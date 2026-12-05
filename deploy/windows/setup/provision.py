"""Provision or remove the machine-local SimplPOS services."""

import json
import os
import secrets
import socket
import subprocess
import sys
import time
from pathlib import Path
from urllib.error import URLError
from urllib.request import urlopen

import psycopg
from psycopg import sql


APP = Path(__file__).resolve().parent
DATA = Path(os.environ["ProgramData"]) / "SimplPOS"
PGDATA = DATA / "postgres"
PG = APP / "postgres" / "bin"
SERVER = APP / "server"
API_SERVICE = "SimplPOSLocalApi"
DB_SERVICE = "SimplPOSLocalDatabase"
BACKUP_TASK = "SimplPOS Local Backup"
WRAPPER = APP / "service.exe"
SC = Path(os.environ["SystemRoot"]) / "System32" / "sc.exe"
SCHEDULE = SC.with_name("schtasks.exe")
DB_PORT = 55439


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def service_exists(name):
    result = subprocess.run([SC, "query", name], capture_output=True)
    if result.returncode == 1060:
        return False
    result.check_returncode()
    return True


def remove_service(name):
    if service_exists(name):
        subprocess.run([SC, "stop", name], capture_output=True)
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline:
            result = subprocess.run([SC, "query", name], capture_output=True, check=True)
            if b"STOPPED" in result.stdout:
                run(SC, "delete", name)
                return
            time.sleep(1)
        raise RuntimeError(f"The service {name} did not stop.")


def require_free_port(port):
    with socket.socket() as sock:
        if sock.connect_ex(("127.0.0.1", port)) == 0:
            raise RuntimeError(f"Local port {port} is already in use.")


def wait_for_database(password):
    for _ in range(30):
        try:
            return psycopg.connect(
                host="127.0.0.1", port=DB_PORT, dbname="postgres",
                user="postgres", password=password, autocommit=True, connect_timeout=2,
            )
        except psycopg.OperationalError:
            time.sleep(1)
    raise RuntimeError("The local PostgreSQL service did not become ready.")


def install(admin_password):
    if DATA.exists():
        raise RuntimeError("SimplPOS data already exists. This installer is for new installations.")
    for name in (API_SERVICE, DB_SERVICE):
        if service_exists(name):
            raise RuntimeError(f"The service {name} already exists.")
    for port in (8000, DB_PORT):
        require_free_port(port)

    DATA.mkdir()
    run(
        SC.with_name("icacls.exe"), DATA, "/inheritance:r", "/grant:r",
        "*S-1-5-18:(OI)(CI)F", "*S-1-5-32-544:(OI)(CI)F", "*S-1-5-19:(OI)(CI)M",
    )
    for folder in ("logs", "backups"):
        (DATA / folder).mkdir(exist_ok=True)
    credentials = {name: secrets.token_hex(32) for name in ("postgres", "db", "django")}
    pending = DATA / "postgres-initializing"
    password_file = DATA / "initdb.password"
    password_file.write_text(credentials["postgres"] + "\n", encoding="ascii")
    try:
        run(
            PG / "initdb.exe", "-D", pending, "-U", "postgres",
            "--encoding=UTF8", "--locale=C", "-A", "scram-sha-256",
            f"--pwfile={password_file}",
        )
    finally:
        password_file.unlink(missing_ok=True)
    with (pending / "postgresql.conf").open("a", encoding="ascii") as config:
        config.write(f"\nlisten_addresses = '127.0.0.1'\nport = {DB_PORT}\n")
    pending.rename(PGDATA)

    database_registered = api_registered = backup_registered = False
    try:
        run(PG / "pg_ctl.exe", "register", "-N", DB_SERVICE, "-D", PGDATA, "-S", "auto")
        database_registered = True
        run(SC, "config", DB_SERVICE, "obj=", r"NT AUTHORITY\LocalService")
        run(SC, "start", DB_SERVICE)
        with wait_for_database(credentials["postgres"]) as db:
            if not db.execute("SELECT 1 FROM pg_roles WHERE rolname = 'simplpos'").fetchone():
                db.execute(sql.SQL("CREATE ROLE simplpos LOGIN PASSWORD {}").format(sql.Literal(credentials["db"])))
            if not db.execute("SELECT 1 FROM pg_database WHERE datname = 'simplpos'").fetchone():
                db.execute("CREATE DATABASE simplpos OWNER simplpos")

        env_path = DATA / "server.env"
        env_path.write_text(
            f'SECRET_KEY={credentials["django"]}\n'
            f'DATABASE_URL=postgresql://simplpos:{credentials["db"]}@127.0.0.1:{DB_PORT}/simplpos\n'
            'DEBUG=False\nALLOWED_HOSTS=127.0.0.1,localhost\n'
            'CORS_ALLOWED_ORIGINS=http://127.0.0.1:8000\n',
            encoding="ascii",
        )
        env = {**os.environ, "SIMPLPOS_ENV_FILE": str(env_path)}
        run(sys.executable, SERVER / "manage.py", "migrate", "--noinput", env=env)
        run(sys.executable, SERVER / "manage.py", "seed", env={
            **env, "SEED_ADMIN_USERNAME": "admin", "SEED_ADMIN_PASSWORD": admin_password,
        })
        run(WRAPPER, "install")
        api_registered = True
        run(SC, "config", API_SERVICE, "obj=", r"NT AUTHORITY\LocalService")
        run(SC, "start", API_SERVICE)
        for _ in range(35):
            try:
                with urlopen("http://127.0.0.1:8000/_simplpos/ready", timeout=2) as response:
                    if json.load(response) == {"ready": True, "app": "simplpos-local"}:
                        break
            except (URLError, TimeoutError, ValueError):
                time.sleep(1)
        else:
            raise RuntimeError("The local Django API did not become ready.")
        command = subprocess.list2cmdline([sys.executable, str(APP / "backup.py")])
        run(SCHEDULE, "/Create", "/TN", BACKUP_TASK, "/SC", "DAILY", "/ST", "13:00", "/RU", "SYSTEM", "/TR", command)
        backup_registered = True
        run(sys.executable, APP / "backup.py")
        (DATA / "installed").touch()
    except Exception:
        if backup_registered:
            subprocess.run([SCHEDULE, "/Delete", "/TN", BACKUP_TASK, "/F"])
        for name, registered in ((API_SERVICE, api_registered), (DB_SERVICE, database_registered)):
            if registered:
                try:
                    remove_service(name)
                except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
                    print(error, file=sys.stderr)
        raise


def main():
    if sys.argv[1:] == ["uninstall"]:
        subprocess.run([SCHEDULE, "/Delete", "/TN", BACKUP_TASK, "/F"])
        remove_service(API_SERVICE)
        remove_service(DB_SERVICE)
        return
    if len(sys.argv) != 3 or sys.argv[1] != "install":
        raise SystemExit("Usage: provision.py install <password-file> | uninstall")
    password_file = Path(sys.argv[2])
    try:
        admin_password = password_file.read_text(encoding="utf-8-sig").rstrip("\r\n")
    finally:
        password_file.unlink(missing_ok=True)
    if len(admin_password.strip()) < 10:
        raise SystemExit("The initial password must contain at least 10 characters.")
    install(admin_password)


if __name__ == "__main__":
    main()
