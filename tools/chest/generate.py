"""Build the antique chest through the installed Meshy MCP server.

    python tools/chest/generate.py

Task IDs are saved before waiting, so reruns resume without buying another
model. Raw downloads stay in artifacts/chest/source; only the fitted asset
is copied into the game by the preparation step.
"""
import asyncio
import json
import os
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "artifacts/chest"
STATE = ART / "tasks.json"
PROMPT = (
    "One closed antique Vietnamese wooden treasure chest, dark warm teak wood, "
    "beautiful visible wood grain and restrained traditional carved floral panels, "
    "weathered brass corner guards and two narrow brass straps with small rivets. "
    "Broad rectangular lower box and gently curved barrel lid, a very clear straight "
    "horizontal lid seam, two small hinges on the BACK edge, a small flat brass "
    "hasp plate on the front center (NO hanging padlock, NO chain). "
    "Two small iron ring handles on the sides, short wooden feet. "
    "Width 64 cm, depth 42 cm, closed height 54 cm; the lid seam is 36 cm above the feet. "
    "Realistic detailed game prop, no magical glow, no treasure outside the chest, "
    "no ground or scenery, no words, no logos, no people. "
    "Entire chest visible, three-quarter front view slightly from above, "
    "plain light gray background, even soft studio illumination."
)


def key():
    value = os.environ.get("MESHY_API_KEY", "")
    if not value and os.name == "nt":
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment") as handle:
            value = winreg.QueryValueEx(handle, "MESHY_API_KEY")[0]
    if not value:
        raise RuntimeError("MESHY_API_KEY is not set")
    return value


def save(state):
    STATE.write_text(json.dumps(state, indent=2), encoding="utf-8")


async def call(session, name, **args):
    result = await session.call_tool(name, {**args, "response_format": "json"})
    text = "\n".join(c.text for c in result.content if c.type == "text")
    if result.isError:
        raise RuntimeError(f"{name}: {text}")
    if isinstance(result.structuredContent, dict):
        return result.structuredContent
    try:
        value = json.loads(text)
    except json.JSONDecodeError:
        print(text, flush=True)
        raise RuntimeError(f"{name}: expected JSON")
    return value


def task_id(result):
    for field in ("task_id", "id", "result"):
        if isinstance(result.get(field), str):
            return result[field]
    raise RuntimeError(f"No task ID: {result}")


async def wait(session, tid, kind):
    for _ in range(60):
        # MCP marks an expired blocking wait as an error even while the paid
        # task is healthy. Poll without blocking and retain its saved ID.
        result = await call(session, "meshy_get_task_status", task_id=tid,
                            task_type=kind, wait=False)
        print(json.dumps(result, ensure_ascii=True), flush=True)
        if result.get("status") == "SUCCEEDED" or result.get("outcome") == "SUCCEEDED":
            return result
        if result.get("status") in ("FAILED", "CANCELED") or result.get("outcome") in ("FAILED", "CANCELED"):
            raise RuntimeError(f"Meshy task failed: {tid}")
        await asyncio.sleep(60)
    raise RuntimeError(f"Task still running; rerun to resume {tid}")


async def main():
    ART.mkdir(parents=True, exist_ok=True)
    state = json.loads(STATE.read_text(encoding="utf-8")) if STATE.exists() else {}
    params = StdioServerParameters(
        command="cmd", args=["/c", "npx", "-y", "@meshy-ai/meshy-mcp-server"],
        env={**os.environ, "MESHY_API_KEY": key()},
    )
    async with stdio_client(params) as (read, write):
        async with ClientSession(read, write) as session:
            await session.initialize()
            if not state.get("image_task"):
                image = await call(session, "meshy_text_to_image", ai_model="nano-banana-2",
                                   prompt=PROMPT, aspect_ratio="1:1")
                state.update(image_task=task_id(image), prompt=PROMPT)
                save(state)
                print("Image task:", state["image_task"], flush=True)
            if not state.get("image_result"):
                state["image_result"] = await wait(session, state["image_task"], "text-to-image")
                save(state)
            if not state.get("model_task"):
                model = await call(session, "meshy_image_to_3d", input_task_id=state["image_task"],
                                   ai_model="meshy-7.1", target_polycount=9000, should_remesh=True,
                                   should_texture=True, enable_pbr=True, texture_resolution="2k",
                                   target_formats=["glb"], multi_view_thumbnails=True)
                state["model_task"] = task_id(model)
                save(state)
                print("Model task:", state["model_task"], flush=True)
            if not state.get("model_result"):
                state["model_result"] = await wait(session, state["model_task"], "image-to-3d")
                save(state)
            print("Meshy generation finished; task details:", STATE, flush=True)


if __name__ == "__main__":
    asyncio.run(main())
