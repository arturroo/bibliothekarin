---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
created_at: 2026-12-30
updated_at: 2027-01-02
---

# Backlog — Minecraft Bibliothekarin ("Lydia")

Active stories ordered by delivery sequence. Each story is sized for an **isolated SDD session** under `specs/s<epic>-<feature>-<story>-<slug>/` (`BRD.md` → `ADR.md` → `PRD.md` → **Spec Goldfish Review** → Implementation → **`/code-review-loop`** → PR).

Parent architecture: [docs/ADR-000-system-architecture.md](docs/ADR-000-system-architecture.md) | Roadmap: [ROADMAP.md](ROADMAP.md)

---

## Epic 1: Cloud Foundation, Zero-Trust Terraform & WIF CI/CD *(Now)*

### Feature 1.1: GCP Project Bootstrap, GCS Remote State & GitHub Actions WIF Pipeline

1. [✓] **[PRIO 1] Story 1.1.1: Git Clean-Slate Commit, `.gitignore`, Python `3.13.18` Baseline & Pre-Commit Quality Gates** *(created_at: `2026-12-30`, completed_at: `2027-01-02`)*
   - **Goal:** Commit the removal of legacy 10xdevs/Astro files, establish `.gitignore`, `.python-version` (`3.13.18`), root `pyproject.toml` (`uv`), and baseline GitHub Actions PR workflow (Ruff, Mypy, Pytest, Gitleaks, Bandit, Semgrep, Trivy).
   - **Deliverables:** Clean `main` baseline, working PR CI pipeline, zero static credentials, Apache-2.0 `LICENSE`, `media/public/` & gitignored `media/private/`.

2. [✓] **[PRIO 1] Story 1.1.2: Terraform `~> 7.0` Bootstrap, GCS Remote State & GitHub Actions WIF Authentication** *(created_at: `2027-01-02`, completed_at: `2027-01-02`)*
   - **Goal:** Configure `terraform/` (`backend.tf`, `providers.tf`, `main.tf`, `variables.tf`, `terraform.tfvars`, `outputs.tf`) targeting **`bibliothekarin` (`272209271457`)**, wire **Workload Identity Federation (WIF)** from this GitHub repo to dual RO/RW SAs (`sa-gha-tf-plan` / `sa-gha-tf-apply`), and run automated `terraform plan` on PRs and `terraform apply` on merge to `main` — using 100% short-lived OIDC tokens with zero static SA JSON keys.
   - **Deliverables:** Green GHA Terraform WIF run, enabled core GCP APIs (Vertex AI, Cloud Run, Firestore, BigQuery, Secret Manager, Artifact Registry), zero SA JSON keys.

### Feature 1.2: Financial Circuit Breakers & Observability Baseline

3. [ ] **[PRIO 2] Story 1.2.1: Terraform GCP Billing Budget Alerts (`CHF 5 / 15 / 25`) & Core Monitoring**
   - **Goal:** Provision IaC-managed monthly billing budget alerts (`CHF 5 / 15 / 25` actual + `CHF 25` forecasted) and a dedicated email Cloud Monitoring notification channel before deploying any Gemini Live or Vision workloads.
   - **Scope Note:** Cloud Run `5xx`/latency alerting policies are intentionally deferred until `cr-lydia-agent` is deployed in Story 3.2.1 (avoiding empty/no-op policies before the service exists).
   - **Deliverables:** Active budget notifications (`billingbudgets.googleapis.com`, `TF_VAR_` secrets in GitHub Actions) protecting against Live API cost spikes.

---

## Epic 2: Kallax Data Model & Multimodal Shelf-Photo Ingestion *(Now)*

### Feature 2.1: Decoupled Kallax Wall Matrix & Book Catalog Schema

4. [ ] **[PRIO 1] Story 2.1.1: Kallax Layout Matrix Config & Firestore Book Catalog Contracts**
   - **Goal:** Define strict Pydantic v2 models (`KallaxUnit`, `KallaxCube`, `BookRecord`, `SpineColor`, `LanguageCode`) and Firestore database provisioning in Terraform, cleanly separating the physical 3-unit wall matrix (12 active book cubes + 6 excluded toy/game cubes) from book metadata.
   - **Deliverables:** Shared Python package `bibliothekarin_core`, seeded current Kallax layout config, unit/contract tests.

### Feature 2.2: Batch Cube-Photo Vision Extraction & Enrichment

5. [ ] **[PRIO 1] Story 2.2.1: Gemini Multimodal Shelf-Photo Spine Extractor Spike (Real Photos)**
   - **Goal:** Build and benchmark the multimodal extraction pipeline against the actual photos in `media/private/kallax_on_wall/` (using Vertex AI `gemini-3.8-flash` / `gemini-4-neon` with structured Pydantic output) to extract title, author, language, spine color, left-to-right position, and confidence flags for unreadable thin spines.
   - **Deliverables:** Extraction CLI + accuracy report on all 12 real Kallax cube photos (~220–260 books).

6. [ ] **[PRIO 2] Story 2.2.2: Bilingual Thematic Enrichment, Parent Review Diff & Firestore Upsert Pipeline**
   - **Goal:** Enrich extracted books with German/Polish thematic descriptions, tags, and age-appropriateness, export a quick human-reviewable diff (flagging low-confidence spines), and idempotently sync approved records into Firestore (`<= 20 min` full seasonal resync workflow).
   - **Deliverables:** Live Firestore catalog populated with Maja's real wall Kallax books + GCS photo archive.

### Feature 2.3: Ad-Hoc Single-Book Maintenance

7. [ ] **[PRIO 3] Story 2.3.1: Ad-Hoc Single-Book Add/Move/Remove CLI (Cover Photo or ISBN)**
   - **Goal:** Allow Artur to add 1–5 newly purchased quarterly books (by cover photo or ISBN), move a book between cubes, or remove sold/donated books without re-photographing the whole wall.
   - **Deliverables:** Idempotent CLI commands with actionable error handling and tests.

---

## Epic 3: Lydia Voice AI Agent (Cloud Run + Vertex AI Gemini Live) *(Now)*

### Feature 3.1: Cross-Lingual Library Retrieval Tools & Age-10 Persona

8. [ ] **[PRIO 1] Story 3.1.1: Library Search Tools, Minecraft Coordinates & "Rätsel-Modus" Engine (Text Mode + Eval)**
   - **Goal:** Decide retrieval strategy (Firestore Vector Search vs. structured catalog retrieval for ~250 books), implement contract-first Pydantic agent tools (`search_library`, `get_shelf_layout`, `generate_coordinate_riddle`), and validate age-10 German responses (Top 3 books, spine color, XYZ coordinates, zero hallucinations) via an automated test/eval suite.
   - **Deliverables:** Tested agent core + bilingual evaluation dataset (e.g., *"Schmetterlinge"*, *"lustige Katzen"*, *"Abenteuer"*).

19. [ ] **[PRIO 3] Story 3.1.2: Voice-Driven Book Move & Read-Status Tools (`move_book`, `mark_book_read`) *(Post-MVP Enhancement)***
    - **Goal:** Let Maja update Firestore strictly through the Minecraft Bookshelf voice session (never via direct Nest Hub phrasing) to move a book between cubes or mark a book as read (supporting the discovery KPI). Enforce **explicit voice confirmation (`Ja/Nein`)** before writes, record `previous_cube_id` + `updated_at` for instant undo, and keep **delete / bulk resets strictly parent-only** (CLI / Web UI).
    - **Deliverables:** Contract-first Pydantic tools (`move_book`, `mark_book_read`), undo/audit metadata fields, confirmation-flow tests.

### Feature 3.2: Vertex AI Gemini Live Voice Service (Cloud Run)

9. [ ] **[PRIO 1] Story 3.2.1: Gemini Live Bidirectional Voice Relay on Cloud Run (Laptop Mic E2E)**
   - **Goal:** Re-check and decide in the Story ADR between **`gemini-3.8-live`** (Vertex AI `us-central1`; omit `thinkingLevel`, 30 voices, no implicit caching) and **`gemini-live-1`** (GA on AI Studio; `thinking_level`, WebRTC, 2,000+ voices, implicit caching — verify Vertex AI rollout status; exclude `gemini-live-duplex-1` & `gemini-4-live`), referencing [docs/gemini-live-api-models-20270101.md](docs/gemini-live-api-models-20270101.md). Deploy a stateless Cloud Run WebSocket voice agent (Google ADK streaming or FastAPI relay) wired to Story 3.1.1 tools (building/pushing container images in GitHub Actions CI and passing the immutable image digest to Terraform — never via Terraform `local-exec`), and test full live German/Polish voice conversations + barge-in from a laptop mic & speaker.
   - **Deliverables:** Story ADR (`gemini-3.8-live` vs. `gemini-live-1` + `us-central1` vs. EU residency), deployed private Cloud Run service (`cr-lydia-agent`), Cloud Run `5xx`/latency alerting policies (reusing Story 1.2.1's monitoring notification channel), local Python voice test client, measured end-to-end latency (`<= 5s`).

### Feature 3.3: Cost Guardrails & Anonymized Telemetry

10. [ ] **[PRIO 2] Story 3.3.1: Live Session Cost Guardrails (5-Min Cap, Idle Shutoff, Compression) & BigQuery Telemetry**
    - **Goal:** Enforce automatic idle silence shutoff (20–30s), hard 5-minute session cap, `sliding_window` context compression, and zero-raw-audio anonymized event logging to BigQuery (token counts, latency, recommended ISBNs/titles, estimated CHF cost per session).
    - **Deliverables:** Hardened Live session lifecycle + verified BigQuery audit table.

---

## Epic 4: Physical Minecraft Bookshelf Block & Google Home `OnOff` Activation *(Now)*

### Feature 4.1: Dual-Trigger Privacy Switch Prototype (Zero New Hardware)

11. [ ] **[PRIO 1] Story 4.1.1: Arduino Nano ESP32 Matter `OnOff` Switch + Emerald Button + Status LED Spike**
    - **Goal:** Flash the existing **Arduino Nano ESP32 WiFi** (ESP32-S3) as a local **Matter-over-Wi-Fi `OnOff` device** paired directly to Maja's Nest Hub v2, plus a physical button & LED, verifying that both *"Hey Google, schalte Lydia ein"* and a button press toggle the listening state cleanly (and reset to `OFF` on timeout).
    - **Deliverables:** Working hardware prototype on desk + Story ADR deciding final production hardware (ESP32-S3 vs. Raspberry Pi Zero 2 W).

### Feature 4.2: Production Bedroom Minecraft Bookshelf Block

12. [ ] **[PRIO 2] Story 4.2.1: Voice Block Audio Client, Echo-Guard Chime (*"Hmmm!"*) & Cloud Run Streaming**
    - **Goal:** Connect the mic, speaker, Emerald button, and `OnOff` trigger to `cr-lydia-agent` over authenticated WebSocket, tune the ~1.5s echo-guard chime after Nest Hub's confirmation speech, and house it inside the screenless Minecraft Bookshelf cube on Maja's Kallax.
    - **Deliverables:** Full hands-free bedroom MVP tested live with Maja and Kasia.

---

## Epic 5: Ambient Philips Hue & Nest Hub v2 Cast *(Next)*

13. [ ] **[PRIO 3] Story 5.1.1: Philips Hue Shelf-Color Glow Tool (Optional Room Feedback)**
    - **Goal:** Add an agent tool that tints Maja's Philips Hue Color room bulb to the dominant spine color of the recommended Kallax cube (via Google Home APIs / Home MCP or local Hue Bridge) and restores normal lighting afterward.

14. [ ] **[PRIO 3] Story 5.2.1: Local Google Cast Card on Nest Hub v2 (Lydia Avatar + Top 3 Books)**
    - **Goal:** Optionally push a crisp visual card (Lydia avatar + Top 3 titles + spine color badges + XYZ coordinates) to Maja's existing Nest Hub v2 display during a voice session without adding any extra screen.

---

## Epic 6: Parent Companion Web UI *(Next)*

15. [ ] **[PRIO 3] Story 6.1.1: Mobile-Friendly Authenticated Photo Upload & Extraction Review UI (`lydia.aiflows.ch`)**
    - **Goal:** Provide a simple Google Sign-In web UI at **`lydia.aiflows.ch`** (reusing the proven `studio.florka.ch` Firebase Hosting + Google Sign-In pattern, strictly allowlisting Artur & Kasia) to upload cube photos from a phone, review/edit AI-extracted spines, and publish to Firestore. Wraps the reusable Epic 2 backend (~1–2 days to stand up).

16. [ ] **[PRIO 3] Story 6.2.1: Visual Kallax Matrix Configurator UI**
    - **Goal:** Allow editing unit grids, toggling excluded toy/game cubes, and assigning dominant colors visually after Easter/Christmas reorganizations.

---

## Epic 7: Discovery Analytics & GDG Showcase *(Later)*

17. [ ] **[PRIO 4] Story 7.1.1: BigQuery Discovery KPI Views & Looker Studio Dashboard**
    - **Goal:** Visualize Maja's wall-library discovery trends, most-explored topics, latency, and actual monthly Gemini Live CHF spend.

18. [ ] **[PRIO 4] Story 7.2.1: GDG Talk Reference Architecture, Benchmarks & Live Demo Mode**
    - **Goal:** Package architecture diagrams, Bookend Double-Goldfish SDD case study, WIF Terraform templates, and a safe offline/demo mode for GDG stage talks.
