# Muse Launcher for iOS

1:1 native **iOS 17.0+** port of [`seekstars306/muse-launcher`](https://github.com/seekstars306/muse-launcher) (v1.6.0, MIT License).

## Features
- **True Multi-Account Isolation**: Each account uses its own persistent `WKWebsiteDataStore(forIdentifier:)`.
- **Per-Account Proxy**: HTTP / HTTPS / SOCKS5 with optional Keychain-encrypted credentials via iOS 17 `WKWebsiteDataStore.proxyConfigurations`, local port probing (`7890–7899`, `6152`, `6153`, `1082`, `8888`), and mandatory 10s health check with exit IP / country display.
- **High-Fidelity Layout**: Collapsible left avatar rail, slide-out account drawer, search filter (name + tags), drag reorder & menu reorder, fullscreen immersive mode, floating "Back to Muse" button, dark/light theme sync with `muse.ai`, bilingual UI (`System` / `简体中文` / `English`).
- **Media & Voice**: Streamed `blob:` / `data:` / `http(s):` downloads to Photos / Files (with custom folder support), long-press media save, microphone permission passthrough.
- **iOS Quick Launch**: `muselauncher://open?account=<id>&token=<tok>&fullscreen=1` URL scheme, Apple Shortcuts `AppIntents`, and Safari Home Screen guide.
- **Full Advanced Module Parity**:
  - 4-level Auto-Approve Assistant (`L0–L3`, v2.5-launcher)
  - Cross-Account Task Board (max 50 tasks, `/` → `/thread/...` migration)
  - Merged Sessions / Joint Workgroup (`merged_pools.json` v1, weekly-quota-first handoff, balance confirmation, loopback ephemeral media streaming)
  - Local Shared Space (`manifest.json` v1 & `.musespace.zip`)
  - Deterministic Multi-Account Workflow Engine (`workflow.json` v1 DAG)
  - Sandboxed Plugin System (`muse-launcher-plugins` catalog + local `.zip` import, `PluginStorage`, live Muse fuel bridge, `AVSpeechSynthesizer` + `SFSpeechRecognizer` voice bridge)
- **Background Policy**: Standard iOS power-safe mode by default + opt-in **Background Keep-Alive** toggle in Global Settings.

## Installation
Download the latest unsigned `.ipa` from **Releases** and install via **TrollStore**, **SideStore**, **AltStore**, **Sideloadly**, or your signing tool.

### Optional CI Signing
To let GitHub Actions also emit a signed `.ipa`, add repository Secrets: `P12_BASE64`, `P12_PASSWORD`, and `PROVISIONING_PROFILE_BASE64`.

## License
MIT
