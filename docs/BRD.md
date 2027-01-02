---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
status: Draft
version: 0.1.0
created_at: 2026-12-29
updated_at: 2027-01-02
---

# Business Requirements Document (BRD) — Minecraft Bibliothekarin ("Lydia")

## 1. Overview

**Minecraft Bibliothekarin ("Lydia")** is a voice-first, AI-powered home library assistant built for Artur's 9-year-old daughter Maja (designed for a 10-year-old's curiosity and cognitive level).

### Problem Statement
Maja owns roughly 220–260 books organized across a multi-unit IKEA Kallax wall system in her room, yet in practice she repeatedly reads only the handful of books kept in her small 1×2 bedside Kallax. Because the wall library is large, spans Polish and German titles, and is reorganized 1–2 times per year during seasonal cleanings, discovering an unread or forgotten book that matches her current interest is difficult.

### Primary Goal
Enable Maja — and optionally her parents (Artur and Kasia) — to walk into her room, activate the assistant hands-free or with a single physical tap, ask in natural spoken language for a topic she wants to read about (e.g., *"Ich möchte etwas über Schmetterlinge lesen"*), and immediately receive **top 3 curated book recommendations** from her actual wall Kallax library, complete with spine color cues and playful Minecraft-style shelf coordinates.

### Secondary Goal (GDG Showcase)
Deliver the system with production-grade Google Cloud Data, ML, Agentic AI, Zero-Trust IAM, and GitHub Actions + Terraform (WIF) engineering practices suitable as a live architecture showcase for future **Google Developer Group (GDG)** talks.

---

## 2. Users & Stakeholders

| Persona | Role | Access & Context |
| :--- | :--- | :--- |
| **Maja (Age 9 → designed for 10)** | Primary Reader | Uses voice in her room. Under-13 Google Family Link account (cannot use consumer Gemini App on Galaxy Tab 9 / Watch 9, but uses Google Nest Hub v2 natively in German). Loves mathematics, Minecraft XYZ coordinates, and reading; actively developing stronger German vocabulary. |
| **Artur (Dad)** | Household Admin & Engineer | Google Home family member. Manages catalog ingestion, Kallax layout reconfigurations, and cloud infrastructure. |
| **Kasia (Mom)** | Household Reader & Shelf Organizer | **Not** registered as a Google Home family member (by choice). Reorganizes Kallax shelves 1–2×/year (Easter & Christmas cleanings), sells outgrown books, and buys new books quarterly/semi-annually. Should be able to trigger Lydia without needing a Google Family account. |

---

## 3. Physical Domain Model: The Kallax Wall Library

### Current Wall Matrix (as of 2026-12-29)
Three IKEA Kallax units mounted on the wall, with cubes color-coded by book spine color (see local reference photos in `media/private/kallax_on_wall/`, gitignored):

```text
Top 2x2 (Unit 1):               Side 2x3 (Unit 3):
[111*, 112*]                    (mounted right of Unit 2)
[121,  122 ]

Bottom 2x4 (Unit 2):            Side 2x3 (Unit 3):
[211, 212]                      [311, 312]
[221, 222]                      [321, 322]
[231, 232]                      [331*, 332*]   (*noted as 333 in initial sketch)
[241*, 242*]
```

- **Excluded / Non-Book Cubes (`*`):**
  - `111`, `112`: Board games (skipped).
  - `241`, `242`, `331`, `332`/`333`: Fabric toy boxes (skipped).
- **Active Book Cubes (12 cubes total):** `121`, `122`, `211`, `212`, `221`, `222`, `231`, `232`, `311`, `312`, `321`, `322` (~18–25 books per cube, ~220–260 books total).
- **Out of Scope for MVP:**
  - Bedside 1×2 Kallax (`media/private/kallax_by_bed/`, gitignored) containing Maja's current rotation and rented local library (*Winlib*) books. Only owned books on the wall Kallax are indexed in MVP.

### Shelf Volatility Constraint
The size, shape, and cube assignment of the Kallax wall changes **1–2 times per year** (Easter and/or Christmas cleaning). Therefore, the physical shelf matrix (unit definitions, cube coordinates, active/excluded flags, dominant spine colors) MUST be **data-driven and decoupled** from application code and book metadata.

---

## 4. Functional Requirements

### FR-1: Privacy-First, Zero-Friction Activation (No Extra Screen)
- **No additional screen** may be placed in Maja's bedroom.
- **No tablet/watch unlocking** required to ask a question.
- **Privacy-by-Design Microphone Gating:** The custom voice hardware (a compact screenless Minecraft Bookshelf block sitting on/near the Kallax) MUST keep its microphone **OFF by default** (no 24/7 passive wake-word listening in a child's bedroom).
- **Dual Activation Triggers:**
  1. **Native Google Home Trigger:** Saying *"Hey Google, schalte Lydia ein"* to the existing Google Nest Hub v2 switches ON the registered Google Home `Lydia` device (`OnOff` trait), which activates the block's microphone, plays an audible ready chime (e.g., Minecraft Villager *"Hmmm!"*), illuminates an Emerald status LED, and listens for Maja's question.
  2. **Physical Emerald Button Trigger:** Pressing the physical Emerald button on the Minecraft Bookshelf block activates the exact same listening session immediately — working identically for Maja, Artur, and **Kasia** (with zero Google Family account dependency).
- **Auto-Shutoff:** After delivering the response (or after an idle timeout), the microphone automatically turns OFF and the status LED turns off, resetting the Google Home `Lydia` switch state to OFF.

### FR-2: Free-Language Thematic Book Discovery (Top 3 Recommendations)
- Accept open-ended, natural-language voice queries in **German** (and optionally **Polish**).
- Perform cross-lingual semantic discovery across **all books equally** regardless of book language (Polish, German, English), matching general themes, moods, plot elements, animals, adventures, or educational topics (e.g., *"Ich möchte über Schmetterlinge lesen"*).
- Always respond via voice in **natural, rich German calibrated for a bright 10-year-old** (supporting Maja's German language growth — avoiding overly simplified/babyish phrasing).
- Return the **Top 3** most relevant book recommendations (or fewer if fewer genuinely match, with an honest, helpful response when nothing fits — never hallucinate non-existent books).
- Each recommendation MUST include at minimum:
  1. **Book Title** (and note its language if non-German, e.g., Polish edition),
  2. **Spine/Cover Edge Color**,
  3. **Shelf Location Coordinates** (Minecraft-style XYZ / matrix cube coordinate + approximate position cues).

### FR-3: Minecraft Coordinate Navigation & Optional "Rätsel-Modus"
- Present shelf locations using **Minecraft-inspired coordinate / matrix notation** plus spine color (e.g., unit, row, column / `(X, Y, Z)` + cube color) tailored to a 10-year-old who understands tables and Minecraft coordinates.
- Support an optional **"Rätsel-Modus"** (Puzzle Mode) triggered on request (e.g., *"Gib mir ein Mathe-Rätsel!"*): Lydia presents a fun, age-10 math or logic clue to unlock the shelf coordinate instead of stating the digits directly.
- Default mode stays direct and fast (coordinates + color) so book lookup remains effortless.

### FR-4: Sustainable Catalog Ingestion & Lifecycle Management
- **Batch Cube-Photo Ingestion (Initial Load & Seasonal Cleanings):**
  - Parent uploads one photo per active Kallax cube (tagged with cube coordinate), using existing high-resolution phone photos (as in `media/private/kallax_on_wall/`).
  - Multimodal AI extracts visible books (title, author, language, spine color, relative left-to-right order) and enriches each book with bilingual (DE/PL) semantic descriptions, age suitability, and thematic tags.
  - Parent can quickly review, correct edge cases (e.g., unreadable thin spines), and approve/publish updates.
- **Ad-Hoc Single-Book Maintenance (Quarterly Purchases / Sales):**
  - Support adding individual newly purchased books (e.g., by cover photo or ISBN) and removing sold/donated books without re-photographing the entire wall.
- **Layout Reconfiguration:**
  - Updating the Kallax wall matrix (adding/removing units, marking cubes as excluded toy/game storage) requires only configuration changes, not code changes.

### FR-5: Optional Ambient Shelf-Color Feedback (Stretch / v2)
- *(Optional / Non-Blocking for MVP)* When Lydia recommends a book (or when Maja selects one of the top 3), optionally trigger Maja's existing **Philips Hue Color** room bulb via Google Home APIs / Home MCP to briefly glow in the recommended book/cube's dominant spine color.

---

## 5. Non-Functional Requirements & Constraints

### Safety, Privacy & Child-Appropriateness
- **Child Safety:** All AI responses must be strictly age-appropriate, encouraging, and grounded exclusively in the verified household catalog (zero hallucinated titles).
- **Bedroom Privacy:** Hardware/software mic-off-by-default with visible LED indicator when listening; no persistent storage of raw child voice audio recordings beyond transient processing (unless explicitly opted in for debugging).
- **Zero-Trust Security:** All cloud services enforce least-privilege IAM, exact service-account allowlisting, and resource-scoped Secret Manager access. Zero hardcoded URLs, tokens, or API keys in repository files.

### Reliability, Latency & Cost Constraints
- **End-to-End Voice Latency Target:** $\le$ **5–8 seconds** from end-of-speech to first spoken audio byte so conversation feels natural for a child.
- **Monthly Operating Cost Budget:** Target near-zero / low single-digit CHF per month (scale-to-zero Cloud Run, efficient `gemini-3.8-flash` / `gemini-3.5-flash-lite` usage with `thinking_level="LOW"` for interactive queries).
- **Actionable Errors:** Failures (Wi-Fi drop, cloud timeout, unreadable shelf photo) must communicate a clear spoken/UI message and log actionable diagnostics (what failed, where to inspect, next step).

### Engineering & Deployment Constraints
- **Python Runtime:** Pinned `3.13.18` with `uv`, Ruff, Mypy, Pytest.
- **Infrastructure as Code:** 100% declarative Terraform (`~> 7.0`) with remote GCS state.
- **CI/CD & Portability:** All Terraform plans/applies and service deployments execute automatically via **GitHub Actions authenticated via Workload Identity Federation (WIF)** — using short-lived OIDC tokens with zero static Service Account JSON keys — enabling full remote/cloud development sessions.

---

## 6. Success Metrics (KPIs — Proposed for Validation)

| Metric | Target (Initial Proposal) | Measurement Method |
| :--- | :--- | :--- |
| **Wall-Library Discovery Rate** | Maja reads $\ge$ 2–4 previously unread/forgotten wall-Kallax books per month | Periodic parent/Maja check-in + query logs |
| **Physical Find Time** | Maja locates a recommended book on the wall Kallax in $\le$ 30 seconds (default mode) | Observational test with Maja |
| **Recommendation Relevance** | $\ge$ 80% of voice queries return at least 1 book Maja finds genuinely matching her topic | Query/response evaluation logs |
| **Seasonal Re-Indexing Effort** | Full 12-cube Easter/Christmas resync completed in $\le$ 20 minutes (photo capture + review) | Timed parent workflow |
| **Voice Activation Reliability** | $\ge$ 95% successful activation via both *"Hey Google, schalte Lydia ein"* and Emerald button | Telemetry / audit logs |

---

## 7. Data Inputs & External Integrations (Abstracted)

### Data Inputs
- **Kallax Cube Photos:** High-resolution JPEG images per active cube (local reference samples in `media/private/kallax_on_wall/`, gitignored).
- **Kallax Layout Configuration:** Structured configuration defining units, coordinates, active/excluded cubes, and dominant cube colors.
- **Spoken Audio Queries:** Short German/Polish voice utterances captured via the Minecraft Bookshelf voice block during an active session.

### External Integrations (Detailed in Upcoming `ADR.md`)
- **Vertex AI (Gemini 3.8 Flash / 3.5 Flash Lite):** Multimodal shelf-photo extraction, book thematic enrichment, and conversational AI Agent orchestration.
- **Speech-to-Text / Text-to-Speech (or Gemini Live Audio):** German/Polish voice recognition and German voice synthesis.
- **Google Home Smart Device Integration (`OnOff` Trait):** Exposes `Lydia` as a controllable switch (`"Hey Google, schalte Lydia ein"`) via Matter or Cloud-to-Cloud fulfillment.
- **Optional Google Home APIs / Home MCP:** Outbound control of Philips Hue bulb color in Maja's room.

### Environment Setup (Placeholder Contract — Zero Hardcoded URLs)
All deployment endpoints, project IDs, and credentials MUST be supplied via GCP Secret Manager (production) or gitignored `.env` (local dev):
- `$GOOGLE_CLOUD_PROJECT` — Target GCP project ID
- `$GOOGLE_CLOUD_LOCATION` — Vertex AI region (`global` / `europe-west6`)
- `$LYDIA_AGENT_BASE_URL` — Cloud Run AI Agent endpoint URL
- `$LYDIA_DEVICE_AUTH_SECRET` — Device-to-cloud authentication credential (Secret Manager)
- `$GOOGLE_HOME_BRIDGE_ENDPOINT` — *(If Cloud-to-Cloud)* Smart Home fulfillment / Home API endpoint

---

## 8. Open Questions for the Architecture Decision Record (`docs/ADR.md`)

1. **Google Home `OnOff` Protocol:** Implement `Lydia` as a **local Matter-over-Wi-Fi `OnOff` device** directly on ESP32-S3 (zero OAuth server, native Nest Hub v2 Matter controller support, ultra-low latency) vs. **Google Home Cloud-to-Cloud (`SYNC/QUERY/EXECUTE`)** webhook?
2. **Voice Block Hardware:** **ESP32-S3** (e.g., M5Stack Atom Echo / ESP32-S3-BOX / custom enclosure inside a Minecraft Bookshelf block) vs. **Raspberry Pi Zero 2 W** (full Linux/Python, easier audio/WebSocket/Gemini Live integration)?
3. **Audio & Agent Pipeline:** **Gemini Live API** (bidirectional low-latency voice + tool calling) vs. **STT → Cloud Run Agent (ADK / LangChain + Gemini 3.8 Flash) → TTS**?
4. **Catalog & Retrieval Store:** **Firestore** (native vector search or full-catalog structured context caching for ~250 books) + **BigQuery** (analytics & GDG telemetry dashboard)?
5. **Philips Hue Integration Path:** Local Philips Hue Bridge API vs. Google Home APIs / Home MCP Server (optional v2)?
