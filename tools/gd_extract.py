"""Extracts the GDScript corpus as graphify extraction JSON.

    python tools/gd_extract.py

Graphify's detector does not know .gd files, so the game's 360+ scripts were
invisible to it. This scans every .gd under the repo (skipping .superpowers,
artifacts, graphify-out) and emits a .graphify_gd.json fragment:

  file node   id = normalized path stem            (file_type "code")
  symbol node id = {stem}_{func|const|var|signal}  (file_type "code")
  edges       contains    file -> symbol
              references  file -> file (preload / load / extends res://)
              calls       symbol -> symbol within the same file (name match)

Merge it with the AST + semantic fragments before build_from_json:
  extraction = ast + semantic + gd
"""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKIP_DIRS = {".superpowers", "artifacts", "graphify-out", ".git", "baked", ".godot"}

RE_FUNC = re.compile(r"^\s*(?:static\s+)?func\s+([A-Za-z_]\w*)")
RE_CONST = re.compile(r"^\s*const\s+([A-Za-z_]\w*)")
RE_SIGNAL = re.compile(r"^\s*signal\s+([A-Za-z_]\w*)")
RE_VAR = re.compile(r"^\s*(?:@\w+\s+)*var\s+([A-Za-z_]\w*)")
RE_CLASSNAME = re.compile(r"^\s*class_name\s+([A-Za-z_]\w*)")
RE_RES = re.compile(r'(?:preload|load|extends)\s*\(?\s*"res://([^"]+\.gd)"')
RE_CALL = re.compile(r"\b([a-zA-Z_]\w*)\s*\(")


def norm_stem(rel: Path) -> str:
    parts = [re.sub(r"[^a-z0-9]", "_", p.lower()) for p in rel.with_suffix("").parts]
    return "_".join(parts)


def main() -> None:
    files = sorted(
        p for p in ROOT.rglob("*.gd")
        if not any(part in SKIP_DIRS or part.startswith(".") for part in p.relative_to(ROOT).parts[:-1])
    )
    by_stem = {}  # rel posix -> stem id
    for p in files:
        by_stem[p.relative_to(ROOT).as_posix()] = norm_stem(p.relative_to(ROOT))

    nodes, edges = [], []
    seen_ids = set()

    def add_node(nid, label, source_file, loc=None):
        if nid in seen_ids:
            return
        seen_ids.add(nid)
        nodes.append({
            "id": nid, "label": label, "file_type": "code",
            "source_file": source_file,
            "source_location": ("L%d" % loc) if loc else None,
            "source_url": None, "captured_at": None, "author": None, "contributor": None,
        })

    for p in files:
        rel = p.relative_to(ROOT).as_posix()
        stem = by_stem[rel]
        add_node(stem, p.name, rel)
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        # resolve res:// references -> file nodes (targets may not exist yet)
        for m in RE_RES.finditer(text):
            target = m.group(1)
            tstem = norm_stem(Path(target))
            add_node(tstem, Path(target).name, target)
            edges.append({
                "source": stem, "target": tstem, "relation": "references",
                "confidence": "EXTRACTED", "confidence_score": 1.0,
                "source_file": rel, "source_location": None, "weight": 1.0,
            })
        funcs = {}  # name -> (id, lineno)
        for ln, line in enumerate(text.splitlines(), 1):
            for rex, kind in ((RE_FUNC, "func"), (RE_CONST, "const"), (RE_SIGNAL, "signal"), (RE_VAR, "var"), (RE_CLASSNAME, "class")):
                mm = rex.match(line)
                if not mm:
                    continue
                name = mm.group(1)
                nid = f"{stem}_{re.sub(r'[^a-z0-9]', '_', name.lower())}"
                add_node(nid, name, rel, ln)
                edges.append({
                    "source": stem, "target": nid, "relation": "contains",
                    "confidence": "EXTRACTED", "confidence_score": 1.0,
                    "source_file": rel, "source_location": "L%d" % ln, "weight": 1.0,
                })
                if kind == "func":
                    funcs[name] = (nid, ln)
                break
        # intra-file call edges: func -> func when the callee's name appears
        # inside the caller's body (cheap heuristic; GDScript is not parsed).
        lines = text.splitlines()
        bounds = sorted(l for _, l in funcs.values()) + [len(lines) + 1]
        for name, (nid, ln) in funcs.items():
            end = next((b for b in bounds if b > ln), len(lines) + 1)
            body = "\n".join(lines[ln:end - 1])
            for other, (oid, oln) in funcs.items():
                if other == name:
                    continue
                if RE_CALL.search(body) and re.search(r"\b%s\s*\(" % re.escape(other), body):
                    edges.append({
                        "source": nid, "target": oid, "relation": "calls",
                        "confidence": "EXTRACTED", "confidence_score": 1.0,
                        "source_file": rel, "source_location": "L%d" % ln, "weight": 1.0,
                    })

    out = {"nodes": nodes, "edges": edges, "hyperedges": [], "input_tokens": 0, "output_tokens": 0}
    dest = ROOT / "graphify-out" / ".graphify_gd.json"
    dest.parent.mkdir(exist_ok=True)
    dest.write_text(json.dumps(out, indent=2, ensure_ascii=False), encoding="utf-8")
    print("gd extract: %d files -> %d nodes, %d edges -> %s" % (len(files), len(nodes), len(edges), dest))


if __name__ == "__main__":
    main()
