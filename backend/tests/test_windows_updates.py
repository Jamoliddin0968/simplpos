import json

import pytest

MANIFEST_URL = "/api/v1/updates/windows-x64.json"
INSTALLER = "SimplPOS-Kassa-API-1.10.2-Setup-x64.exe"
INSTALLER_URL = f"/api/v1/updates/{INSTALLER}"
RELEASE = {"version": "1.10.2", "installer": INSTALLER, "sha256": "a" * 64}


@pytest.mark.django_db
def test_public_manifest_and_download(client, settings, tmp_path):
    settings.WINDOWS_UPDATE_DIR = tmp_path
    (tmp_path / "windows-x64.json").write_text(json.dumps(RELEASE))
    (tmp_path / INSTALLER).write_bytes(b"test installer")

    manifest = client.get(MANIFEST_URL)
    assert manifest.status_code == 200
    assert manifest.json() == RELEASE
    assert "no-store" in manifest["Cache-Control"]

    response = client.get(INSTALLER_URL)
    assert response.status_code == 200
    assert response["Content-Disposition"] == f'attachment; filename="{INSTALLER}"'
    assert b"".join(response.streaming_content) == b"test installer"
    response.close()
    head = client.head(INSTALLER_URL)
    assert head["Content-Length"] == "14"
    head.close()
    assert client.post(INSTALLER_URL).status_code == 405


def test_unpublished_or_invalid_manifest(client, settings, tmp_path):
    settings.WINDOWS_UPDATE_DIR = ""
    assert client.get(MANIFEST_URL).status_code == 404
    settings.WINDOWS_UPDATE_DIR = tmp_path
    manifest = tmp_path / "windows-x64.json"
    manifest.write_text(json.dumps(RELEASE))
    assert client.get(MANIFEST_URL).status_code == 404
    (tmp_path / INSTALLER).write_bytes(b"test installer")
    manifest.write_text(json.dumps({**RELEASE, "installer": "secret.txt"}))
    (tmp_path / "secret.txt").write_text("not a release artifact")
    assert client.get(MANIFEST_URL).status_code == 404
    assert client.get("/api/v1/updates/secret.txt").status_code == 404
