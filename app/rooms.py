from __future__ import annotations

import asyncio
import json
import logging
import time
import uuid
from pathlib import Path
from typing import Any

from app.memory import append_note, delete_note, memory_prompt, read_notes
from app.schemas import SessionCreate

logger = logging.getLogger("starbot.rooms")


def _visible_history(messages: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Finished, non-empty transcript entries.

    Pending placeholders are the replies being generated right now, so they
    are skipped without discarding the previous member's finished reply.
    """
    return [
        item
        for item in messages
        if item.get("status") != "pending" and (item.get("text") or "").strip()
    ]


def _wait_outcome(
    status: str, error: str | None, timeout_message: str
) -> tuple[str, str] | None:
    """Terminal result for a finished/blocked session, or None to keep waiting."""
    if status == "waiting_confirmation":
        return ("这条回复需要审批，请打开对应会话处理后再回到房间。", "error")
    if status == "paused":
        return ("这条回复已暂停，请打开对应会话继续后再回到房间。", "error")
    if status == "error":
        return (error or "运行失败", "error")
    return None


class RoomNotFoundError(Exception):
    pass


class RoomBusyError(Exception):
    pass


class RoomService:
    """Group chat where every member is an Agent.

    A room keeps its own transcript. Each reply is produced by a real session
    (one session per room+bot, reused for continuity) with the room transcript
    injected as context.
    """

    def __init__(self, manager: Any, settings: Any) -> None:
        self._manager = manager
        self._settings = settings

    # ------------------------------------------------------------- storage

    def _path(self, room_id: str) -> Path:
        return self._settings.data_dir / "rooms" / room_id / "messages.json"

    def _memory_path(self, room_id: str) -> Path:
        return self._settings.data_dir / "rooms" / room_id / "memory.jsonl"

    def memory_notes(self, room_id: str) -> list[dict[str, Any]]:
        return read_notes(self._memory_path(room_id))

    def add_memory(self, room_id: str, text: str) -> dict[str, Any]:
        if self._manager.store.get_room(room_id) is None:
            raise RoomNotFoundError(room_id)
        return append_note(self._memory_path(room_id), text, source="manual")

    def delete_memory(self, room_id: str, note_id: str) -> bool:
        if self._manager.store.get_room(room_id) is None:
            raise RoomNotFoundError(room_id)
        return delete_note(self._memory_path(room_id), note_id)

    def read_messages(self, room_id: str) -> list[dict[str, Any]]:
        path = self._path(room_id)
        if not path.exists():
            return []
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return []
        return data if isinstance(data, list) else []

    def _write_messages(self, room_id: str, messages: list[dict[str, Any]]) -> None:
        path = self._path(room_id)
        path.parent.mkdir(parents=True, exist_ok=True)
        temp = path.with_suffix(".tmp")
        temp.write_text(json.dumps(messages, ensure_ascii=False), encoding="utf-8")
        temp.replace(path)

    def _append(self, room_id: str, message: dict[str, Any]) -> dict[str, Any]:
        messages = self.read_messages(room_id)
        messages.append(message)
        self._write_messages(room_id, messages[-400:])
        return message

    def _update_message(
        self, room_id: str, message_id: str, **fields: Any
    ) -> None:
        messages = self.read_messages(room_id)
        for item in messages:
            if item.get("id") == message_id:
                item.update(fields)
                break
        self._write_messages(room_id, messages)

    # --------------------------------------------------------------- views

    def _members(self, room: dict[str, Any]) -> list[dict[str, Any]]:
        bots = {bot["id"]: bot for bot in self._manager.store.list_bots()}
        members: list[dict[str, Any]] = []
        for bot_id in room.get("member_ids") or []:
            bot = bots.get(bot_id)
            if bot:
                members.append(
                    {
                        "id": bot["id"],
                        "name": bot["name"],
                        "emoji": bot["emoji"],
                        "avatar": bot.get("avatar") or "avatar-user",
                        "preset": bot["preset"],
                    }
                )
        return members

    def room_view(self, room: dict[str, Any]) -> dict[str, Any]:
        messages = self.read_messages(room["id"])
        last = next((m for m in reversed(messages) if m.get("text")), None)
        return {
            "id": room["id"],
            "name": room["name"],
            "emoji": room["emoji"],
            "mode": room.get("mode") or "single",
            "member_ids": room.get("member_ids") or [],
            "members": self._members(room),
            "memory_count": len(self.memory_notes(room["id"])),
            "last_message": (
                {
                    "text": (last.get("text") or "")[:80],
                    "bot_name": last.get("bot_name") or "你",
                }
                if last
                else None
            ),
            "updated_at": room["updated_at"],
        }

    def list_rooms(self) -> list[dict[str, Any]]:
        return [self.room_view(room) for room in self._manager.store.list_rooms()]

    def get_room(self, room_id: str) -> dict[str, Any] | None:
        room = self._manager.store.get_room(room_id)
        return self.room_view(room) if room else None

    # ------------------------------------------------------------ lifecycle

    def create(
        self,
        name: str,
        emoji: str,
        member_ids: list[str],
        mode: str = "single",
    ) -> dict[str, Any]:
        clean = [bot_id for bot_id in dict.fromkeys(member_ids) if bot_id]
        if not clean:
            raise ValueError("at least one member is required")
        known = {bot["id"] for bot in self._manager.store.list_bots()}
        if any(bot_id not in known for bot_id in clean):
            raise ValueError("unknown bot in members")
        now = time.strftime("%Y-%m-%dT%H:%M:%S+00:00", time.gmtime())
        record = {
            "id": str(uuid.uuid4()),
            "name": name.strip() or "新房间",
            "emoji": emoji.strip() or "👥",
            "mode": mode if mode in ("single", "roundtable") else "single",
            "member_ids": clean,
            "created_at": now,
            "updated_at": now,
        }
        self._manager.store.create_room(record)
        return self.room_view(record)

    def update(self, room_id: str, **fields: Any) -> dict[str, Any]:
        room = self._manager.store.get_room(room_id)
        if room is None:
            raise RoomNotFoundError(room_id)
        clean: dict[str, Any] = {}
        if fields.get("name") is not None:
            clean["name"] = str(fields["name"]).strip() or room["name"]
        if fields.get("emoji") is not None:
            clean["emoji"] = str(fields["emoji"]).strip() or room["emoji"]
        if fields.get("mode") is not None:
            clean["mode"] = (
                fields["mode"] if fields["mode"] in ("single", "roundtable") else "single"
            )
        if fields.get("member_ids") is not None:
            members = [bot_id for bot_id in dict.fromkeys(fields["member_ids"]) if bot_id]
            if not members:
                raise ValueError("at least one member is required")
            clean["member_ids"] = members
        self._manager.store.update_room(room_id, **clean)
        return self.room_view(self._manager.store.get_room(room_id) or room)

    def delete(self, room_id: str) -> None:
        if self._manager.store.get_room(room_id) is None:
            raise RoomNotFoundError(room_id)
        self._manager.store.delete_room(room_id)
        path = self._path(room_id)
        if path.exists():
            path.unlink(missing_ok=True)

    # -------------------------------------------------------------- chatting

    def _pick_responder(
        self,
        members: list[dict[str, Any]],
        messages: list[dict[str, Any]],
        content: str,
    ) -> dict[str, Any]:
        for member in members:
            if f"@{member['name']}" in content:
                return member
        counts = {member["id"]: 0 for member in members}
        for message in messages:
            if message.get("role") == "agent" and message.get("bot_id") in counts:
                counts[message["bot_id"]] += 1
        return min(members, key=lambda member: counts[member["id"]])

    def _build_prompt(
        self,
        room: dict[str, Any],
        members: list[dict[str, Any]],
        bot: dict[str, Any],
        history: list[dict[str, Any]],
        content: str,
    ) -> str:
        names = "、".join(f"{m['emoji']}{m['name']}" for m in members)
        memory = memory_prompt(self._memory_path(room["id"]), limit=30, max_chars=2500)
        lines = [
            f"【群聊「{room['name']}」】",
            f"成员：{names}",
            "",
        ]
        if memory:
            lines.extend([memory.strip(), ""])
        lines.append("最近的对话：")
        for item in history[-6:]:
            speaker = item.get("bot_name") or "用户"
            text = (item.get("text") or "").strip()
            if text:
                lines.append(f"{speaker}：{text[:300]}")
        lines.extend(
            [
                "",
                f"你是 {bot['emoji']}{bot['name']}。只回复你这一条，不要替其他成员说话，也不要复述群聊规则。",
                f"用户：{content}",
            ]
        )
        return "\n".join(lines)

    async def send(self, room_id: str, content: str) -> dict[str, Any]:
        room = self._manager.store.get_room(room_id)
        if room is None:
            raise RoomNotFoundError(room_id)
        text = " ".join(content.split()).strip()
        if not text:
            raise ValueError("message is empty")

        messages = self.read_messages(room_id)
        if any(m.get("status") == "pending" for m in messages):
            raise RoomBusyError("room is waiting for a reply")

        members = self._members(room)
        if not members:
            raise ValueError("room has no available members")
        mode = room.get("mode") or "single"
        bot = self._pick_responder(members, messages, text)

        user_message = {
            "id": str(uuid.uuid4()),
            "role": "user",
            "text": text,
            "bot_id": "",
            "bot_name": "",
            "bot_emoji": "",
            "bot_avatar": "",
            "created_at": time.strftime("%Y-%m-%dT%H:%M:%S+00:00", time.gmtime()),
            "status": "done",
        }
        responders = members if mode == "roundtable" else [bot]
        placeholders = []
        for responder in responders:
            placeholders.append(
                {
                    "id": str(uuid.uuid4()),
                    "role": "agent",
                    "text": "",
                    "bot_id": responder["id"],
                    "bot_name": responder["name"],
                    "bot_emoji": responder["emoji"],
                    "bot_avatar": responder.get("avatar") or "avatar-user",
                    "created_at": time.strftime(
                        "%Y-%m-%dT%H:%M:%S+00:00", time.gmtime()
                    ),
                    "status": "pending",
                }
            )
        self._write_messages(room_id, messages + [user_message] + placeholders)
        self._manager.store.update_room(room_id, updated_at=self._now())

        first = responders[0]
        first_prompt = self._build_prompt(room, members, first, messages, text)
        if mode == "roundtable":
            asyncio.create_task(
                self._roundtable(room, members, placeholders, text, first_prompt)
            )
        else:
            asyncio.create_task(
                self._fill(room, first, placeholders[0]["id"], first_prompt)
            )
        return {
            "messages": self.read_messages(room_id),
            "pending": True,
            "responder": {
                "id": first["id"],
                "name": first["name"],
                "emoji": first["emoji"],
            },
            "responders": [
                {"id": m["id"], "name": m["name"], "emoji": m["emoji"]}
                for m in responders
            ],
        }

    async def _roundtable(
        self,
        room: dict[str, Any],
        members: list[dict[str, Any]],
        placeholders: list[dict[str, Any]],
        content: str,
        first_prompt: str,
    ) -> None:
        for index, (member, placeholder) in enumerate(
            zip(members, placeholders)
        ):
            prompt = first_prompt if index == 0 else self._build_prompt(
                room,
                members,
                member,
                _visible_history(self.read_messages(room["id"])),
                content,
            )
            await self._fill(room, member, placeholder["id"], prompt)

    async def _fill(
        self,
        room: dict[str, Any],
        bot: dict[str, Any],
        message_id: str,
        prompt: str,
    ) -> None:
        try:
            runtime = await self._session_for(room, bot)
            before = runtime.info().last_seq
            await runtime.send_message(prompt)
            text, status = await self._wait(runtime, before)
            self._update_message(
                room["id"], message_id, text=text, status=status
            )
        except Exception as exc:  # noqa: BLE001 - surfaced in the room
            logger.exception("room reply failed for %s", room["id"])
            self._update_message(
                room["id"],
                message_id,
                text=f"回复失败：{exc}"[:400],
                status="error",
            )
        finally:
            self._manager.store.update_room(room["id"], updated_at=self._now())

    async def _session_for(self, room: dict[str, Any], bot: dict[str, Any]) -> Any:
        wanted_room = room["id"]
        wanted_bot = bot["id"]
        for record in self._manager.store.list():
            metadata = record.get("metadata") or {}
            if (
                metadata.get("room_id") == wanted_room
                and metadata.get("bot_id") == wanted_bot
            ):
                return await self._manager.get(record["id"])
        return await self._manager.create(
            SessionCreate(
                bot_id=wanted_bot,
                title=f"{room['name']} · {bot['name']}",
                metadata={"room_id": wanted_room, "room_name": room["name"]},
            )
        )

    async def _wait(self, runtime: Any, before: int) -> tuple[str, str]:
        deadline = time.time() + 600
        while time.time() < deadline:
            await asyncio.sleep(3)
            info = runtime.info()
            outcome = _wait_outcome(info.status, info.error, "回复超时")
            if outcome is not None:
                return outcome
            if info.status == "idle":
                frames = runtime.event_tail(before)
                for frame in reversed(frames):
                    if (
                        frame.get("type") == "message"
                        and frame["data"].get("source") == "agent"
                        and str(frame["data"].get("content") or "").strip()
                    ):
                        return (str(frame["data"]["content"]).strip(), "done")
                return ("（没有返回内容）", "error")
        return ("回复超时", "error")

    @staticmethod
    def _now() -> str:
        return time.strftime("%Y-%m-%dT%H:%M:%S+00:00", time.gmtime())
