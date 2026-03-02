# Codex Remote (iOS)

A dedicated native iPhone app (SwiftUI) to remotely control Codex running on your Mac bridge.

## Features

- Bridge connection over WebSocket JSON-RPC (`/rpc`)
- Header-based bearer auth (no query-token fallback)
- Secure token storage in iOS Keychain
- Thread list + thread detail view
- Send prompts (`turn/start`)
- Approval queue (`bridge/approvals/list` + `bridge/approvals/resolve`)
- Local iOS notifications for approval requests
- Read-only mode toggle to disable write actions
- Optional Face ID/Passcode lock for write actions
- Session activity feed + health checks

## Security Posture

This app is designed for private networking only:

- Use Tailscale or trusted private LAN
- Never expose bridge port to public internet
- Never port-forward bridge port in your router
- Rotate bridge token if device is lost

## Generate Xcode Project

This repo uses [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cd codex-remote-ios
xcodegen generate
open CodexRemote.xcodeproj
```

If `xcodegen` is missing:

```bash
brew install xcodegen
```

## Run on iPhone

1. Ensure your Mac bridge is running and reachable from iPhone (prefer Tailscale IP `100.x.x.x`).
2. Build and run app from Xcode to your iPhone.
3. Enter bridge URL and token in app.
4. Verify health and thread list load.

### One-Command Local Deploy (Archive + Install + Launch)

Use this for repeat personal installs to your connected iPhone:

```bash
cd codex-remote-ios
./scripts/deploy_local.sh
```

Optional flags:

- `--device <udid-or-name>` target a specific device
- `--archive-path <path>` custom archive output path
- `--bundle-id <id>` override bundle identifier
- `--clean-install` uninstall first to clear stale icon/name cache
- `--skip-launch` install only

## Recommended Bridge Config (Mac)

Set these in your bridge config (`.env.secure`):

```bash
BRIDGE_ALLOW_INSECURE_NO_AUTH=false
BRIDGE_ALLOW_QUERY_TOKEN_AUTH=false
BRIDGE_ALLOW_OUTSIDE_ROOT_CWD=false
```

## Public Release Checklist

Run these commands before first public push:

```bash
git add -n .
git diff --cached --name-only
./scripts/public_safe_check.sh
```

## Project Layout

- `project.yml` - XcodeGen project spec
- `CodexRemote/App` - app entry + app state
- `CodexRemote/Models` - UI model types
- `CodexRemote/Services` - URL validation, keychain, websocket RPC, bridge controller
- `CodexRemote/Views` - SwiftUI screens
