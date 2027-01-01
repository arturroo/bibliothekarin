---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
source_url: https://aistudio.google.com/docs/live-api
snapshot_date: 2027-01-01
created_at: 2027-01-01
updated_at: 2027-01-01
---

# Gemini Live API Reference & Available Models (Snapshot: 2027-01-01)

> [!NOTE]
> Snapshot captured on `2027-01-01` from **Google AI Studio / Gemini Developer API** documentation (`https://aistudio.google.com/docs/live-api` and linked `.md` model, capability, rate-limit, and deprecation pages).
> **Vertex AI availability differs** from AI Studio — see [Section 6](#6-empirical-vertex-ai-availability-check-af-aidevs-2027-01-01) for our live `af-aidevs` probe on the same date.

---

## 1. Choosing a Live Model (Overview)

Source: `https://aistudio.google.com/docs/live-api`

- **`gemini-live-1` (Stable / GA):** Global production voice agents, telephony, multilingual conversations (70+ languages), multi-step tool calling, and third-party framework plugins. Supports both Live Interactions API (WebRTC, WebSocket) and `BidiGenerateContent` (WebSocket).
- **`gemini-live-duplex-1` (`v1beta`):** Full-duplex audio-visual peers that listen, see live 1 FPS camera/screen feeds, and speak simultaneously with natural backchannels and smooth barge-in. Optimized for English with preset voices (no voice replication, no Vertex AI). Free and Paid tiers with tiered concurrent-session caps; not intended for always-on apps.
- **`gemini-4-live` (Stable / GA):** Turn-based dialogue on `BidiGenerateContent` (WebSocket) only. Recommended migration target is `gemini-live-1`.

| Feature | `gemini-live-1` | `gemini-live-duplex-1` | `gemini-4-live` | `gemini-4-live-translate` | `gemini-transcribe-live-1` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Status & Access** | Stable (GA); Free & Paid | `v1beta`; Free & Paid (1/10/25/50 concurrent caps) | Stable (GA); Free & Paid | Stable (GA); Free & Paid | Stable (GA); Free & Paid |
| **Billing** | Per token | Per minute of session time + thinking tokens | Per token | Per token | Per token |
| **Interaction Style** | Turn-based, barge-in, auto/manual VAD, Proactive Video | Full-duplex AV stream, backchannels, 1 FPS vision | Turn-based, barge-in, Proactive Video | Continuous speech-to-speech translation (audio only) | Continuous speech-to-text transcription (audio only) |
| **API & Transport** | Live Interactions (WebRTC, WSS) & `BidiGenerateContent` (WSS) | Live Interactions only (WebRTC recommended, WSS) | `BidiGenerateContent` (WSS) only | `BidiGenerateContent` (WSS) only | `BidiGenerateContent` (WSS) only |
| **Languages & Voices** | 70+ languages; 2,000+ preset voices; Tier 3 voice replication | Optimized for English; preset voices (default `Fola`) | 70+ languages; 2,000+ preset voices; Tier 3 voice replication | 70+ languages; 2,000+ voices; instant voice replication | 88 languages; 1,000-term custom vocabulary |
| **Reasoning & Tools** | `thinking_level` (`minimal`–`high`), async tools, Google Search | Async reasoning (`low`–`high`; no `minimal`), async tools, Google Search | `thinking_level` (`minimal`–`high`), tools, Google Search | Dedicated real-time translation | Smart transcription & voice editing |
| **Best For** | Production voice agents, telephony, partner SDKs | Full-duplex peers, live critique, camera coaching | Existing `BidiGenerateContent` apps | Live multilingual speech translation | Live captions, meeting ASR, 8 kHz telephony |

### API Surfaces & Transports

| API Surface | Transports | Supported Models |
| :--- | :--- | :--- |
| **Live Interactions API** | WebRTC (`/v1beta/interactions/{id}:webrtc`) & WebSocket (`wss://generativelanguage.googleapis.com/v1beta/interactions/live`) | `gemini-live-1`, `gemini-live-duplex-1` |
| **Live API (`BidiGenerateContent`)** | WebSocket (`BidiGenerateContent`, `BidiGenerateContentConstrained`) | `gemini-live-1`, `gemini-4-live`, `gemini-4-live-translate`, `gemini-transcribe-live-1` |

### Technical Specifications

| Category | Live Interactions API | Live API (`BidiGenerateContent`) |
| :--- | :--- | :--- |
| **Input Modalities** | Audio (WebRTC Opus RTP or 16 kHz 16-bit PCM), video (WebRTC track or 1 FPS JPEG), text (`gemini-live-1` only) | Audio (raw 16-bit PCM, 16 kHz LE; 8 kHz telephony), images/video (JPEG ≤ 1 FPS), text |
| **Output Modalities** | Audio (WebRTC Opus RTP or 24 kHz 16-bit PCM), streaming transcripts (`output.transcript.*`) | Audio (raw 16-bit PCM, 24 kHz LE), text transcripts |
| **Audio Session Limits** | `"store": false` required; in-memory up to 24h while active | Audio-only: 15 min; Audio + video: 2 min (extendable via session management) |
| **Context Window** | Server-managed / implicit caching | `128k` tokens (native audio output models) / `32k` others |

---

## 2. Detailed Model Catalog & Paid-Tier Pricing (USD)

### Active / Recommended Models

#### `gemini-live-1` (Released `2026-12-16`)
- **Limits:** Input `131,072` | Output `65,536`
- **Thinking:** `thinking_level` (`minimal` default/omitted, `low`, `medium`, `high`). `thinkingBudget` and `XHIGH` rejected. Spoken progress updates during background reasoning.
- **Function Calling:** `NON_BLOCKING` (default) and `BLOCKING` (in default/`minimal` mode). Google Search supported.
- **Proactive Audio / Video:** Proactive audio permanently enabled (`false` errors). `proactive_video: true` supported.
- **Affective Dialogue:** Not supported (omit `enable_affective_dialog`).
- **Pricing (per 1M tokens):**
  - Input: `$0.75` text | `$3.00` (`$0.005/min`) audio | `$1.00` (`~$0.015/min` at 1 FPS) image/video
  - Output (incl. thinking): `$4.50` text | `$12.00` (`$0.018/min`) audio
  - Implicit context caching (95% off): `$0.0375` text | `$0.15` audio | `$0.05` image/video

#### `gemini-live-duplex-1` (`v1beta`, Released `2026-12-16`)
- **API:** Live Interactions API only (no Vertex AI, no partner plugins, no 8 kHz telephony).
- **Thinking:** `low`, `medium` (default), `high` (`minimal` rejected with `INVALID_ARGUMENT`).
- **Session Rules:** `"store": false` required; `session_idle_timeout` = 60s. WebSocket requires zero-PCM silence chunks every 100–500 ms.
- **Pricing:**
  - Audio session: `$0.09/min` (billed/sec; 15s min on WebRTC if no conversation)
  - Audio + video (1 FPS): `$0.105/min` (`$0.09` + `$0.015`)
  - Standby (WebRTC opt-in): `$0.02/min`
  - Thinking input: `$1.50`/1M tokens | Thinking output: `$7.50`/1M tokens | Implicit cache: `$0.075`/1M tokens

#### `gemini-4-live` (Released `2026-12-02`)
- **API:** `BidiGenerateContent` (WSS) only. Recommended upgrade: `gemini-live-1`.
- **Limits:** Input `131,072` | Output `65,536`
- **Thinking:** `thinkingLevel` (`MINIMAL` default, `LOW`, `MEDIUM`, `HIGH`, supports `includeThoughts`). `thinkingBudget` and `XHIGH` not supported.
- **Tools:** In `MINIMAL`: `NON_BLOCKING` & `BLOCKING` + scheduling. In `LOW`/`MEDIUM`/`HIGH`: `NON_BLOCKING` only.
- **Pricing (per 1M tokens):** Input `$0.75` text | `$3.00` (`$0.005/min`) audio | `$1.00` (`$0.002/min`) image/video; Output `$4.50` text | `$12.00` (`$0.018/min`) audio.

#### `gemini-4-live-translate` (Released `2026-12-02`)
- **Limits:** Input `16,384` | Output `32,768` | Max session `60 min` | Idle timeout `120s`.
- **Pricing:** Input `$3.50` (`$0.0053/min`) audio; Output `$21.00` (`$0.0315/min`) audio (~`$0.0368/min` effective at 25 tok/s).

#### `gemini-transcribe-live-1` (Released `2026-12-10`)
- **Limits:** Input `32,768` | Output `8,192` | Max session `10 min`.
- **Pricing:** Input `$2.50` (`$0.0038/min`) audio; Output `$15.00` (`$0.0026/min`) text (~`$0.0064/min` blended).

### Previous-Generation Models

| Model ID | Release | Limits (In / Out) | Key Differences | Pricing Summary (USD / 1M tok) |
| :--- | :--- | :--- | :--- | :--- |
| `gemini-3.8-live` | `2026-09-15` | `131,072` / `65,536` | Interleaved reasoning (`thinkingLevel` NOT supported — omit); 30 preset voices; `NON_BLOCKING` default; no proactive video | `$0.75` text / `$3.00` audio / `$1.00` img-vid in; `$4.50` text / `$12.00` audio out |
| `gemini-3.8-live-extended-thinking` | `2026-09-15` | `131,072` / `65,536` | `low`/`medium`/`high` background reasoning (no `minimal`); async-only tools; 30 preset voices | Same as `gemini-3.8-live` |
| `gemini-3.5-transcribe-live` | `2026-08` | — | Streaming ASR (85+ languages, max 10 min) | `$3.50` (`$0.005/min`) audio in; `$21.00` (`$0.004/min`) text out |
| `gemini-3.5-live-translate-preview` | `2026-06` | `131,072` / `65,536` | Speech-to-speech translation preview | `$3.50` (`$0.0053/min`) in; `$21.00` (`$0.0315/min`) out |
| `gemini-3.1-flash-live-preview` | `2026-03-11` | `131,072` / `65,536` | `thinkingLevel` (`minimal` default); sync tools only; no proactive audio | `$0.75` text / `$3.00` audio / `$1.00` img-vid in; `$4.50` text / `$12.00` audio out |
| `gemini-2.5-flash-native-audio-preview-12-2025` | `2025-12-12` | `131,072` / `8,192` | Legacy `thinkingBudget`; supports `enable_affective_dialog`; **shutdown `2027-03-31`** | `$0.50` text / `$3.00` audio-vid in; `$2.00` text / `$12.00` audio out |

---

## 3. API Flag Parity Notes

Source: `https://aistudio.google.com/docs/live-api/capabilities#model-comparison`

- **Thinking parameter:**
  - `gemini-live-1` & `gemini-4-live`: `thinking_level` (`minimal` default, `low`, `medium`, `high`).
  - `gemini-live-duplex-1` & `gemini-3.8-live-extended-thinking`: `low`, `medium`, `high` (`minimal` rejected).
  - `gemini-3.8-live`: interleaved reasoning; omit `thinkingLevel`.
  - `gemini-2.5-flash-native-audio-preview-12-2025`: legacy `thinkingBudget`.
- **Turn completion:** For `gemini-live-1`, `gemini-4-live`, and `gemini-3.8-live-extended-thinking` under background reasoning, check `server_content.interaction_status` (`IN_PROGRESS` vs `IDLE`) — not solely `turnComplete: true`.
- **Voices:** `gemini-live-1` & `gemini-4-live` support 2,000+ preset voices (70+ languages); `gemini-3.8-live*`, `3.1`, and `2.5` have 30 preset voices; `gemini-live-duplex-1` defaults to `Fola`.
- **Google Search grounding (Paid Tier):** 5,000 free queries/month across Gemini 3+ models, then `$14` / 1,000 queries (default cap 1,500/day).

---

## 4. Rate Limits (AI Studio / Gemini Developer API)

Source: `https://aistudio.google.com/docs/rate-limits`

| Model | Tier | Concurrent Sessions | RPM | TPM | RPD |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `gemini-live-1` | Free | 5 | 5 | 65,000 | 20 |
| `gemini-live-1` | Tier 1 | 100 | 150 | 250,000 | 5,000 |
| `gemini-live-1` | Tier 2 | 250 | 300 | 600,000 | 15,000 |
| `gemini-live-1` | Tier 3 | 1,000 | 1,000 | 5,000,000 | 50,000 |
| `gemini-live-duplex-1` | Free | 1 | 5 | 65,000 | 5 |
| `gemini-live-duplex-1` | Tier 1 | 10 | 10 | 200,000 | 500 |
| `gemini-live-duplex-1` | Tier 2 | 25 | 25 | 1,000,000 | Unlimited |
| `gemini-live-duplex-1` | Tier 3 | 50 | 50 | 2,000,000 | Unlimited |
| `gemini-4-live` | Free / T1 / T2 / T3 | — | Not set | 65k / 250k / 600k / 15M | Not set |
| `gemini-4-live-translate` | Free / T1 / T2 / T3 | — | Not set | 20k / 100k / 1M / 5M | Not set |
| `gemini-transcribe-live-1` | Free / T1 / T2 / T3 | — | Not set | 50k / 200k / 1M / 2M | Not set |

---

## 5. Deprecation & Shutdown Schedule

Source: `https://aistudio.google.com/docs/deprecations#live-api-models`

| Model | Release Date | Shutdown Date | Recommended Replacement |
| :--- | :--- | :--- | :--- |
| `gemini-live-1` | `2026-12-16` | None announced | — |
| `gemini-live-duplex-1` (`v1beta`) | `2026-12-16` | None announced | — |
| `gemini-transcribe-live-1` | `2026-12-10` | None announced | — |
| `gemini-4-live` | `2026-12-02` | None announced | — |
| `gemini-4-live-translate` | `2026-12-02` | None announced | — |
| `gemini-3.8-live` | `2026-09-15` | None announced | `gemini-live-1` |
| `gemini-3.8-live-extended-thinking` | `2026-09-15` | None announced | `gemini-live-1` |
| `gemini-3.5-transcribe-live` | `2026-08` | None announced | `gemini-transcribe-live-1` |
| `gemini-3.5-live-translate-preview` | `2026-06` | None announced | `gemini-4-live-translate` |
| `gemini-3.1-flash-live-preview` | `2026-03-11` | None announced | `gemini-live-1` |
| `gemini-2.5-flash-native-audio-preview-12-2025` | `2025-12-12` | **`2027-03-31`** | `gemini-live-1` |
| `gemini-live-2.5-flash-preview` *(retired)* | `2025-06-17` | `2025-12-09` | `gemini-4-live` |
| `gemini-2.0-flash-live-001` *(retired)* | `2025-04-09` | `2025-12-09` | `gemini-4-live` |

---

## 6. Empirical Vertex AI Availability Check (`af-aidevs`, `2027-01-01`)

Probed via `GET /v1beta1/publishers/google/models/{model}` using project `af-aidevs`:

| Model ID | `global` | `us-central1` | `europe-west6` (CH) | `europe-west1 / -4 / central2` |
| :--- | :---: | :---: | :---: | :---: |
| `gemini-3.8-live` | 404 | **OK** | 404 | 404 |
| `gemini-live-1` | 404 | 404 | 404 | 404 |
| `gemini-live-2.5-flash-native-audio` | **OK** | **OK** | 404 | **OK** |
| `gemini-3.8-flash` / `gemini-helium` / `gemini-4-neon` | **OK** | **OK** | 404 | 404 |
| `gemini-3.8-flash-tts` / `gemini-3.8-flash-lite-tts` | **OK** | **OK** | 404 | 404 |
| `gemini-3.5-transcribe-live` | **OK** | **OK** | 404 | 404 |
| `gemini-transcribe-live-1` | 404 | **OK** | 404 | 404 |
| `gemini-4-live-translate` | **OK** | 404 | 404 | 404 |

Additional EU/multi-region checks for `gemini-3.8-live`: `europe-west2`, `europe-west3`, `europe-west8`, `europe-west9`, `europe-north1`, `europe-southwest1`, `eu`, and `us` all returned `404`.
