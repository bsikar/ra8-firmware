#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Unit tests for scripts/builders/find_tools.sh.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/builders/find_tools.sh
. "${SCRIPT_DIR}/find_tools.sh"

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

pass=0
assert_ok() {
  local label="$1"
  shift
  if ! "$@"; then
    echo "FAIL (${label}): expected success" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

assert_fail() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL (${label}): expected failure" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

assert_eq() {
  local got="$1" want="$2" label="$3"
  if [ "$got" != "$want" ]; then
    echo "FAIL (${label}): got '${got}', want '${want}'" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

# 1. ra8_version_gt
assert_ok "0.17.0 > 0.16.1" ra8_version_gt "0.17.0" "0.16.1"
assert_ok "0.17.1 > 0.17" ra8_version_gt "0.17.1" "0.17"
assert_fail "0.17.0 == 0.17.0" ra8_version_gt "0.17.0" "0.17.0"
assert_fail "0.13.0 < 0.17.0" ra8_version_gt "0.13.0" "0.17.0"

# 2. ra8_path_has
assert_ok "PATH contains /usr/bin" env PATH="/usr/bin:/bin" bash -c ". '${SCRIPT_DIR}/find_tools.sh' && ra8_path_has /usr/bin"
assert_fail "PATH lacks /nonexistent" env PATH="/usr/bin:/bin" bash -c ". '${SCRIPT_DIR}/find_tools.sh' && ra8_path_has /nonexistent"

# 3. ra8_find_zig respects RA8_ZIG and rejects non-executable override
cat <<'EOF' >"${TMP_DIR}/fake_zig"
#!/usr/bin/env bash
echo "0.17.0"
EOF
chmod +x "${TMP_DIR}/fake_zig"
assert_eq "$(RA8_ZIG="${TMP_DIR}/fake_zig" ra8_find_zig)" "${TMP_DIR}/fake_zig" "RA8_ZIG valid override"
assert_fail "RA8_ZIG missing binary" env RA8_ZIG="${TMP_DIR}/missing_zig" bash -c ". '${SCRIPT_DIR}/find_tools.sh' && ra8_find_zig"

# 4. ra8_find_zig picks newest zig under synthetic HOME when zig is not on PATH
mkdir -p "${TMP_DIR}/home/zig/zig-0.13.0" "${TMP_DIR}/home/opt/zig-0.17.0"
cat <<'EOF' >"${TMP_DIR}/home/zig/zig-0.13.0/zig"
#!/usr/bin/env bash
echo "0.13.0"
EOF
cat <<'EOF' >"${TMP_DIR}/home/opt/zig-0.17.0/zig"
#!/usr/bin/env bash
echo "0.17.0"
EOF
chmod +x "${TMP_DIR}/home/zig/zig-0.13.0/zig" "${TMP_DIR}/home/opt/zig-0.17.0/zig"

picked="$(env -i HOME="${TMP_DIR}/home" PATH="/usr/bin:/bin" bash -c ". '${SCRIPT_DIR}/find_tools.sh' && ra8_find_zig")"
assert_eq "$picked" "${TMP_DIR}/home/opt/zig-0.17.0/zig" "newest zig wins across user-space layouts"

echo "test_find_tools.sh: PASS (${pass} assertions)"
