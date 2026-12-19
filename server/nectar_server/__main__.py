"""Command line for the Nectar sync server.

    python -m nectar_server serve [--port 8000]
    python -m nectar_server setup-code      # code for the first device, or recovery
    python -m nectar_server status
    python -m nectar_server backup FILE      # consistent copy of the database
    python -m nectar_server restore FILE --force
    python -m nectar_server reset --force    # erase everything (start over)
"""

from __future__ import annotations

import argparse
import os
import shutil
import sqlite3
import sys
from pathlib import Path

from .db import SETUP_CODE_HOURS, Store


def data_dir() -> Path:
    return Path(os.environ.get("NECTAR_DATA", "data"))


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="nectar_server")
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("serve")
    s.add_argument("--host", default="0.0.0.0")
    s.add_argument("--port", type=int, default=8000)
    sub.add_parser("setup-code")
    sub.add_parser("status")
    b = sub.add_parser("backup")
    b.add_argument("file")
    r = sub.add_parser("restore")
    r.add_argument("file")
    r.add_argument("--force", action="store_true")
    z = sub.add_parser("reset")
    z.add_argument("--force", action="store_true")
    args = p.parse_args(argv)

    db_path = data_dir() / "nectar.db"

    if args.cmd == "serve":
        import uvicorn

        from .app import create_app

        uvicorn.run(create_app(Store(db_path)), host=args.host, port=args.port,
                    proxy_headers=True, forwarded_allow_ips="*")
        return 0

    if args.cmd == "setup-code":
        code = Store(db_path).new_code("setup")
        print(f"Setup code: {code}")
        print(f"Valid for {SETUP_CODE_HOURS} hours, once. Enter it in Nectar on your Mac:")
        print("Settings → Sync → Set up sync.")
        return 0

    if args.cmd == "status":
        st = Store(db_path)
        print(st.stats())
        for d in st.devices():
            print(f"  {d['id']}  {d['name']}")
        return 0

    if args.cmd == "backup":
        Store(db_path).backup_to(Path(args.file))
        print(f"Backed up to {args.file}")
        return 0

    if args.cmd == "reset":
        if not args.force:
            print("This erases every synced change and device on this server.")
            print("Your devices keep their own copies. Add --force to go ahead.")
            return 1
        Store(db_path).reset()
        print("Erased. Run setup-code to start again.")
        return 0

    if args.cmd == "restore":
        src = Path(args.file)
        try:
            con = sqlite3.connect(src)
            con.execute("SELECT COUNT(*) FROM ops").fetchone()
            con.close()
        except sqlite3.Error as e:
            print(f"Not a Nectar backup: {e}", file=sys.stderr)
            return 1
        if not args.force:
            print("Add --force to replace the current data.", file=sys.stderr)
            return 1
        db_path.parent.mkdir(parents=True, exist_ok=True)
        for suffix in ("", "-wal", "-shm"):
            Path(f"{db_path}{suffix}").unlink(missing_ok=True)
        shutil.copy(src, db_path)
        print("Restored. Start the server again.")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
