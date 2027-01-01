---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
status: Accepted
version: 1.0.0
created_at: 2026-12-30
updated_at: 2027-01-01
---

# Project Roadmap — Minecraft Bibliothekarin ("Lydia")

Authoritative high-level delivery plan organized into **Now (MVP Core)**, **Next (Post-MVP Polish)**, and **Later (Analytics & GDG Showcase)**.
Granular stories live in [BACKLOG.md](BACKLOG.md). Parent architecture lives in [docs/ADR-000-system-architecture.md](docs/ADR-000-system-architecture.md).

---

## Now (MVP Core — End-to-End Voice Discovery)

### Epic 1: Cloud Foundation, Zero-Trust Terraform & WIF CI/CD
- **Theme:** Platform & DevSecOps
- **Goal:** Establish a clean, reproducible GCP foundation deployed 100% via GitHub Actions + Workload Identity Federation (zero static SA JSON keys), with financial circuit breakers and automated security/code quality gates from Day 1.
- **Key Features:**
  - Feature 1.1: GCP Project Bootstrap, GCS Remote State & GitHub Actions WIF Pipeline
  - Feature 1.2: Python `3.13.18` Workspace Baseline, CI Quality Gates & Security Baseline + Billing Budget Alerts

### Epic 2: Kallax Data Model & Multimodal Shelf-Photo Ingestion
- **Theme:** Data & ML Engineering
- **Goal:** Turn the 12 existing high-resolution Kallax cube photos ([media/kallax_on_wall/](media/kallax_on_wall/)) into a verified, bilingual (DE/PL) Firestore book catalog with spine colors, coordinates, and semantic themes — reusable in <= 20 minutes after Kasia's Easter & Christmas cleanings.
- **Key Features:**
  - Feature 2.1: Decoupled Kallax Wall Matrix & Book Catalog Schema (Firestore + Pydantic)
  - Feature 2.2: Batch Cube-Photo Vision Extraction, Bilingual Enrichment & Parent Review CLI
  - Feature 2.3: Ad-Hoc Single-Book Add/Remove Workflow (Quarterly Purchases & Sales)

### Epic 3: Lydia Voice AI Agent (Cloud Run + Vertex AI Gemini Live)
- **Theme:** Agentic AI & Real-Time Voice
- **Goal:** Build and verify the core Cloud Run AI Agent using Vertex AI Gemini Live API + Firestore tools so Maja can ask open-ended German/Polish questions and get Top 3 recommendations in natural age-10 German with Minecraft coordinates, spine colors, optional *Rätsel-Modus*, and strict cost guardrails.
- **Key Features:**
  - Feature 3.1: Cross-Lingual Library Retrieval Tools & Age-10 Minecraft Persona (Text & Eval Harness)
  - Feature 3.2: Vertex AI Gemini Live Bidirectional Streaming Service (Cloud Run + Laptop Mic End-to-End Test)
  - Feature 3.3: Live Cost Guardrails (Session Cap, Idle Shutoff, Sliding-Window Compression & Anonymized Telemetry)

### Epic 4: Physical Minecraft Bookshelf Block & Google Home `OnOff` Activation
- **Theme:** Edge Hardware & Smart Home Integration
- **Goal:** Deliver privacy-first, hands-free bedroom interaction with zero extra screens: Maja activates Lydia via *"Hey Google, schalte Lydia ein"* (Nest Hub v2) or the physical **Emerald Button** (works for Kasia too), speaks, hears the reply, and the mic automatically turns OFF.
- **Key Features:**
  - Feature 4.1: Prototype Dual-Trigger Switch (`OnOff` Matter/C2C + Emerald Button + LED on Arduino Nano ESP32)
  - Feature 4.2: Production Voice Block (Mic + Speaker + Echo-Guard Chime + Auto-Shutoff inside Minecraft Cube)

---

## Next (Post-MVP Delight & Usability)

### Epic 5: Ambient Philips Hue Shelf-Color Feedback & Nest Hub v2 Cast
- **Theme:** Multi-Sensory Room Experience
- **Goal:** Elevate book finding into a magical room experience by glowing Maja's Philips Hue Color bulb in the recommended cube's spine color and optionally casting Lydia's visual Top-3 card to her Nest Hub v2 display.
- **Key Features:**
  - Feature 5.1: Philips Hue Shelf-Color Light Cue (via Google Home APIs / Home MCP or Local Hue Bridge)
  - Feature 5.2: Optional Local Google Cast Card (Lydia Avatar + Top 3 Books + Coordinates on Nest Hub v2)

### Epic 6: Parent Companion Web UI (Zero-CLI Maintenance)
- **Theme:** Household Usability
- **Goal:** Replace CLI photo ingestion with a lightweight, mobile-friendly authenticated web tool hosted at **`lydia.aiflows.ch`** (reusing the proven `studio.florka.ch` Firebase Hosting + Google Sign-In allowlist pattern) so Artur or Kasia can snap 12 cube photos on a phone after seasonal cleaning, approve AI diffs, and add/remove ad-hoc books effortlessly.
- **Note:** Estimated ~1–2 days to stand up DNS, Firebase Hosting, Auth, and UI — kept in `Next` so Epic 2 stays focused on the reusable extraction/enrichment/upsert backend + thin CLI first.
- **Key Features:**
  - Feature 6.1: Authenticated Mobile Photo Upload & AI Extraction Diff Review UI
  - Feature 6.2: Visual Kallax Wall Matrix Editor (Toggle Active/Excluded Cubes & Unit Shapes)

---

## Later (Analytics, Growth & GDG Showcase)

### Epic 7: Discovery Telemetry, Evaluation & GDG Talk Packaging
- **Theme:** Data Engineering & Community Showcase
- **Goal:** Measure real reading discovery KPIs from [docs/BRD.md](docs/BRD.md) in BigQuery + Looker Studio and package the architecture, Bookend Double-Goldfish SDD workflow, and cost telemetry into a live GDG presentation demo.
- **Key Features:**
  - Feature 7.1: BigQuery Discovery & Cost Telemetry Pipeline + Looker Studio Dashboard
  - Feature 7.2: Automated Evaluation Suite (Bilingual Relevance, Hallucination = 0, Latency) & GDG Architecture Deck Assets
