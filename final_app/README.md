# Alaap — production-structured local build

Local-first, non-clinical music-therapy companion:

- `backend/` — FastAPI + SQLite (async `aiosqlite`) + local Ollama SLM
- `android_app/` — Flutter Android client (Material 3, four tabs)
- `backend/app/rag/` — local retrieval from the supplied affect and music corpus

The original prototype folders at the repository root (`backend/`, `android_app/`)
are untouched and remain the reference implementation.

> **Not medical care.** Alaap is a wellness and music-reflection companion. It does
> not diagnose, treat, or replace professional care. Sensor readings are optional,
> on-device, non-clinical estimates.

---

## 1. Ollama (local SLM)

Models sized for a 4 GB VRAM laptop GPU (RTX 3050 Laptop):

```powershell
ollama pull qwen2.5:3b       # default (recommended for JSON safety classifier)
# alternatives:
ollama pull llama3.2:3b
ollama pull gemma3:4b
ollama serve
```

Verify Ollama is up: `curl http://127.0.0.1:11434/api/tags`

The backend queries `/api/tags` at startup, logs available models, and degrades
gracefully to warm deterministic replies if Ollama is not running or the model is
missing. Copy `.env.example` to `.env` to change `OLLAMA_MODEL` or
`OLLAMA_BASE_URL`.

Normal reflection turns retrieve short excerpts from the local RAG index and show
their source names in chat. Retrieval does not run on the safety-response path.
The existing index under the original `backend/data/chroma/` is reused when the
new backend has no index yet. Build or refresh it from `final_app/backend` with:

```powershell
.venv\Scripts\python.exe -m app.rag.ingest
```

The source corpus is `RAG DOCs/` at the project root. The sentence-transformer
embedding model runs locally and downloads on first use if it is not cached.

## 2. Backend (Windows)

```powershell
cd final_app\backend
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
# edit .env and set a strong ALAAP_APP_TOKEN (must match the app's Settings field)
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

- Swagger UI: http://127.0.0.1:8000/docs
- Health: http://127.0.0.1:8000/health
- Bind to `0.0.0.0` so the Android emulator (`10.0.2.2`) and a phone on the same
  Wi-Fi can reach it. Allow Python/port `8000` through Windows Firewall if prompted.

Jamendo suggestions return playable tracks with track and license links. The
backend reads `JAMENDO_CLIENT_ID` from `final_app/backend/.env` first, then reuses
the same variable from the original project-root `.env` when the local value is
blank. On another machine, set the ID in `final_app/backend/.env`.

### Tests

```powershell
cd final_app\backend
.venv\Scripts\activate
pytest -q
```

Coverage: negation-aware safety gate + SLM merge + recovery, session expiry /
auth / cap / raw-sensor rejection, emotion shift + offline music catalog, and an
end-to-end API flow.

### API summary

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/health` | Server, DB, and Ollama model status (no auth) |
| POST | `/api/sessions` | Create session; returns `session_id` + per-session bearer token |
| POST | `/api/sessions/{id}/chat` | Layered safety gate, RAG-grounded reflection, optional aggregated `sensor_summary` |
| POST | `/api/sessions/{id}/checkin` | `kind: before \| after` self-report + optional sensor snapshot |
| GET | `/api/sessions/{id}/shift` | Self-report deltas, sensor trends, reflective summary |
| GET | `/api/music/recommend` | Match → Shift → Sustain tracks (Jamendo or offline catalog) |
| GET | `/api/sessions/history` | Recent active sessions |
| DELETE | `/api/sessions/{id}` | Delete one session (bearer required) |
| DELETE | `/api/sessions` | Delete all session history |
| GET | `/api/support/resources` | Helpline / support access points |

All `/api/*` routes except support resources require `X-App-Token`; session-scoped
routes also require `Authorization: Bearer <session_token>`.

**Safety gate layers**

1. Negation-aware lexical pre-check (suppresses "I am not feeling suicidal",
   third-person mentions, media mentions).
2. Local SLM JSON classifier `{risk_level, reason, needs_helpline}` (cannot
   downgrade a lexical crisis signal; failures fall back to lexical).
3. Graceful session recovery: clarification clears the active flag; neutral
   follow-ups step down instead of locking out; support/helpline stays reachable
   from the top bar at any time.

**Privacy contract**: `sensor_summary` / `sensor_snapshot` accept only short
snake_case numeric/label summaries. Keys containing raw payload hints
(`raw`, `image`, `frame`, `audio`, `stream`, …) are rejected with `422`.

## 3. Android app (Flutter)

```powershell
cd final_app\android_app
flutter pub get
flutter analyze
flutter test
```

### Run on emulator

```powershell
flutter emulators                 # list AVDs
flutter emulators --launch <avd_name>
flutter run -d emulator-5554
```

Default server URL is `http://10.0.2.2:8000` (emulator loopback to the laptop).
The Home tab shows **Connected** / **Offline**; tap the pill or use Settings to
re-test. App token defaults to `alaap-local-dev-token`; change it in
**Settings & privacy → App token** to match `ALAAP_APP_TOKEN` in `.env`.

### Physical phone on the same Wi-Fi

1. Find laptop IP: `ipconfig` (Wi-Fi IPv4, e.g. `192.168.1.42`).
2. Start FastAPI with `--host 0.0.0.0`; allow port `8000` in Windows Firewall.
3. In the app: **Settings → Server URL → LAN / Phone** and enter
   `http://<laptop-ip>:8000`, then **Test connection**, then **Save**.

Debug builds allow cleartext HTTP only for `10.0.2.2`, `localhost`,
`127.0.0.1`, and `.local` hostnames (`android/app/src/debug/res/xml/network_security_config.xml`).
Android's network security config matches literal hosts, not CIDR ranges. For a
numeric LAN IP either add it as one `<domain>` entry in that debug file, or use
USB with `adb reverse` (recommended, no cleartext exposure):

```powershell
adb reverse tcp:8000 tcp:8000
# then set server URL to http://127.0.0.1:8000
```

Release builds use the HTTPS-only config in
`android/app/src/main/res/xml/network_security_config.xml`.

### Build and install APK

The Android app uses `health` 14 and compiles against Android SDK 37. Install that SDK platform before building.

```powershell
cd final_app\android_app
flutter build apk --debug --split-per-abi
adb devices
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-debug.apk
```

Use `app-arm64-v8a-debug.apk` for most modern Android phones. Use `app-x86_64-debug.apk` for the x86_64 emulator. These debug APKs use debug signing. For a phone using the laptop backend over USB, run `adb reverse tcp:8000 tcp:8000` and set the app server URL to `http://127.0.0.1:8000`.

`minSdk` is 26 (required by Health Connect via the `health` package).

## 4. Sensors & privacy model

| Sensor | Package / source | Where data lives | Notes |
| --- | --- | --- | --- |
| Face expression | `camera` + `google_mlkit_face_detection` | On-device only | Front camera, ~1 FPS, runs only while the Sensors tab is open; frames discarded immediately. |
| Motion & stillness | `sensors_plus` | On-device only | Low-rate accelerometer/gyroscope aggregates; may also run during an active session. |
| Ambient light | Native `EventChannel` (`Sensor.TYPE_LIGHT`) | On-device only | Shown only while Sensors tab is open; gracefully unavailable on emulators. |
| Watch / Health Connect | `health` (`HealthConnectWearableSource`) | On-device sums only | Reads HR, HRV (RMSSD), resting HR, sleep. Falls back to `MockWatchDataSource` when unavailable, not permitted, or empty, with a **Simulated** badge. |

- Every sensor is **off by default** and requires per-sensor opt-in during
  onboarding or in Settings.
- Raw camera frames, audio, and raw accelerometer streams never leave the device.
  Only rounded numeric summaries of consented, active sensors are sent to the
  local backend.
- No microphone audio is recorded.
- **Emulator debug controls**: on the Sensors tab, the smartwatch card includes a
  debug-only toggle for `Stressed baseline`, `Calm baseline`, and `Disconnected`,
  plus a simulated pre → during → post trend preview. Use it to test the shift
  chart before moving to a phone.

## 5. Project layout

```
final_app/
├── backend/
│   ├── app/            config, schemas, db, safety, llm, music, shift, main
    │   │   └── rag/        local Chroma retrieval and document ingestion
│   ├── tests/          pytest suite (safety, sessions, shift, API flow)
│   ├── requirements.txt
│   └── .env.example
└── android_app/
    ├── lib/
    │   ├── main.dart, app_shell.dart, app_scope.dart, theme.dart, models.dart
    │   ├── services/   api, app_state, settings, sensors, watch sources
    │   ├── screens/    home, therapy, sensors, settings, onboarding
    │   └── widgets/    common, mood_picker, track_card, shift_summary, support_sheet
    └── android/        debug/release network security configs, Health Connect manifest
```
