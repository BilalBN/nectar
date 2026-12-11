from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from nectar_server.__main__ import main
from nectar_server.app import create_app
from nectar_server.db import Store


@pytest.fixture()
def store(tmp_path):
    s = Store(tmp_path / "nectar.db")
    yield s
    s.close()


@pytest.fixture()
def client(store):
    return TestClient(create_app(store))


def first_device(client, store, name="Mac"):
    code = store.new_code("setup")
    r = client.post("/v1/setup", json={"code": code.lower(), "device_name": name})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['token']}"}


def test_health(client):
    r = client.get("/v1/health")
    assert r.json()["status"] == "ok"
    assert r.json()["ready"] is False


def test_setup_code_works_once(client, store):
    code = store.new_code("setup")
    assert client.post("/v1/setup", json={"code": code}).status_code == 200
    assert client.post("/v1/setup", json={"code": code}).status_code == 403
    assert client.post("/v1/setup", json={"code": "AAAA-BBBB-CCCC-DDDD"}).status_code == 403


def test_expired_codes_are_refused(client, store, monkeypatch):
    code = store.new_code("setup")
    import nectar_server.db as db

    monkeypatch.setattr(db, "_now", lambda: 10**12)
    assert client.post("/v1/setup", json={"code": code}).status_code == 403


def test_everything_needs_a_signed_in_device(client):
    assert client.get("/v1/ops").status_code == 401
    assert client.post("/v1/ops", json={"ops": []}).status_code == 401
    assert client.post("/v1/invites").status_code == 401
    assert client.get("/v1/ops", headers={"Authorization": "Bearer nope"}).status_code == 401


def test_invite_and_join(client, store):
    mac = first_device(client, store)
    invite = client.post("/v1/invites", headers=mac).json()["invite"]
    r = client.post("/v1/join", json={"invite": invite, "device_name": "Nothing Phone"})
    assert r.status_code == 200
    phone = {"Authorization": f"Bearer {r.json()['token']}"}
    assert client.post("/v1/join", json={"invite": invite}).status_code == 403
    names = [d["name"] for d in client.get("/v1/devices", headers=phone).json()["devices"]]
    assert names == ["Mac", "Nothing Phone"]


def test_push_and_pull_in_order_without_duplicates(client, store):
    mac = first_device(client, store)
    ops = [{"id": f"op{i}", "blob": f"sealed-{i}"} for i in range(5)]
    assert client.post("/v1/ops", json={"ops": ops}, headers=mac).json()["last_seq"] == 5
    # Retrying the same push after a dropped connection stores nothing new.
    assert client.post("/v1/ops", json={"ops": ops[:2]}, headers=mac).json()["last_seq"] == 5

    r = client.get("/v1/ops?since=0&limit=3", headers=mac).json()
    assert [o["id"] for o in r["ops"]] == ["op0", "op1", "op2"]
    assert r["more"] is True and r["last_seq"] == 3
    r = client.get(f"/v1/ops?since={r['last_seq']}", headers=mac).json()
    assert [o["id"] for o in r["ops"]] == ["op3", "op4"]
    assert r["more"] is False
    r = client.get("/v1/ops?since=5", headers=mac).json()
    assert r["ops"] == [] and r["last_seq"] == 5


def test_removed_device_is_locked_out(client, store):
    mac = first_device(client, store)
    invite = client.post("/v1/invites", headers=mac).json()["invite"]
    j = client.post("/v1/join", json={"invite": invite, "device_name": "Old phone"}).json()
    phone = {"Authorization": f"Bearer {j['token']}"}
    assert client.delete(f"/v1/devices/{j['device_id']}", headers=mac).status_code == 200
    assert client.get("/v1/ops", headers=phone).status_code == 401


def test_oversized_and_bad_requests_are_refused(client, store):
    mac = first_device(client, store)
    big = {"ops": [{"id": "x", "blob": "a" * 2_000_001}]}
    assert client.post("/v1/ops", json=big, headers=mac).status_code == 422
    assert client.get("/v1/ops?since=-1", headers=mac).status_code == 422


def test_cli_setup_code_backup_and_restore(tmp_path, monkeypatch, capsys):
    monkeypatch.setenv("NECTAR_DATA", str(tmp_path / "data"))
    assert main(["setup-code"]) == 0
    assert "Setup code:" in capsys.readouterr().out

    s = Store(tmp_path / "data" / "nectar.db")
    dev, _ = s.add_device("Mac")
    s.push(dev, [("a", "sealed")])
    s.close()
    backup = tmp_path / "b.db"
    assert main(["backup", str(backup)]) == 0
    assert main(["restore", str(backup)]) == 1  # needs --force
    (tmp_path / "data" / "nectar.db").unlink()
    assert main(["restore", str(backup), "--force"]) == 0
    s = Store(tmp_path / "data" / "nectar.db")
    assert s.stats() == {"ops": 1, "devices": 1}
    bad = tmp_path / "bad.db"
    bad.write_text("nope")
    assert main(["restore", str(bad), "--force"]) == 1


def test_reset_starts_over(tmp_path, monkeypatch, capsys):
    monkeypatch.setenv("NECTAR_DATA", str(tmp_path / "data"))
    s = Store(tmp_path / "data" / "nectar.db")
    dev, _ = s.add_device("Mac")
    s.push(dev, [("a", "sealed")])
    s.close()
    assert main(["reset"]) == 1
    assert main(["reset", "--force"]) == 0
    s = Store(tmp_path / "data" / "nectar.db")
    assert s.stats() == {"ops": 0, "devices": 0}
    assert s.has_devices() is False


def test_files_pass_through_in_parts(client, store):
    h = first_device(client, store)
    data = bytes(range(256)) * 100
    r = client.put("/v1/files/f1?part=1&parts=2", content=data[12800:], headers=h)
    assert r.json()["complete"] is False
    assert client.get("/v1/files/f1", headers=h).status_code == 404
    r = client.put("/v1/files/f1?part=0&parts=2", content=data[:12800], headers=h)
    assert r.json()["complete"] is True
    assert client.get("/v1/files", headers=h).json()["files"] == ["f1"]
    assert client.get("/v1/files/f1", headers=h).content == data
    assert client.delete("/v1/files/f1", headers=h).status_code == 200
    assert client.get("/v1/files/f1", headers=h).status_code == 404
    assert client.get("/v1/files", headers=h).json() == {"files": [], "bytes": 0}


def test_files_need_a_device_and_a_clean_id(client, store):
    assert client.put("/v1/files/f1", content=b"x").status_code == 401
    h = first_device(client, store)
    assert client.put("/v1/files/..%2Fx", content=b"x", headers=h).status_code in (400, 404)
    assert client.put("/v1/files/a.b", content=b"x", headers=h).status_code == 400
    assert client.put("/v1/files/f2", content=b"", headers=h).status_code == 413


def test_old_files_are_cleared(client, store, tmp_path):
    import os
    import time

    h = first_device(client, store)
    client.put("/v1/files/old", content=b"x", headers=h)
    p = store.path.parent / "files" / "old"
    past = time.time() - 31 * 86400
    os.utime(p, (past, past))
    # The sweep runs at most hourly; a fresh app sweeps on first use.
    fresh = TestClient(create_app(store))
    assert fresh.get("/v1/files", headers=h).json()["files"] == []
