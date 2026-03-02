# Contributing

## Development Setup

```bash
brew install xcodegen
cd codex-remote-ios
xcodegen generate
open CodexRemote.xcodeproj
```

## Branch and Commit Style

- Branch from `main`
- Keep commits focused and small
- Use present-tense commit messages:
  - `Add artifact parser for tool events`
  - `Fix websocket reconnect timeout`

## Code Guidelines

- Keep network/security logic inside `Services/`
- Keep UI composition inside `Views/`
- Keep model-only types in `Models/`
- Prefer small, testable pure functions for parsing logic
- Avoid hardcoding personal identifiers in tracked config

## Before Opening a PR

Run:

```bash
./scripts/public_safe_check.sh
xcodegen generate
```

Then verify:

- project still generates cleanly
- no secrets, key material, or private local paths are staged
- `.xcodeproj` changes are intentional

## Pull Request Checklist

- [ ] Purpose is clear in PR description
- [ ] Scope is limited to one change set
- [ ] Security implications reviewed
- [ ] Public-safe gate passed
