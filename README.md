# JPetRemAI

**macOS desktop pets that actually live on your screen — and react to what you're building.**

SwiftUI + Liquid Glass front-end, ShimejiEE (Java) physics engine inside, self-contained JRE, zero runtime dependencies.

![Platform](https://img.shields.io/badge/platform-macOS%2026%2B%20arm64-000000)
![Swift](https://img.shields.io/badge/Swift-5.x-FA7343)
![Java](https://img.shields.io/badge/Java-17-orange)
![Release](https://img.shields.io/badge/release-v6.0.2-blue)
![License](https://img.shields.io/badge/license-MIT-green)

<img width="880" alt="JPetRemAI characters" src="https://github.com/user-attachments/assets/f5048787-74a6-4d7c-8bf1-103f9ba75c06" />
<img width="1083" alt="JPetRemAI settings" src="https://github.com/user-attachments/assets/c17a4a86-74fd-46d6-8a1f-ecfb5b389c31" />

<details>
<summary>中文速览</summary>

蕾姆主题的 macOS 桌面宠物应用。SwiftUI 画界面，ShimejiEE 跑物理，JDK 已内嵌（jlink），装上就能用。

- **17 只内置角色**，可同时召唤多只，支持开机默认召唤（默认蕾姆 + 初音未来）
- **在线宠物图库**：接 petdex，5000+ 只一键安装
- **Agent 联动**：Claude Code 干活时，桌宠会跟着坐下、奔跑、起身
- **液态玻璃界面**，8 种语言，右键卡片可打开角色文件夹

</details>

---

## ✨ Highlights

### 🐾 Pets that behave like pets
- **17 bundled characters** — Rem, Ram, Hatsune Miku, Mikasa, Naruto, Killua, Kurama, and more
- **Multi-summon** — several pets at once, each with its own physics body
- **46-frame ShimejiEE animation** per character: walking, climbing walls, clinging to windows, falling
- **Default summon** — pick any set (comma-separated) to appear on launch; defaults to Rem + Hatsune Miku
- **Right-click a card** — open the character folder, reveal it in Finder, summon or dismiss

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

The app listens on `127.0.0.1:17523` (loopback only, no firewall prompt). One click installs `~/.claude/jpet-hook.sh` and merges the seven events into `~/.claude/settings.json` — the previous file is kept as `settings.json.jpetbak`, and **Remove** undoes it.

### 🛒 Petdex gallery
- **Local scan** of `~/.petdex/pets` and `~/.codex/pets`
- **Online gallery** over `https://petdex.dev/api/manifest` (5,400+ pets, cached 24 h)
- 8×9 spritesheet → 46-frame ShimejiEE sequence, resampled to 128×128 with feet on the baseline

---

## 🚀 Install

Download the latest `JPetRemAI.dmg` from [Releases](https://github.com/Alexanderava/JPetRemAI/releases), drag to `/Applications`, launch.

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
