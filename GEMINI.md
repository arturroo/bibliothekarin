---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
version: 0.1.0
created_at: 2026-12-29
updated_at: 2027-01-02
---

# Project: Minecraft Bibliothekarin (`bibliothekarin`)

> [!IMPORTANT]
> **Context Budget Guardrail (Max 16 KB):** Keep this root `GEMINI.md` strictly under 16 KB. Put deep specifications, decisions, and runbooks in `docs/` and link them here with 1-line pointers.

---

## 1. Project Overview & Goals

**Minecraft Bibliothekarin ("Lydia")** is a voice-activated, AI-powered home library discovery system built for Maja (age 9, designed for age-10 cognitive growth) to help her discover and physically locate books on her wall-mounted IKEA Kallax bookshelves.

- **Primary Goal:** Increase book discovery and reading variety from the ~220–260 books on Maja's wall Kallax shelves through effortless, privacy-first voice interaction and playful Minecraft-style coordinate navigation in natural German.
- **Secondary Goal (GDG Showcase):** Serve as a reference-grade Google Cloud Data, ML, Agentic AI, and Infrastructure-as-Code engineering showcase for future Google Developer Group (GDG) talks — zero shortcuts, full Specification-Driven Development (SDD), Zero-Trust security, and automated CI/CD.

---

## 2. Repository Directory Map

| Path | Purpose & Key Contents |
| :--- | :--- |
| `docs/` | Canonical parent specifications (`BRD.md`, `ADR-000-system-architecture.md`) and architecture docs. |
| `specs/` | *(Per-story SDD)* Isolated story folders (`specs/s<epic>-<feature>-<story>-<slug>/{BRD,ADR,PRD}.md`, `reports/`, `scripts/`). |
| `ROADMAP.md` / `BACKLOG.md` | Agile planning hierarchy (Epics/Features in `ROADMAP.md`, actionable Stories in `BACKLOG.md`). |
| `media/public/` | Committed public assets (e.g., Lydia avatar `bibliothekarin.jpg`). |
| `media/private/` | Gitignored raw Kallax shelf photos (`kallax_on_wall/`, `kallax_by_bed/`) — stored privately, never committed to Git. |
| `poc/` | Archived Kaggle 5-Day GenAI Course PoC notebook ([minecraft-bibliothekarin.ipynb](poc/minecraft-bibliothekarin.ipynb)) — read-only reference. |
| `cloud_functions/` | *(Planned)* Gen 2 Cloud Functions (`entry_point = "main"`, isolated `pyproject.toml` + `.python-version` per function). |
| `cloud_run/` | *(Planned)* Stateless Cloud Run microservices (isolated `pyproject.toml` + `.python-version` + Dockerfile per service). |
| `python_packages/` | *(Planned)* Shared pinned Python packages. |
| `terraform/` | GCP Infrastructure as Code (`~> 7.0`, project-local versioned GCS remote state, WIF CI/CD). |
| `.github/workflows/` | CI/CD pipelines (Ruff, Mypy, Pytest, security baseline, Terraform via WIF). |

### Key Documents

| Area / Topic | Authoritative File |
| :--- | :--- |
| **Business Requirements (MVP)** | [docs/BRD.md](docs/BRD.md) |
| **Parent System Architecture** | [docs/ADR-000-system-architecture.md](docs/ADR-000-system-architecture.md) |
| **Gemini Live API Model Reference** | [docs/gemini-live-api-models-20270101.md](docs/gemini-live-api-models-20270101.md) |
| **Agile Roadmap (Epics & Features)** | [ROADMAP.md](ROADMAP.md) |
| **Story Backlog** | [BACKLOG.md](BACKLOG.md) |

---

## 3. Specification-Driven Development (SDD) & Double-Goldfish Lifecycle

Every Story in [BACKLOG.md](BACKLOG.md) is executed in its own clean session under `specs/s<epic>-<feature>-<story>-<slug>/`:

1. **Elephant Phase (Spec Only — Zero Code):** Draft Story `BRD.md`, `ADR.md`, and `PRD.md` aligned with [docs/ADR-000-system-architecture.md](docs/ADR-000-system-architecture.md).
2. **Pre-Implementation Goldfish Gate:** Spawn a fresh, zero-context read-only subagent to audit `PRD.md` purely from disk (exposing unstated assumptions & edge cases before writing code).
3. **Implementation & Verification:** Implement `PRD.md` with strict typing, targeted tests, and pre-flight quality gates.
4. **Post-Implementation Goldfish Gate (`/code-review-loop`):** For substantial changes (> 1,000 lines or security/IAM-sensitive changes), run parallel fresh-context Fullstack + Security review subagents until `P0 + P1 == 0`. Fix straightforward `P2` items automatically; pause for **Human-in-the-Loop (HITL)** approval before applying any `P2` fix that requires architectural changes.

---

## 4. Core Engineering & Cloud Standards

### Python & Code Quality
- **Toolchain:** Strictly `uv` with pinned Python **`3.13.18`** (`requires-python = "==3.13.18"` and `.python-version`).
- **Dependencies:** `pyproject.toml` only, exact pinned versions (`==`, never `^` or `~`), sorted **alphabetically**.
- **Typing & Idioms:** Modern Python 3.13 (`list[str]`, `dict[str, str]`, `X | None`), `Literal` / `StrEnum` for closed sets, `Field(default_factory=...)` for mutable Pydantic defaults, `pathlib.Path` only.
- **Quality Gate:**
  - `uvx ruff check . --exclude .venv --fix`
  - `uvx ruff format . --exclude .venv`
  - `uvx mypy . --ignore-missing-imports --exclude .venv`
  - `uv run pytest -v`
- **Actionable Errors:** Every user-facing, CLI, and backend failure must emit an actionable error stating (1) what failed and why, (2) where to inspect logs/config, and (3) a concrete next step. No silent fallbacks.

### Vertex AI & Gemini Standard
- **Approved Models Only:** Exclusively `gemini-3.8-flash`, `gemini-3.5-flash-lite`, and approved Gemini 4 / next-gen tracks (Helium, Neon, Carbon, Argon, `gemini-live-1` for Live API) via Vertex AI (`vertexai=True`). Legacy models (< Gemini 3.5) are strictly forbidden. Never hardcode model IDs — configure via environment variables with runtime override support.
- **Thinking Configuration:** Configure reasoning exclusively via `thinking_level` (`MINIMAL`, `LOW`, `MEDIUM`, `HIGH`) in `types.ThinkingConfig` — never `thinking_budget`. Pin Live voice sessions to `MINIMAL` or `LOW` with session caps and sliding-window compression.
- **Telemetry Hygiene:** Never log raw Base64 images, binary audio buffers, or raw secrets to stdout, Cloud Logging, BigQuery, or LLM traces. Log metadata only (MIME type, size, SHA-256).

### GCP, Terraform & CI/CD (Zero-Trust)
- **Naming:** Kebab-case with `af-` global prefix where needed and functional prefixes (`cr-`, `cf-`, `fs-`, `bq-`, `sa-`). Service accounts follow `sa-{resource_short}-{name}` (max 30 chars). Cloud Functions entry point is always `main`.
- **Terraform (`~> 7.0`):** Remote state in a dedicated project-local versioned GCS bucket (`EUROPE-WEST6`, UBLA + PAP enforced). On Windows (`ARTSPACE9`), run `terraform` via **WSL** from `~/git/arturroo/bibliothekarin` (`wsl bash -lc "cd ~/git/arturroo/bibliothekarin && terraform ..."`), and run `gcloud` directly from PowerShell (`PATH`). Keep `variables.tf` lean (type schemas only) and place non-sensitive config in `terraform.tfvars` / domain-split `*.auto.tfvars` while keeping reusable modules under `terraform/modules/`. Build and push Cloud Run container images in GitHub Actions CI and pass immutable digests to Terraform (never via `local-exec` `gcloud builds submit`). `archive_file` source packaging must include standard exclusions (`[".git", ".venv", "__pycache__", ".pytest_cache", ".zips", "zips", ".gemini", "node_modules", ".DS_Store"]`).
- **GitHub Actions + Workload Identity Federation (WIF):** All Terraform plans/applies and cloud deployments run via GitHub Actions using **WIF** (short-lived OIDC token exchange) — zero static Service Account JSON keys.
- **Zero-Trust IAM & Secrets:**
  - Never use wildcard principals or domain-suffix checks; allowlist exact, fully-qualified service account emails.
  - Scope `roles/secretmanager.secretAccessor` strictly per secret via `google_secret_manager_secret_iam_member` — never at project level.
- **Git Hygiene:** Never commit directly to `main`; use feature branches and PRs. Stage files explicitly (never blind `git add .`). Use strictly relative markdown links in repository docs (never local absolute paths).
- **Date & Time Formats:** ISO 8601 `yyyy-MM-dd` and `HH:mm:ss` in docs/UI/logs; compact `yyyyMMdd` for technical identifiers/filenames.
