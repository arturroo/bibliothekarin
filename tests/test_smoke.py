"""Baseline smoke tests verifying repository setup and Python runtime."""

import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent


def test_python_version_pinned() -> None:
    """Ensure the active interpreter matches the repository's pinned Python version."""
    assert sys.version_info[:3] == (3, 13, 18), (
        f"Expected Python 3.13.18 (per .python-version and pyproject.toml), "
        f"got {sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro}. "
        "Run `uv sync --dev` after installing Python 3.13.18 with `uv python install 3.13.18`."
    )


def test_baseline_repository_files_exist() -> None:
    """Ensure core specification and engineering baseline files are present."""
    required_files = [
        "BACKLOG.md",
        "GEMINI.md",
        "README.md",
        "ROADMAP.md",
        "pyproject.toml",
        "ruff.toml",
        ".python-version",
        ".env.example",
        ".gitleaks.toml",
        ".semgrep.yml",
        "docs/BRD.md",
        "docs/ADR-000-system-architecture.md",
        "docs/gemini-live-api-models-20270101.md",
    ]
    missing = [rel for rel in required_files if not (REPO_ROOT / rel).is_file()]
    assert not missing, f"Missing required baseline files: {missing}. Verify git checkout and Story 1.1.1 deliverables."
