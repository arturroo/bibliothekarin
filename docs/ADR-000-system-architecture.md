---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
status: Accepted (Parent Architecture)
version: 1.0.0
created_at: 2026-12-30
updated_at: 2027-01-02
---

# ADR-000: High-Level System Architecture — Minecraft Bibliothekarin ("Lydia")

## 1. Context & Purpose

This is the **Parent Architecture Decision Record** for Minecraft Bibliothekarin ("Lydia"), establishing system boundaries, data ownership, privacy/cost guardrails, and integration contracts across all Epics defined in [ROADMAP.md](../ROADMAP.md) and [BACKLOG.md](../BACKLOG.md).

Granular component decisions (exact Firestore schema, Matter firmware stack, ADK vs. custom Live proxy wiring, Cast receiver protocol, Hue Bridge vs. Home MCP) are intentionally **delegated to Story-level ADRs** (`specs/s<id>-<slug>/ADR.md`) to prevent monolithic design sprawl and preserve clean context isolation per session.

Requirements baseline: [docs/BRD.md](BRD.md).

---

## 2. System Topology (High-Level)

```mermaid
flowchart LR
    Maja["Maja / Kasia / Artur"]
    NestHub["Google Nest Hub v2 (Existing)"]
    Block["Minecraft Bookshelf Block (Mic + Speaker + Emerald Button + LED)"]
    Hue["Philips Hue Color Bulb (Optional v2)"]

    subgraph GCP["Google Cloud Platform (Zero-Trust, Terraform + WIF)"]
        CRLive["Cloud Run: Lydia Voice Agent (Gemini Live WebSocket Relay + Tools)"]
        CRIngest["Cloud Run / CLI: Shelf Photo Ingestion (Gemini Vision)"]
        FS["Firestore: Books Catalog + Kallax Layout Matrix"]
        GCS["GCS: Shelf Photo Archive (Private)"]
        BQ["BigQuery: Anonymized Discovery Telemetry & Cost Metrics"]
        SM["Secret Manager (Resource-Scoped IAM)"]
    end

    Maja -->|"Hey Google, schalte Lydia ein"| NestHub
    NestHub -->|"OnOff = true (Matter / C2C)"| Block
    Maja -->|"Tap Emerald Button (Works for Kasia too)"| Block
    Block <-->|"Bidirectional Audio Stream (Only while ON)"| CRLive
    CRLive <-->|"Tool Calls: search_library / get_layout / riddle"| FS
    CRLive -->|"Telemetry Events (Zero Raw Audio)"| BQ
    CRLive -.->|"Optional v2: Shelf Color Glow"| Hue
    Block -.->|"Optional v2: Local Cast Card + Audio"| NestHub
    CRIngest -->|"Read Photos"| GCS
    CRIngest -->|"Upsert Verified Books"| FS
    CRLive -.->|"Scoped Secrets"| SM
    CRIngest -.->|"Scoped Secrets"| SM
```

---

## 3. Core Architectural Decisions (Locked at Parent Level)

### Decision 1: Privacy-First Dual-Trigger Edge Device ("Body") + Cloud Run Brain ("Mind")
- **Decision:** Split the system into a screenless bedroom edge device (mic, speaker, Emerald button, status LED) and a stateless GCP Cloud Run AI Agent.
- **Trigger Mechanism:** The edge device exposes a native Google Home **`OnOff` switch** (`"Hey Google, schalte Lydia ein"`) alongside a physical **Emerald Button** (zero Google Family account dependency for Kasia).
- **Privacy Invariant:** Microphone is **OFF by default**. Activating Lydia plays a short ready chime (*"Hmmm!"*) after a brief echo-guard delay, turns on the Emerald LED, runs one bounded voice session, and automatically shuts the mic back OFF (`OnOff = false`).
- **Hardware Phasing:**
  - *Prototype (Zero-Cost Start):* Use existing **Arduino Nano ESP32 WiFi** (ESP32-S3, Matter-capable) + prototype mic/speaker for the initial `OnOff` + button + LED spike.
  - *Production Target (Evaluated in Story 4.1.1 ADR):* **Raspberry Pi Zero 2 W** (full Linux/Python for rock-solid Gemini Live WebSocket audio + local Nest Hub v2 Cast) or ESP32-S3 paired with a Cloud Run audio relay.

### Decision 2: Vertex AI Gemini Live API as Core Conversational Engine
- **Decision:** Adopt **Gemini Live API** (native bidirectional speech-to-speech with real-time Function Calling and barge-in) as the primary voice conversation engine — rather than legacy `< 3.5` models (`gemini-2.5-flash-native-audio-preview-12-2025` shuts down `2027-03-31`) or separate STT + LLM + TTS chains.
- **Model Track Evaluation (Deferred to Story 3.2.1):**
  - Compare **`gemini-3.8-live`** (already verified available on Vertex AI in `us-central1` as of `2027-01-01`; interleaved reasoning — omit `thinkingLevel`; 30 preset voices) vs. **`gemini-live-1`** (GA flagship on AI Studio / Gemini Developer API as of `2026-12-16` with `thinking_level`, WebRTC, 2,000+ voices, and implicit caching — verify whether it has landed on Vertex AI before Story 3.2.1 starts).
  - **Excluded:** `gemini-live-duplex-1` (English-optimized, no Vertex AI, `$0.09/min` ~4× costlier) and `gemini-4-live` (superseded by `gemini-live-1`).
  - Full snapshot & empirical `af-aidevs` matrix: [docs/gemini-live-api-models-20270101.md](gemini-live-api-models-20270101.md).
- **Offline Vision Ingestion:** Decouple batch shelf-photo extraction from live voice latency; use high-accuracy multimodal models (**Gemini 3.8 Flash / Gemini 4 Neon**) with structured Pydantic output schemas and parent review before publishing.
- **Model Portability Rule:** Never hardcode model identifiers or regions in application logic; inject `GEMINI_LIVE_MODEL` and `VERTEX_LIVE_LOCATION` via environment variables with runtime overrides for zero-downtime migration as EU/Vertex AI Live tracks roll out.

### Decision 3: Live API Cost Estimates & Mandatory Guardrails (Anti-Runaway Billing)
Both `gemini-3.8-live` and `gemini-live-1` share identical paid-tier per-token rates (25 tokens/sec = 1,500 tokens/min): **`$3.00 / 1M` audio input (`$0.0045/min`, rounded to `$0.005/min`)**, **`$12.00 / 1M` audio output (`$0.018/min` — 4× input)**, **`$0.75 / 1M` text input**, and **`$4.50 / 1M` text/thinking output** (source: [docs/gemini-live-api-models-20270101.md](gemini-live-api-models-20270101.md)).

**Worked 3-minute session baseline (50/50 dialogue — 1.5 min in, 1.5 min out, 3 turns each, ~1,500 text tokens):**
- New tokens subtotal: `(1.5 × $0.0045) + (1.5 × $0.0180) + $0.0011` = **`$0.0349`** (**`$0.0116/min`**).
- Prior audio re-billed as input across turns (~4,500 tokens):
  - **`gemini-live-1` (implicit cache, 95% off at `$0.15/1M`):** `+$0.0007` → **`$0.0356` (`~$0.012/min`)**.
  - **`gemini-3.8-live` (no caching, `$3.00/1M`):** `+$0.0135` → **`$0.0484` (`~$0.016/min`)**.
  - Chatty output (70% Lydia speaking) + thinking/tool retries: **`~$0.024–$0.035/min`** (uncached).
- *(For comparison, `gemini-live-duplex-1` bills a flat **`$0.09/min` + thinking tokens**.)*

| Phase | Assumed Usage | Realistic (`gemini-live-1` cached, `~$0.015/min`) | Worst-Case Buffer (`~$0.05/min`) | Notes |
| :--- | :--- | :---: | :---: | :--- |
| **Week 1** (Novelty) | 30–60 min/day (~315 min/wk) | **`~$4.75`** | **`~$15.75`** | Could exceed **\$30+** if left in one long uncompressed session |
| **Weeks 2–4** (Settling) | ~10 min/day (~210 min) | **`~$3.15`** | **`~$10.50`** | Normal daily book lookups & riddles |
| **Month 2+** (Steady State) | 1–3 min/day (~60 min/mo) | **`~$0.90 / mo`** | **`~$3.00 / mo`** | Short bedtime discovery sessions |
| **Cloud Run + Firestore + BQ + Ingestion** | Scale-to-zero + ~24 photos/yr | **`< $1 / mo`** | **`< $1 / mo`** | Negligible at household scale |

**Mandatory Guardrails:**
1. **Short-Session Cap:** Hard maximum session duration (**5 minutes** per activation) with polite wrap-up and automatic mic shutoff.
2. **Idle Silence Shutoff:** Auto-close session after **20–30 seconds** of silence.
3. **Context Window Compression:** Enable `sliding_window` context compression on all Live sessions.
4. **Minimal Voice Reasoning:** Use `thinking_level=MINIMAL` or `LOW` on `gemini-live-1` (omit `thinkingLevel` on `gemini-3.8-live`).
5. **Financial Circuit Breakers:** Terraform-managed GCP Billing Budget Alerts (**CHF 5 / CHF 15 / CHF 25** monthly thresholds).

### Decision 4: Decoupled Data Model (Catalog vs. Kallax Wall Matrix)
- **Decision:** Store **Books** (`books` collection) and **Physical Shelf Layout** (`kallax_layouts` config/collection) as separate Firestore entities joined by `cube_id` (e.g., `211`, `322`). Provision Firestore strictly in **`FIRESTORE_NATIVE`** mode so both Python/Cloud Run and future Firebase Web SDKs (Epic 6) share the same database seamlessly.
- **Rationale:** Kasia reorganizes the Kallax 1–2×/year (Easter/Christmas) and excludes non-book cubes (`111`, `112` board games; `241`, `242`, `331`, `332` toy boxes). Decoupling lets seasonal cube swaps and shape changes happen via configuration + photo resync with zero code edits.
- **Catalog Scale Pragmatism:** At ~220–260 books (~300 max), keep retrieval simple, cross-lingual (DE + PL equally), and deterministic — evaluate **Firestore Native Vector Search vs. compact full-catalog structured retrieval** in Story 3.1.1's ADR without over-engineering external vector databases.

### Decision 5: Zero-Trust Infrastructure, Terraform `~> 7.0`, and GitHub Actions WIF
- **Decision:** Provision 100% of GCP resources in the existing **`bibliothekarin`** project (project number `272209271457`) via declarative **Terraform (`~> 7.0`)** backed by GCS remote state, deployed exclusively via **GitHub Actions using Workload Identity Federation (WIF)**.
- **Technical vs. Persona Decoupling:** Keep `bibliothekarin` permanently as the GCP project/repo/GDG-friendly technical name; configure the spoken librarian persona name, voice ID, and greeting chime dynamically via runtime config (`LIBRARIAN_NAME`) so Maja can choose or rename her anytime with zero infra changes.
- **Firebase Deferral (Epic 6):** Do **not** attach Firebase (`google_firebase_project`) during Epics 1–4; attach it non-destructively when starting Epic 6 (`lydia.aiflows.ch`) to keep the MVP Zero-Trust attack surface minimal.
- **Zero Static Keys:** Zero static Service Account JSON keys anywhere; authenticate CI/CD exclusively via short-lived OIDC tokens (WIF). All Cloud Run/Function secrets are strictly resource-scoped via `google_secret_manager_secret_iam_member`.
- **Immutable CI Container Builds (No `local-exec`):** Build and push Cloud Run container images in GitHub Actions CI and pass them to Terraform by immutable image digest — never via Terraform `local-exec` (`gcloud builds submit`).
- **CI Security Baseline:** Every PR runs Ruff, Mypy, Pytest, `pip-audit`, Bandit, Semgrep, Trivy, and Gitleaks (mirroring `floralkaleidoskop` standards).

### Decision 6: Agile Story SDD + Bookend Double-Goldfish Quality Gate
- **Decision:** Deliver the system as independent Agile Stories ([BACKLOG.md](../BACKLOG.md)), each executed in its own clean session under `specs/s<epic>-<feature>-<story>-<slug>/`:
  1. **Elephant Phase:** Draft Story `BRD.md`, `ADR.md`, and `PRD.md` (zero code written).
  2. **Pre-Implementation Goldfish Gate:** Spawn a fresh, zero-context read-only subagent to audit `PRD.md` solely from disk (catching unstated assumptions & ambiguities before coding).
  3. **Implementation Phase:** Execute `PRD.md` with targeted tests & quality gates.
  4. **Post-Implementation Goldfish Gate (`/code-review-loop`):** For substantial changes (or PRs > 1,000 lines / security-sensitive changes), run parallel fresh-context Fullstack + Security review subagents until `P0 + P1 == 0`. Resolve straightforward `P2` findings directly; if a `P2` requires an architectural change, **stop for Human-in-the-Loop (HITL) approval** from Artur before modifying.

---

## 4. Delegated Story-Level ADR Register

| Decision Area | Owner Story | Key Trade-Offs to Resolve |
| :--- | :--- | :--- |
| GCP Project, WIF Pool & Remote State Topology | Story 1.1.2 | Target project **locked: `bibliothekarin` (`272209271457`)**; project-local WIF pool/provider + dedicated project-local versioned GCS state bucket (Firebase deferred to Epic 6) |
| Kallax Cube Photo Extraction & Enrichment Pipeline | Story 2.1.1 | Single-pass vs. 2-pass vision + web/ISBN grounding, spine color normalization, human diff UX |
| Library Search & Retrieval Strategy | Story 3.1.1 | Firestore vector embeddings vs. cached structured catalog matching for ~250 bilingual books |
| Gemini Live Voice Orchestration & Session Proxy | Story 3.2.1 | **`gemini-3.8-live` (Vertex AI `us-central1`, omit `thinkingLevel`) vs. `gemini-live-1` (check Vertex AI rollout vs. Developer API + implicit caching)**; Google ADK `LiveRequestQueue` vs. lightweight FastAPI WebSocket bridge on Cloud Run |
| Google Home `OnOff` Integration & Edge Hardware | Story 4.1.1 | Local **Matter-over-Wi-Fi** (ESP32-S3 / RPi) vs. Cloud-to-Cloud `SYNC/QUERY/EXECUTE` webhook; Nest Hub Cast vs. built-in speaker |
| Ambient Philips Hue Integration | Story 5.1.1 | Local Hue Bridge API vs. Google Home APIs / Home MCP Server |

---

## 5. Consequences

### Positive
- Clean separation of concerns keeps every Story small, testable, and safe for isolated AI sessions.
- Privacy-by-design bedroom mic gating + hard cost guardrails eliminate the top two family risks.
- WIF + Zero-Trust Terraform + Gemini Live + Bookend Double-Goldfish SDD creates an authentic, end-to-end **GDG engineering showcase**.

### Trade-Offs & Risks
- Dual-device choreography (Nest Hub v2 `OnOff` → Edge Block chime → Cloud Run Live WebSocket) introduces a small (~1.5–2s) handoff delay that must be tuned carefully to avoid Nest Hub echo capture.
- **Empirical Vertex AI probe (`af-aidevs`, `2027-01-01`):** `gemini-3.8-live` is currently available **only in `us-central1`** (`404` in `global`, `europe-west6`, and all tested EU regions); `gemini-live-1` returned `404` on Vertex AI (available on AI Studio / Gemini Developer API). See [docs/gemini-live-api-models-20270101.md](gemini-live-api-models-20270101.md). Story 3.2.1 must re-verify Vertex AI rollout and EU data-residency trade-offs before committing hardware firmware.
