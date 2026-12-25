# Tangdou Online (移糖豆大作战)

<p align="center">
  <strong>English</strong> | <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src="docs/screenshots/gameplay-battle.png" alt="Tangdou Online Gameplay Screenshot" width="860" />
</p>

A real-time two-player 2D cartoon strategy tabletop game with **cross-platform multiplayer** and **live voice chat**. Both players secretly arrange 25 five-color candy beans, decide who goes first with Rock-Paper-Scissors, and take turns blind-picking colors to kick beans from the bottom of the opponent's queue—culminating in a full grand reveal and step-by-step match replay.

---

## Key Features

- **5-Phase Authoritative Multiplayer State Machine (`tangdou-online-v1`)**
  1. **Lobby (`lobby`)**: Supports one-click Quick Match (`/ws?mode=quick`) and 4–8 character room codes, plus room lock/unlock (locked rooms are skipped by Quick Match and accessible by room code only).
  2. **Secret Prep (`prep`)**: 3-minute timer to arrange 25 candy beans (5 each of Red, Green, Blue, Yellow, Brown) via drag/tap insertion or one-click presets (Shuffle / Rainbow / Grouped). Arrangements stay hidden from the opponent.
  3. **Rock-Paper-Scissors (`rps`)**: 10-second timer per round to determine the first player; timeout forfeits the round and ties automatically rematch.
  4. **Blind Battle (`battle`)**: Players alternate picking a color blindly. Starting from slot `#1` (bottom) toward `#25` (tail), the first matching bean and everything ahead of it are kicked out while remaining beans shift forward. Attackers cannot see their own hit results until the game ends, while defenders immediately see which beans were removed. First to clear all 25 opponent beans wins.
  5. **Grand Reveal & Replay (`finished`)**: Reveals both players' initial 25-bean queues, match statistics, and an interactive turn-by-turn replay player (0.75x / 1x / 1.5x / 2x speed), with mutual Rematch support.
- **Cross-Platform Interoperable Clients**
  - **Godot 4.7 Client (Desktop & Web)**: Native 2D cartoon table rendering and animations, exportable to WebAssembly.
  - **Uni-app Lightweight Client (H5 / WeChat Mini Program / Alipay / Douyin / App)**: Built with Vue 3 + TypeScript, sharing the exact same authoritative server so Web, Mini Program, and Godot players can match and play together directly.
- **3-Tier Cross-Platform Voice Chat**
  - Browser ↔ Browser (H5 / Godot Web): Peer-to-peer **WebRTC** real-time voice.
  - WeChat Mini Program ↔ WeChat Mini Program: Native **`wx.joinVoIPChat`**.
  - Cross-platform (Mini Program ↔ Browser) or restricted networks: Seamless fallback to **Push-to-Talk (`voice_clip`)** voice messages.
- **Disconnect Resilience & Server Snapshots**
  - Persistent `resume_token` with one-click return to unfinished matches.
  - 4-minute seat reservation on disconnect with automatic phase timer pause; the online opponent can extend wait time, issue a one-time 6-digit takeover code (for switching devices), or claim victory after grace expiry.
  - Atomic JSON state snapshots automatically restore active rooms across server restarts.

---

## Project Structure

```text
.
├── project.godot              # Godot 4.7 main client project
├── scenes/                    # Godot main scene
├── scripts/                   # Godot gameplay stages, netcode & WebRTC voice bridge
│   ├── game/                  # prep / rps / battle / reveal stage controllers
│   ├── net/                   # WebSocket connection, protocol codec & voice signaling
│   └── main.gd                # Main game flow controller
├── autoload/                  # Godot autoload singletons (audio, save, i18n, tuning)
├── localization/              # Localization strings
├── server/                    # Node.js (ws) authoritative server & automated tests
│   ├── authoritative_server.mjs
│   ├── server.test.mjs
│   └── e2e_clients.mjs
├── clients/
│   └── uni-app/               # Vue 3 + TypeScript multi-platform client (H5 / Mini Program / App)
│       ├── src/core/          # Protocol, connection, 3-tier voice engine, storage, audio
│       ├── src/components/    # CandySlot, TopBar, VoiceOverlay, OfflineRecoveryBar, modals
│       ├── src/pages/         # Main match page (index) & legal/privacy page (legal)
│       └── tests/             # Protocol unit tests
├── docs/screenshots/          # README showcase screenshots
├── test/                      # Godot test suite
└── tools/                     # Verification, build & capture scripts
```

---

## Quick Start

### 1. Start the Authoritative Server (Node.js 18+)

```bash
cd server
npm install   # or pnpm install --frozen-lockfile --prod
HOST=0.0.0.0 PORT=8788 node authoritative_server.mjs
```

- Health check: `http://127.0.0.1:8788/healthz`
- WebSocket endpoint: `ws://127.0.0.1:8788/ws`

Run server tests:

```bash
cd server
node --test server.test.mjs
```

### 2. Run / Build the Uni-app Multi-Platform Client

```bash
cd clients/uni-app
npm install
```

- **Start H5 dev server** (proxies `/ws` and `/api` to `127.0.0.1:8788` on port `5173`):
  ```bash
  npm run dev:h5
  ```
- **Build H5 production bundle** (`clients/uni-app/dist/build/h5`):
  ```bash
  npm run build:h5
  ```
- **Build WeChat Mini Program** (`clients/uni-app/dist/build/mp-weixin`, open in WeChat DevTools):
  ```bash
  npm run build:mp-weixin
  ```
- **Build Android APK** (requires JDK 17 + Android SDK; prebuilt APK available in [GitHub Releases](https://github.com/CambridgeZ/tangdou-online/releases)):
  ```bash
  npm run build:android
  ```
  > Inside the Android app, tap the server pill on the home screen (or **Settings**) to enter any custom LAN IP or domain (`192.168.x.x:8788` / `game.example.com`) and test connectivity.
- **Type check & unit tests**:
  ```bash
  npm run type-check
  npm test
  ```

> See [`clients/uni-app/.env.example`](clients/uni-app/.env.example) for configuring `VITE_DEFAULT_WS_URL`, `VITE_WECHAT_APPID`, and optional WeChat Cloud VoIP signing.

### 3. Run / Export the Godot 4.7 Client

- Open [`project.godot`](project.godot) in **Godot 4.7+** to run directly.
- Export the Web build:
  ```bash
  npm run export
  ```

---

## Server Environment Variables

| Variable | Default | Description |
| :--- | :--- | :--- |
| `HOST` | `127.0.0.1` | Bind address (use `0.0.0.0` for LAN / public access) |
| `PORT` | `8788` | HTTP & WebSocket port |
| `RPS_DURATION_MS` | `10000` | Rock-Paper-Scissors time limit per round (ms) |
| `RECONNECT_GRACE_MS` | `240000` | Disconnect seat reservation window (ms, default 4 min) |
| `TAKEOVER_CODE_TTL_MS` | `300000` | One-time 6-digit seat takeover code TTL (ms) |
| `VOICE_RECONNECT_GRACE_MS` | `15000` | Voice brief-disconnect auto-recovery grace (ms) |
| `VOICE_ICE_SERVERS_JSON` | Google STUN | Custom WebRTC STUN/TURN servers JSON array |
| `STATE_SNAPSHOT_FILE` | `server/data/rooms_snapshot.json` | Atomic room snapshot path (set `off` to disable) |

---

## License

Released under the [MIT License](LICENSE). Bundled fonts and third-party assets follow their respective open-source licenses; see `docs/provenance/` for details.
