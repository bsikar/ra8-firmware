#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# rot_provision.sh -- root-of-trust signing-key ceremony.
#
# Generates a NIST P-256 root keypair, writes the PRIVATE key out of the repo
# tree, emits the PUBLIC key as the root_public_key Zig initialiser, and (with
# --patch) provisions it into libs/security/ra8_rot/src/rot.zig. The private key never
# enters git; it is what tools/ra8_dfu_tool (rot-sign) uses to sign every launched image.
#
# The signing key is the single anchor of the secure-boot chain of trust: if it
# is lost, no new image can be signed for the provisioned public key (you must
# re-key and re-flash). BACK IT UP -- the script prints how.
#
# Usage:
#   /bin/bash -p scripts/secrets/rot_provision.sh              # keygen only (prints header)
#   /bin/bash -p scripts/secrets/rot_provision.sh --patch      # also write s_rot_root_pubkey
#   /bin/bash -p scripts/secrets/rot_provision.sh --key <path> --patch
#   /bin/bash -p scripts/secrets/rot_provision.sh --patch --store
#   /bin/bash -p scripts/secrets/rot_provision.sh --store --backend local
#
# --store persists the key into the versioned, tagged key store
# (scripts/secrets/rot_keystore.py): OpenBao when reachable, else a local directory.
# For routine re-keying, prefer `scripts/secrets/rot_keystore.py rekey --patch`, which
# backs up the outgoing key, generates + tags a new one, and installs it.
if [[ "$-" == *p* ]]; then
  unset -v BASH_ENV ENV
  declare -a ra8_startup_env_unset=()
  _ra8_startup_refuse() {
    printf 'error: privileged startup %s\n' "$1" >&2
    exit 1
  }
  ra8_startup_env_done_count=0
  while IFS= read -r -d '' ra8_startup_env_row; do
    ra8_startup_env_name="${ra8_startup_env_row%%=*}"
    case "$ra8_startup_env_name" in
      RA8_STARTUP_ENV_DONE)
        ra8_startup_env_done_count=$((ra8_startup_env_done_count + 1))
        ;;
      BASH_FUNC_*%% | BASH_FUNC_*'()') ra8_startup_env_unset+=(-u "$ra8_startup_env_name") ;;
    esac
  done < <(
    /usr/bin/env -u RA8_STARTUP_ENV_DONE -0 &&
      /usr/bin/printf 'RA8_STARTUP_ENV_DONE=1\0'
  )
  ((ra8_startup_env_done_count == 1)) && [[ "$ra8_startup_env_name" == RA8_STARTUP_ENV_DONE ]] || _ra8_startup_refuse 'environment enumeration was incomplete'
  if ((${#ra8_startup_env_unset[@]})); then
    [[ -z "${RA8_STARTUP_ENV_SCRUBBED-}" ]] || _ra8_startup_refuse 'scrub did not converge'
    ra8_startup_reentry="$0"
    [[ "$ra8_startup_reentry" == */* ]] || _ra8_startup_refuse 'requires a script path'
    if [[ "$ra8_startup_reentry" != /* ]]; then
      ra8_startup_reentry="$PWD/$ra8_startup_reentry"
    fi
    ra8_startup_check="$ra8_startup_reentry"
    while [[ "$ra8_startup_check" != "/" ]]; do
      [[ ! -L "$ra8_startup_check" ]] || _ra8_startup_refuse 'refuses a symlinked path'
      ra8_startup_parent="${ra8_startup_check%/*}"
      [[ -n "$ra8_startup_parent" ]] || ra8_startup_parent="/"
      [[ "$ra8_startup_parent" != "$ra8_startup_check" ]] ||
        _ra8_startup_refuse 'cannot validate its script path'
      ra8_startup_check="$ra8_startup_parent"
    done
    [[ -f "$ra8_startup_reentry" ]] || _ra8_startup_refuse 'refuses a non-regular path'
    if ! exec /usr/bin/env "${ra8_startup_env_unset[@]}" -u BASH_ENV -u ENV \
      -u RA8_STARTUP_ENV_DONE RA8_STARTUP_ENV_SCRUBBED=1 \
      /bin/bash -p -- "$ra8_startup_reentry" "$@"; then
      _ra8_startup_refuse 'could not enter sanitized process'
    fi
  fi
  unset -v ra8_startup_check ra8_startup_env_done_count
  unset -v ra8_startup_env_name ra8_startup_env_row
  unset -v ra8_startup_env_unset ra8_startup_parent ra8_startup_reentry
  unset -v RA8_STARTUP_ENV_DONE
  unset -v RA8_STARTUP_ENV_SCRUBBED
  unset -f _ra8_startup_refuse

  set -euo pipefail

  REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  KEY_FILE="${HOME}/ra8d2-rot-signing-key.pem"
  PATCH=0
  STORE=0
  BACKEND=local

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --key)
        if [[ $# -lt 2 || -z "$2" ]]; then
          echo "missing value for --key" >&2
          exit 2
        fi
        KEY_FILE="$2"
        shift 2
        ;;
      --patch)
        PATCH=1
        shift
        ;;
      --store)
        STORE=1
        shift
        ;;
      --backend)
        if [[ $# -lt 2 || -z "$2" ]]; then
          echo "missing value for --backend" >&2
          exit 2
        fi
        BACKEND="$2"
        shift 2
        ;;
      --selftest)
        SELFTEST=1
        shift
        ;;
      *)
        echo "unknown argument: $1" >&2
        exit 2
        ;;
    esac
  done

  validate_inputs() {
    case "$BACKEND" in
      local) ;;
      openbao | auto)
        echo "rot_provision.sh: --backend '$BACKEND' is unsupported by ra8_ci_tools rot-keystore (use --backend local)" >&2
        return 2
        ;;
      *)
        echo "rot_provision.sh: invalid --backend '$BACKEND' (expected local)" >&2
        return 2
        ;;
    esac
    if [[ -z "$KEY_FILE" || "$KEY_FILE" == -* || "$KEY_FILE" == *$'\n'* || "$KEY_FILE" == *$'\r'* ]]; then
      echo "rot_provision.sh: invalid --key path" >&2
      return 2
    fi
  }

  if [[ "${SELFTEST:-0}" -eq 1 ]]; then
    tmp_dir="$(umask 077 && mktemp -d)"
    trap 'rm -rf -- "$tmp_dir"' EXIT INT TERM
    if /bin/bash -p "$0" --backend bogus --key "$tmp_dir/k.pem" >/dev/null 2>&1; then
      echo "rot_provision.sh --selftest: invalid backend was accepted" >&2
      exit 1
    fi
    if /bin/bash -p "$0" --backend openbao --key "$tmp_dir/k.pem" >/dev/null 2>&1; then
      echo "rot_provision.sh --selftest: unsupported openbao backend was accepted" >&2
      exit 1
    fi
    if /bin/bash -p "$0" --key "-evil.pem" >/dev/null 2>&1; then
      echo "rot_provision.sh --selftest: dash-prefixed --key was accepted" >&2
      exit 1
    fi
    ln -s "$tmp_dir/nonexistent-target" "$tmp_dir/dangling.pem"
    if /bin/bash -p "$0" --key "$tmp_dir/dangling.pem" >/dev/null 2>&1; then
      echo "rot_provision.sh --selftest: dangling symlink --key was accepted" >&2
      exit 1
    fi
    echo "rot_provision.sh --selftest: PASS (backend allowlist, key-path guard, dangling symlink refusal)"
    exit 0
  fi

  validate_inputs || exit $?

  ROT_C="${REPO_ROOT}/libs/security/ra8_rot/src/rot.zig"
  HEADER_TMP="$(umask 077 && mktemp)"
  trap 'rm -f -- "${HEADER_TMP}"' EXIT INT TERM

  if [[ -e "${KEY_FILE}" || -L "${KEY_FILE}" ]]; then
    echo "refusing to overwrite existing key or symlink: ${KEY_FILE}" >&2
    echo "(remove it deliberately, or pass --key <new-path>, to re-key)" >&2
    exit 1
  fi

  # 1. Generate the keypair under umask 077 so the private key is never world-readable.
  (
    umask 077
    /bin/bash -p "${REPO_ROOT}/scripts/ci/ra8_dfu_tool.sh" keygen --key "${KEY_FILE}" --pubkey-zig "${HEADER_TMP}"
  )
  chmod 600 "${KEY_FILE}"

  FINGERPRINT="$(openssl ec -in "${KEY_FILE}" -pubout 2>/dev/null | openssl dgst -sha256 | awk '{print $NF}')"

  # 2. Optionally provision the public key into rot.zig.
  if [[ "${PATCH}" -eq 1 ]]; then
    /bin/bash -p "${REPO_ROOT}/scripts/ci/ra8_ci_tools.sh" rot-patch-pubkey "${ROT_C}" "${HEADER_TMP}"
    if command -v zig >/dev/null 2>&1; then
      zig fmt "${ROT_C}"
    fi
  fi

  # 2b. Optionally persist the key into the versioned local key store
  # (via tools/ra8_ci_tools rot-keystore).
  if [[ "${STORE}" -eq 1 ]]; then
    /bin/bash -p "${REPO_ROOT}/scripts/ci/ra8_ci_tools.sh" rot-keystore --backend "${BACKEND}" \
      store --key "${KEY_FILE}" --note "provision ceremony"
  fi

  # 3. Report + tell the operator how to back the key up.
  cat <<EOF

Root-of-trust key ceremony complete.
  Private key:  ${KEY_FILE}  (mode 0600 -- keep it secret)
  Pubkey SHA-256 fingerprint: ${FINGERPRINT}
  Provisioned into rot.zig:  $([[ "${PATCH}" -eq 1 ]] && echo yes || echo "no (re-run with --patch)")

BACK UP THE PRIVATE KEY NOW so it cannot be lost. Persist it into the
versioned key store:
  /bin/bash -p scripts/ci/ra8_ci_tools.sh rot-keystore store --key ${KEY_FILE}
  /bin/bash -p scripts/ci/ra8_ci_tools.sh rot-keystore history
Re-run this ceremony with --store to do that automatically. Anyone with this
key can sign firmware.

To sign an application image for this key:
  /bin/bash -p scripts/ci/ra8_dfu_tool.sh rot-sign --key ${KEY_FILE} --image app.bin --out app.signed.bin --img-version N
EOF
else
  [[ "$-" == *p* ]]
fi
