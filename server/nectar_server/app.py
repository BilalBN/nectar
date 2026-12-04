"""HTTP API for Nectar sync. All changes arrive already encrypted."""

from __future__ import annotations

import os
from pathlib import Path

from fastapi import Depends, FastAPI, Header, HTTPException, Query
from pydantic import BaseModel, Field

from . import __version__
from .db import Store

MAX_BLOB = 2_000_000  # one sealed change; a whole-book snapshot fits easily
MAX_BATCH = 500
PAGE = 500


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

    @app.get("/v1/devices")
    def devices(me: dict = Depends(device)):
        return {"devices": store.devices(), "you": me["id"]}

    @app.delete("/v1/devices/{device_id}")
    def remove(device_id: str, me: dict = Depends(device)):
        if not store.revoke(device_id):
            raise HTTPException(404, "No such device.")
        return {"removed": device_id}

    return app
