# Architecture

## Runtime Topology

`Codex Remote` is a SwiftUI iOS client that connects to a bridge process running on macOS.

- Transport: WebSocket JSON-RPC (`/rpc`)
- Auth: `Authorization: Bearer <token>` header
- Storage:
  - URL and feature flags in `UserDefaults`
  - token in iOS Keychain

## Main Layers

- `App/`
  - App lifecycle, navigation root, shared app state
- `Models/`
  - Bridge domain models (`BridgeMessage`, `BridgeArtifact`, approvals)
- `Services/`
  - Networking and RPC transport
  - URL validation and normalization
  - Keychain access
  - Artifact parsing and HTML sanitization
  - Bridge session orchestration
- `Views/`
  - Feature screens
  - Reusable components
  - Artifact detail/editor/preview UI

## Message and Artifact Flow

1. `RPCWebSocketClient` receives RPC payloads.
2. `BridgeController` transforms payloads into app models.
3. `ArtifactParser` extracts structured artifacts:
   - commands
   - tool calls
   - file diffs
   - code snippets
   - HTML previews
4. Views render thread content and artifact cards.
5. `HTMLArtifactSanitizer` strips active content for safe HTML preview rendering.

## Security Boundaries

- Remote bridge is considered sensitive.
- App assumes private networking only.
- Write actions can be restricted by:
  - read-only mode
  - optional biometric gate
- HTML preview blocks scripts/events/remote assets and disallows external navigation.

## Build System

- Source of truth: `project.yml` (XcodeGen)
- Generated artifact: `CodexRemote.xcodeproj`
- Local deploy script: `scripts/deploy_local.sh`
- Public publish safety gate: `scripts/public_safe_check.sh`
