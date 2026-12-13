# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#

set working-directory := ".."

mod shared 'shared.just'
mod host 'host.just'
mod board 'board.just'
mod test 'app_test.just'
mod emulator 'emu.just'
mod hardware 'hw.just'
mod filter 'filter.just'
mod example 'example.just'

# Show apps help menu and category overview
default:
    @echo "APP - Firmware Applications and Examples"
    @echo ""
    @echo "SUBMODULES:"
    @echo "  just apps::shared            App-level shared libraries (portable)"
    @echo "  just apps::host              Standalone desktop applications"
    @echo "  just apps::board             On-target standalone board applications"
    @echo "  just apps::test              Host application unit & integration tests"
    @echo "  just apps::emulator          run apps on the ra8-emulator"
    @echo "  just apps::hardware          Local bench hardware flash and debug"
    @echo "  just apps::filter            Pre-configured firmware application queues"
    @echo "  just apps::example           Firmware examples and reference code"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just apps::build <app>       Build one firmware application"
    @echo "  just apps::clean             Remove all build output directories"
    @echo "  just apps::compile_commands  Regenerate compile_commands.json database"
    @echo ""

# Build a single firmware application
build app="" build_type="RelWithDebInfo":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{ app }}" ]; then
        echo "Error: Please specify a firmware application to build."
        echo ""
        python3 scripts/dev/ra8_apps.py list --all
        exit 1
    fi
    if [ "{{ app }}" = "all" ]; then
        echo "Error: 'just apps::build all' has moved. Use 'just apps::example::build all' or 'just build_all'."
        exit 1
    fi
    activate_zig_arm() {
        if [ -z "${RA8_ZIG:-}" ] || ! command -v "${RA8_ZIG}" >/dev/null 2>&1 || ! command -v arm-none-eabi-gcc >/dev/null 2>&1; then
            # shellcheck source=scripts/builders/find_tools.sh
            . scripts/builders/find_tools.sh
            ra8_find_tools_activate
        fi
    }
    copy_zig_arm_artifacts() {
        local src_dir="$1" dst_dir="$2" name="$3"
        mkdir -p "$dst_dir"
        for ext in elf hex bin map; do
            if [ -f "$src_dir/${name}.${ext}" ]; then
                cp -f "$src_dir/${name}.${ext}" "$dst_dir/${name}.${ext}"
            fi
            if [ -f "$src_dir/${name}_ns.${ext}" ]; then
                cp -f "$src_dir/${name}_ns.${ext}" "$dst_dir/${name}_ns.${ext}"
            fi
            if [ -f "$src_dir/${name}_cpu1.${ext}" ]; then
                cp -f "$src_dir/${name}_cpu1.${ext}" "$dst_dir/${name}_cpu1.${ext}"
            fi
        done
        for extra in "${name}_secure.hex" "${name}_cmse_import.o"; do
            if [ -f "$src_dir/$extra" ]; then
                cp -f "$src_dir/$extra" "$dst_dir/$extra"
            fi
        done
    }
    lookup_zig_cross_app() {
        python3 - "$1" <<'PY_ZIG_APP'
    import pathlib, re, sys

    wanted = sys.argv[1].strip()
    if "@" in wanted:
        raise SystemExit(1)
    short = wanted.replace("/", "::").split("::")[-1]
    root = pathlib.Path("tests/zig_build_graph")
    pat = re.compile(r'^\s*\.name\s*=\s*"([^"]+)",\s*\n\s*\.dir\s*=\s*"([^"]+)",', re.M)
    for fname in ("app_table.zig", "app_table_m85_txm.zig", "app_table_tail.zig"):
        p = root / fname
        if not p.is_file():
            continue
        for m in pat.finditer(p.read_text(encoding="utf-8")):
            name, rel_dir = m.group(1), m.group(2)
            if name == short:
                print(f"{name}\t{rel_dir}")
                raise SystemExit(0)
    raise SystemExit(1)
    PY_ZIG_APP
    }
    # Check whether the selector resolves to an app owned by the root Zig graph.
    if [[ "{{ app }}" != *"@"* ]]; then
        if zig_entry="$(lookup_zig_cross_app "{{ app }}" 2>/dev/null)"; then
            app_name="${zig_entry%%$'\t'*}"
            app_dir="${zig_entry#*$'\t'}"
            build_dir="${app_dir}/build"
            activate_zig_arm
            zig_prefix="${build_dir}/.zig-out"
            "${RA8_ZIG:-zig}" build arm -Dapp="$app_name" -Dbuild-type="{{ build_type }}" --prefix "$zig_prefix"
            copy_zig_arm_artifacts "$zig_prefix/arm" "$build_dir" "$app_name"
            exit 0
        fi
    fi
    app_dir="$(python3 scripts/dev/ra8_apps.py dir "{{ app }}")"
    toolchain="$(python3 scripts/dev/ra8_apps.py toolchain "{{ app }}")"
    build_dir="$(python3 scripts/dev/ra8_apps.py build-dir "{{ app }}")"
    cmake_args=()
    while IFS= read -r -d '' argument; do
        cmake_args+=("$argument")
    done < <(python3 scripts/dev/ra8_apps.py cmake-args "{{ app }}")
    if [ "$toolchain" = "zig-rust" ]; then
        app_name="$(python3 scripts/dev/ra8_apps.py name "{{ app }}")"
        if ! command -v cargo >/dev/null 2>&1 && [ -x "${HOME:-}/.cargo/bin/cargo" ]; then
            export PATH="${HOME}/.cargo/bin:${PATH}"
        fi
        activate_zig_arm
        zig_prefix="${build_dir}/.zig-out"
        "${RA8_ZIG:-zig}" build rust-arm -Dapp="$app_name" -Dbuild-type="{{ build_type }}" --prefix "$zig_prefix"
        copy_zig_arm_artifacts "$zig_prefix/arm" "$build_dir" "$app_name"
        exit 0
    fi
    # CMake caches absolute source paths; discard only an incompatible cache
    # when switching between native macOS and the /workspace devcontainer.
    # shellcheck source=scripts/builders/select_host_compiler.sh
    . scripts/builders/select_host_compiler.sh
    ra8_cmake_reset_if_incompatible "$build_dir" "$app_dir"
    mkdir -p "$build_dir"
    unset RA8_C6_WIFI_SSID RA8_C6_WIFI_PSK
    cmake -S "$app_dir" -B "$build_dir" \
      -DCMAKE_TOOLCHAIN_FILE="$PWD/$toolchain" \
      -DCMAKE_BUILD_TYPE="{{ build_type }}" \
      -U 'RA8_C6_WIFI_*' \
      -DCMAKE_EXPORT_COMPILE_COMMANDS=ON ${cmake_args[@]+"${cmake_args[@]}"}
    cmake --build "$build_dir"
    if [ -d "$build_dir/zig" ] && { [ ! -f "$build_dir/compile_commands.json" ] || [ "$(tr -d "[:space:]" < "$build_dir/compile_commands.json")" = "[]" ]; }; then
        rm -f "$build_dir/compile_commands.json"
        app_name="$(python3 scripts/dev/ra8_apps.py name "{{ app }}")"
        python3 scripts/checks/check_freestanding_runtime.py --check-scripts \
          --elf "$build_dir/${app_name}.elf" --map "$build_dir/${app_name}.map" --app-name "$app_name"
    else
        python3 scripts/checks/check_freestanding_runtime.py --scan-dir "$build_dir"
    fi

# Remove all build output directories
clean:
    #!/usr/bin/env python3
    import os, shutil, glob
    print("Cleaning all build directories...")
    for p in glob.glob("apps/**/build", recursive=True) + glob.glob("apps/**/build-*", recursive=True) + glob.glob("examples/**/build", recursive=True) + glob.glob("examples/**/build-*", recursive=True):
        if os.path.isdir(p) and not p.startswith(".git/"):
            print(f"  rm -rf {p}")
            shutil.rmtree(p, ignore_errors=True)

# Regenerate the repository-root compile_commands.json across all apps
compile_commands:
    "${RA8_ZIG:-zig}" build compile-db
    cp zig-out/analysis/compile_commands.json compile_commands.json
