# Codex Remote (iOS)

[![iOS](https://img.shields.io/badge/iOS-17%2B-0A84FF)](https://developer.apple.com/ios/)
[![Swift](https://img.shields.io/badge/Swift-6.0-FA7343)](https://www.swift.org/)
[![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)](https://developer.apple.com/xcode/swiftui/)
[![Security](https://img.shields.io/badge/Auth-Bearer%20Header-2EA043)](#security-model)

Native iPhone app for controlling a Codex bridge running on your Mac over private networking.

## What This App Does

- Connects to bridge WebSocket JSON-RPC (`/rpc`)
- Stores bridge token in iOS Keychain
- Lists threads and renders thread details
- Starts new turns (`turn/start`)
- Shows approval queue and resolves approvals
- Supports read-only mode for safer remote usage
- Supports optional Face ID / passcode gate for write actions
- Sends local iOS notifications for approval requests
- Renders structured artifacts (commands, diffs, code, HTML previews)

## Security Model

This project is built for private network access only.

- Use Tailscale or trusted LAN
- Do not expose bridge port to public internet
- Do not port-forward bridge port on router/firewall
- Use header auth only (no query-token fallback)
- Rotate bridge token if a device is lost

Recommended bridge settings (`.env.secure`):

```bash
BRIDGE_ALLOW_INSECURE_NO_AUTH=false
BRIDGE_ALLOW_QUERY_TOKEN_AUTH=false
BRIDGE_ALLOW_OUTSIDE_ROOT_CWD=false
```

## Quick Start

### 1. Generate the Xcode Project

This repo uses [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
cd codex-remote-ios
xcodegen generate
open CodexRemote.xcodeproj
```

### 2. Run on iPhone

1. Ensure your bridge is running and reachable from iPhone (for example `100.x.x.x` via Tailscale).
2. Build and run from Xcode to your device.
3. Enter bridge URL and token in the app.
4. Confirm health and thread list load.

### 3. Optional One-Command Local Deploy

```bash
./scripts/deploy_local.sh
```

Flags:

- `--device <udid-or-name>`
- `--archive-path <path>`
- `--bundle-id <id>`
- `--clean-install`
- `--skip-launch`

## Repository Structure

```text
.
├── CodexRemote/                 # Swift source
│   ├── App/                     # App lifecycle and app model
│   ├── Models/                  # Domain models and view models
│   ├── Resources/               # Assets and Info.plist
│   ├── Services/                # Bridge client, parsing, storage, auth
│   └── Views/                   # Screens and reusable UI components
├── CodexRemote.xcodeproj/       # Generated Xcode project
├── scripts/                     # Operational scripts
├── docs/                        # Architecture and contributor docs
├── project.yml                  # XcodeGen spec
├── generate_project.sh          # Helper for project generation
└── README.md
```

## Development Workflow

```bash
./generate_project.sh
./scripts/public_safe_check.sh
```

Before public push:

```bash
git add -n .
git diff --cached --name-only
./scripts/public_safe_check.sh
```

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Contributing](CONTRIBUTING.md)
- [Security Policy](SECURITY.md)
