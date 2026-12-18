#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

failures=0

fail() {
  echo "FAIL: $1" >&2
  failures=$((failures + 1))
}

pass() {
  echo "PASS: $1"
}

if ! git_root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
  fail "Not inside a Git repository."
else
  if [[ "$git_root" != "$ROOT_DIR" ]]; then
    fail "Git root mismatch. Expected '$ROOT_DIR' but got '$git_root'."
  else
    pass "Git root is project-local: $git_root"
  fi
fi

secret_regex='BEGIN [A-Z ]*PRIVATE KEY|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{36}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|sk-[A-Za-z0-9]{20,}|([A-Za-z_]*(TOKEN|API_KEY|SECRET|PASSWORD))[[:space:]]*=[[:space:]]*[^[:space:]]{16,}'
secret_scan_status=0
if command -v rg >/dev/null 2>&1; then
  rg -n -I --hidden --glob '!.git/*' -e "$secret_regex" . >/tmp/public_safe_check_secrets.txt || secret_scan_status=$?
else
  grep -rnEI --exclude-dir=.git -e "$secret_regex" . >/tmp/public_safe_check_secrets.txt || secret_scan_status=$?
fi

if [[ "$secret_scan_status" -eq 0 ]]; then
  fail "Potential secret-like patterns found. Review matches below."
  cat /tmp/public_safe_check_secrets.txt >&2
elif [[ "$secret_scan_status" -eq 1 ]]; then
  pass "No secret-like patterns detected by heuristic scan"
else
  fail "Secret scan command failed with exit code $secret_scan_status."
fi
rm -f /tmp/public_safe_check_secrets.txt

blocked_path_regex='(^|/)\.DS_Store$|(^|/)\.env(\..+)?$|\.pem$|\.p12$|\.key$|\.mobileprovision$|\.cer$|\.crt$|\.jks$|\.keystore$|(^|/).*xcuserdata/|\.xcuserstate$'
blocked_staged=0
while IFS= read -r staged_path; do
  [[ -z "$staged_path" ]] && continue
  if [[ "$staged_path" =~ $blocked_path_regex ]]; then
    if [[ "$blocked_staged" -eq 0 ]]; then
      fail "Blocked file patterns are staged:"
      blocked_staged=1
    fi
    echo "  - $staged_path" >&2
  fi
done < <(git diff --cached --name-only)

if [[ "$blocked_staged" -eq 0 ]]; then
  pass "No blocked staged file paths detected"
fi

if [[ "$failures" -gt 0 ]]; then
  echo "Public safety check failed with $failures issue(s)." >&2
  exit 1
fi

echo "Public safety check passed."
