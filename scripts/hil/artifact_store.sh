#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Self-hosted HIL ELF artifact publish/fetch client with SHA-256 verification
# and collision-free path-encoded artifact keys.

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
  artifact_store.sh publish --board <id> --run-id <id> --sha <sha> [options]
  artifact_store.sh fetch   --board <id> --run-id <id> --sha <sha> [options]
  artifact_store.sh --selftest

Options:
  --board <id>          Target board (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --run-id <id>         Workflow run identifier
  --sha <sha>           Commit SHA (7-64 hex chars)
  --config <path>       Path to ci-config.json (default: ci/ci-config.json)
  --repo-root <path>    Repository root (default: repo root)
  --url <base_url>      Lab artifact base URL (auto-discovered if omitted)
  --dest-dir <dir>      Destination directory for fetch (default: .hil-artifact)
  --out-manifest <path> Write resolved hil-manifest.json to path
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

build_curl_tls_args() {
  curl_tls_args=()
  [ -n "${RA8_HIL_ARTIFACTS_CACERT:-}" ] && curl_tls_args+=(--cacert "$RA8_HIL_ARTIFACTS_CACERT")
  [ -n "${RA8_HIL_ARTIFACTS_CERT:-}" ] && curl_tls_args+=(--cert "$RA8_HIL_ARTIFACTS_CERT")
  [ -n "${RA8_HIL_ARTIFACTS_KEY:-}" ] && curl_tls_args+=(--key "$RA8_HIL_ARTIFACTS_KEY")
  return 0
}

discover_hil_base_url() {
  local explicit="${1:-}" mode="${2:-fetch}" candidate="" gw=""
  if [ -n "$explicit" ]; then
    candidate="${explicit%/}"
  elif [ "$mode" = "fetch" ] && [ -n "${RA8_HIL_ARTIFACTS_URL:-}" ]; then
    candidate="${RA8_HIL_ARTIFACTS_URL%/}"
  elif [ -n "${RA8_LAB_CACHE_URL:-}" ]; then
    candidate="${RA8_LAB_CACHE_URL%/}"
  elif [ "$mode" = "publish" ] && [ -n "${RA8_HIL_ARTIFACTS_URL:-}" ]; then
    candidate="${RA8_HIL_ARTIFACTS_URL%/}"
  elif command -v ip >/dev/null 2>&1; then
    gw="$(ip route show default 2>/dev/null | awk '/^default/ {print $3; exit}' || true)"
    if [ -n "$gw" ]; then
      candidate="http://${gw}:8080"
    fi
  fi

  if [ -z "$candidate" ]; then
    printf 'artifact_store.sh: unable to determine lab artifact server URL (set RA8_HIL_ARTIFACTS_URL or RA8_LAB_CACHE_URL)\n' >&2
    return 1
  fi

  case "$candidate" in
    */hil-artifacts)
      printf '%s\n' "$candidate"
      ;;
    *)
      printf '%s/hil-artifacts\n' "$candidate"
      ;;
  esac
}

upload_file_with_sha256() {
  local base_prefix="$1" local_file="$2" remote_name="$3"
  local sha_val tmp_sha
  sha_val="$(sha256sum "$local_file" | awk '{print tolower($1)}')"
  tmp_sha="$(mktemp "${TMPDIR:-/tmp}/ra8_hil_sha.XXXXXX")"
  printf '%s  %s\n' "$sha_val" "$remote_name" >"$tmp_sha"

  build_curl_tls_args
  if ! curl -fsS --connect-timeout 3 --max-time 120 ${curl_tls_args[@]+"${curl_tls_args[@]}"} \
    -X PUT --upload-file "$local_file" "${base_prefix}/${remote_name}" >/dev/null; then
    rm -f "$tmp_sha"
    printf 'artifact_store.sh: failed to upload %s/%s\n' "$base_prefix" "$remote_name" >&2
    return 1
  fi
  if ! curl -fsS --connect-timeout 3 --max-time 20 ${curl_tls_args[@]+"${curl_tls_args[@]}"} \
    -X PUT --upload-file "$tmp_sha" "${base_prefix}/${remote_name}.sha256" >/dev/null; then
    rm -f "$tmp_sha"
    printf 'artifact_store.sh: failed to upload %s/%s.sha256\n' "$base_prefix" "$remote_name" >&2
    return 1
  fi
  rm -f "$tmp_sha"
  printf '%s\n' "$sha_val"
}

download_file_verified() {
  local base_prefix="$1" remote_name="$2" dest_file="$3" manifest_sha="${4:-}"
  local sha_text expected_sha actual_sha tmp_file

  build_curl_tls_args
  if ! sha_text="$(curl -fsSL --connect-timeout 3 --max-time 20 ${curl_tls_args[@]+"${curl_tls_args[@]}"} \
    "${base_prefix}/${remote_name}.sha256")"; then
    printf 'artifact_store.sh: failed to fetch checksum %s/%s.sha256\n' "$base_prefix" "$remote_name" >&2
    return 1
  fi

  expected_sha="$(printf '%s\n' "$sha_text" | awk 'NR==1 {print tolower($1)}')"
  if ! [[ "$expected_sha" =~ ^[0-9a-f]{64}$ ]]; then
    printf 'artifact_store.sh: malformed checksum in %s.sha256\n' "$remote_name" >&2
    return 1
  fi
  if [ -n "$manifest_sha" ] && [ "$expected_sha" != "$manifest_sha" ]; then
    printf 'artifact_store.sh: checksum mismatch vs manifest for %s (sidecar=%s manifest=%s)\n' \
      "$remote_name" "$expected_sha" "$manifest_sha" >&2
    return 1
  fi

  mkdir -p "$(dirname -- "$dest_file")"
  tmp_file="$(mktemp "${dest_file}.tmp.XXXXXX")"
  if ! curl -fsSL --connect-timeout 3 --max-time 120 ${curl_tls_args[@]+"${curl_tls_args[@]}"} \
    -o "$tmp_file" "${base_prefix}/${remote_name}"; then
    rm -f "$tmp_file"
    printf 'artifact_store.sh: failed to download %s/%s\n' "$base_prefix" "$remote_name" >&2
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

cmd_publish() {
  local board="$1" run_id="$2" sha="$3" cfg_path="$4" repo_root="$5" explicit_url="$6" out_manifest="$7"
  local hil_base prefix resolved_json tmp_dir manifest_file

  hil_base="$(discover_hil_base_url "$explicit_url" "publish")"
  prefix="${hil_base}/${run_id}/${sha}/${board}"

  tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ra8_hil_pub.XXXXXX")"
  # shellcheck disable=SC2329  # invoked via RETURN trap
  cleanup_pub() {
    rm -rf "${_ra8_pub_tmp:-}"
  }
  _ra8_pub_tmp="$tmp_dir"
  trap cleanup_pub RETURN

  resolved_json="$(python3 "${ROOT}/ci/validate_ci_config.py" \
    --config "$cfg_path" --repo-root "$repo_root" resolve-hil --board "$board")"

  manifest_file="${tmp_dir}/hil-manifest.json"
  python3 - "$resolved_json" "$repo_root" "$run_id" "$sha" "$manifest_file" <<'PY'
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
    elf_path = repo_root / case["elf"]
    if not elf_path.is_file():
        print(f"artifact_store.sh: missing built ELF for {case['id']}: {elf_path}", file=sys.stderr)
        sys.exit(1)
    data = elf_path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    item = dict(case)
    item["artifact_file"] = f"{case['artifact_key']}.elf"
    item["elf_sha256"] = digest
    item["elf_bytes"] = len(data)
    enriched_cases.append(item)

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
out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
PY

  local -a rows=()
  mapfile -t rows < <(python3 - "$manifest_file" <<'PY'
import json, sys
from pathlib import Path
m = json.loads(Path(sys.argv[1]).read_text())
for c in m["cases"]:
    print(f"{c['elf']}\t{c['artifact_file']}\t{c['elf_sha256']}")
PY
  )

  local rel_elf remote_elf expected_sha uploaded_sha
  for row in "${rows[@]}"; do
    IFS=$'\t' read -r rel_elf remote_elf expected_sha <<<"$row"
    uploaded_sha="$(upload_file_with_sha256 "$prefix" "${repo_root}/${rel_elf}" "$remote_elf")"
    if [ "$uploaded_sha" != "$expected_sha" ]; then
      printf 'artifact_store.sh: internal digest mismatch for %s\n' "$rel_elf" >&2
      return 1
    fi
  done

  upload_file_with_sha256 "$prefix" "$manifest_file" "hil-manifest.json" >/dev/null
  if [ -n "$out_manifest" ]; then
    mkdir -p "$(dirname -- "$out_manifest")"
    cp -f "$manifest_file" "$out_manifest"
  fi
  log_info "published ${#rows[@]} ELF(s) + hil-manifest.json to ${prefix}"
}

cmd_fetch() {
  local board="$1" run_id="$2" sha="$3" dest_dir="$4" explicit_url="$5" out_manifest="$6"
  local hil_base prefix remote_manifest local_manifest

  hil_base="$(discover_hil_base_url "$explicit_url" "fetch")"
  prefix="${hil_base}/${run_id}/${sha}/${board}"

  mkdir -p "$dest_dir"
  dest_dir="$(cd -- "$dest_dir" && pwd -P)"
  remote_manifest="${dest_dir}/hil-manifest.remote.json"
  local_manifest="${out_manifest:-${dest_dir}/hil-manifest.json}"

  download_file_verified "$prefix" "hil-manifest.json" "$remote_manifest"

  local -a rows=()
  mapfile -t rows < <(python3 - "$remote_manifest" "$board" "$run_id" "$sha" <<'PY'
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

  python3 - "$remote_manifest" "$dest_dir" "$local_manifest" <<'PY'
import json, sys
from pathlib import Path

m = json.loads(Path(sys.argv[1]).read_text())
dest_dir = Path(sys.argv[2])
out_path = Path(sys.argv[3])
for c in m["cases"]:
    c["source_elf"] = c["elf"]
    c["elf"] = str(dest_dir / c["artifact_file"])
out_path.parent.mkdir(parents=True, exist_ok=True)
out_path.write_text(json.dumps(m, indent=2) + "\n", encoding="utf-8")
PY
  rm -f "$remote_manifest"
  log_info "fetched and verified ${#rows[@]} ELF(s) into ${dest_dir}"
}

run_selftest() {
  _ra8_art_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_art_selftest.XXXXXX")"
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
  mkdir -p "${repo}/examples/a/blink/build" "${repo}/examples/b/blink/build" \
    "${repo}/examples/fpb_ra8e1/blink_fpb_ra8e1/build" \
    "${repo}/examples/fpb_ra4t1/blink_fpb_ra4t1/build" \
    "$store"

  printf 'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_blink_a"\nHIL_PROBE_MIN_ADVANCE=5\nHIL_PROBE_SECONDS=3\n' \
    >"${repo}/examples/a/blink/hil.conf"
  printf 'HIL_MODE=uart_scrape\nHIL_EXPECT="hello from b"\nHIL_TIMEOUT_S=10\n' \
    >"${repo}/examples/b/blink/hil.conf"
  printf 'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_blink_fpb_ra8e1_tick"\nHIL_PROBE_MIN_ADVANCE=5\nHIL_PROBE_SECONDS=3\n' \
    >"${repo}/examples/fpb_ra8e1/blink_fpb_ra8e1/hil.conf"
  printf 'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_blink_fpb_ra4t1_tick"\nHIL_PROBE_MIN_ADVANCE=5\nHIL_PROBE_SECONDS=3\n' \
    >"${repo}/examples/fpb_ra4t1/blink_fpb_ra4t1/hil.conf"

  printf 'ELF-PAYLOAD-A-UNIQUE\n' >"${repo}/examples/a/blink/build/blink.elf"
  printf 'ELF-PAYLOAD-B-UNIQUE\n' >"${repo}/examples/b/blink/build/blink.elf"
  printf 'ELF-8E1\n' >"${repo}/examples/fpb_ra8e1/blink_fpb_ra8e1/build/blink_fpb_ra8e1.elf"
  printf 'ELF-4T1\n' >"${repo}/examples/fpb_ra4t1/blink_fpb_ra4t1/build/blink_fpb_ra4t1.elf"

  local cfg="${tmp_dir}/ci-config.json"
  cat >"$cfg" <<'JSON'
{
  "schema_version": 1,
  "emulator": {
    "commit": null,
    "force_recompile": false,
    "cache_url": "auto"
  },
  "hil": {
    "ek-ra8d2": {
      "uart_device": "/dev/serial/by-id/usb-SEGGER_J-Link_001086567198-if00",
      "uart_baud": 115200,
      "lease_duration": "30m",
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

  python3 - "$store" "$port_file" "$put_log" <<'PY' >/dev/null 2>&1 &
import http.server, os, sys
from pathlib import Path

store = Path(sys.argv[1])
port_file = Path(sys.argv[2])
put_log = Path(sys.argv[3])

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass
    def do_GET(self):
        rel = self.path.lstrip("/")
        p = (store / rel).resolve()
        if not p.is_file() or store.resolve() not in p.parents:
            self.send_response(404)
            self.end_headers()
            return
        data = p.read_bytes()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def do_PUT(self):
        rel = self.path.lstrip("/")
        p = (store / rel).resolve()
        if store.resolve() not in p.parents:
            self.send_response(403)
            self.end_headers()
            return
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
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
  local run_id="12345" sha="0123456789abcdef"

  # 1. Publish two colliding-basename ELFs (examples/a/blink & examples/b/blink).
  "$0" publish --board ek-ra8d2 --run-id "$run_id" --sha "$sha" \
    --config "$cfg" --repo-root "$repo" --url "$url"

  # Verify hil-manifest.json was uploaded last.
  [ "$(tail -n 2 "$put_log" | head -n 1)" = "hil-artifacts/${run_id}/${sha}/ek-ra8d2/hil-manifest.json" ]
  [ "$(tail -n 1 "$put_log")" = "hil-artifacts/${run_id}/${sha}/ek-ra8d2/hil-manifest.json.sha256" ]

  # 2. Fetch and verify both ELFs arrived cleanly without clobbering each other.
  local fetch_dir="${tmp_dir}/fetched"
  "$0" fetch --board ek-ra8d2 --run-id "$run_id" --sha "$sha" \
    --dest-dir "$fetch_dir" --url "$url"

  python3 - "$fetch_dir/hil-manifest.json" <<'PY'
import json, sys
from pathlib import Path
m = json.loads(Path(sys.argv[1]).read_text())
by_id = {c["id"]: c for c in m["cases"]}
assert Path(by_id["examples/a/blink"]["elf"]).read_text() == "ELF-PAYLOAD-A-UNIQUE\n"
assert Path(by_id["examples/b/blink"]["elf"]).read_text() == "ELF-PAYLOAD-B-UNIQUE\n"
PY

  # 3. Tamper with one remote ELF -> fetch must fail checksum verification.
  local first_elf
  first_elf="$(find "${store}/hil-artifacts/${run_id}/${sha}/ek-ra8d2" -name '*.elf' | head -n 1)"
  printf 'TAMPERED\n' >"$first_elf"
  if "$0" fetch --board ek-ra8d2 --run-id "$run_id" --sha "$sha" \
    --dest-dir "${tmp_dir}/fetched_bad" --url "$url" >/dev/null 2>&1; then
    echo "FAIL: tampered ELF should have failed SHA-256 verification" >&2
    return 1
  fi

  # 4. Missing local ELF on publish -> must fail closed.
  rm -f "${repo}/examples/a/blink/build/blink.elf"
  if "$0" publish --board ek-ra8d2 --run-id "$run_id" --sha "$sha" \
    --config "$cfg" --repo-root "$repo" --url "$url" >/dev/null 2>&1; then
    echo "FAIL: missing local ELF should have failed publish" >&2
    return 1
  fi

  echo "artifact_store.sh --selftest: PASS (collision-free publish, manifest order, verified fetch, tamper reject, missing ELF reject)"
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
run_id=""
sha=""
cfg_path="${ROOT}/ci/ci-config.json"
repo_root="${ROOT}"
explicit_url=""
dest_dir=".hil-artifact"
out_manifest=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --board)
      require_arg "$1" "${2:-}"
      board="$2"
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

validate_segment "board" "$board" '^[a-z0-9][a-z0-9_-]{1,31}$'
validate_segment "run_id" "$run_id" '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'
validate_segment "sha" "$sha" '^[0-9a-fA-F]{7,64}$'

case "$subcmd" in
  publish)
    cmd_publish "$board" "$run_id" "$sha" "$cfg_path" "$repo_root" "$explicit_url" "$out_manifest"
    ;;
  fetch)
    cmd_fetch "$board" "$run_id" "$sha" "$dest_dir" "$explicit_url" "$out_manifest"
    ;;
  *)
    printf 'artifact_store.sh: unknown subcommand: %s\n' "$subcmd" >&2
    usage >&2
    exit 2
    ;;
esac
