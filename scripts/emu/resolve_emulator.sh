#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Resolve the target ra8_emulator binary via the lab LRU binary cache or build
# from source at the commit pinned in ci/ci-config.json.
# Outputs the resolved executable path on stdout.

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
Usage: resolve_emulator.sh [options]
  --config <path>             Path to ci-config.json (default: ci/ci-config.json)
  --commit <sha>              Override emulator commit (40-hex SHA or "submodule" for pinned)
  --force-recompile <bool>    Force source build and cache refresh (true/false/1/0)
  --cache-url <url|auto|off>  Override lab cache URL
  --out-dir <dir>             Local output cache directory
  --print-key                 Print computed cache key and exit
  --write-override            Persist RA8_EMULATOR_* dispatch overrides for nested steps
  --clear-override            Remove persisted dispatch overrides
  --selftest                  Run self-contained mock cache & checkout tests
  -h, --help                  Show this help message
EOF
}

log_info() {
  printf '[resolve_emulator] %s\n' "$*" >&2
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'resolve_emulator.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

sanitize_segment() {
  printf '%s' "$1" | tr '+' '-' | tr -c 'A-Za-z0-9._-' '-' | sed 's/^-*//; s/-*$//'
}

discover_cache_url() {
  local configured="$1" candidate="" gw=""
  case "$configured" in
    off | "")
      printf ''
      return 0
      ;;
    auto)
      if [ -n "${RA8_LAB_CACHE_URL:-}" ]; then
        candidate="${RA8_LAB_CACHE_URL%/}"
      elif command -v ip >/dev/null 2>&1; then
        gw="$(ip route show default 2>/dev/null | awk '/^default/ {print $3; exit}' || true)"
        if [ -n "$gw" ]; then
          candidate="http://${gw}:8080"
        fi
      fi
      ;;
    http://* | https://*)
      candidate="${configured%/}"
      ;;
    *)
      log_info "invalid cache URL '$configured'; disabling cache"
      printf ''
      return 0
      ;;
  esac

  if [ -z "$candidate" ]; then
    printf ''
    return 0
  fi

  if curl -fsS --connect-timeout 2 --max-time 3 "${candidate}/health" >/dev/null 2>&1; then
    printf '%s' "$candidate"
  else
    log_info "cache server unreachable at ${candidate}; falling back to local build"
    printf ''
  fi
}

compute_cache_key() {
  local commit="$1" flags="$2"
  local os_part arch_part arch zig_bin zig_ver flags_hash
  os_part="$(uname -s | tr '[:upper:]' '[:lower:]')"
  arch_part="$(uname -m)"
  arch="$(sanitize_segment "${os_part}_${arch_part}")"

  zig_bin="${RA8_ZIG:-$(command -v zig 2>/dev/null || true)}"
  if [ -z "$zig_bin" ] || [ ! -x "$zig_bin" ]; then
    log_info "zig binary not found on PATH; cannot compute zig version for cache key"
    return 1
  fi
  zig_ver="$(sanitize_segment "$("$zig_bin" version)")"
  flags_hash="$(printf '%s' "$flags" | sha256sum | awk '{print substr($1, 1, 12)}')"
  printf '%s-%s-%s-%s' "$commit" "$arch" "$zig_ver" "$flags_hash"
}

try_cache_hit() {
  local base_url="$1" key="$2" dest_bin="$3"
  local sha_url="${base_url}/emu-cache/${key}.sha256"
  local bin_url="${base_url}/emu-cache/${key}.bin"
  local tmp_dir sha_text expected_sha actual_sha tmp_bin

  tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ra8_emu_dl.XXXXXX")"
  tmp_bin="${tmp_dir}/ra8_emulator"

  if ! sha_text="$(curl -fsSL --connect-timeout 2 --max-time 15 "$sha_url" 2>/dev/null)"; then
    rm -rf "$tmp_dir"
    return 1
  fi

  expected_sha="$(printf '%s\n' "$sha_text" | tr -d '\r' | awk 'NR==1 {print tolower($1)}')"
  if ! [[ "$expected_sha" =~ ^[0-9a-f]{64}$ ]]; then
    log_info "malformed remote sha256 sidecar for ${key}; treating as miss"
    rm -rf "$tmp_dir"
    return 1
  fi

  if ! curl -fsSL --connect-timeout 2 --max-time 120 -o "$tmp_bin" "$bin_url" 2>/dev/null; then
    log_info "failed to download ${bin_url}; treating as miss"
    rm -rf "$tmp_dir"
    return 1
  fi

  actual_sha="$(sha256sum "$tmp_bin" | awk '{print tolower($1)}')"
  if [ "$actual_sha" != "$expected_sha" ]; then
    log_info "SHA-256 mismatch for ${key} (expected=${expected_sha}, actual=${actual_sha}); rebuilding"
    rm -rf "$tmp_dir"
    return 1
  fi

  mkdir -p "$(dirname -- "$dest_bin")"
  chmod 0755 "$tmp_bin"
  mv -f "$tmp_bin" "$dest_bin"
  rm -rf "$tmp_dir"
  return 0
}

upload_to_cache() {
  local base_url="$1" key="$2" bin_path="$3"
  local bin_url="${base_url}/emu-cache/${key}.bin"
  local sha_url="${base_url}/emu-cache/${key}.sha256"
  local sha_val tmp_sha

  sha_val="$(sha256sum "$bin_path" | awk '{print tolower($1)}')"
  tmp_sha="$(mktemp "${TMPDIR:-/tmp}/ra8_emu_sha.XXXXXX")"
  printf '%s  %s.bin\n' "$sha_val" "$key" >"$tmp_sha"

  if ! curl -fsS --connect-timeout 2 --max-time 120 -X PUT --upload-file "$bin_path" "$bin_url" >/dev/null 2>&1; then
    log_info "warning: failed to upload ${key}.bin to ${base_url}"
    rm -f "$tmp_sha"
    return 0
  fi
  if ! curl -fsS --connect-timeout 2 --max-time 15 -X PUT --upload-file "$tmp_sha" "$sha_url" >/dev/null 2>&1; then
    log_info "warning: failed to upload ${key}.sha256 to ${base_url}"
    rm -f "$tmp_sha"
    return 0
  fi
  rm -f "$tmp_sha"
  log_info "published ${key} (${sha_val:0:12}) to ${base_url}/emu-cache/"
}

checkout_scratch_commit() {
  local target_commit="$1" scratch_dir="$2"
  local local_dir="${RA8_EMULATOR_DIR:-}"
  local remote_url="${RA8_EMULATOR_REPO_URL:-https://github.com/bsikar/ra8-emulator.git}"

  if [ -n "$local_dir" ] && { [ -d "$local_dir/.git" ] || [ -f "$local_dir/.git" ]; }; then
    if ! git -C "$local_dir" cat-file -e "${target_commit}^{commit}" 2>/dev/null; then
      git -C "$local_dir" fetch --no-tags origin "$target_commit" >&2 2>&1 ||
        git -C "$local_dir" fetch --no-tags origin >&2 2>&1 || true
    fi
    if git -C "$local_dir" cat-file -e "${target_commit}^{commit}" 2>/dev/null; then
      git clone --no-checkout "$local_dir" "$scratch_dir" >/dev/null 2>&1
      git -C "$scratch_dir" checkout --detach "$target_commit" >/dev/null 2>&1
      return 0
    fi
  fi

  git clone --no-checkout "$remote_url" "$scratch_dir" >/dev/null 2>&1
  if ! git -C "$scratch_dir" cat-file -e "${target_commit}^{commit}" 2>/dev/null; then
    git -C "$scratch_dir" fetch --no-tags origin "$target_commit" >&2 2>&1
  fi
  git -C "$scratch_dir" checkout --detach "$target_commit" >/dev/null 2>&1
}

build_from_source() {
  local target_commit="$1" custom_commit="$2" build_flags="$3" dest_bin="$4"
  local local_dir="${RA8_EMULATOR_DIR:-}"
  local build_src="" stage_prefix="" built_bin=""
  _ra8_build_scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/ra8_emu_build.XXXXXX")"
  stage_prefix="${_ra8_build_scratch_root}/prefix"
  mkdir -p "$stage_prefix"

  # shellcheck disable=SC2329  # invoked via RETURN trap
  cleanup_build_scratch() {
    if [ -n "${_ra8_build_scratch_root:-}" ]; then
      rm -rf "$_ra8_build_scratch_root"
      _ra8_build_scratch_root=""
    fi
  }
  trap cleanup_build_scratch RETURN

  if [ "$custom_commit" != "true" ] && [ -n "$local_dir" ] && [ -f "${local_dir}/build.zig" ]; then
    build_src="$local_dir"
    log_info "building from local RA8_EMULATOR_DIR=${local_dir}"
  else
    build_src="${_ra8_build_scratch_root}/src"
    log_info "checking out emulator commit ${target_commit} in isolated scratch dir"
    checkout_scratch_commit "$target_commit" "$build_src"
  fi

  if [ ! -f "${build_src}/build.zig" ]; then
    log_info "FATAL: build.zig missing in emulator source (${build_src})"
    return 1
  fi

  local zig_bin="${RA8_ZIG:-zig}"
  local -a flag_arr=()
  # shellcheck disable=SC2206  # intentional word split of space-delimited build flags
  flag_arr=($build_flags)

  log_info "building ra8_emulator (${target_commit:0:12}, ${build_flags})..."
  (cd "$build_src" && "$zig_bin" build "${flag_arr[@]}" --prefix "$stage_prefix") >&2

  built_bin="${stage_prefix}/bin/ra8_emulator"
  if [ ! -x "$built_bin" ]; then
    log_info "FATAL: expected built emulator missing or not executable: ${built_bin}"
    return 1
  fi

  mkdir -p "$(dirname -- "$dest_bin")"
  local dest_tmp=""
  dest_tmp="$(mktemp "${dest_bin}.tmp.XXXXXX")"
  if ! cp -f "$built_bin" "$dest_tmp" || ! chmod 0755 "$dest_tmp" || ! mv -f "$dest_tmp" "$dest_bin"; then
    rm -f "$dest_tmp"
    return 1
  fi
}

run_selftest() {
  "${SCRIPT_DIR}/ra8_emu_hil.sh" --help >/dev/null
  local srv_port="" repo_dir="" commit1="" commit2=""
  local fake_bin_dir="" zig_count_file="" cfg_file="" out_dir=""
  _ra8_selftest_tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ra8_emu_selftest.XXXXXX")"
  _ra8_selftest_srv_pid=""
  local tmp_dir="$_ra8_selftest_tmp_dir"
  # shellcheck disable=SC2329  # invoked via EXIT/RETURN trap
  cleanup_selftest() {
    if [ -n "${_ra8_selftest_srv_pid:-}" ]; then
      kill "$_ra8_selftest_srv_pid" 2>/dev/null || true
      wait "$_ra8_selftest_srv_pid" 2>/dev/null || true
      _ra8_selftest_srv_pid=""
    fi
    if [ -n "${_ra8_selftest_tmp_dir:-}" ]; then
      rm -rf "$_ra8_selftest_tmp_dir"
      _ra8_selftest_tmp_dir=""
    fi
  }
  trap cleanup_selftest EXIT RETURN

  # 1. Mock git emulator repository with 2 distinct commits.
  repo_dir="${tmp_dir}/mock-emu-repo"
  mkdir -p "$repo_dir"
  git -C "$repo_dir" init -q
  git -C "$repo_dir" config user.name "Selftest"
  git -C "$repo_dir" config user.email "selftest@example.com"
  printf '// v1\n' >"${repo_dir}/build.zig"
  git -C "$repo_dir" add build.zig
  git -C "$repo_dir" commit -q -m "v1"
  commit1="$(git -C "$repo_dir" rev-parse HEAD)"
  printf '// v2\n' >"${repo_dir}/build.zig"
  git -C "$repo_dir" add build.zig
  git -C "$repo_dir" commit -q -m "v2"
  commit2="$(git -C "$repo_dir" rev-parse HEAD)"

  # 2. Fake zig compiler counting invocations and emitting commit-tagged script.
  fake_bin_dir="${tmp_dir}/bin"
  zig_count_file="${tmp_dir}/zig_calls"
  mkdir -p "$fake_bin_dir"
  : >"$zig_count_file"
  cat >"${fake_bin_dir}/zig" <<EOF
#!/bin/bash
if [ "\${1:-}" = "version" ]; then
  echo "0.17.0"
  exit 0
fi
if [ "\${1:-}" = "build" ]; then
  echo "1" >>"${zig_count_file}"
  prefix=""
  while [ "\$#" -gt 0 ]; do
    if [ "\$1" = "--prefix" ]; then
      prefix="\$2"
      shift 2
      continue
    fi
    shift
  done
  mkdir -p "\${prefix}/bin"
  ver="\$(head -n 1 build.zig)"
  printf '#!/bin/sh\necho "fake-emu %s"\n' "\$ver" >"\${prefix}/bin/ra8_emulator"
  chmod +x "\${prefix}/bin/ra8_emulator"
  exit 0
fi
exit 1
EOF
  chmod +x "${fake_bin_dir}/zig"

  # 3. Local mock /emu-cache/ + /health HTTP server.
  local store_dir="${tmp_dir}/store" port_file="${tmp_dir}/port"
  mkdir -p "$store_dir/emu-cache"
  python3 - "$store_dir" "$port_file" <<'PY' >/dev/null 2>&1 &
import http.server
import os
import sys
from pathlib import Path

store = Path(sys.argv[1])
port_file = Path(sys.argv[2])

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass
    def do_GET(self):
        if self.path == "/health":
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"ok\n")
            return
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
        self.send_response(201)
        self.end_headers()

srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
port_file.write_text(str(srv.server_address[1]))
srv.serve_forever()
PY
  _ra8_selftest_srv_pid=$!

  local tries=0
  while [ ! -s "$port_file" ] && [ "$tries" -lt 100 ]; do
    sleep 0.05
    tries=$((tries + 1))
  done
  srv_port="$(cat "$port_file")"
  local cache_url="http://127.0.0.1:${srv_port}"

  cfg_file="${tmp_dir}/ci-config.json"
  python3 - "$ROOT/ci/ci-config.json" "$cfg_file" "$commit1" "$cache_url" <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path(sys.argv[1]).read_text())
data["emulator"]["commit"] = sys.argv[3]
data["emulator"]["force_recompile"] = False
data["emulator"]["cache_url"] = sys.argv[4]
Path(sys.argv[2]).write_text(json.dumps(data, indent=2))
PY

  out_dir="${tmp_dir}/out"
  local common_env=(
    "PATH=${fake_bin_dir}:${PATH}"
    "RA8_ZIG=${fake_bin_dir}/zig"
    "RA8_EMULATOR_REPO_URL=${repo_dir}"
    "RA8_EMULATOR_DIR="
  )

  # Test A: cache miss -> compiles once and uploads .bin + .sha256.
  local emu_a
  emu_a="$(env "${common_env[@]}" "$0" --config "$cfg_file" --out-dir "${out_dir}/a")"
  [ "$("$emu_a")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 1 ]

  local key1
  key1="$(env "${common_env[@]}" "$0" --config "$cfg_file" --print-key)"
  [ -f "${store_dir}/emu-cache/${key1}.bin" ]
  [ -f "${store_dir}/emu-cache/${key1}.sha256" ]

  # Test B: cache hit -> zero zig compile calls.
  local emu_b
  emu_b="$(env "${common_env[@]}" "$0" --config "$cfg_file" --out-dir "${out_dir}/b")"
  [ "$("$emu_b")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 1 ]

  # Test C: corrupted cached .bin -> SHA-256 mismatch triggers rebuild & re-upload.
  printf 'CORRUPT' >"${store_dir}/emu-cache/${key1}.bin"
  local emu_c
  emu_c="$(env "${common_env[@]}" "$0" --config "$cfg_file" --out-dir "${out_dir}/c")"
  [ "$("$emu_c")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 2 ]

  # Test D: force_recompile=1 bypasses cache hit.
  local emu_d
  emu_d="$(env "${common_env[@]}" RA8_EMULATOR_FORCE_RECOMPILE=1 "$0" --config "$cfg_file" --out-dir "${out_dir}/d")"
  [ "$("$emu_d")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 3 ]

  # Test E: custom commit override resolves v2 cleanly with distinct key.
  local emu_e key2
  emu_e="$(env "${common_env[@]}" RA8_EMULATOR_COMMIT="$commit2" "$0" --config "$cfg_file" --out-dir "${out_dir}/e")"
  key2="$(env "${common_env[@]}" RA8_EMULATOR_COMMIT="$commit2" "$0" --config "$cfg_file" --print-key)"
  [ "$key1" != "$key2" ]
  [ "$("$emu_e")" = "fake-emu // v2" ]
  [ "$(wc -l <"$zig_count_file")" -eq 4 ]

  # Test E2: persisted dispatch override.json applies when env vars are stripped.
  local ov_xdg="${tmp_dir}/xdg_ov"
  env "${common_env[@]}" XDG_CACHE_HOME="$ov_xdg" \
    RA8_EMULATOR_COMMIT="$commit2" RA8_EMULATOR_FORCE_RECOMPILE=true \
    "$0" --write-override
  local emu_ov
  emu_ov="$(env "${common_env[@]}" XDG_CACHE_HOME="$ov_xdg" "$0" --config "$cfg_file" --out-dir "${out_dir}/ov")"
  [ "$("$emu_ov")" = "fake-emu // v2" ]
  [ "$(wc -l <"$zig_count_file")" -eq 5 ]
  env "${common_env[@]}" XDG_CACHE_HOME="$ov_xdg" "$0" --clear-override
  [ ! -f "${ov_xdg}/ra8-emulator/override.json" ]

  # Test F: unreachable cache server degrades gracefully to local source build.
  local emu_f
  emu_f="$(env "${common_env[@]}" RA8_EMULATOR_CACHE_URL="http://127.0.0.1:1" "$0" --config "$cfg_file" --out-dir "${out_dir}/f")"
  [ "$("$emu_f")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 6 ]

  # Test G: pre-populated local dest_bin short-circuits even when cache server is unreachable.
  local emu_g
  emu_g="$(env "${common_env[@]}" RA8_EMULATOR_CACHE_URL="http://127.0.0.1:1" "$0" --config "$cfg_file" --out-dir "${out_dir}/f")"
  [ "$emu_g" = "$emu_f" ]
  [ "$("$emu_g")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 6 ]

  # Test H: force_recompile=1 bypasses pre-populated local dest_bin and rebuilds.
  local emu_h
  emu_h="$(env "${common_env[@]}" RA8_EMULATOR_CACHE_URL="http://127.0.0.1:1" RA8_EMULATOR_FORCE_RECOMPILE=1 "$0" --config "$cfg_file" --out-dir "${out_dir}/f")"
  [ "$("$emu_h")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 7 ]

  # Test I: CRLF single-column .sha256 sidecar still yields a cache hit (0 rebuilds).
  local crlf_sha
  crlf_sha="$(awk 'NR==1 {print $1}' "${store_dir}/emu-cache/${key1}.sha256")"
  printf '%s\r\n' "$crlf_sha" >"${store_dir}/emu-cache/${key1}.sha256"
  local emu_i
  emu_i="$(env "${common_env[@]}" "$0" --config "$cfg_file" --out-dir "${out_dir}/i")"
  [ "$("$emu_i")" = "fake-emu // v1" ]
  [ "$(wc -l <"$zig_count_file")" -eq 7 ]

  # Test J: CLI --commit before --write-override persists the CLI override.
  local ov_cli_xdg="${tmp_dir}/xdg_ov_cli"
  env "${common_env[@]}" XDG_CACHE_HOME="$ov_cli_xdg" "$0" --commit "$commit2" --write-override
  local emu_j
  emu_j="$(env "${common_env[@]}" XDG_CACHE_HOME="$ov_cli_xdg" "$0" --config "$cfg_file" --out-dir "${out_dir}/j")"
  [ "$("$emu_j")" = "fake-emu // v2" ]
  env "${common_env[@]}" XDG_CACHE_HOME="$ov_cli_xdg" "$0" --clear-override

  echo "resolve_emulator.sh --selftest: PASS (miss+upload, hit, local hit, checksum mismatch, force_recompile, commit override, crlf sidecar, offline degrade)"
}

cfg_path="${ROOT}/ci/ci-config.json"
cli_commit="${RA8_EMULATOR_COMMIT:-}"
cli_force="${RA8_EMULATOR_FORCE_RECOMPILE:-}"
cli_cache_url="${RA8_EMULATOR_CACHE_URL:-}"
out_dir="${RA8_EMULATOR_CACHE_DIR:-${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/ra8-emulator}"
build_flags="${RA8_EMULATOR_BUILD_FLAGS:--Doptimize=ReleaseFast -Dcpu=baseline}"
print_key=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --selftest)
      run_selftest
      exit 0
      ;;
    --config)
      require_arg "$1" "${2:-}"
      cfg_path="$2"
      shift 2
      ;;
    --commit)
      require_arg "$1" "${2:-}"
      cli_commit="$2"
      shift 2
      ;;
    --force-recompile)
      require_arg "$1" "${2:-}"
      cli_force="$2"
      shift 2
      ;;
    --cache-url)
      require_arg "$1" "${2:-}"
      cli_cache_url="$2"
      shift 2
      ;;
    --out-dir)
      require_arg "$1" "${2:-}"
      out_dir="$2"
      shift 2
      ;;
    --print-key)
      print_key=1
      shift
      ;;
    --write-override)
      local_ov="${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/ra8-emulator/override.json"
      "${SCRIPT_DIR}/ra8_emu_hil.sh" override-write --out "$local_ov" \
        --commit "${cli_commit:-}" --force-recompile "${cli_force:-}"
      exit 0
      ;;
    --clear-override)
      rm -f "${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/ra8-emulator/override.json"
      exit 0
      ;;
    *)
      printf 'resolve_emulator.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

# Activate zig if not already on PATH.
if [ -z "${RA8_ZIG:-}" ] && ! command -v zig >/dev/null 2>&1; then
  # shellcheck source=scripts/builders/find_tools.sh
  . "${ROOT}/scripts/builders/find_tools.sh"
  ra8_find_zig_activate
fi

override_file="${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/ra8-emulator/override.json"
if [ -f "$override_file" ]; then
  if [ -z "$cli_commit" ]; then
    cli_commit="$("${SCRIPT_DIR}/ra8_emu_hil.sh" override-get --file "$override_file" --field commit)"
  fi
  if [ -z "$cli_force" ]; then
    cli_force="$("${SCRIPT_DIR}/ra8_emu_hil.sh" override-get --file "$override_file" --field force_recompile)"
  fi
fi

resolver_args=(--config "$cfg_path" --repo-root "$ROOT" resolve-emulator)
[ -n "$cli_commit" ] && resolver_args+=(--commit "$cli_commit")
[ -n "$cli_force" ] && resolver_args+=(--force-recompile "$cli_force")
[ -n "$cli_cache_url" ] && resolver_args+=(--cache-url "$cli_cache_url")

resolved_json="$(python3 "${ROOT}/ci/validate_ci_config.py" "${resolver_args[@]}")"
target_commit="$("${SCRIPT_DIR}/ra8_emu_hil.sh" json-field --json "$resolved_json" --field commit)"
custom_commit="$("${SCRIPT_DIR}/ra8_emu_hil.sh" json-field --json "$resolved_json" --field custom_commit)"
force_recompile="$("${SCRIPT_DIR}/ra8_emu_hil.sh" json-field --json "$resolved_json" --field force_recompile)"
configured_cache_url="$("${SCRIPT_DIR}/ra8_emu_hil.sh" json-field --json "$resolved_json" --field cache_url)"

cache_key="$(compute_cache_key "$target_commit" "$build_flags")"
if [ "$print_key" -eq 1 ]; then
  printf '%s\n' "$cache_key"
  exit 0
fi

dest_bin="${out_dir%/}/${cache_key}/ra8_emulator"

if [ "$force_recompile" != "true" ] && [ -x "$dest_bin" ]; then
  log_info "local cache HIT ${cache_key} -> ${dest_bin}"
  printf '%s\n' "$dest_bin"
  exit 0
fi

active_cache_url="$(discover_cache_url "$configured_cache_url")"

if [ "$force_recompile" != "true" ] && [ -n "$active_cache_url" ]; then
  if try_cache_hit "$active_cache_url" "$cache_key" "$dest_bin"; then
    log_info "cache HIT ${cache_key} -> ${dest_bin}"
    printf '%s\n' "$dest_bin"
    exit 0
  fi
  log_info "cache MISS ${cache_key}"
elif [ "$force_recompile" = "true" ]; then
  log_info "force_recompile enabled; skipping cache lookup for ${cache_key}"
fi

build_from_source "$target_commit" "$custom_commit" "$build_flags" "$dest_bin"
if [ -n "$active_cache_url" ]; then
  upload_to_cache "$active_cache_url" "$cache_key" "$dest_bin"
fi
printf '%s\n' "$dest_bin"
