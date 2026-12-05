import json
import re
from pathlib import Path

from django.conf import settings
from django.db import transaction
from django.http import FileResponse, Http404, JsonResponse
from django.views.decorators.cache import never_cache
from django.views.decorators.http import require_safe

VERSION = r"(?:0|[1-9][0-9]{0,4})(?:\.(?:0|[1-9][0-9]{0,4})){2}"
INSTALLER = re.compile(rf"SimplPOS-Kassa-API-({VERSION})-Setup-x64\.exe")
MANIFEST_NAME = "windows-x64.json"
MANIFEST_LIMIT = 16 * 1024
INSTALLER_LIMIT = 200 * 1024 * 1024


def release_file(filename):
    if not settings.WINDOWS_UPDATE_DIR:
        raise Http404("Windows updates are not published")
    return Path(settings.WINDOWS_UPDATE_DIR) / filename


def installer_file(filename):
    match = INSTALLER.fullmatch(filename)
    if not match or any(int(part) > 65535 for part in match[1].split(".")):
        raise Http404("Installer not found")
    return release_file(filename)


@transaction.non_atomic_requests
@require_safe
@never_cache
def windows_update_manifest(request):
    try:
        with release_file(MANIFEST_NAME).open("rb") as source:
            raw = source.read(MANIFEST_LIMIT + 1)
        if len(raw) > MANIFEST_LIMIT:
            raise Http404("Windows update manifest is unavailable")
        release = json.loads(raw)
        if not isinstance(release, dict):
            raise Http404("Windows update manifest is unavailable")

        version = release.get("version")
        filename = release.get("installer")
        digest = release.get("sha256")
        if (
            not isinstance(version, str)
            or filename != f"SimplPOS-Kassa-API-{version}-Setup-x64.exe"
            or not isinstance(digest, str)
            or not re.fullmatch(r"[0-9a-f]{64}", digest)
        ):
            raise Http404("Windows update manifest is unavailable")

        package = installer_file(filename)
        if not package.is_file() or not 0 < package.stat().st_size <= INSTALLER_LIMIT:
            raise Http404("Windows update installer is unavailable")
    except (OSError, ValueError) as error:
        raise Http404("Windows update manifest is unavailable") from error

    return JsonResponse({"version": version, "installer": filename, "sha256": digest})


@transaction.non_atomic_requests
@require_safe
def windows_update_installer(request, filename):
    try:
        package = installer_file(filename)
        if not package.is_file() or not 0 < package.stat().st_size <= INSTALLER_LIMIT:
            raise Http404("Installer not found")
        stream = package.open("rb")
    except OSError as error:
        raise Http404("Installer not found") from error

    response = FileResponse(stream, as_attachment=True, content_type="application/octet-stream")
    response["Cache-Control"] = "public, max-age=86400, immutable"
    return response
