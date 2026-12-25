#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: check_non_utf8_parity.sh <zig-executable>" >&2
  exit 2
fi

fixture_dir="$(mktemp -d "${TMPDIR:-/tmp}/firmware-pipeline-non-utf8.XXXXXX")"
trap 'rm -rf -- "$fixture_dir"' EXIT
fixture_path="${fixture_dir}/firmware-"$'\xff'".bin"
printf 'hello' >"$fixture_path"

expected=$'bytes=5\nzero=0\nerased=0\nfnv1a64=a430d84680aabd0b\nzig_xor8=62\nzig_stage=5a'
zig_output="$($1 "$fixture_path")"

if [[ "$zig_output" != "$expected" ]]; then
  echo "Zig main output mismatch for non-UTF-8 input path: got [$zig_output]" >&2
  exit 1
fi
