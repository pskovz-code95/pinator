from __future__ import annotations

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def test_sideload_constraints():
    script = ROOT / "scripts" / "check-sideload-ready.sh"
    result = subprocess.run(["sh", str(script)], check=False, capture_output=True, text=True)
    assert result.returncode == 0, result.stdout + result.stderr


def test_ci_files_exist():
    for relative in (
        ".github/workflows/ios-unsigned.yml",
        ".github/workflows/ios-testflight.yml",
        ".github/workflows/ios.yml",
        "codemagic.yaml",
        "ios/Config/Shared.xcconfig",
    ):
        assert (ROOT / relative).is_file()
    unsigned = (ROOT / ".github/workflows/ios-unsigned.yml").read_text(encoding="utf-8")
    assert "CODE_SIGNING_ALLOWED=NO" in unsigned
    assert "refs/tags/v" in unsigned
    config = (ROOT / "ios/Config/Shared.xcconfig").read_text(encoding="utf-8")
    assert "PRODUCT_BUNDLE_IDENTIFIER" in config
    assert "DEVELOPMENT_TEAM" in config
    assert "API_BASE_URL" in config
