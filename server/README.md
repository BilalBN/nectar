# Nectar sync server

Stores only encrypted changes and the devices allowed to read them. It can't read your book: the key stays on your devices.

| | |
| --- | --- |
| `nectar_server/app.py` | HTTP API: setup, invites, join, push/pull, devices |
| `nectar_server/db.py` | SQLite storage |
| `python -m nectar_server` | `serve`, `setup-code`, `status`, `backup`, `restore`, `reset` |

On the droplet use `deploy/droplet/setup.sh`. To try it on the Mac: `bash tools/test-server.sh`.

```bash
pip install -r requirements-dev.txt && python -m pytest
```
