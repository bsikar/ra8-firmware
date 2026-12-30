# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""The tools this server exposes, and the JSON schema that advertises them.

One function per tool, plus the :data:`TOOLS` table mapping the advertised
name to its schema and handler.  Implementation and schema live in the same
file on purpose: a tool whose schema drifts from its handler is invisible to
the server -- the client is told about a parameter nothing reads, or a
parameter the handler requires is never sent -- and nothing else in the
protocol layer can detect that.
"""

from __future__ import annotations

import subprocess
from typing import Any

from mcp_util import (
    REPO_ROOT,
    discover_apps,
    read_text,
    require_app,
    run_command,
    which,
)

# MCP clients commonly start from a GUI with a reduced PATH. Enter Just through
# the repository resolver, and use the platform shell's absolute path so the
# resolver remains reachable even when PATH contains no command directories.
_JUST_LAUNCHER = ("/bin/bash", "-p", "scripts/dev/run_just.sh")


def _just_argv(*args: str) -> list[str]:
    """Return a Just command routed through the repository-owned resolver."""
    return [*_JUST_LAUNCHER, *args]


# ---------------------------------------------------------------------------
# Tool implementations -- each returns plain text shown to the assistant
# ---------------------------------------------------------------------------
def tool_list_apps(args: dict[str, Any]) -> str:
    """List discovered firmware apps, optionally filtered by a substring."""
    needle = str(args.get("filter", "")).lower()
    apps = discover_apps()
    rows = []
    for app in apps:
        app_identifier = app["id"]
        hay = f"{app_identifier} {app['group']} {app['description']}".lower()
        if needle and needle not in hay:
            continue
        rows.append(f"  {app['group']:<28} {app_identifier:<60} {app['description']}")
    header = f"{len(rows)} firmware app(s)" + (f" matching '{needle}'" if needle else "")
    body = "\n".join(rows) if rows else "  (none matched)"
    return (
        f"{header}\n"
        "  build: just apps::build <app> | flash: just apps::hardware::flash <app> | "
        "emulate: just apps::emulator::only <app>\n\n"
        f"{'  TIER/GROUP':<30} {'APP IDENTIFIER':<60} DESCRIPTION\n{body}\n"
    )


def tool_app_info(args: dict[str, Any]) -> str:
    """Show details for one firmware app: location, description, boot files, README."""
    name = str(args.get("app", "")).strip()
    app = require_app(name)
    app_dir = REPO_ROOT / app["dir"]
    boot_files = [
        f
        for f in (
            "src/main.zig",
            "src/cpu1_main.zig",
            "src/ns_main.zig",
            "src/vector_table.zig",
            "src/system_init.zig",
            "src/secure_exception.zig",
            "src/trustzone_init.zig",
            "src/main.c",
            "src/cpu1_main.c",
            "src/ns_main.c",
            "src/vector_table.c",
            "src/system_init.c",
            "src/secure_exception.c",
            "src/trustzone_init.c",
            "inc/trustzone_init.h",
            "linker_script.ld",
            "linker_script_cpu1.ld",
            "payload.ld",
            "app.zon",
            "verify.zon",
            "README.md",
        )
        if (app_dir / f).is_file()
    ]
    out = [
        f"app:         {app['id']}",
        f"group/tier:  {app['group']}",
        f"directory:   {app['dir']}",
        f"description: {app['description'] or '(none)'}",
        f"files:       {', '.join(boot_files)}",
        "",
        "build:    just apps::build " + app["id"],
        "flash:    just apps::hardware::flash " + app["id"] + "   (local J-Link)",
        "emulate:  just apps::emulator::only "
        + app["name"]
        + "     (bsikar/ra8-emulator)",
    ]
    readme = app_dir / "README.md"
    if readme.is_file():
        out += ["", "--- README.md (first 60 lines) ---", read_text(readme, 60)]
    return "\n".join(out)


def tool_search_code(args: dict[str, Any]) -> str:
    """Search first-party source with ripgrep (falls back to grep -r)."""
    pattern = str(args.get("pattern", "")).strip()
    if not pattern:
        msg = "pattern is required"
        raise ValueError(msg)
    glob = str(args.get("glob", "")).strip()
    max_results = int(args.get("max_results", 80))
    roots = [
        d
        for d in ("libs", "examples", "tests", "coprocessor", "just", "scripts", "tools", "docs")
        if (REPO_ROOT / d).is_dir()
    ]
    if which("rg"):
        argv = [
            "rg",
            "--line-number",
            "--no-heading",
            "--max-count",
            "5",
            "-g",
            "!third_party",
            "-g",
            "!build",
        ]
        if glob:
            argv += ["-g", glob]
        argv += ["--", pattern, *roots]
    else:
        argv = [
            "grep",
            "-rnI",
            "--exclude-dir=third_party",
            "--exclude-dir=build",
            "-e",
            pattern,
            "--",
            *roots,
        ]
    result = run_command(argv, timeout=30)
    lines = result.splitlines()
    if len(lines) > max_results + 3:
        lines = [*lines[: max_results + 3], f"[... capped at {max_results} hits ...]"]
    return "\n".join(lines)


def tool_repo_overview(_args: dict[str, Any]) -> str:
    """Summarise the target hardware, key commands, and repo layout."""
    apps = discover_apps()
    return (
        "ra8-firmware -- bare-metal RA8D2 firmware (hand-written HAL, Zig + "
        "arm-none-eabi-gcc).\n\n"
        "TARGET: Renesas R7KA8D2KFLCAC -- Cortex-M85 @ 1 GHz (+ Helium) primary, "
        "Cortex-M33 @ 250 MHz secondary; 1 MB MRAM, 2 MB SRAM (ECC); EK-RA8D2 board.\n\n"
        f"APPS: {len(apps)} firmware apps under examples/. "
        "Use list_apps / app_info.\n\n"
        "COMMON WORKFLOWS (also exposed as tools):\n"
        "  just apps::build <app>              cross-compile one app\n"
        "  just apps::hardware::flash <app>    build + flash via local J-Link\n"
        "  just apps::emulator::only <app>     run the real .elf on ra8_emulator\n"
        "AUTHORITATIVE DOCS are exposed as MCP resources (CLAUDE.md, STYLE_GUIDE, "
        "RING_AND_WORLD, CONTRIBUTING, the HUM chapter map, the app catalogue)."
    )


def tool_hum_lookup(args: dict[str, Any]) -> str:
    """Look up Hardware User's Manual chapter page ranges from the chapter map."""
    query = str(args.get("query", "")).strip().lower()
    chapter_map = REPO_ROOT / "docs" / "reference" / "CHAPTER_MAP.md"
    if not chapter_map.is_file():
        return "docs/reference/CHAPTER_MAP.md not found in this tree."
    lines = read_text(chapter_map).splitlines()
    if not query:
        return read_text(chapter_map, 60)
    hits = [ln for ln in lines if query in ln.lower()]
    if not hits:
        return f"No chapter-map entry matched '{query}'."
    return f"CHAPTER_MAP.md entries matching '{query}':\n" + "\n".join(hits[:40])


def tool_build_app(args: dict[str, Any]) -> str:
    """Cross-compile one firmware app via Just and return the log tail."""
    app = require_app(str(args.get("app", "")).strip())
    return run_command(_just_argv("apps::build", app["id"]), timeout=900)


def tool_run_tests(_args: dict[str, Any]) -> str:
    """Compile and run unit tests in the host's supported local environment."""
    return run_command(_just_argv("tests::local::run", "all"), timeout=900)


_JUST_GATES: dict[str, str] = {
    "local": "checks::local",
    "portability": "checks::portability",
    "atlas-parity": "checks::atlas-parity",
    "regen-drift": "checks::regen-drift",
    "ci-scripts": "tests::ci_scripts",
}

_RA8_CI_GATES: dict[str, str] = {
    "format-check": "format-check",
    "ascii": "ascii",
    "version": "since",
    "inclusive": "inclusive-terminology-commits",
}


def tool_quality_gate(args: dict[str, Any]) -> str:
    """Run one named local check (`just checks::*` / `tests::ci_scripts`) or `ra8-ci` gate."""
    gate = str(args.get("gate", "")).strip()
    just_recipe = _JUST_GATES.get(gate)
    if just_recipe is not None:
        timeout = 900 if gate in ("local", "portability", "regen-drift") else 300
        return run_command(_just_argv(just_recipe), timeout=timeout)
    ci_task = _RA8_CI_GATES.get(gate)
    if ci_task is not None:
        return run_command(["ra8-ci", ci_task], timeout=300)
    valid = sorted([*_JUST_GATES, *_RA8_CI_GATES])
    msg = f"unknown gate '{gate}'. Choose one of: {', '.join(valid)}"
    raise ValueError(msg)


_EIL_BOARD_BY_GROUP: dict[str, str] = {
    "ek_ra8d2": "ek-ra8d2",
    "fpb_ra8e1": "fpb-ra8e1",
    "fpb_ra4t1": "fpb-ra4t1",
    "ra8p1_foundation": "ra8p1",
}


def tool_emu_app(args: dict[str, Any]) -> str:
    """Boot one app's real ``.elf`` on ``ra8_emulator`` -- no hardware.

    Dispatches ``just apps::emulator::only <app> [board]``, which builds the
    app and runs pure-Zig ``ra8_eil`` verification headlessly against the
    pinned ``bsikar/ra8-emulator`` library.
    """
    app = require_app(str(args.get("app", "")).strip())
    board = _EIL_BOARD_BY_GROUP.get(app["group"], "ek-ra8d2")
    if board == "ek-ra8d2":
        return run_command(_just_argv("apps::emulator::only", app["name"]), timeout=900)
    return run_command(_just_argv("apps::emulator::only", app["name"], board), timeout=900)


def _capture(argv: list[str], timeout: int = 20) -> str:
    """Return the stripped stdout of ``argv`` (or a short error marker)."""
    try:
        proc = subprocess.run(  # noqa: S603  # trusted: fixed git/gh argv from internal callers
            argv,
            cwd=str(REPO_ROOT),
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout,
            check=False,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired) as exc:
        return f"[not run: {exc}]"
    return (proc.stdout or "").strip() or "(no output)"


def tool_git_status(args: dict[str, Any]) -> str:
    """Read-only repo state: current branch, working-tree status, recent commits, open PRs."""
    del args  # no arguments
    branch = _capture(["git", "rev-parse", "--abbrev-ref", "HEAD"])
    status = _capture(["git", "status", "--short", "--branch"])
    commits = _capture(["git", "log", "--oneline", "-8"])
    prs = (
        _capture(
            [
                "gh",
                "pr",
                "list",
                "--state",
                "open",
                "--limit",
                "10",
                "--json",
                "number,title,headRefName",
                "--template",
                "{{range .}}#{{.number}} {{.title}} ({{.headRefName}})\n{{end}}",
            ]
        )
        if which("gh")
        else "(gh not on PATH)"
    )
    return (
        f"branch:  {branch}\n\n"
        f"--- working tree ---\n{status}\n\n"
        f"--- recent commits ---\n{commits}\n\n"
        f"--- open PRs ---\n{prs}\n"
    )


def tool_hum_citation(args: dict[str, Any]) -> str:
    """Emit the HUM register-citation skeleton the project requires above every MMIO access."""
    chapter = str(args.get("chapter", "")).strip()
    section = str(args.get("section", "")).strip()
    page = str(args.get("page", "")).strip()
    if not chapter:
        msg = "chapter is required, e.g. '38.2.3' (use hum_lookup to find it)"
        raise ValueError(msg)
    sect = f' "{section}"' if section else ' "<section name>"'
    pg = f" p {page}" if page else " p <NNNN>"
    return (
        f"/* HUM Ch {chapter}{sect}{pg} */\n\n"
        "Place this comment IMMEDIATELY above the register read/write (CLAUDE.md\n"
        "External HUM Citations policy). Fill the section name + page range from\n"
        "docs/reference/CHAPTER_MAP.md (the hum_lookup tool / chapter-map resource).\n"
        "Cite the Hardware User's Manual, never an in-tree file:line."
    )


def tool_flash_app(args: dict[str, Any]) -> str:
    """Build and flash an app to a locally attached EK-RA8D2 (hardware write).

    Gated: with ``confirm`` false (the default) this only previews the exact
    command. Pass ``confirm`` true to actually program the board.
    """
    app = require_app(str(args.get("app", "")).strip())
    argv = _just_argv("apps::hardware::flash", app["id"])
    if not bool(args.get("confirm", False)):
        return (
            "[dry run] hardware write withheld. This would program a locally "
            "attached EK-RA8D2 via J-Link.\n"
            f"Command: just apps::hardware::flash {app['id']}\n"
            "Re-call flash_app with confirm=true to execute."
        )
    return run_command(argv, timeout=300)


# ---------------------------------------------------------------------------
# Tool registry -- name, JSON-Schema input, handler. Descriptions are what the
# assistant reads to decide when to call each tool, so they carry real intent.
# ---------------------------------------------------------------------------
def _schema(props: dict[str, Any], required: list[str] | None = None) -> dict[str, Any]:
    return {"type": "object", "properties": props, "required": required or []}


TOOLS: list[dict[str, Any]] = [
    {
        "name": "list_apps",
        "description": "List discovered RA8D2 firmware apps (name, tier/group, "
        "description). Optional 'filter' substring narrows the list.",
        "inputSchema": _schema(
            {"filter": {"type": "string", "description": "case-insensitive substring filter"}}
        ),
        "handler": tool_list_apps,
    },
    {
        "name": "app_info",
        "description": "Details for one firmware app: directory, description, which "
        "boot files are present, build/flash/emulator commands, README head.",
        "inputSchema": _schema({"app": {"type": "string", "description": "app name"}}, ["app"]),
        "handler": tool_app_info,
    },
    {
        "name": "repo_overview",
        "description": "One-shot orientation: target hardware, app count, the common "
        "build/test/flash/HIL workflows, and where the docs live.",
        "inputSchema": _schema({}),
        "handler": tool_repo_overview,
    },
    {
        "name": "search_code",
        "description": "Search first-party source (libs, examples, tests, coprocessor, "
        "just, scripts, tools, docs) for a regex pattern. Skips third_party and build.",
        "inputSchema": _schema(
            {
                "pattern": {"type": "string", "description": "regex to search for"},
                "glob": {"type": "string", "description": "optional file glob, e.g. *.c"},
                "max_results": {"type": "integer", "description": "hit cap (default 80)"},
            },
            ["pattern"],
        ),
        "handler": tool_search_code,
    },
    {
        "name": "hum_lookup",
        "description": "Look up Hardware User's Manual chapter page ranges from "
        "docs/reference/CHAPTER_MAP.md (useful for register citations).",
        "inputSchema": _schema(
            {"query": {"type": "string", "description": "chapter number or section keyword"}}
        ),
        "handler": tool_hum_lookup,
    },
    {
        "name": "build_app",
        "description": "Cross-compile one firmware app (just apps::build <app>) and return the "
        "build log tail with the real exit status.",
        "inputSchema": _schema({"app": {"type": "string", "description": "app name"}}, ["app"]),
        "handler": tool_build_app,
    },
    {
        "name": "run_tests",
        "description": "Host-compile and run the unit-test suite (just tests::local::run all).",
        "inputSchema": _schema({}),
        "handler": tool_run_tests,
    },
    {
        "name": "quality_gate",
        "description": "Run one named local check (local, portability, atlas-parity, "
        "regen-drift, ci-scripts) or ra8-ci gate (format-check, ascii, version, inclusive).",
        "inputSchema": _schema({"gate": {"type": "string", "description": "gate name"}}, ["gate"]),
        "handler": tool_quality_gate,
    },
    {
        "name": "flash_app",
        "description": "Build and flash an app to a locally attached EK-RA8D2 via "
        "J-Link. HARDWARE WRITE -- previews unless confirm=true.",
        "inputSchema": _schema(
            {
                "app": {"type": "string", "description": "app name"},
                "confirm": {"type": "boolean", "description": "true to actually flash"},
            },
            ["app"],
        ),
        "handler": tool_flash_app,
    },
    {
        "name": "emu_app",
        "description": "Boot one app's real .elf on ra8_emulator (no "
        "hardware): build + run headless, assert it reaches its run budget "
        "without faulting plus its peripheral UART banner. Returns the verdict.",
        "inputSchema": _schema({"app": {"type": "string", "description": "app name"}}, ["app"]),
        "handler": tool_emu_app,
    },
    {
        "name": "git_status",
        "description": "Read-only repo state: current branch, working-tree status, the last "
        "few commits, and open GitHub PRs.",
        "inputSchema": _schema({}),
        "handler": tool_git_status,
    },
    {
        "name": "hum_citation",
        "description": "Emit the HUM register-citation comment skeleton the project requires "
        "immediately above every MMIO access. Args: chapter (e.g. 38.2.3), "
        "optional section + page.",
        "inputSchema": _schema(
            {
                "chapter": {"type": "string", "description": "HUM chapter, e.g. 38.2.3"},
                "section": {"type": "string", "description": "section name (optional)"},
                "page": {"type": "string", "description": "page or range, e.g. 2181 (optional)"},
            },
            ["chapter"],
        ),
        "handler": tool_hum_citation,
    },
]

TOOL_INDEX: dict[str, dict[str, Any]] = {t["name"]: t for t in TOOLS}
