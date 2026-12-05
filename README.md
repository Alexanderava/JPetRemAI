# JPetRemAI

**macOS desktop pets that actually live on your screen — and react to what you're building.**

SwiftUI + Liquid Glass front-end, ShimejiEE (Java) physics engine inside, self-contained JRE, zero runtime dependencies.

![Platform](https://img.shields.io/badge/platform-macOS%2026%2B%20arm64-000000)
![Swift](https://img.shields.io/badge/Swift-5.x-FA7343)
![Java](https://img.shields.io/badge/Java-17-orange)
![Release](https://img.shields.io/badge/release-v6.2.99-blue)
![License](https://img.shields.io/badge/license-MIT-green)

![JPetRemAI](screenshots/main.png)

## 📦 Install

Download **[JPetRemAI-6.2.99.dmg](https://github.com/Alexanderava/JPetRemAI/releases/latest)** → drag into Applications → right-click **Open** on first launch (ad-hoc signed).

If macOS still blocks it ("cannot be opened because the developer cannot be verified"), remove the quarantine flag instead:

```bash
xattr -dr com.apple.quarantine /Applications/JPetRemAI.app
```

Or, if you keep it elsewhere (e.g. on Desktop), point the command at that path. After that, open the app normally — no right-click needed anymore.

<details>
<summary>中文速览</summary>

蕾姆主题的 macOS 桌面宠物应用。SwiftUI 画界面，ShimejiEE 跑物理，JDK 已内嵌（jlink），装上就能用。

- **11 只内置角色**，可同时召唤多只
- **在线宠物图库**：接 petdex，5000+ 只一键安装，导入自动检测跑姿朝向（不倒跑）
- **AI 对话**：DeepSeek 驱动的角色人设聊天（液态玻璃对话胶囊 + 思考链路事件气泡），默认关闭
- **Agent 联动**：Claude Code / WorkBuddy / Codex 等 agent 干活时桌宠跟着坐下、奔跑、起身，事件气泡实时显示思考过程（默认关闭）
- **液态玻璃界面**：GlassEffectContainer 玻璃融合 + 60fps 平滑跟随 + 悬停 Q 弹，8 种语言
- **默认克制**：AI 对话 / Agent 事件 / 角色分裂默认关闭，首次安装即安静

</details>

---

## ✨ Highlights

### 🐾 Pets that behave like pets
- **17 bundled characters** — Rem, Ram, Hatsune Miku, Mikasa, Naruto, Killua, Kurama, and more
- **Multi-summon** — several pets at once, each with its own physics body
- **46-frame ShimejiEE animation** per character: walking, climbing walls, clinging to windows, falling
- **Default summon** — pick any set (comma-separated) to appear on launch; defaults to Rem + Hatsune Miku
- **Right-click a card** — open the character folder, reveal it in Finder, summon or dismiss

### 💬 AI chat with a thinking trail (default off)
- **DeepSeek-powered persona chat** — configure API key in Settings → AI; each character keeps her own persona prompt
- **Liquid-glass dock** under the pet: compose + voice buttons, hover Q-bounce, 60fps follow
- **Event caption bubble** replays the reasoning trail sentence by sentence ("思考 1/5 → … → 完成")
- Default **off** on first install; enable per session when you want it

### 🎨 Native Liquid Glass UI
- Built on macOS 26 `glassEffect` / `GlassEffectContainer`, `.buttonStyle(.glass)` throughout
- Square glass tiles per character, 12 pt gutters, no chrome stealing your content
- **8 languages**: `zh-CN` `zh-TW` `ja-JP` `en-US` `ko-KR` `de-DE` `fr-FR` `es-ES` — 331 keys
- Light / dark adaptive, accent colour and corner-radius controls

### 🕹️ Agent link (Claude Code → desktop)
Your pet mirrors what the agent is doing. Opened in **Settings → Agent Link**, off by default.

| Hook event | Pet behaviour |
|---|---|
| `SessionStart` | stands up |
| `UserPromptSubmit` | sits and faces you |
| `PreToolUse` | runs along the floor |
| `PostToolUse` / `SubagentStop` | sits down |
| `Notification` | sits and spins head |
| `PreCompact` | lies down |
| `Stop` | stands up |

Every event also drives a **glass caption bubble** above the pet (tool name → action caption, thinking trail), toggleable separately. Off by default on first install.

The app listens on `127.0.0.1:17523` (loopback only, no firewall prompt). Settings → Agent 聯動 lists every detected coding agent:

| Agent | Integration | Undo |
|---|---|---|
| **Claude Code** | writes `~/.claude/jpet-hook.sh` + merges 7 events into `~/.claude/settings.json` | `settings.json.jpetbak` kept, **Remove** restores |
| **WorkBuddy** | same hooks format, into `~/.workbuddy/` | same |
| **Codex** | takes over `notify` in `~/.codex/config.toml` and **chains the original notifier** (e.g. computer-use) so nothing is lost | backup at `config.toml.jpetbak` |
| **Cursor** | writes `~/.cursor/hooks.json` — works for the editor Agent and `cursor-agent` CLI | same `.jpetbak` mechanism |
| **DeepSeek Harness** | writes `~/.dsh/hooks.json`; **DSH needs the official bridge plugin first**: `npm i -g @deepseek-ai/dsh` then `dsh plugin --profile <profile> add @deepseek-ai/dsh-hooks-claude-code@$(dsh --version)` | same |
| **Antigravity** | writes `~/.gemini/config/hooks.json`; hook replies `{"decision":"allow"}` per protocol (never auto-approves) | same |
| **Muse (Meta)** | writes `~/.config/muse/jpet-hook.sh` + merges 7 events into `~/.config/muse/settings.json` (sets `schema_version: 1`, matcher `.*`); hook replies `{}` per Muse protocol | same |
| anything else (Grok / 豆包 / scripts) | one-line universal hook: `curl -X POST http://127.0.0.1:17523/hook -H 'Content-Type: application/json' -d '{"event":"Stop"}'` | nothing is written to disk |

Extra behaviors wired to agent events: **chase you when you submit a prompt**, **hop on computer-use actions** (`left_click` / `type` / `screenshot` / …), and **everyone naps** after 3 minutes without keyboard/mouse input (wakes up the moment you move).

### 🛒 Petdex gallery
- **Local scan** of `~/.petdex/pets` and `~/.codex/pets`
- **Online gallery** over `https://petdex.dev/api/manifest` (5,400+ pets, cached 24 h)
- 8×9 spritesheet → 46-frame ShimejiEE sequence, resampled to 128×128 with feet on the baseline

---

## 🚀 Install

Download the latest `JPetRemAI.dmg` from [Releases](https://github.com/Alexanderava/JPetRemAI/releases), drag to `/Applications`, launch.

> **First launch on a new Mac**: because the build is ad-hoc signed, Gatekeeper may say the app "can't be opened". Right-click the app → **Open** once, or run `xattr -cr /Applications/JPetRemAI.app` — after that it starts normally forever.

Requires **macOS 26 (arm64)**. No Java, Homebrew or Python needed — the JRE is bundled.

First launch: pick characters in the **Mascots** tab and hit **Summon**, or turn on *Launch at Login* in Settings to have them greet you every morning.

---

## 🔌 Socket API

The SwiftUI front-end drives the engine over loopback TCP — you can too.

```bash
nc 127.0.0.1 17521        # then type a command
```

| Command | Meaning |
|---|---|
| `summon:<name>` | spawn one character (`蕾姆`, `pd_rem-5`, …) |
| `summon_n:<n>` | spawn *n* random characters |
| `dismissall` | remove every pet |
| `act:<Behaviour>` | switch all pets to a behaviour from `conf/behaviors.xml` |
| `stats` | engine counters |
| `diag:` | live manager state (`LIVE`, `mascots`, loaded image sets) |
| `setting:<k=v>` | runtime property overrides |
| `feed` / `play` / `walk` / `sleep` / `bath` / `pet` | affection interactions |
| `chat:<text>` / `chat_clear:` | speech bubble |

`act:` accepts any of the 57 behaviour names — `SitDown`, `StandUp`, `RunAlongWorkAreaFloor`, `SitAndFaceMouse`, `LieDown`, `SitAndSpinHead`, `ClimbAlongWall`, …

---

## 🔨 Build

```bash
git clone https://github.com/Alexanderava/JPetRemAI.git
cd JPetRemAI
./build.sh                 # → output/JPetRemAI.app + .dmg + .pkg
OUT_DIR=/tmp/build ./build.sh   # build somewhere else
```

Requirements:
- macOS 26 + Xcode Command Line Tools (Liquid Glass APIs are 26+ only)
- **JDK 17** — used to bundle a trimmed JRE via `jlink` and to compile the Java engine patches

`engine/` ships scripts and docs only; the ShimejiEE binaries and character assets are not in git. See [engine/README.md](engine/README.md).

### What `build.sh` does

1. `swiftc` the whole `Sources/JPetRemAI` tree into one arm64 binary
2. Copy `conf/` + `img/`, bundle flatlaf and the engine jar
3. Compile `Sources/custom/java` against the engine and `jar uf` the classes back in — this is what gives you **centered spawn** and the **`act:` / `diag:`** commands; a failed patch falls back to the stock jar instead of breaking the build
4. `jlink` a minimal JRE 17
5. Ad-hoc sign, then package `.pkg` and `.dmg`

---

## 📁 Layout

```
JPetRemAI/
├── Sources/
│   ├── JPetRemAI/                # SwiftUI app
│   │   ├── ContentView.swift     # Mascot grid, sidebar, layout
│   │   ├── SettingsView.swift    # Settings, agent link, gallery entry
│   │   ├── PetViewModel.swift    # Summon / dismiss state, engine status
│   │   ├── JavaBridge.swift      # TCP 17521 client, default pets
│   │   ├── AgentBridge.swift     # TCP 17523 hook server + hook installer
│   │   ├── PetdexImport.swift    # Spritesheet → 46 frames
│   │   ├── PetdexGallery.swift   # Online gallery + install
│   │   ├── I18N.swift            # 8-language lookup with `char.` fallback
│   │   └── Resources/I18N.json   # 331 keys × 8 languages
│   └── custom/
│       ├── StartupLoader.java    # Boots socket server, then the engine
│       └── java/                 # Engine patches (Manager, Configuration, …)
├── engine/                       # Engine scripts & docs (binaries excluded)
├── build.sh                      # Compile → patch → bundle → sign → dmg
├── screenshots/
└── LICENSE
```

### Architecture

```
SwiftUI app ──TCP 17521──▶ SocketCommandServer ──▶ ShimejiEE engine ──▶ AWT/patch windows
     ▲                                                 │
     └──────── TCP 17523 ◀── Claude Code hooks ─────────┘   (behaviour feedback)
```

One JVM, one class loader: the socket server starts first, then `Main.main()` is reflected in, so the control plane is up before any pet exists — which is why `diag:` can legitimately answer `mascots=0` during the first seconds after launch.

---

## 🌐 i18n

Missing keys fall back gracefully: `char.pd_rem-5` renders as `rem-5`, unknown keys render as the key itself.

| Key | zh-CN | ja-JP | en-US |
|---|---|---|---|
| `char.蕾姆` | 蕾姆 | レム | Rem |
| `char.拉姆` | 拉姆 | ラム | Ram |
| `settings.agent` | Agent 聯動 | エージェント連携 | Agent Link |

---

## ⚖️ License & credits

MIT for this app. See [LICENSE](LICENSE).

- ShimejiEE engine — derived from [Shimeji-ee](https://github.com/nick-fedesna/Shimeji-ee), GPL-compatible
- [petdex](https://petdex.dev) — community pet spritesheets
- Character art belongs to its respective creators; this project is a non-commercial fan work.
