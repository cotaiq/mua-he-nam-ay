"""Regression checks for the MCP's structured task responses (no paid calls)."""
import asyncio
import importlib.util
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import AsyncMock, patch


class QueuedSession:
    def __init__(self):
        self.polls = 0

    async def call_tool(self, _name, args):
        self.polls += 1
        pending = self.polls == 1
        return SimpleNamespace(
            isError=pending and args.get("wait", False),
            structuredContent={"status": "PENDING" if pending else "SUCCEEDED", "task_id": "saved-task"},
            content=[SimpleNamespace(type="text", text="# Still Running" if pending else "# Task Completed")],
        )

spec = importlib.util.spec_from_file_location("chest_generate", Path(__file__).with_name("generate.py"))
generate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generate)


class Session:
    async def call_tool(self, _name, _args):
        return SimpleNamespace(
            isError=False,
            structuredContent={"status": "SUCCEEDED", "task_id": "saved-task"},
            content=[SimpleNamespace(type="text", text="# Task Completed\n100% — SUCCEEDED")],
        )


class ResponseTests(unittest.TestCase):
    def test_task_status_uses_structured_content_not_markdown(self):
        result = asyncio.run(generate.call(Session(), "meshy_get_task_status", task_id="saved-task"))
        self.assertEqual(result["status"], "SUCCEEDED")
        self.assertEqual(generate.task_id(result), "saved-task")

    def test_pending_model_keeps_waiting_for_the_same_task(self):
        session = QueuedSession()
        with patch.object(generate.asyncio, "sleep", new_callable=AsyncMock) as sleep:
            result = asyncio.run(generate.wait(session, "saved-task", "image-to-3d"))
        self.assertEqual(result["status"], "SUCCEEDED")
        self.assertEqual(session.polls, 2)
        sleep.assert_awaited_once_with(60)


if __name__ == "__main__":
    unittest.main()
