#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Self-hosted HIL ELF artifact publish/fetch client with SHA-256 verification
# and collision-free path-encoded artifact keys backed by ra8-ci control plane.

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
fi

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd -P)"

usage() {
  cat <<'EOF'
Usage:
  artifact_store.sh publish   --board <id> --run-id <id> --sha <sha> [options]
  artifact_store.sh fetch     --board <id> --run-id <id> --sha <sha> [options]
  artifact_store.sh check-url [--url <base_url>] [--repo <owner/repo>] [--timeout <sec>]
  artifact_store.sh --selftest

Options:
  --board <id>          Target board (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --lane <name>         Optional HIL lane name for publish (default: board default)
  --run-id <id>         Workflow run identifier
  --sha <sha>           Commit SHA (7-64 hex chars)
  --repo <owner/repo>   Repository (default: RA8_CI_HIL_ARTIFACTS_REPO, GITHUB_REPOSITORY, or bsikar/ra8-firmware)
  --config <path>       Path to ci-config.json (default: ci/ci-config.json)
  --repo-root <path>    Repository root (default: repo root)
  --url <base_url>      ra8-ci base URL (default: RA8_CI_HIL_ARTIFACTS_URL or RA8_CI_SERVER_URL)
  --dest-dir <dir>      Destination directory for fetch (default: .hil-artifact)
  --out-manifest <path> Write resolved hil-manifest.json to path
  --timeout <sec>       Reachability probe timeout in seconds for check-url (default: 3)
  --skip-if-unavailable Skip publish cleanly (exit 0) if artifact store URL is unset or unreachable
EOF
}

log_info() {
  printf '[artifact_store] %s\n' "$*" >&2
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'artifact_store.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

validate_segment() {
  local kind="$1" val="$2" pattern="$3"
  if ! [[ "$val" =~ $pattern ]]; then
    printf 'artifact_store.sh: invalid %s segment: %s\n' "$kind" "$val" >&2
    exit 2
  fi
}

validate_repo_slug() {
  local repo_val="$1"
  if ! [[ "$repo_val" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}/[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$ ]] ||
    [[ "$repo_val" == *".."* ]]; then
    printf 'artifact_store.sh: invalid repository slug: %s\n' "$repo_val" >&2
    exit 2
  fi
}

is_loopback_http_url() {
  local u="$1"
  [[ "$u" =~ ^http://(127\.0\.0\.1|localhost|\[::1\])(:[0-9]+)?(/|$) ]]
}

run_curl_with_auth() {
  local mode="$1"
  shift
  local cacert="" cert="" key="" token_file="" token="" target_url="" arg=""
  for arg in "$@"; do
    case "$arg" in
      http://* | https://*) target_url="$arg" ;;
    esac
  done
  local -a tls_args=(--proto '=https' --proto-redir '=https' --max-redirs 0)
  if [[ "$target_url" == http://* ]]; then
    if is_loopback_http_url "$target_url"; then
      tls_args=(--proto '=https,http' --proto-redir '=https,http' --max-redirs 0)
    else
      printf 'artifact_store.sh: refusing plaintext http:// URL for non-loopback host: %s\n' "$target_url" >&2
      return 1
    fi
  elif [[ -n "$target_url" && "$target_url" != https://* ]]; then
    printf 'artifact_store.sh: unsupported URL scheme (require https://): %s\n' "$target_url" >&2
    return 1
  fi

  cacert="${RA8_CI_HIL_ARTIFACTS_CACERT:-${RA8_CI_HIL_ARTIFACTS_CA_FILE:-${RA8_CI_SERVER_CA:-}}}"
  cert="${RA8_CI_HIL_ARTIFACTS_CERT:-${RA8_CI_CLIENT_CERT:-}}"
  key="${RA8_CI_HIL_ARTIFACTS_KEY:-${RA8_CI_CLIENT_KEY:-}}"
  token_file="${RA8_CI_HIL_ARTIFACTS_TOKEN_FILE:-}"

  [ -n "$cacert" ] && tls_args+=(--cacert "$cacert")

  if [ "$mode" = "publish" ] && [ -n "$token_file" ]; then
    if [ ! -r "$token_file" ]; then
      printf 'artifact_store.sh: unreadable upload token file: %s\n' "$token_file" >&2
      return 1
    fi
    IFS= read -r token <"$token_file" || true
    token="${token%$'\r'}"
    if [ -z "$token" ] || ! [[ "$token" =~ ^[A-Za-z0-9_.-]+$ ]]; then
      printf 'artifact_store.sh: invalid upload token format in %s\n' "$token_file" >&2
      return 1
    fi
    # Pass bearer token over stdin (-K -) so it never appears in process argv.
    curl ${tls_args[@]+"${tls_args[@]}"} -K - "$@" <<EOF
header = "Authorization: Bearer ${token}"
EOF
    return $?
  fi

  [ -n "$cert" ] && tls_args+=(--cert "$cert")
  [ -n "$key" ] && tls_args+=(--key "$key")
  curl ${tls_args[@]+"${tls_args[@]}"} "$@"
}

discover_hil_base_url() {
  local explicit="${1:-}" repo_slug="$2" candidate=""
  if [ -n "$explicit" ]; then
    candidate="${explicit%/}"
  elif [ -n "${RA8_CI_HIL_ARTIFACTS_URL:-}" ]; then
    candidate="${RA8_CI_HIL_ARTIFACTS_URL%/}"
  elif [ -n "${RA8_CI_SERVER_URL:-}" ]; then
    candidate="${RA8_CI_SERVER_URL%/}"
  fi

  if [ -z "$candidate" ]; then
    printf 'artifact_store.sh: unable to determine ra8-ci URL (set RA8_CI_HIL_ARTIFACTS_URL or RA8_CI_SERVER_URL)\n' >&2
    return 1
  fi

  case "$candidate" in
    */v1/hil-artifacts/"${repo_slug}")
      printf '%s\n' "$candidate"
      ;;
    */v1/hil-artifacts)
      printf '%s/%s\n' "$candidate" "$repo_slug"
      ;;
    *)
      printf '%s/v1/hil-artifacts/%s\n' "$candidate" "$repo_slug"
      ;;
  esac
}

upload_file_verified() {
  local base_prefix="$1" local_file="$2" remote_name="$3"
  local sha_val
  sha_val="$(sha256sum "$local_file" | awk '{print tolower($1)}')"

  if ! run_curl_with_auth publish -fsS --connect-timeout 5 --max-time 120 \
    -H "X-Artifact-SHA256: ${sha_val}" \
    -X PUT --upload-file "$local_file" "${base_prefix}/${remote_name}" >/dev/null; then
    printf 'artifact_store.sh: failed to upload %s/%s\n' "$base_prefix" "$remote_name" >&2
    return 1
  fi
  printf '%s\n' "$sha_val"
}

download_file_verified() {
  local base_prefix="$1" remote_name="$2" dest_file="$3" manifest_sha="${4:-}"
  local hdr_file tmp_file header_sha expected_sha actual_sha

  mkdir -p "$(dirname -- "$dest_file")"
  hdr_file="$(umask 077 && mktemp "${dest_file}.hdr.XXXXXX")"
  tmp_file="$(umask 077 && mktemp "${dest_file}.tmp.XXXXXX")"

  if ! run_curl_with_auth fetch -fsS --connect-timeout 5 --max-time 120 \
    -D "$hdr_file" -o "$tmp_file" "${base_prefix}/${remote_name}"; then
    rm -f "$hdr_file" "$tmp_file"
    printf 'artifact_store.sh: failed to download %s/%s\n' "$base_prefix" "$remote_name" >&2
    return 1
  fi

  header_sha="$(awk -F: 'tolower($1) == "x-artifact-sha256" {gsub(/[ \t\r\n]/, "", $2); print tolower($2); exit}' "$hdr_file")"
  rm -f "$hdr_file"
  if [ -n "$header_sha" ] && ! [[ "$header_sha" =~ ^[0-9a-f]{64}$ ]]; then
    rm -f "$tmp_file"
    printf 'artifact_store.sh: malformed X-Artifact-SHA256 header for %s\n' "$remote_name" >&2
    return 1
  fi

  expected_sha=""
  if [ -n "$manifest_sha" ]; then
    expected_sha="$manifest_sha"
    if [ -n "$header_sha" ] && [ "$header_sha" != "$expected_sha" ]; then
      rm -f "$tmp_file"
      printf 'artifact_store.sh: digest mismatch vs manifest for %s (server=%s manifest=%s)\n' \
        "$remote_name" "$header_sha" "$expected_sha" >&2
      return 1
    fi
  elif [ -n "$header_sha" ]; then
    expected_sha="$header_sha"
  fi

  if [ -z "$expected_sha" ]; then
    rm -f "$tmp_file"
    printf 'artifact_store.sh: missing integrity digest (manifest or X-Artifact-SHA256) for %s\n' \
      "$remote_name" >&2
    return 1
  fi

  actual_sha="$(sha256sum "$tmp_file" | awk '{print tolower($1)}')"
  if [ "$actual_sha" != "$expected_sha" ]; then
    rm -f "$tmp_file"
    printf 'artifact_store.sh: SHA-256 verification failed for %s (expected=%s actual=%s)\n' \
      "$remote_name" "$expected_sha" "$actual_sha" >&2
    return 1
  fi

  mv -f "$tmp_file" "$dest_file"
}

cmd_check_url() {
  local explicit_url="$1" repo_slug="$2" timeout_s="${3:-3}"
  local hil_base=""
  if ! hil_base="$(discover_hil_base_url "$explicit_url" "$repo_slug" 2>/dev/null)"; then
    log_info "lab artifact store URL not configured (RA8_CI_HIL_ARTIFACTS_URL/RA8_CI_SERVER_URL unset)"
    return 3
  fi
  if ! run_curl_with_auth check -sS --connect-timeout "$timeout_s" --max-time "$timeout_s"     -o /dev/null "$hil_base" >/dev/null 2>&1; then
    log_info "lab artifact store URL unreachable: ${hil_base}"
    return 3
  fi
  return 0
}

cmd_publish() {
  local board="$1" run_id="$2" sha="$3" cfg_path="$4" repo_root="$5" explicit_url="$6" out_manifest="$7" repo_slug="$8" lane="${9:-}" skip_unavailable="${10:-0}" check_timeout="${11:-3}"
  local hil_base prefix resolved_json tmp_dir manifest_file
  local -a resolve_args=(--config "$cfg_path" --repo-root "$repo_root" resolve-hil --board "$board")
  [ -n "$lane" ] && resolve_args+=(--lane "$lane")

  if [ "$skip_unavailable" = "1" ]; then
    if ! cmd_check_url "$explicit_url" "$repo_slug" "$check_timeout"; then
      log_info "skipping lab artifact publish for ${board} (--skip-if-unavailable)"
      return 0
    fi
  fi

  hil_base="$(discover_hil_base_url "$explicit_url" "$repo_slug")"
  prefix="${hil_base}/${board}/${run_id}/${sha}"

  tmp_dir="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/ra8_hil_pub.XXXXXX")"
  # shellcheck disable=SC2329  # invoked via RETURN trap
  cleanup_pub() {
    rm -rf "${_ra8_pub_tmp:-}"
  }
  _ra8_pub_tmp="$tmp_dir"
  trap cleanup_pub RETURN

  resolved_json="$(python3 -B -E -s "${ROOT}/ci/validate_ci_config.py" "${resolve_args[@]}")"

  manifest_file="${tmp_dir}/hil-manifest.json"
  python3 -B -I - "$resolved_json" "$repo_root" "$run_id" "$sha" "$manifest_file" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

resolved = json.loads(sys.argv[1])
repo_root = Path(sys.argv[2])
run_id = sys.argv[3]
sha = sys.argv[4]
out_path = Path(sys.argv[5])

enriched_cases = []
for case in resolved["cases"]:
    rec = dict(case)
    if case.get("self_build"):
        enriched_cases.append(rec)
        continue
    zig_elf = repo_root / "zig-out" / "arm" / Path(case["elf"]).name
    elf_path = zig_elf if zig_elf.is_file() else (repo_root / case["elf"])
    if not elf_path.is_file():
        print(
            f"artifact_store.sh: missing built ELF for {case['id']}: {elf_path}",
            file=sys.stderr,
        )
        sys.exit(1)
    digest = hashlib.sha256(elf_path.read_bytes()).hexdigest()
    artifact_file = f"{case['artifact_key']}.elf"
    rec["elf"] = elf_path.relative_to(repo_root).as_posix()
    rec["artifact_file"] = artifact_file
    rec["elf_sha256"] = digest
    enriched_cases.append(rec)

manifest = {
    "schema_version": 1,
    "board": resolved["board"],
    "run_id": run_id,
    "commit_sha": sha,
    "uart_device": resolved.get("uart_device"),
    "uart_baud": resolved.get("uart_baud", 115200),
    "lease_duration": resolved.get("lease_duration", "30m"),
    "cases": enriched_cases,
}
for field in ("lane", "sw4_profile", "sw4_switches", "coprocessor_probe", "recovery_elf"):
    if field in resolved and resolved[field] is not None:
        manifest[field] = resolved[field]
if isinstance(manifest.get("coprocessor_probe"), dict):
    coproc = dict(manifest["coprocessor_probe"])
    probe_key = coproc.get("probe_artifact_key")
    if probe_key:
        coproc["probe_artifact_file"] = f"{probe_key}.elf"
    manifest["coprocessor_probe"] = coproc
out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
PY

  local -a rows=()
  mapfile -t rows < <(
    python3 -B -I - "$manifest_file" <<'PY'
import json, sys
from pathlib import Path
m = json.loads(Path(sys.argv[1]).read_text())
for c in m["cases"]:
    if c.get("self_build") or not c.get("artifact_file"):
        continue
    print(f"{c['elf']}\t{c['artifact_file']}\t{c['elf_sha256']}")
PY
  )

  local rel_elf remote_elf expected_sha uploaded_sha
  for row in "${rows[@]}"; do
    IFS=$'\t' read -r rel_elf remote_elf expected_sha <<<"$row"
    uploaded_sha="$(upload_file_verified "$prefix" "${repo_root}/${rel_elf}" "$remote_elf")"
    if [ "$uploaded_sha" != "$expected_sha" ]; then
      printf 'artifact_store.sh: internal digest mismatch for %s\n' "$rel_elf" >&2
      return 1
    fi
  done

  upload_file_verified "$prefix" "$manifest_file" "hil-manifest.json" >/dev/null
  if [ -n "$out_manifest" ]; then
    mkdir -p "$(dirname -- "$out_manifest")"
    cp -f "$manifest_file" "$out_manifest"
  fi
  log_info "published ${#rows[@]} ELF(s) + hil-manifest.json to ${prefix}"
}

cmd_fetch() {
  local board="$1" run_id="$2" sha="$3" dest_dir="$4" explicit_url="$5" out_manifest="$6" repo_slug="$7"
  local hil_base prefix remote_manifest local_manifest

  hil_base="$(discover_hil_base_url "$explicit_url" "$repo_slug")"
  prefix="${hil_base}/${board}/${run_id}/${sha}"

  mkdir -p "$dest_dir"
  dest_dir="$(cd -- "$dest_dir" && pwd -P)"
  remote_manifest="${dest_dir}/hil-manifest.remote.json"
  local_manifest="${out_manifest:-${dest_dir}/hil-manifest.json}"

  download_file_verified "$prefix" "hil-manifest.json" "$remote_manifest" "${RA8_HIL_MANIFEST_SHA256:-}"

  local -a rows=()
  mapfile -t rows < <(
    python3 -B -I - "$remote_manifest" "$board" "$run_id" "$sha" <<'PY'
import json, sys
from pathlib import Path

m = json.loads(Path(sys.argv[1]).read_text())
board, run_id, sha = sys.argv[2], sys.argv[3], sys.argv[4]
if m.get("board") != board:
    print(f"artifact_store.sh: manifest board mismatch ({m.get('board')} != {board})", file=sys.stderr)
    sys.exit(1)
if m.get("run_id") != run_id or m.get("commit_sha") != sha:
    print("artifact_store.sh: manifest run_id/commit_sha mismatch", file=sys.stderr)
    sys.exit(1)
cases = m.get("cases", [])
if not cases:
    print("artifact_store.sh: manifest has zero cases", file=sys.stderr)
    sys.exit(1)
for c in cases:
    if c.get("self_build") or not c.get("artifact_file"):
        continue
    print(f"{c['artifact_file']}\t{c['elf_sha256']}")
PY
  )

  local remote_elf expected_sha local_elf
  for row in "${rows[@]}"; do
    IFS=$'\t' read -r remote_elf expected_sha <<<"$row"
    validate_segment "file" "$remote_elf" '^[A-Za-z0-9][A-Za-z0-9._-]{0,199}$'
    local_elf="${dest_dir}/${remote_elf}"
    download_file_verified "$prefix" "$remote_elf" "$local_elf" "$expected_sha"
  done

  python3 -B -I - "$remote_manifest" "$dest_dir" "$local_manifest" <<'PY'
import json, sys
from pathlib import Path

m = json.loads(Path(sys.argv[1]).read_text())
dest_dir = Path(sys.argv[2])
out_path = Path(sys.argv[3])
for c in m["cases"]:
    if c.get("self_build") or not c.get("artifact_file"):
        continue
    c["source_elf"] = c["elf"]
    c["elf"] = str(dest_dir / c["artifact_file"])
if m.get("recovery_elf"):
    m["recovery_elf"] = str(dest_dir / m["recovery_elf"])
if isinstance(m.get("coprocessor_probe"), dict):
    coproc = m["coprocessor_probe"]
    if coproc.get("probe_artifact_file"):
        coproc["probe_elf"] = str(dest_dir / coproc["probe_artifact_file"])
out_path.parent.mkdir(parents=True, exist_ok=True)
out_path.write_text(json.dumps(m, indent=2) + "\n", encoding="utf-8")
PY
  rm -f "$remote_manifest"
  log_info "fetched and verified ${#rows[@]} ELF(s) into ${dest_dir}"
}

run_selftest() {
  _ra8_art_tmp="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/ra8_art_selftest.XXXXXX")"
  _ra8_art_srv_pid=""
  # shellcheck disable=SC2329  # invoked via EXIT/RETURN trap
  cleanup_art_selftest() {
    if [ -n "${_ra8_art_srv_pid:-}" ]; then
      kill "$_ra8_art_srv_pid" 2>/dev/null || true
      wait "$_ra8_art_srv_pid" 2>/dev/null || true
      _ra8_art_srv_pid=""
    fi
    if [ -n "${_ra8_art_tmp:-}" ]; then
      rm -rf "$_ra8_art_tmp"
      _ra8_art_tmp=""
    fi
  }
  trap cleanup_art_selftest EXIT RETURN

  local tmp_dir="$_ra8_art_tmp"
  local repo="${tmp_dir}/repo" store="${tmp_dir}/store" port_file="${tmp_dir}/port" put_log="${tmp_dir}/puts.log"
  local token_file="${tmp_dir}/upload.token"
  mkdir -p "${repo}/examples/a/blink/build" "${repo}/examples/b/blink/build" \
    "${repo}/examples/fpb_ra8e1/blink_fpb_ra8e1/build" \
    "${repo}/examples/fpb_ra4t1/blink_fpb_ra4t1/build" \
    "$store"

  printf 'test-upload-token-123\n' >"$token_file"
  chmod 0600 "$token_file"

  printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .jlink_memprobe, .memprobe = .{ .symbol = "g_blink_a", .min_advance = 5, .probe_seconds = 3 } } }\n' \
    >"${repo}/examples/a/blink/verify.zon"
  printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .uart_scrape, .expect = "hello from b", .hil_timeout_s = 10 } }\n' \
    >"${repo}/examples/b/blink/verify.zon"
  printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"fpb-ra8e1"}, .mode = .jlink_memprobe, .memprobe = .{ .symbol = "g_blink_fpb_ra8e1_tick", .min_advance = 5, .probe_seconds = 3 } } }\n' \
    >"${repo}/examples/fpb_ra8e1/blink_fpb_ra8e1/verify.zon"
  printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"fpb-ra4t1"}, .mode = .jlink_memprobe, .memprobe = .{ .symbol = "g_blink_fpb_ra4t1_tick", .min_advance = 5, .probe_seconds = 3 } } }\n' \
    >"${repo}/examples/fpb_ra4t1/blink_fpb_ra4t1/verify.zon"

  printf 'ELF-PAYLOAD-A-UNIQUE\n' >"${repo}/examples/a/blink/build/blink.elf"
  printf 'ELF-PAYLOAD-B-UNIQUE\n' >"${repo}/examples/b/blink/build/blink.elf"
  mkdir -p "${repo}/zig-out/arm"
  printf 'ELF-8E1\n' >"${repo}/zig-out/arm/blink_fpb_ra8e1.elf"
  printf 'ELF-4T1\n' >"${repo}/examples/fpb_ra4t1/blink_fpb_ra4t1/build/blink_fpb_ra4t1.elf"

  local cfg="${tmp_dir}/ci-config.json"
  cat >"$cfg" <<'JSON'
{
  "schema_version": 1,
  "hil": {
    "ek-ra8d2": {
      "uart_device": "/dev/serial/by-id/usb-SEGGER_J-Link_000000000001-if00",
      "uart_baud": 115200,
      "lease_duration": "90m",
      "selectors": {
        "roots": ["examples/a", "examples/b"],
        "modes": ["jlink_memprobe", "uart_scrape"],
        "exclude": {}
      },
      "cases": []
    },
    "fpb-ra8e1": {
      "uart_device": null,
      "uart_baud": 115200,
      "lease_duration": "15m",
      "selectors": {
        "roots": ["examples/fpb_ra8e1"],
        "modes": ["jlink_memprobe"],
        "exclude": {}
      },
      "cases": []
    },
    "fpb-ra4t1": {
      "uart_device": null,
      "uart_baud": 115200,
      "lease_duration": "15m",
      "selectors": {
        "roots": ["examples/fpb_ra4t1"],
        "modes": ["jlink_memprobe"],
        "exclude": {}
      },
      "cases": []
    }
  }
}
JSON

  python3 -B -I - "$store" "$port_file" "$put_log" <<'PY' >/dev/null 2>&1 &
import hashlib, http.server, os, sys
from pathlib import Path

store = Path(sys.argv[1])
port_file = Path(sys.argv[2])
put_log = Path(sys.argv[3])

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass
    def do_GET(self):
        rel = self.path.lstrip("/")
        if "/redirect-board/" in rel:
            self.send_response(302)
            self.send_header("Location", "/v1/hil-artifacts/bsikar/ra8-firmware/ek-ra8d2/12345/0123456789abcdef/hil-manifest.json")
            self.end_headers()
            return
        if "/no-sha-board/" in rel:
            body = b'{"schema_version":1,"board":"no-sha-board","run_id":"12345","commit_sha":"0123456789abcdef","cases":[]}'
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        p = (store / rel).resolve()
        if not p.is_file() or store.resolve() not in p.parents:
            self.send_response(404)
            self.end_headers()
            return
        data = p.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Artifact-SHA256", digest)
        self.end_headers()
        self.wfile.write(data)
    def do_PUT(self):
        if self.headers.get("Authorization") != "Bearer test-upload-token-123":
            self.send_response(401)
            self.end_headers()
            return
        rel = self.path.lstrip("/")
        p = (store / rel).resolve()
        if store.resolve() not in p.parents:
            self.send_response(403)
            self.end_headers()
            return
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        actual = hashlib.sha256(body).hexdigest()
        expected = self.headers.get("X-Artifact-SHA256", "").lower()
        if not expected or expected != actual:
            self.send_response(400)
            self.end_headers()
            return
        p.parent.mkdir(parents=True, exist_ok=True)
        tmp = p.with_suffix(p.suffix + ".tmp")
        tmp.write_bytes(body)
        os.replace(tmp, p)
        with put_log.open("a", encoding="utf-8") as fh:
            fh.write(rel + "\n")
        self.send_response(201)
        self.end_headers()

srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
port_file.write_text(str(srv.server_address[1]))
srv.serve_forever()
PY
  _ra8_art_srv_pid=$!

  local tries=0
  while [ ! -s "$port_file" ] && [ "$tries" -lt 100 ]; do
    sleep 0.05
    tries=$((tries + 1))
  done
  local port url
  port="$(cat "$port_file")"
  url="http://127.0.0.1:${port}"
  local run_id="12345" sha="0123456789abcdef" repo_slug="bsikar/ra8-firmware"

  # 1a. Publish a zig-out/arm-only ELF (fpb-ra8e1) with token file auth.
  RA8_CI_HIL_ARTIFACTS_TOKEN_FILE="$token_file" "$0" publish \
    --board fpb-ra8e1 --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --config "$cfg" --repo-root "$repo" --url "$url"

  # 1b. Publish two colliding-basename ELFs with token file auth.
  RA8_CI_HIL_ARTIFACTS_TOKEN_FILE="$token_file" "$0" publish \
    --board ek-ra8d2 --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --config "$cfg" --repo-root "$repo" --url "$url"

  # Verify hil-manifest.json was uploaded last under /v1/hil-artifacts/...
  [ "$(tail -n 1 "$put_log")" = "v1/hil-artifacts/${repo_slug}/ek-ra8d2/${run_id}/${sha}/hil-manifest.json" ]

  # 2. Fetch via RA8_CI_SERVER_URL fallback and verify both ELFs arrived cleanly.
  local fetch_dir="${tmp_dir}/fetched"
  RA8_CI_SERVER_URL="$url" "$0" fetch \
    --board ek-ra8d2 --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --dest-dir "$fetch_dir"

  python3 -B -I - "$fetch_dir/hil-manifest.json" <<'PY'
import json, sys
from pathlib import Path
m = json.loads(Path(sys.argv[1]).read_text())
by_id = {c["id"]: c for c in m["cases"]}
assert Path(by_id["examples/a/blink"]["elf"]).read_text() == "ELF-PAYLOAD-A-UNIQUE\n"
assert Path(by_id["examples/b/blink"]["elf"]).read_text() == "ELF-PAYLOAD-B-UNIQUE\n"
PY

  # 3. Tamper with one remote ELF -> fetch must fail checksum verification.
  local first_elf
  first_elf="$(find "${store}/v1/hil-artifacts/${repo_slug}/ek-ra8d2/${run_id}/${sha}" -name '*.elf' | head -n 1)"
  printf 'TAMPERED\n' >"$first_elf"
  if RA8_CI_SERVER_URL="$url" "$0" fetch \
    --board ek-ra8d2 --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --dest-dir "${tmp_dir}/fetched_bad" >/dev/null 2>&1; then
    echo "FAIL: tampered ELF should have failed SHA-256 verification" >&2
    return 1
  fi

  # 4. Missing local ELF on publish -> must fail closed.
  rm -f "${repo}/examples/a/blink/build/blink.elf"
  if RA8_CI_HIL_ARTIFACTS_TOKEN_FILE="$token_file" "$0" publish \
    --board ek-ra8d2 --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --config "$cfg" --repo-root "$repo" --url "$url" >/dev/null 2>&1; then
    echo "FAIL: missing local ELF should have failed publish" >&2
    return 1
  fi

  # 5. Redirect response on fetch -> must fail closed (never follow redirects with auth).
  if RA8_CI_SERVER_URL="$url" "$0" fetch \
    --board redirect-board --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --dest-dir "${tmp_dir}/fetched_redir" >/dev/null 2>&1; then
    echo "FAIL: HTTP redirect should have been rejected on fetch" >&2
    return 1
  fi

  # 6. Plaintext http:// to non-loopback host -> must fail closed before sending auth.
  if RA8_CI_HIL_ARTIFACTS_TOKEN_FILE="$token_file" "$0" publish \
    --board fpb-ra8e1 --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --config "$cfg" --repo-root "$repo" --url "http://example.invalid:8080" >/dev/null 2>&1; then
    echo "FAIL: non-loopback plaintext http:// publish should have been rejected" >&2
    return 1
  fi
  if RA8_CI_SERVER_URL="http://example.invalid:8080" "$0" fetch \
    --board ek-ra8d2 --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --dest-dir "${tmp_dir}/fetched_http" >/dev/null 2>&1; then
    echo "FAIL: non-loopback plaintext http:// fetch should have been rejected" >&2
    return 1
  fi

  # 7. hil-manifest.json without X-Artifact-SHA256 header -> must fail closed.
  if RA8_CI_SERVER_URL="$url" "$0" fetch \
    --board no-sha-board --repo "$repo_slug" --run-id "$run_id" --sha "$sha" \
    --dest-dir "${tmp_dir}/fetched_nosha" >/dev/null 2>&1; then
    echo "FAIL: manifest missing X-Artifact-SHA256 should have been rejected" >&2
    return 1
  fi

  # 8. check-url succeeds on reachable loopback server, fails when unset/unreachable/non-loopback http.
  "$0" check-url --repo "$repo_slug" --url "$url" --timeout 2
  if env -u RA8_CI_HIL_ARTIFACTS_URL -u RA8_CI_SERVER_URL "$0" check-url --repo "$repo_slug" --timeout 1 >/dev/null 2>&1; then
    echo "FAIL: check-url should fail when URL is unset" >&2
    return 1
  fi
  if "$0" check-url --repo "$repo_slug" --url "http://127.0.0.1:1" --timeout 1 >/dev/null 2>&1; then
    echo "FAIL: check-url should fail for unreachable loopback port" >&2
    return 1
  fi
  if "$0" check-url --repo "$repo_slug" --url "http://example.invalid:8080" --timeout 1 >/dev/null 2>&1; then
    echo "FAIL: check-url should reject non-loopback plaintext http://" >&2
    return 1
  fi
  # 9. publish --skip-if-unavailable exits 0 cleanly when URL is unset.
  env -u RA8_CI_HIL_ARTIFACTS_URL -u RA8_CI_SERVER_URL "$0" publish     --board fpb-ra8e1 --repo "$repo_slug" --run-id "$run_id" --sha "$sha"     --config "$cfg" --repo-root "$repo" --skip-if-unavailable --timeout 1 >/dev/null 2>&1

  echo "artifact_store.sh --selftest: PASS (ra8-ci route, token auth, fallback URL, verified fetch, tamper reject, redirect reject, https-only, manifest-sha, check-url, skip-if-unavailable)"
}

if [ "${1:-}" = "--selftest" ]; then
  run_selftest
  exit 0
fi
if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  usage
  exit 0
fi

subcmd="${1:-}"
if [ -z "$subcmd" ]; then
  usage >&2
  exit 2
fi
shift

board=""
lane=""
run_id=""
sha=""
repo_slug="${RA8_CI_HIL_ARTIFACTS_REPO:-${GITHUB_REPOSITORY:-bsikar/ra8-firmware}}"
cfg_path="${ROOT}/ci/ci-config.json"
repo_root="${ROOT}"
explicit_url=""
dest_dir=".hil-artifact"
out_manifest=""
check_timeout="3"
skip_if_unavailable="0"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --board)
      require_arg "$1" "${2:-}"
      board="$2"
      shift 2
      ;;
    --lane)
      require_arg "$1" "${2:-}"
      lane="$2"
      shift 2
      ;;
    --run-id)
      require_arg "$1" "${2:-}"
      run_id="$2"
      shift 2
      ;;
    --sha)
      require_arg "$1" "${2:-}"
      sha="$2"
      shift 2
      ;;
    --repo)
      require_arg "$1" "${2:-}"
      repo_slug="$2"
      shift 2
      ;;
    --config)
      require_arg "$1" "${2:-}"
      cfg_path="$2"
      shift 2
      ;;
    --repo-root)
      require_arg "$1" "${2:-}"
      repo_root="$2"
      shift 2
      ;;
    --url)
      require_arg "$1" "${2:-}"
      explicit_url="$2"
      shift 2
      ;;
    --dest-dir)
      require_arg "$1" "${2:-}"
      dest_dir="$2"
      shift 2
      ;;
    --out-manifest)
      require_arg "$1" "${2:-}"
      out_manifest="$2"
      shift 2
      ;;
    --timeout)
      require_arg "$1" "${2:-}"
      check_timeout="$2"
      shift 2
      ;;
    --skip-if-unavailable)
      skip_if_unavailable="1"
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'artifact_store.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

validate_repo_slug "$repo_slug"
if ! [[ "$check_timeout" =~ ^[0-9]+$ ]] || [ "$check_timeout" -lt 1 ] || [ "$check_timeout" -gt 60 ]; then
  printf 'artifact_store.sh: invalid --timeout: %s\n' "$check_timeout" >&2
  exit 2
fi

case "$subcmd" in
  check-url)
    cmd_check_url "$explicit_url" "$repo_slug" "$check_timeout"
    ;;
  publish)
    validate_segment "board" "$board" '^[a-z0-9][a-z0-9_-]{1,31}$'
    validate_segment "run_id" "$run_id" '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'
    validate_segment "sha" "$sha" '^[0-9a-fA-F]{7,64}$'
    cmd_publish "$board" "$run_id" "$sha" "$cfg_path" "$repo_root" "$explicit_url" "$out_manifest" "$repo_slug" "$lane" "$skip_if_unavailable" "$check_timeout"
    ;;
  fetch)
    validate_segment "board" "$board" '^[a-z0-9][a-z0-9_-]{1,31}$'
    validate_segment "run_id" "$run_id" '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'
    validate_segment "sha" "$sha" '^[0-9a-fA-F]{7,64}$'
    cmd_fetch "$board" "$run_id" "$sha" "$dest_dir" "$explicit_url" "$out_manifest" "$repo_slug"
    ;;
  *)
    printf 'artifact_store.sh: unknown subcommand: %s\n' "$subcmd" >&2
    usage >&2
    exit 2
    ;;
esac
