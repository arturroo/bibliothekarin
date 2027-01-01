# Minecraft Bibliothekarin ("Lydia")

Voice-activated, AI-powered home library discovery system built for Maja (age 9, designed for age-10 curiosity) to discover and locate books on her wall-mounted IKEA Kallax bookshelves using natural German voice interaction and Minecraft-style coordinates.

> **Status:** Foundation & Architecture Baseline (Story 1.1.1). License: **[Apache-2.0](LICENSE)**.

## Key Goals

- **Effortless, Privacy-First Discovery:** Screenless bedroom device with microphone **OFF by default**, triggered via Google Home (`"Hey Google, schalte Lydia ein"`) or a physical Emerald button.
- **Cross-Lingual Recommendations:** Finds books across German, Polish, and English titles on the wall Kallax and replies in natural, age-10 German with Top 3 matches, spine colors, and Minecraft coordinates.
- **Reference Cloud Engineering:** Built with pinned Python `3.13.18` (`uv`), Vertex AI Gemini Live API, Firestore, BigQuery, Zero-Trust Terraform (`~> 7.0`), and GitHub Actions with Workload Identity Federation (WIF).

## Repository Documentation

- [GEMINI.md](GEMINI.md) — Engineering standards, SDD workflow, and repository map.
- [ROADMAP.md](ROADMAP.md) — Agile Epics and Features (`Now`, `Next`, `Later`).
- [BACKLOG.md](BACKLOG.md) — Ordered, story-level implementation backlog.
- [docs/BRD.md](docs/BRD.md) — Business Requirements Document (MVP scope, Kallax matrix, KPIs).
- [docs/ADR-000-system-architecture.md](docs/ADR-000-system-architecture.md) — Parent System Architecture Decision Record.
- [docs/gemini-live-api-models-20270101.md](docs/gemini-live-api-models-20270101.md) — Gemini Live API model evaluation snapshot.
- [poc/minecraft-bibliothekarin.ipynb](poc/minecraft-bibliothekarin.ipynb) — Archived Kaggle 5-Day GenAI Course proof-of-concept notebook (read-only reference).

> **Note on `media/`:** Public avatar assets live in [media/public/](media/public/) (`bibliothekarin.jpg`). Raw local shelf photos under `media/private/` are gitignored and kept strictly private (local / private GCS bucket).

## Planned Directory Structure

Mirroring our standard GCP monorepo layout (`floralkaleidoskop` / `af-aidevs`), root `pyproject.toml` holds shared dev/CI tooling while each deployable microservice owns its own isolated `pyproject.toml` and `.python-version`:

- `cloud_functions/` *(planned)* — Gen 2 Cloud Functions (`entry_point = "main"`)
- `cloud_run/` *(planned)* — Stateless Cloud Run microservices (e.g., `cr-lydia-agent`)
- `python_packages/` *(planned)* — Shared pinned libraries
- `terraform/` *(planned)* — Declarative GCP IaC (`~> 7.0`, GCS remote state, WIF CI/CD)
- `media/public/` — Committed public assets (`bibliothekarin.jpg`)
- `media/private/` — Gitignored local bedroom/shelf reference photos

## Local Development Setup

Prerequisites: [uv](https://docs.astral.sh/uv/) (`>= 0.14.0` for `cpython-3.13.18` download support).

```powershell
uv python install 3.13.18
uv sync --dev
Copy-Item .env.example .env
```

### Quality Gates

```powershell
uv run ruff check .
uv run ruff format --check .
uv run mypy . --ignore-missing-imports --exclude .venv
uv run pytest -v
```

## CI & Security Baseline

Every pull request runs [.github/workflows/ci-quality-and-security.yml](.github/workflows/ci-quality-and-security.yml) with `permissions: contents: read`:

- Ruff lint & format check, Mypy type check, and Pytest
- `pip-audit` dependency vulnerability scan (automatically activates once runtime dependencies are added)
- Bandit Python SAST and Semgrep (`.semgrep.yml` + `p/python`)
- Gitleaks secret scan (`.gitleaks.toml`) and Trivy filesystem/IaC scan
