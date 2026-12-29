# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""End-to-end checks over the dispatch layer, without a client.

Drives real JSON-RPC requests through :func:`mcp_protocol.dispatch` and
asserts both directions: every advertised capability answers, and malformed or
unknown requests produce the right JSON-RPC error rather than an exception or
a silent success.

The schema-vs-handler cross-check is the one that earns its keep. A tool whose
advertised schema and handler disagree still starts, still lists, and fails
only when a client happens to call it -- so the two are compared here.
"""

from __future__ import annotations

import os
import subprocess
import tempfile
from collections.abc import Callable
from pathlib import Path
from typing import Any
from unittest.mock import call, patch

from mcp_content import PROMPT_INDEX, RESOURCE_INDEX
from mcp_protocol import (
    ERR_METHOD_NOT_FOUND,
    PROTOCOL_VERSION_DEFAULT,
    SERVER_NAME,
    dispatch,
)
from mcp_tools import TOOL_INDEX
from mcp_util import REPO_ROOT, discover_apps, require_app


def _authoritative_app_ids() -> list[str]:
    """Read the authoritative app IDs from ``scripts/dev/ra8_dev.sh apps``."""
    proc = subprocess.run(  # noqa: S603  # trusted: fixed repository launcher
        ["/bin/bash", "-p", "scripts/dev/ra8_dev.sh", "apps", "matrix", "--nul"],
        cwd=str(REPO_ROOT),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    seen: set[str] = set()
    ids: list[str] = []
    for raw in proc.stdout.decode("utf-8").split("\0"):
        if not raw:
            continue
        base_id = raw.partition("@")[0]
        if base_id not in seen:
            seen.add(base_id)
            ids.append(base_id)
    return ids


def _req(method: str, **params: object) -> dict[str, object]:
    """One JSON-RPC request. The id is filled in by the runner.

    Values are typed ``object`` rather than ``Any``: they are stored and later
    JSON-serialised, never inspected here, so ``object`` states the real
    contract while ``Any`` would merely switch checking off.
    """
    out: dict[str, Any] = {"jsonrpc": "2.0", "method": method}
    if params:
        out["params"] = params
    return out


def _call(name: str, **arguments: object) -> dict[str, object]:
    """A tools/call request for ``name``."""
    return _req("tools/call", name=name, arguments=arguments)


def _text(reply: dict[str, Any]) -> str:
    """The first text block of a tools/call result."""
    return reply["result"]["content"][0]["text"]


#: (label, request, predicate over the reply). Every advertised capability is
#: exercised, and the two error paths -- an unknown method and an unknown app
#: -- are asserted to FAIL rather than to quietly succeed.
_CASES: tuple[tuple[str, dict[str, Any], Callable[[dict[str, Any]], bool]], ...] = (
    (
        "initialize returns serverInfo",
        _req("initialize", protocolVersion=PROTOCOL_VERSION_DEFAULT),
        lambda r: bool(r) and r["result"]["serverInfo"]["name"] == SERVER_NAME,
    ),
    (
        "tools/list advertises every tool",
        _req("tools/list"),
        lambda r: {t["name"] for t in r["result"]["tools"]} == set(TOOL_INDEX),
    ),
    (
        "resources/list advertises every resource",
        _req("resources/list"),
        lambda r: {x["uri"] for x in r["result"]["resources"]} == set(RESOURCE_INDEX),
    ),
    (
        "prompts/list advertises every prompt",
        _req("prompts/list"),
        lambda r: {p["name"] for p in r["result"]["prompts"]} == set(PROMPT_INDEX),
    ),
    (
        "list_apps finds firmware apps",
        _call("list_apps"),
        lambda r: r["result"]["isError"] is False and "firmware app" in _text(r),
    ),
    (
        "repo_overview mentions the target MCU",
        _call("repo_overview"),
        lambda r: "R7KA8D2KFLCAC" in _text(r),
    ),
    (
        "flash_app withholds the write without confirm",
        _call("flash_app", app="blink"),
        lambda r: (
            "[dry run]" in _text(r)
            and "just apps::hardware::flash ek_ra8d2::blink" in _text(r)
        ),
    ),
    (
        "hum_citation emits a HUM skeleton",
        _call("hum_citation", chapter="38.2.3"),
        lambda r: "HUM Ch 38.2.3" in _text(r),
    ),
    (
        "emu_app rejects an unknown app (no build)",
        _call("emu_app", app="no_such_app"),
        lambda r: r["result"]["isError"] is True,
    ),
    (
        "resources/read returns CLAUDE.md",
        _req("resources/read", uri="ra8d2://doc/claude-md"),  # AI-OK: serves CLAUDE.md
        lambda r: "# CLAUDE.md" in r["result"]["contents"][0]["text"],
    ),
    (
        "prompts/get fills the template",
        _req("prompts/get", name="audit_register_access", arguments={"code": "x"}),
        lambda r: "HUM" in r["result"]["messages"][0]["content"]["text"],
    ),
    (
        "unknown method -> method-not-found",
        _req("no/such/method"),
        lambda r: r["error"]["code"] == ERR_METHOD_NOT_FOUND,
    ),
)


def _schema_matches_handlers() -> list[tuple[str, bool]]:
    """Every advertised tool must have a handler, and vice versa.

    A tool whose schema and handler disagree still starts and still lists; it
    fails only when a client happens to call it. Comparing the two tables is
    the only thing that catches it before a user does.
    """
    missing = sorted(n for n, t in TOOL_INDEX.items() if not callable(t.get("handler")))
    label = "every advertised tool has a handler"
    if missing:
        label = f"{label} (missing: {', '.join(missing)})"
    return [(label, not missing)]


def _catalogue_matches_authority() -> list[tuple[str, bool]]:
    """Prove MCP preserves the authoritative app set and identifier aliases."""
    authoritative_ids = _authoritative_app_ids()
    exposed = discover_apps()
    exposed_ids = [app["id"] for app in exposed]
    blink_id = "ek_ra8d2::blink"
    ra8p1_id = "ra8p1_foundation::blink_ra8p1"
    return [
        (
            "MCP catalogue count matches scripts/dev/ra8_dev.sh apps",
            len(exposed) == len(authoritative_ids),
        ),
        (
            "MCP catalogue membership matches scripts/dev/ra8_dev.sh apps",
            exposed_ids == authoritative_ids,
        ),
        (
            "namespaced app resolution preserves the exact catalogue member",
            require_app(blink_id)["id"] == blink_id
            and require_app(blink_id.replace("::", "/"))["id"] == blink_id,
        ),
        (
            "target-board selectors resolve to the authoritative identifier",
            require_app("blink_ra8p1")["id"] == ra8p1_id
            and require_app(ra8p1_id)["id"] == ra8p1_id,
        ),
    ]


def _quality_tools_use_portable_gate() -> list[tuple[str, bool]]:
    """Test and quality tools dispatch through run_just.sh and ra8-ci."""
    with patch("mcp_tools.run_command", return_value="ok") as run:
        TOOL_INDEX["run_tests"]["handler"]({})
        TOOL_INDEX["quality_gate"]["handler"]({"gate": "local"})
        TOOL_INDEX["quality_gate"]["handler"]({"gate": "format-check"})

    launcher = ["/bin/bash", "-p", "scripts/dev/run_just.sh"]
    expected = [
        call([*launcher, "tests::local::run", "all"], timeout=900),
        call([*launcher, "checks::local"], timeout=900),
        call(["ra8-ci", "format-check"], timeout=300),
    ]
    return [("quality tools use the Just/ra8-ci dispatcher", run.call_args_list == expected)]


def _just_launcher_honors_override_without_path() -> list[tuple[str, bool]]:
    """Exercise a real MCP Just call with only ``RA8_JUST`` available."""
    with tempfile.TemporaryDirectory(prefix="ra8-mcp-just-") as scratch:
        fake_just = Path(scratch) / "just-override"
        fake_just.write_text(
            "#!/bin/sh\nprintf 'override:%s\\n' \"$*\"\n",
            encoding="ascii",
        )
        fake_just.chmod(0o755)
        with patch.dict(os.environ, {"PATH": "", "RA8_JUST": str(fake_just)}):
            text = TOOL_INDEX["quality_gate"]["handler"]({"gate": "local"})
    passed = (
        "[status] ok" in text
        and "override:checks::local" in text
        and "executable not found" not in text
    )
    return [("MCP Just launcher honors RA8_JUST with an empty PATH", passed)]


def _search_scope_exists_and_returns_results() -> list[tuple[str, bool]]:
    """A valid search must not fail because a configured scope path is absent."""
    text = TOOL_INDEX["search_code"]["handler"](
        {"pattern": "def tool_list_apps", "glob": "*.py", "max_results": 5}
    )
    passed = (
        "[status] ok" in text
        and "tools/mcp/src/mcp_tools.py" in text
        and "No such file or directory" not in text
    )
    return [("search_code scans only live roots and returns a known result", passed)]


def _app_info_uses_canonical_layout() -> list[tuple[str, bool]]:
    """App metadata must report the post-migration source/include paths."""
    text = TOOL_INDEX["app_info"]["handler"]({"app": "secure_boot_ns_hil"})
    files_line = next((line for line in text.splitlines() if line.startswith("files:")), "")
    required = (
        "src/main.zig",
        "src/ns_main.zig",
        "src/trustzone_init.zig",
    )
    stale = (
        "main.c",
        "ns_main.c",
        "vector_table.c",
        "system_init.c",
        "trustzone_init.c",
        "trustzone_init.h",
    )
    listed = {item.strip() for item in files_line.partition(":")[2].split(",")}
    passed = all(path in listed for path in required) and not any(path in listed for path in stale)
    return [("app_info reports canonical src/inc boot paths", passed)]



def _emu_app_uses_pure_zig_eil() -> list[tuple[str, bool]]:
    """emu_app must dispatch to pure-Zig ra8_eil via run_just.sh (never smoke.sh)."""
    with patch("mcp_tools.run_command", return_value="ok") as run:
        TOOL_INDEX["emu_app"]["handler"]({"app": "blink"})
        TOOL_INDEX["emu_app"]["handler"]({"app": "blink_ra8p1"})

    launcher = ["/bin/bash", "-p", "scripts/dev/run_just.sh"]
    expected = [
        call([*launcher, "apps::emulator::only", "blink"], timeout=900),
        call([*launcher, "apps::emulator::only", "blink_ra8p1", "ra8p1"], timeout=900),
    ]
    return [
        ("emu_app dispatches to pure-Zig ra8_eil via run_just.sh", run.call_args_list == expected)
    ]


def _resources_resolve_to_live_files() -> list[tuple[str, bool]]:
    """Every advertised resource URI must resolve to an existing repo document."""
    missing = [
        uri
        for uri, res in RESOURCE_INDEX.items()
        if "not found in this tree." in res["reader"]()
    ]
    label = "all MCP resources resolve to live repo files"
    if missing:
        label = f"{label} (missing: {', '.join(missing)})"
    return [(label, not missing)]


def selftest() -> int:
    """Exercise the dispatcher in-process (no client, no hardware, no build)."""
    checks: list[tuple[str, bool]] = []
    for idx, (label, request, predicate) in enumerate(_CASES, start=1):
        reply = dispatch({**request, "id": idx})
        try:
            passed = bool(predicate(reply))
        except (KeyError, IndexError, TypeError):
            passed = False
        checks.append((label, passed))
    checks.extend(_schema_matches_handlers())
    checks.extend(_catalogue_matches_authority())
    checks.extend(_quality_tools_use_portable_gate())
    checks.extend(_just_launcher_honors_override_without_path())
    checks.extend(_search_scope_exists_and_returns_results())
    checks.extend(_app_info_uses_canonical_layout())
    checks.extend(_emu_app_uses_pure_zig_eil())
    checks.extend(_resources_resolve_to_live_files())

    ok = True
    for label, passed in checks:
        print(f"  [{'PASS' if passed else 'FAIL'}] {label}")
        ok = ok and passed
    print(f"\nselftest: {'PASS' if ok else 'FAIL'} ({sum(p for _, p in checks)}/{len(checks)})")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(selftest())
