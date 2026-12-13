# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# The emulator is bsikar/ra8-emulator, pinned at tools/ra8_emulator. It builds
# with Zig (`zig build`) and exposes a browser-based Angular workbench in
# `tools/ra8_emulator/src/interfaces/gui/` backed by `ra8_emulator serve`.

set working-directory := ".."

# Show emulator help menu
default:
    @echo "EMULATOR - ra8-emulator (tools/ra8_emulator submodule)"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just apps::emulator::run <app>         Build an app and run it on the emulator (headless)"
    @echo "  just apps::emulator::smoke_ra8p1       Build and run RA8P1 NPU + MVE smoke suite (--part ra8p1)"
    @echo "  just apps::emulator::serve [app]       Start ra8_emulator serve for the Angular workbench"
    @echo "  just apps::emulator::profile <app>     Profile an app and write folded stacks"
    @echo "  just apps::emulator::list              List all apps capable of being emulated"
    @echo "  just apps::emulator::search <keyword>  Search emulatable apps by keyword"
    @echo ""
    @echo "Every other ra8_emulator flag (SD cards, frame dumps, tracing, consoles,"
    @echo "instruction budgets) is available directly:"
    @echo "  tools/ra8_emulator/zig-out/bin/ra8_emulator --help"
    @echo ""

# Build the ra8_emulator binary
build_emu:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -f tools/ra8_emulator/build.zig ]; then
        echo "tools/ra8_emulator is a submodule (bsikar/ra8-emulator) and is not checked out." >&2
        echo "Run 'git submodule update --init tools/ra8_emulator' and retry." >&2
        exit 1
    fi
    (cd tools/ra8_emulator && zig build -Doptimize=ReleaseFast)

# List all emulatable apps
list:
    "{{ just_executable() }}" apps::example::list

# Search emulatable apps
search keyword="":
    "{{ just_executable() }}" apps::example::search "{{ keyword }}"

# Build an app and run it on the emulator (headless; workbench server is apps::emulator::serve)
run app="ereader_ui" build_type="RelWithDebInfo":
    #!/usr/bin/env bash
    set -euo pipefail
    "{{ just_executable() }}" apps::emulator::build_emu
    app_name="$(python3 scripts/dev/ra8_apps.py name "{{ app }}")"

    resolve_emu_elf() {
        local app_dir="$1" name="$2"
        if [ -f "zig-out/arm/${name}.elf" ]; then
            printf '%s\n' "zig-out/arm/${name}.elf"
        else
            printf '%s\n' "${app_dir}/build/${name}.elf"
        fi
    }
    if [ "$app_name" = "ra8d2-ereader" ]; then
        dir="apps/board/stand_alone/ereader"
        "{{ just_executable() }}" apps::build ra8d2-ereader "{{ build_type }}"
        elf="$(resolve_emu_elf "$dir" "ra8d2-ereader")"
        extra_args=()
        [ -f "${elf%.elf}_ns.elf" ] && extra_args+=(--ns "${elf%.elf}_ns.elf")
        [ -f "${elf%.elf}_cpu1.elf" ] && extra_args+=(--cpu1 "${elf%.elf}_cpu1.elf")
        tools/ra8_emulator/zig-out/bin/ra8_emulator "$elf" ${extra_args[@]+"${extra_args[@]}"}
    elif [ "$app_name" = "dualcore_mailbox" ]; then
        dir="$(python3 scripts/dev/ra8_apps.py dir dualcore_mailbox)"
        "{{ just_executable() }}" apps::build dualcore_mailbox Debug
        tools/ra8_emulator/zig-out/bin/ra8_emulator "$dir/build/dualcore_mailbox.elf"
    elif [ "$app_name" = "tz_threadx_demo" ]; then
        dir="$(python3 scripts/dev/ra8_apps.py dir tz_threadx_demo)"
        "{{ just_executable() }}" apps::build tz_threadx_demo Debug
        tools/ra8_emulator/zig-out/bin/ra8_emulator "$dir/build/tz_threadx_demo.elf" --ns "$dir/build/tz_threadx_demo_ns.elf"
    else
        dir="$(python3 scripts/dev/ra8_apps.py dir "{{ app }}")"
        "{{ just_executable() }}" apps::build "{{ app }}" "{{ build_type }}"
        tools/ra8_emulator/zig-out/bin/ra8_emulator "$dir/build/$app_name.elf"
    fi

# Start ra8_emulator serve for the Angular workbench (tools/ra8_emulator/src/interfaces/gui/)
serve app="" listen="tcp:127.0.0.1:4567":
    #!/usr/bin/env bash
    set -euo pipefail
    "{{ just_executable() }}" apps::emulator::build_emu
    extra=()
    if [ -n "{{ app }}" ]; then
        app_dir="$(python3 scripts/dev/ra8_apps.py dir "{{ app }}")"
        app_name="$(python3 scripts/dev/ra8_apps.py name "{{ app }}")"
        "{{ just_executable() }}" apps::build "{{ app }}"
        extra=("$app_dir/build/$app_name.elf")
    fi
    echo "Angular workbench: (cd tools/ra8_emulator/src/interfaces/gui && npm ci && npm start)"
    echo "Connect to:        {{ listen }}"
    tools/ra8_emulator/zig-out/bin/ra8_emulator serve --listen "{{ listen }}" ${extra[@]+"${extra[@]}"}

# Profile an app and write folded stacks (pipe build/<app>.folded into flamegraph.pl)
profile app="ereader_ui":
    #!/usr/bin/env bash
    set -euo pipefail
    "{{ just_executable() }}" apps::emulator::build_emu
    "{{ just_executable() }}" apps::build "{{ app }}"
    app_dir="$(python3 scripts/dev/ra8_apps.py dir "{{ app }}")"
    app_name="$(python3 scripts/dev/ra8_apps.py name "{{ app }}")"
    mkdir -p build
    tools/ra8_emulator/zig-out/bin/ra8_emulator "$app_dir/build/$app_name.elf" --profile --profile-folded "build/$app_name.folded"
    echo "folded profile: build/$app_name.folded"

# Build and run the RA8P1 Ethos-U55 + Helium/MVE smoke suite under --part ra8p1
smoke_ra8p1:
    /bin/bash -p scripts/emu/smoke.sh --target ra8p1
