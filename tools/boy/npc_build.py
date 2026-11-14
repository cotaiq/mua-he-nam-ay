"""Turn a Meshy-rigged villager into a game-ready rig.

    python tools/boy/npc_build.py <name> <rigged.glb>

Writes assets/characters/npc/<name>.glb: the Meshy mesh (scaled to 1.3 m in
bind space; RealismCharacters scales the model node to the person's height)
on the Quaternius skeleton whose joints sit on Meshy's joints, with Meshy's
weights (fingers split by distance to the finger bones). Same steps as the
player (rig_boy.py, then meshy_weights.py); the npz is written next to the
rigged file.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
from gltf_io import acc, load  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]


def npz_from_rigged(rigged: Path, out: Path) -> None:
    g, b = load(str(rigged))
    pr = g.meshes[0].primitives[0]
    sk = g.skins[0]
    names = [g.nodes[j].name for j in sk.joints]
    p = acc(g, b, pr.attributes.POSITION)
    J = acc(g, b, pr.attributes.JOINTS_0).astype(int)
    Wt = acc(g, b, pr.attributes.WEIGHTS_0)
    W = np.zeros((len(p), len(names)))
    for c in range(4):
        np.add.at(W, (np.arange(len(p)), J[:, c]), Wt[:, c])
    ibm = acc(g, b, sk.inverseBindMatrices).reshape(-1, 4, 4).transpose(0, 2, 1)
    heads = np.array([np.linalg.inv(m)[:3, 3] for m in ibm])
    tob = lambda a: np.stack([a[:, 0], -a[:, 2], a[:, 1]], 1)  # glTF -> Blender axes
    np.savez(out, co=tob(p), W=W, names=np.array(names), heads=tob(heads), tails=tob(heads))


def main():
    name, rigged = sys.argv[1], Path(sys.argv[2])
    npz = rigged.with_suffix(".npz")
    npz_from_rigged(rigged, npz)
    out = ROOT / "assets/characters/npc" / (name + ".glb")
    out.parent.mkdir(parents=True, exist_ok=True)
    py = sys.executable
    subprocess.run([py, str(ROOT / "tools/boy/rig_boy.py"), str(rigged), "--old=assets/characters/scholar/scholar_rig.glb",
                    "--out=" + str(out.relative_to(ROOT)), "--mat=" + name, "--arm_fit=0"], check=True)
    subprocess.run([py, str(ROOT / "tools/boy/meshy_weights.py"), "--npz=" + str(npz.relative_to(ROOT)),
                    "--rig=" + str(out.relative_to(ROOT)), "--out=" + str(out.relative_to(ROOT)), "--fingers=geo"], check=True)
    print("NPC", name, "->", out)


if __name__ == "__main__":
    main()
