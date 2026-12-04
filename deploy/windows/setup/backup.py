"""Write an atomic, checked local PostgreSQL backup."""

import os
import subprocess
from datetime import datetime
from pathlib import Path
from urllib.parse import urlsplit


def main():
    data = Path(os.environ["ProgramData"]) / "SimplPOS"
    app = Path(__file__).resolve().parent
    pg = app / "postgres" / "bin"
    settings = dict(
        line.split("=", 1) for line in (data / "server.env").read_text(encoding="ascii").splitlines()
        if "=" in line
    )
    database = urlsplit(settings["DATABASE_URL"])
    target = data / "backups" / f"simplpos-{datetime.now():%Y%m%d-%H%M%S-%f}.dump"
    partial = target.with_suffix(".partial")
    try:
        subprocess.run([
            pg / "pg_dump.exe", "-w", "-h", database.hostname, "-p", str(database.port),
            "-U", database.username, "-d", database.path.lstrip("/"), "-Fc", "-f", partial,
        ], check=True, env={**os.environ, "PGPASSWORD": database.password})
        subprocess.run([pg / "pg_restore.exe", "--list", partial], check=True, stdout=subprocess.DEVNULL)
        partial.replace(target)
    finally:
        partial.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
