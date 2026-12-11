"""HTTP API for Nectar sync. All changes arrive already encrypted."""

from __future__ import annotations

import os
import re
import time
from pathlib import Path

from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

from . import __version__
from .db import Store

MAX_BLOB = 2_000_000  # one sealed change; a whole-book snapshot fits easily
MAX_BATCH = 500
PAGE = 500

# Files (bills, invoices) only pass through: a phone leaves one here, sealed,
# and the Mac takes it into Google Drive and deletes it. Parts stay under the
# proxy's 10 MB request limit.
MAX_PART = 8 * 1024 * 1024
MAX_FILE = 200 * 1024 * 1024
MAX_RELAY = 2 * 1024 * 1024 * 1024  # everything waiting, together
FILE_DAYS = 30
_FILE_ID = re.compile(r"^[A-Za-z0-9_-]{1,64}$")


class SetupBody(BaseModel):
    code: str = Field(max_length=64)
    device_name: str = Field(default="Device", max_length=60)


class JoinBody(BaseModel):
    invite: str = Field(max_length=64)
    device_name: str = Field(default="Device", max_length=60)


class SealedOp(BaseModel):
    id: str = Field(min_length=1, max_length=64)
    blob: str = Field(min_length=1, max_length=MAX_BLOB)


class PushBody(BaseModel):
    ops: list[SealedOp] = Field(max_length=MAX_BATCH)


def create_app(store: Store | None = None) -> FastAPI:
    if store is None:
        store = Store(Path(os.environ.get("NECTAR_DATA", "data")) / "nectar.db")
    app = FastAPI(title="Nectar sync", version=__version__, docs_url=None, redoc_url=None)
    app.state.store = store
    files = store.path.parent / "files"
    files.mkdir(parents=True, exist_ok=True)
    swept = {"at": 0.0}

    def sweep(force: bool = False) -> None:
        """Clears files nobody collected in 30 days, and half-sent parts
        after a day. At most once an hour."""
        now = time.time()
        if not force and now - swept["at"] < 3600:
            return
        swept["at"] = now
        for f in files.iterdir():
            age = now - f.stat().st_mtime
            if (".part" in f.name and age > 86400) or age > FILE_DAYS * 86400:
                f.unlink(missing_ok=True)

    def file_path(file_id: str) -> Path:
        if not _FILE_ID.match(file_id):
            raise HTTPException(400, "Bad file id.")
        return files / file_id

    def waiting_bytes() -> int:
        return sum(f.stat().st_size for f in files.iterdir())

    def device(authorization: str = Header(default="")) -> dict:
        token = authorization.removeprefix("Bearer ").strip()
        row = store.device_for_token(token) if token else None
        if row is None:
            raise HTTPException(401, "This device isn’t signed in. Set up sync again.")
        return dict(row)

    @app.get("/v1/health")
    def health():
        return {"status": "ok", "version": __version__, "ready": store.has_devices()}

    @app.post("/v1/setup")
    def setup(body: SetupBody):
        """First device (or recovery): trade a setup code from the droplet
        for a device sign-in."""
        if not store.use_code("setup", body.code):
            raise HTTPException(403, "That setup code is wrong, used or expired.")
        device_id, token = store.add_device(body.device_name)
        return {"device_id": device_id, "token": token}

    @app.post("/v1/invites")
    def invite(me: dict = Depends(device)):
        """A signed-in device makes a 15-minute code for a new device."""
        return {"invite": store.new_code("invite"), "minutes": 15}

    @app.post("/v1/join")
    def join(body: JoinBody):
        if not store.use_code("invite", body.invite):
            raise HTTPException(403, "That join code is used or expired. Make a new one.")
        device_id, token = store.add_device(body.device_name)
        return {"device_id": device_id, "token": token}

    @app.post("/v1/ops")
    def push(body: PushBody, me: dict = Depends(device)):
        last = store.push(me["id"], [(o.id, o.blob) for o in body.ops])
        return {"stored": len(body.ops), "last_seq": last}

    @app.get("/v1/ops")
    def pull(
        since: int = Query(default=0, ge=0),
        limit: int = Query(default=PAGE, ge=1, le=PAGE),
        me: dict = Depends(device),
    ):
        ops, last, more = store.pull(since, limit)
        return {"ops": ops, "last_seq": last, "more": more}

    @app.put("/v1/files/{file_id}")
    async def put_file(
        file_id: str,
        request: Request,
        part: int = Query(default=0, ge=0),
        parts: int = Query(default=1, ge=1, le=MAX_FILE // MAX_PART + 1),
        me: dict = Depends(device),
    ):
        """One part of a sealed file. The file is whole once every part
        has arrived."""
        sweep()
        target = file_path(file_id)
        if part >= parts:
            raise HTTPException(400, "Bad part number.")
        body = await request.body()
        if not body or len(body) > MAX_PART:
            raise HTTPException(413, "Each part must be 1 byte to 8 MB.")
        if waiting_bytes() + len(body) > MAX_RELAY:
            raise HTTPException(507, "The server's file relay is full. Open Nectar on the Mac so it collects the waiting files.")
        tmp = files / f"{file_id}.part{part}.tmp"
        tmp.write_bytes(body)
        tmp.rename(files / f"{file_id}.part{part}")
        have = [files / f"{file_id}.part{i}" for i in range(parts)]
        if not all(p.exists() for p in have):
            return {"stored": part, "complete": False}
        whole = files / f"{file_id}.tmp"
        with whole.open("wb") as out:
            for p in have:
                out.write(p.read_bytes())
        if whole.stat().st_size > MAX_FILE:
            whole.unlink()
            for p in have:
                p.unlink(missing_ok=True)
            raise HTTPException(413, "Files can be up to 200 MB.")
        whole.rename(target)
        for p in have:
            p.unlink(missing_ok=True)
        return {"stored": part, "complete": True, "size": target.stat().st_size}

    @app.get("/v1/files/{file_id}")
    def get_file(file_id: str, me: dict = Depends(device)):
        sweep()
        p = file_path(file_id)
        if not p.exists():
            raise HTTPException(404, "That file isn't waiting on the server.")
        return FileResponse(p, media_type="application/octet-stream")

    @app.delete("/v1/files/{file_id}")
    def delete_file(file_id: str, me: dict = Depends(device)):
        p = file_path(file_id)
        p.unlink(missing_ok=True)
        for part in files.glob(f"{file_id}.part*"):
            part.unlink(missing_ok=True)
        return {"deleted": file_id}

    @app.get("/v1/files")
    def list_files(me: dict = Depends(device)):
        """What's waiting, so devices can tell what to collect."""
        sweep()
        return {
            "files": sorted(
                f.name for f in files.iterdir() if "." not in f.name
            ),
            "bytes": waiting_bytes(),
        }

    @app.get("/v1/devices")
    def devices(me: dict = Depends(device)):
        return {"devices": store.devices(), "you": me["id"]}

    @app.delete("/v1/devices/{device_id}")
    def remove(device_id: str, me: dict = Depends(device)):
        if not store.revoke(device_id):
            raise HTTPException(404, "No such device.")
        return {"removed": device_id}

    return app
