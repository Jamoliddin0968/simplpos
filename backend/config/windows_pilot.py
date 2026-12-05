"""WSGI application for the loopback-only Windows pilot."""

import logging
import os
from pathlib import Path

from django.conf import settings
from django.core.wsgi import get_wsgi_application
from django.db import DatabaseError, connection
from whitenoise import WhiteNoise


os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings")
django_application = get_wsgi_application()
web_root = Path(settings.BASE_DIR) / "web"
index = web_root / "index.html"
if not index.is_file():
    raise RuntimeError("The SimplPOS web build is missing.")

static_application = WhiteNoise(django_application, root=web_root)
static_application.add_files(settings.STATIC_ROOT, prefix="/static/")


def application(environ, start_response):
    path = environ["PATH_INFO"]
    if path == "/_simplpos/ready":
        status, payload = "200 OK", b'{"ready":true,"app":"simplpos-local"}'
        try:
            with connection.cursor() as cursor:
                cursor.execute("SELECT 1")
                cursor.fetchone()
        except DatabaseError:
            status, payload = "503 Service Unavailable", b'{"ready":false}'
        finally:
            connection.close()
        start_response(status, [("Content-Type", "application/json"), ("Cache-Control", "no-store")])
        return [payload]
    if (
        environ["REQUEST_METHOD"] in {"GET", "HEAD"}
        and "text/html" in environ.get("HTTP_ACCEPT", "")
        and not path.startswith(("/api/", "/admin/", "/static/", "/assets/", "/_simplpos/"))
        and path not in static_application.files
        and "." not in path.rsplit("/", 1)[-1]
    ):
        environ = {**environ, "PATH_INFO": "/index.html"}
    return static_application(environ, start_response)

if __name__ == "__main__":
    from waitress import serve

    logging.basicConfig(
        filename=Path(os.environ.get("SIMPLPOS_LOG_FILE", Path(settings.BASE_DIR).parent / "logs" / "server.log")),
        level=logging.INFO,
        encoding="utf-8",
    )
    serve(application, listen="127.0.0.1:8000")
