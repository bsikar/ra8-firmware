# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
"""Physical EK-RA8D2 HIL bench verification for encrypted dfu_bootloader images.

Exercises encrypted DFU boot on physical EK-RA8D2 silicon using the opt-in
non-OTP development decryption key mode (``RA8_DFU_ENC_DEV_KEY_HEADER``,
``allow_dev == 1``) so bench runs NEVER burn permanent Extra-MRAM OTP:

1. **Good encrypted signed image boots + MRAM stays ciphertext at rest:**
   Builds a Code-MRAM-only Intel HEX (``0x0200_0000..0x020F_FFFF``), validates
   it through ``validate_mram_only_hex`` and ``preflash_guard.sh``, flashes via
   J-Link inside a held ``bench.sh`` reservation, confirms SCI8 UART prints
   ``dfu-payload: encrypted Slot A active``, and verifies via J-Link ``mem32``
   that ``0x2201_0000 == 0x454E4331``, SRAM ``0x2202_0000`` holds the decrypted
   plaintext vector table, Slot A MRAM ``0x0202_0000`` still holds the exact
   ciphertext plus ``R8EN`` envelope header, and General Purpose OTP
   ``0x02E0_76A0..0x02E0_76DF`` is unchanged across the run.
2. **Wrong-key encrypted image drops to DFU + scrubs SRAM:**
   Flashes Slot A encrypted for a different P-256 device key, confirms UART
   attempts Slot A and drops cleanly to ``awaiting DFU_DNLOAD`` without running
   the payload, and verifies via J-Link ``mem32`` that SRAM ``0x2202_0000`` is
   scrubbed to ``0x00000000``.
3. **Tampered ciphertext drops to DFU + scrubs SRAM:**
   Flips a ciphertext byte in the good-key encrypted Slot A (with updated outer
   DFU slot CRC so the launch gate executes), confirms ``ROT1`` rejects it,
   SRAM ``0x2202_0000`` is scrubbed to ``0x00000000``, and DFU comes up.

Run:
    python3 examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/scripts/encrypted_boot_hil_test.py \
        --mode selftest
    python3 examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/scripts/encrypted_boot_hil_test.py \
        --mode build-elf --out-dir /tmp/dfu-dev-hil
    python3 examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/scripts/encrypted_boot_hil_test.py \
        --mode hil --bootloader /tmp/dfu-dev-hil/dfu_bootloader.elf \
        --device-pubkey /tmp/dfu-dev-hil/device_pubkey.pem
"""

from __future__ import annotations

import argparse
import os
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

_SCRIPT_DIR = Path(__file__).resolve().parent
if str(_SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPT_DIR))

import encrypted_boot_emu_test as enc_emu  # noqa: E402 -- sibling script in same directory
import trial_boot_emu_test as base_emu  # noqa: E402 -- sibling script in same directory
import trial_boot_hil_test as base_hil  # noqa: E402 -- sibling script in same directory

# HUM Ch 59.7.4.5 Table 59.15 p 3593 / Ch 7.2.25 p 297: General Purpose OTP
# spans 0x02E0_76A0..0x02E0_76FF (96 B); the 64 B key record occupies 16 words.
OTP_ENC_KEY_ADDR = 0x02E0_76A0
OTP_ENC_KEY_WORDS = 16
_MIN_TRAILING_RECORDS = 2
_BOOT_STATE_SPAN_BYTES = 64


def _require(cond: bool, msg: str) -> None:
    """Raise RuntimeError with ``msg`` when ``cond`` is false."""
    if not cond:
        raise RuntimeError(msg)


def _bytes_to_u32_words(blob: bytes, count: int) -> list[int]:
    """Unpack the first ``count`` little-endian u32 words from ``blob``."""
    return list(struct.unpack_from(f"<{count}I", blob, 0))


def _resolve_objcopy() -> str:
    """Resolve ``arm-none-eabi-objcopy`` from env override or PATH."""
    override = os.environ.get("RA8_OBJCOPY")
    if override and Path(override).is_file():
        return override
    return shutil.which("arm-none-eabi-objcopy") or "arm-none-eabi-objcopy"


def build_encrypted_composite_hex(
    bootloader_elf: Path,
    repo_root: Path,
    enc_signed_slot: bytes,
    out_hex: Path,
    *,
    rot_key_path: Path | None = None,
) -> list[tuple[int, int]]:
    """Assemble an option-setting-free Code-MRAM-only Intel HEX with an encrypted Slot A."""
    elf_bytes = bytearray(bootloader_elf.read_bytes())
    if rot_key_path is None:
        old_pk = base_emu.read_prod_pubkey(repo_root)
        new_pk = base_emu.test_pubkey_sec1()
        idx = elf_bytes.find(old_pk)
        if idx < 0 or elf_bytes.find(old_pk, idx + 1) != -1:
            msg = f"expected unique RoT pubkey in {bootloader_elf} (idx={idx})"
            raise RuntimeError(msg)
        elf_bytes[idx : idx + len(old_pk)] = new_pk

    with tempfile.TemporaryDirectory() as td:
        patched_elf = Path(td) / "bootloader_patched.elf"
        base_hex = Path(td) / "bootloader_stripped.hex"
        patched_elf.write_bytes(bytes(elf_bytes))
        objcopy = _resolve_objcopy()
        subprocess.run(  # noqa: S603 -- fixed argv invoking toolchain objcopy
            [
                objcopy,
                "-O",
                "ihex",
                "--remove-section=.option_setting*",
                "--remove-section=.flash_gap*",
                str(patched_elf),
                str(base_hex),
            ],
            check=True,
        )
        raw_lines = base_hex.read_text(encoding="ascii").splitlines()
        lines = [ln.strip() for ln in raw_lines if ln.strip()]

    tail: list[str] = [
        ln
        for ln in lines[-_MIN_TRAILING_RECORDS:]
        if ln.startswith(":04000005") or ln == ":00000001FF"
    ]
    body_lines = [ln for ln in lines if ln not in tail]
    segments = [
        *enc_emu.build_encrypted_slot_segments(
            enc_emu.SLOT_A_BASE,
            enc_emu.DEFAULT_SEQ,
            enc_signed_slot,
        ),
        # Explicitly erase Slot B header and boot_state ping-pong copies so stale
        # MRAM metadata from earlier bench runs cannot override Slot A selection.
        (base_emu.SLOT_B_BASE + enc_emu.HDR_OFFSET, b"\xff" * enc_emu.PAGE_SIZE),
        (base_emu.BOOT_STATE_COPY0, b"\xff" * _BOOT_STATE_SPAN_BYTES),
    ]
    for seg_addr, seg_bytes in sorted(segments, key=lambda kv: kv[0]):
        body_lines.extend(base_hil.segments_to_ihex(seg_addr, seg_bytes))
    body_lines.extend(tail or [":00000001FF"])

    hex_text = "\n".join(body_lines) + "\n"
    ranges = base_hil.validate_mram_only_hex(hex_text)
    out_hex.write_text(hex_text, encoding="ascii")
    return ranges


def parse_jlink_mem32(jlink_text: str, base_addr: int, count: int) -> list[int]:
    """Parse ``count`` consecutive u32 words starting at ``base_addr`` from J-Link ``mem32``."""
    word_map: dict[int, int] = {}
    line_re = re.compile(r"^\s*([0-9A-Fa-f]{8})\s*=\s*(.+)$")
    for line in jlink_text.splitlines():
        match = line_re.match(line)
        if match is None:
            continue
        addr = int(match.group(1), 16)
        for token in match.group(2).split():
            if re.fullmatch(r"[0-9A-Fa-f]{8}", token):
                word_map[addr] = int(token, 16)
                addr += 4

    out: list[int] = []
    for idx in range(count):
        target = base_addr + (idx * 4)
        if target not in word_map:
            msg = f"missing J-Link mem32 word at 0x{target:08X}"
            raise RuntimeError(msg)
        out.append(word_map[target])
    return out


def verify_otp_unchanged(
    pre_jlink_text: str,
    post_jlink_text: str,
    scenario: str,
) -> list[int]:
    """Assert General Purpose OTP ``0x02E0_76A0..0x02E0_76DF`` was never mutated."""
    pre_words = parse_jlink_mem32(pre_jlink_text, OTP_ENC_KEY_ADDR, OTP_ENC_KEY_WORDS)
    post_words = parse_jlink_mem32(post_jlink_text, OTP_ENC_KEY_ADDR, OTP_ENC_KEY_WORDS)
    _require(
        post_words == pre_words,
        f"HIL {scenario}: General Purpose OTP @0x{OTP_ENC_KEY_ADDR:08X} changed across run "
        f"(before={pre_words[:4]!r}, after={post_words[:4]!r})",
    )
    return post_words


def verify_good_hil_transcript(
    uart_text: str,
    jlink_text: str,
    fixture: enc_emu.EncryptedFixture,
) -> None:
    """Assert encrypted payload booted on silicon and MRAM Slot A stayed ciphertext at rest."""
    _require(
        "dfu-bootloader: enc-key provisioned" in uart_text,
        "HIL good-boot: missing 'dfu-bootloader: enc-key provisioned' banner",
    )
    _require(
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000" in uart_text,
        "HIL good-boot: bootloader did not select Slot A",
    )
    _require(
        enc_emu.PAYLOAD_BANNER_TEXT in uart_text,
        f"HIL good-boot: missing payload UART banner '{enc_emu.PAYLOAD_BANNER_TEXT}'",
    )
    _require(
        "entering DFU" not in uart_text,
        "HIL good-boot: bootloader unexpectedly entered DFU",
    )

    marker = parse_jlink_mem32(jlink_text, enc_emu.MARKER_ADDR, 1)[0]
    _require(
        marker == enc_emu.ENCRYPTED_MARKER,
        f"HIL good-boot: expected marker 0x{enc_emu.ENCRYPTED_MARKER:08X}, saw 0x{marker:08X}",
    )

    body_len = len(fixture.plaintext_body)
    sram_words = parse_jlink_mem32(jlink_text, enc_emu.RUN_BASE, enc_emu.DUMP_WORDS)
    expected_pt = _bytes_to_u32_words(fixture.plaintext_body, enc_emu.DUMP_WORDS)
    _require(
        sram_words == expected_pt,
        "HIL good-boot: SRAM 0x22020000 did not match decrypted plaintext vector table",
    )

    mram_words = parse_jlink_mem32(jlink_text, enc_emu.SLOT_A_BASE, enc_emu.DUMP_WORDS)
    expected_ct = _bytes_to_u32_words(fixture.good_encrypted, enc_emu.DUMP_WORDS)
    _require(
        mram_words == expected_ct,
        "HIL mram-ciphertext: Slot A MRAM words diverged from staged ciphertext",
    )
    _require(
        mram_words != expected_pt,
        "HIL mram-ciphertext: Slot A MRAM holds plaintext instead of ciphertext",
    )

    env_addr = enc_emu.SLOT_A_BASE + body_len
    env_words = parse_jlink_mem32(jlink_text, env_addr, enc_emu.ENVELOPE_HDR_WORDS)
    expected_env = [
        enc_emu.ENVELOPE_MAGIC,
        enc_emu.ENVELOPE_VERSION,
        enc_emu.ENVELOPE_FLAGS,
        body_len,
    ]
    _require(
        env_words == expected_env,
        f"HIL mram-ciphertext: R8EN header mismatch at 0x{env_addr:08X}: {env_words!r}",
    )


def verify_dfu_drop_hil_transcript(uart_text: str, jlink_text: str, scenario: str) -> None:
    """Assert rejected encrypted slot scrubbed SRAM and dropped cleanly to USB-FS DFU."""
    _require(
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000" in uart_text,
        f"HIL {scenario}: bootloader never entered Slot A launch gate",
    )
    _require(
        "dfu-bootloader: no bootable slot -- entering DFU" in uart_text,
        f"HIL {scenario}: bootloader did not drop to DFU",
    )
    _require(
        "dfu-bootloader: DFU device up on USB-FS, awaiting DFU_DNLOAD..." in uart_text,
        f"HIL {scenario}: missing USB-FS DFU ready banner",
    )
    _require(
        enc_emu.PAYLOAD_BANNER_TEXT not in uart_text,
        f"HIL {scenario}: rejected payload unexpectedly printed boot banner",
    )

    marker = parse_jlink_mem32(jlink_text, enc_emu.MARKER_ADDR, 1)[0]
    _require(
        marker != enc_emu.ENCRYPTED_MARKER,
        f"HIL {scenario}: rejected payload unexpectedly latched marker 0x{marker:08X}",
    )

    sram_words = parse_jlink_mem32(jlink_text, enc_emu.RUN_BASE, enc_emu.DUMP_WORDS)
    _require(
        all(word == 0 for word in sram_words),
        f"HIL {scenario}: SRAM run window not scrubbed ({sram_words[:4]!r})",
    )


def _star_encrypted_runner_source(
    args: argparse.Namespace,
    cases: list[tuple[str, str, str, list[tuple[int, int]]]],
) -> str:
    """Build a self-contained star Python runner executing all encrypted HIL cases."""
    return (
        "import os, re, select, subprocess, sys, tempfile, threading, time\n"
        "from pathlib import Path\n"
        f"PORT = {args.uart!r}\n"
        f"CASES = {cases!r}\n"
        f"TIMEOUT = {float(args.timeout)!r}\n"
        f"JLINK_DEVICE = {args.jlink_device!r}\n"
        f"JLINK_SN = {args.jlink_sn!r}\n"
        f"OTP_ADDR = {OTP_ENC_KEY_ADDR!r}\n"
        f"OTP_WORDS = {OTP_ENC_KEY_WORDS!r}\n"
        f"MARKER_ADDR = {enc_emu.MARKER_ADDR!r}\n"
        "JLINK = [\n"
        "    'JLinkExe', '-nogui', '1', '-SelectEmuBySN', JLINK_SN,\n"
        "    '-ExitOnError', '1', '-commanderscript',\n"
        "]\n"
        "if os.geteuid() != 0:\n"
        "    if subprocess.run(['sudo', '-n', 'true'], check=False).returncode == 0:\n"
        "        JLINK = ['sudo', '-n', *JLINK]\n"
        "JLINK_ERR_RE = re.compile(\n"
        "    r'\\*{6}\\s*Error|Cannot connect to the probe|Cannot connect to J-Link|'\n"
        "    r'could not be halted|RAMCode did not respond|Writing target memory failed|'\n"
        "    r'Could not read memory|Failed to configure AP|Failed to prepare'\n"
        ")\n"
        "JLINK_FLASH_OK_RE = re.compile(\n"
        "    r'Programming flash.*Done\\.|Skipped\\. Contents already match|O\\.K\\.'\n"
        ")\n"
        "JLINK_HDR = f'device {JLINK_DEVICE}\\nsi SWD\\nspeed 1000\\nconnect\\nhalt\\n'\n"
        "def run_jlink(cmd_file, *, expect_flash=False):\n"
        "    proc = subprocess.run(\n"
        "        [*JLINK, str(cmd_file)], capture_output=True, text=True, check=False\n"
        "    )\n"
        "    out = proc.stdout + proc.stderr\n"
        "    if proc.returncode != 0 or JLINK_ERR_RE.search(out):\n"
        "        sys.stdout.write(out)\n"
        "        raise SystemExit(proc.returncode or 1)\n"
        "    if expect_flash and not JLINK_FLASH_OK_RE.search(out):\n"
        "        sys.stdout.write(out)\n"
        "        raise SystemExit(1)\n"
        "    return out\n"
        "if not os.path.exists(PORT):\n"
        "    raise SystemExit(f'UART device not found: {PORT}')\n"
        "if not os.access(PORT, os.R_OK | os.W_OK):\n"
        "    raise SystemExit(\n"
        "        f'UART device not accessible by euid={os.geteuid()}: {PORT}'\n"
        "    )\n"
        "subprocess.run(['stty', '-F', PORT, '115200', 'raw', '-echo'], check=True)\n"
        "with tempfile.TemporaryDirectory() as td:\n"
        "    tdir = Path(td)\n"
        "    pre_cmd = tdir / 'pre_otp.jlink'\n"
        "    pre_cmd.write_text(\n"
        "        JLINK_HDR + f'mem32 0x{OTP_ADDR:08X} {OTP_WORDS}\\nq\\n',\n"
        "        encoding='ascii',\n"
        "    )\n"
        "    pre_out = run_jlink(pre_cmd)\n"
        "    print('===ENC_HIL_PRE_OTP_BEGIN===')\n"
        "    print(pre_out)\n"
        "    print('===ENC_HIL_PRE_OTP_END===')\n"
        "    for idx, (name, hex_text, stop_tok, mem_reads) in enumerate(CASES):\n"
        "        hex_file = tdir / f'case_{idx}_{name}.hex'\n"
        "        run_cmd = tdir / f'run_{idx}.jlink'\n"
        "        post_cmd = tdir / f'post_{idx}.jlink'\n"
        "        hex_file.write_text(hex_text, encoding='ascii')\n"
        "        run_cmd.write_text(\n"
        "            JLINK_HDR\n"
        "            + 'w2 0x4001E3FA 0xA502\\n'\n"
        "            + 'w1 0x4001EA90 0x00\\n'\n"
        "            + 'w2 0x4001E3FA 0xA500\\n'\n"
        "            + f'w4 0x{MARKER_ADDR:08X} 0x00000000\\n'\n"
        "            + f'loadfile {hex_file}\\nr\\ng\\nq\\n',\n"
        "            encoding='ascii',\n"
        "        )\n"
        "        post_lines = [JLINK_HDR.rstrip('\\n')]\n"
        "        for addr, count in mem_reads:\n"
        "            post_lines.append(f'mem32 0x{addr:08X} {count}')\n"
        "        post_lines.append('q')\n"
        "        post_cmd.write_text('\\n'.join(post_lines) + '\\n', encoding='ascii')\n"
        "        fd = open(PORT, 'rb', buffering=0)\n"
        "        chunks = []\n"
        "        stop_ev = threading.Event()\n"
        "        def reader(fd=fd, chunks=chunks, stop_ev=stop_ev):\n"
        "            while not stop_ev.is_set():\n"
        "                r, _, _ = select.select([fd], [], [], 0.1)\n"
        "                if r:\n"
        "                    b = os.read(fd.fileno(), 4096)\n"
        "                    if b:\n"
        "                        chunks.append(b)\n"
        "        t = threading.Thread(target=reader, daemon=True)\n"
        "        t.start()\n"
        "        time.sleep(0.2)\n"
        "        chunks.clear()\n"
        "        try:\n"
        "            flash_out = run_jlink(run_cmd, expect_flash=True)\n"
        "            print(flash_out)\n"
        "            deadline = time.monotonic() + TIMEOUT\n"
        "            stop_bytes = stop_tok.encode('ascii')\n"
        "            while time.monotonic() < deadline:\n"
        "                joined = b''.join(chunks)\n"
        "                if stop_bytes in joined:\n"
        "                    time.sleep(0.4)\n"
        "                    break\n"
        "                dfu_tok = b'awaiting DFU_DNLOAD'\n"
        "                if stop_bytes != dfu_tok and dfu_tok in joined:\n"
        "                    break\n"
        "                time.sleep(0.2)\n"
        "        finally:\n"
        "            stop_ev.set()\n"
        "            t.join(timeout=1.0)\n"
        "            fd.close()\n"
        "        post_out = run_jlink(post_cmd)\n"
        "        print(f'===ENC_HIL_JLINK_BEGIN:{name}===')\n"
        "        print(post_out)\n"
        "        print(f'===ENC_HIL_JLINK_END:{name}===')\n"
        "        print(f'===ENC_HIL_UART_BEGIN:{name}===')\n"
        "        print(b''.join(chunks).decode('utf-8', errors='replace'))\n"
        "        print(f'===ENC_HIL_UART_END:{name}===')\n"
    )


def _extract_block(text: str, begin: str, end: str) -> str:
    """Extract text enclosed between ``begin`` and ``end`` delimiter lines."""
    pat = re.compile(rf"{re.escape(begin)}\r?\n(.*?){re.escape(end)}", re.DOTALL)
    match = pat.search(text)
    if match is None:
        msg = f"missing capture delimiter {begin}"
        raise RuntimeError(msg)
    return match.group(1)


def _extract_case_block(text: str, kind: str, name: str) -> str:
    """Extract UART or J-Link capture text for one named HIL case."""
    begin = f"===ENC_HIL_{kind}_BEGIN:{name}==="
    end = f"===ENC_HIL_{kind}_END:{name}==="
    return _extract_block(text, begin, end)


def _build_remote_star_command(
    qdir: str,
    uart_port: str,
    *,
    star_bench_sh: str | None,
    bench_held: bool,
) -> str:
    """Build remote bash command running ``runner.py`` with probe access and ``bench.sh``."""
    qport = shlex.quote(uart_port)
    parts = [
        f"if [ -r {qport} ] && [ -w {qport} ] && "
        '(id -nG | grep -qw ra8-probe || [ "$(id -u)" -eq 0 ]); then '
        f"RUN_CMD=(python3 {qdir}/runner.py); "
        "elif sudo -n true >/dev/null 2>&1; then "
        f"RUN_CMD=(sudo -n python3 {qdir}/runner.py); "
        "else "
        f"RUN_CMD=(python3 {qdir}/runner.py); "
        "fi",
    ]
    if bench_held:
        parts.append('"${RUN_CMD[@]}"')
    elif star_bench_sh:
        qbench = shlex.quote(star_bench_sh)
        parts.append(
            f'if [ ! -f {qbench} ]; then echo "missing --star-bench-sh: {star_bench_sh}" >&2; '
            "exit 2; fi"
        )
        parts.append(
            f'/bin/bash -p {qbench} run --intent "dfu_bootloader encrypted boot HIL" '
            '--for 5m -- "${RUN_CMD[@]}"'
        )
    else:
        parts.append(
            'BENCH_SH=""; '
            'for cand in "$HOME/ra8-firmware/scripts/hil/bench.sh" '
            "/opt/ra8-ci/scripts/hil/bench.sh; do "
            'if [ -f "$cand" ]; then BENCH_SH="$cand"; break; fi; done; '
            'if [ -n "$BENCH_SH" ] && [ -z "${RA8_BENCH_HELD:-}" ]; then '
            '/bin/bash -p "$BENCH_SH" run --intent "dfu_bootloader encrypted boot HIL" '
            '--for 5m -- "${RUN_CMD[@]}"; '
            'else "${RUN_CMD[@]}"; fi'
        )
    return "; ".join(parts)


def _execute_star_cases(
    args: argparse.Namespace,
    cases: list[tuple[str, str, str, list[tuple[int, int]]]],
) -> str:
    """Upload the multi-case runner to ``star`` and run inside ``bench.sh`` if available."""
    runner_src = _star_encrypted_runner_source(args, cases)
    ssh_bin = shutil.which("ssh") or "ssh"
    remote_dir = subprocess.run(  # noqa: S603 -- fixed ssh mktemp
        [ssh_bin, "-n", args.star_host, "mktemp -d"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    qdir = shlex.quote(remote_dir)
    try:
        subprocess.run(  # noqa: S603 -- upload runner script to temp dir on star
            [ssh_bin, args.star_host, f"cat > {qdir}/runner.py"],
            input=runner_src,
            text=True,
            check=True,
        )
        bench_held = bool(os.environ.get("RA8_BENCH_HELD"))
        star_bench_sh = getattr(args, "star_bench_sh", None)
        local_bench_sh = args.hil_root / "scripts" / "hil" / "bench.sh"
        use_local_bench = (not bench_held) and (not star_bench_sh) and local_bench_sh.is_file()
        remote_cmd = _build_remote_star_command(
            qdir,
            args.uart,
            star_bench_sh=star_bench_sh,
            bench_held=bench_held or use_local_bench,
        )
        star_cmd = [ssh_bin, "-n", args.star_host, remote_cmd]
        if use_local_bench:
            cmd = [
                "/bin/bash",
                "-p",
                str(local_bench_sh),
                "run",
                "--intent",
                "dfu_bootloader encrypted boot HIL",
                "--for",
                "5m",
                "--",
                *star_cmd,
            ]
        else:
            cmd = star_cmd
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)  # noqa: S603 -- fixed bench command
        combined = proc.stdout + proc.stderr
        sys.stdout.write(combined)
        if proc.returncode != 0:
            msg = f"encrypted HIL bench runner exited with code {proc.returncode}"
            raise RuntimeError(msg)
        return combined
    finally:
        subprocess.run(  # noqa: S603 -- clean remote temp dir on star
            [ssh_bin, "-n", args.star_host, f"rm -rf {qdir}"],
            check=False,
        )


def _run_preflash_guard(hil_root: Path, hex_path: Path) -> None:
    """Enforce ``preflash_guard.sh`` on a generated composite HEX before bench flash."""
    guard_sh = hil_root / "scripts" / "hil" / "lib" / "preflash_guard.sh"
    if not guard_sh.is_file():
        return
    quoted_root = shlex.quote(str(hil_root))
    quoted_hex = shlex.quote(str(hex_path))
    snippet = f"cd {quoted_root} && source {shlex.quote(str(guard_sh))} && "
    snippet += f"ra8_preflash_guard {quoted_hex}"
    subprocess.run(["/bin/bash", "-p", "-c", snippet], check=True)  # noqa: S603 -- fixed argv running repo preflash guard


def build_dev_key_artifacts(args: argparse.Namespace, repo_root: Path) -> tuple[Path, Path]:
    """Provision an ephemeral dev key and build a matching ``dfu_bootloader.elf``."""
    out_dir = args.out_dir
    if out_dir is None:
        msg = "--out-dir is required for --mode build-elf / --build-elf-only"
        raise RuntimeError(msg)
    out_dir.mkdir(parents=True, exist_ok=True)
    dev_hdr, pub_bin, _ = enc_emu.provision_ephemeral_dev_key(
        repo_root,
        out_dir,
        prefix="device",
    )
    pub_pem = out_dir / "device_pub.pem"
    target_pub_pem = out_dir / "device_pubkey.pem"
    if pub_pem.is_file() and pub_pem != target_pub_pem:
        shutil.copy2(pub_pem, target_pub_pem)
    bdir = args.build_dir if args.build_dir is not None else (out_dir / "build-dfu-dev")
    built_elf = enc_emu.build_dev_key_bootloader(
        repo_root,
        dev_hdr,
        bdir,
        build_type=args.build_type,
    )
    target_elf = out_dir / "dfu_bootloader.elf"
    if built_elf.resolve() != target_elf.resolve():
        shutil.copy2(built_elf, target_elf)
    print(f"BUILT_BOOTLOADER_ELF={target_elf}")
    print(f"BUILT_DEVICE_PUBKEY_PEM={target_pub_pem}")
    print(f"BUILT_DEVICE_PUBKEY_BIN={pub_bin}")
    return target_elf, target_pub_pem


def run_hil_bench(args: argparse.Namespace, repo_root: Path) -> None:
    """Build non-OTP encrypted HEX images, guard them, execute on EK-RA8D2, and verify."""
    with tempfile.TemporaryDirectory() as td:
        tdir = Path(td)
        if args.bootloader is not None:
            if args.device_pubkey is None:
                msg = "--device-pubkey is required when --bootloader is supplied"
                raise RuntimeError(msg)
            enc_mod = enc_emu.load_secret_module(repo_root, "dfu_image_encrypt")
            good_pubkey65 = enc_mod.load_device_pubkey(args.device_pubkey)
            bootloader_elf = args.bootloader
        else:
            dev_hdr, _, good_pubkey65 = enc_emu.provision_ephemeral_dev_key(
                repo_root, tdir, prefix="hil_dev"
            )
            bdir = args.build_dir if args.build_dir is not None else (tdir / "build-dfu-dev")
            bootloader_elf = enc_emu.build_dev_key_bootloader(
                repo_root, dev_hdr, bdir, build_type=args.build_type
            )

        _, _, wrong_pubkey65 = enc_emu.provision_ephemeral_dev_key(
            repo_root, tdir, prefix="hil_wrong"
        )
        fixture = enc_emu.build_fixture(
            repo_root,
            good_pubkey65,
            wrong_pubkey65,
            img_version=args.img_version,
            rot_key_path=args.key,
        )

        body_len = len(fixture.plaintext_body)
        case_specs = [
            (
                "good_boot",
                fixture.good_encrypted,
                enc_emu.PAYLOAD_BANNER_TEXT,
                [
                    (enc_emu.MARKER_ADDR, 1),
                    (enc_emu.RUN_BASE, enc_emu.DUMP_WORDS),
                    (enc_emu.SLOT_A_BASE, enc_emu.DUMP_WORDS),
                    (enc_emu.SLOT_A_BASE + body_len, enc_emu.ENVELOPE_HDR_WORDS),
                    (OTP_ENC_KEY_ADDR, OTP_ENC_KEY_WORDS),
                ],
            ),
            (
                "wrong_key",
                fixture.wrong_key_encrypted,
                "awaiting DFU_DNLOAD",
                [
                    (enc_emu.MARKER_ADDR, 1),
                    (enc_emu.RUN_BASE, enc_emu.DUMP_WORDS),
                    (OTP_ENC_KEY_ADDR, OTP_ENC_KEY_WORDS),
                ],
            ),
            (
                "tampered_ciphertext",
                fixture.tampered_encrypted,
                "awaiting DFU_DNLOAD",
                [
                    (enc_emu.MARKER_ADDR, 1),
                    (enc_emu.RUN_BASE, enc_emu.DUMP_WORDS),
                    (OTP_ENC_KEY_ADDR, OTP_ENC_KEY_WORDS),
                ],
            ),
        ]

        runner_cases: list[tuple[str, str, str, list[tuple[int, int]]]] = []
        for name, slot_bytes, stop_tok, mem_reads in case_specs:
            hex_path = tdir / f"encrypted_{name}_hil.hex"
            ranges = build_encrypted_composite_hex(
                bootloader_elf,
                repo_root,
                slot_bytes,
                hex_path,
                rot_key_path=args.key,
            )
            for start, end in ranges:
                print(
                    f"[hil:{name}] staged MRAM range 0x{start:08X}..0x{end:08X} ({end - start} B)"
                )
            _run_preflash_guard(args.hil_root, hex_path)
            runner_cases.append((name, hex_path.read_text(encoding="ascii"), stop_tok, mem_reads))

        combined = _execute_star_cases(args, runner_cases)

    pre_otp_jlink = _extract_block(
        combined, "===ENC_HIL_PRE_OTP_BEGIN===", "===ENC_HIL_PRE_OTP_END==="
    )
    good_jlink = _extract_case_block(combined, "JLINK", "good_boot")
    wrong_jlink = _extract_case_block(combined, "JLINK", "wrong_key")
    tamper_jlink = _extract_case_block(combined, "JLINK", "tampered_ciphertext")

    verify_good_hil_transcript(
        _extract_case_block(combined, "UART", "good_boot"),
        good_jlink,
        fixture,
    )
    verify_otp_unchanged(pre_otp_jlink, good_jlink, "good-boot")

    verify_dfu_drop_hil_transcript(
        _extract_case_block(combined, "UART", "wrong_key"),
        wrong_jlink,
        "wrong-key",
    )
    verify_otp_unchanged(pre_otp_jlink, wrong_jlink, "wrong-key")

    verify_dfu_drop_hil_transcript(
        _extract_case_block(combined, "UART", "tampered_ciphertext"),
        tamper_jlink,
        "tampered-ciphertext",
    )
    verify_otp_unchanged(pre_otp_jlink, tamper_jlink, "tampered-ciphertext")
    print(
        "HIL PASS: encrypted Slot A booted (MRAM stayed ciphertext at rest), "
        "wrong-key and tampered-ciphertext images scrubbed SRAM and dropped cleanly to DFU, "
        f"and GP-OTP @0x{OTP_ENC_KEY_ADDR:08X} stayed untouched."
    )


def _format_jlink_mem32(base_addr: int, words: list[int]) -> str:
    """Format synthetic J-Link ``mem32`` output lines for offline self-test."""
    lines: list[str] = []
    for off in range(0, len(words), 4):
        chunk = " ".join(f"{w:08X}" for w in words[off : off + 4])
        lines.append(f"{base_addr + off * 4:08X} = {chunk}")
    return "\n".join(lines) + "\n"


def _selftest_runner_generation() -> None:
    """Verify generated star runner uses J-Link V9.42 commander script, sudo, and bench.sh."""
    dummy_args = argparse.Namespace(
        uart=base_hil.DEFAULT_UART,
        timeout=15,
        jlink_sn=base_hil.DEFAULT_JLINK_SN,
        jlink_device=base_hil.DEFAULT_JLINK_DEVICE,
    )
    runner_src = _star_encrypted_runner_source(dummy_args, [])
    _require("-SelectEmuBySN" in runner_src, "runner missing -SelectEmuBySN")
    _require("-commanderscript" in runner_src, "runner missing -commanderscript")
    _require("'-USB'" not in runner_src, "runner must not pass broken -USB flag")
    _require("si SWD" in runner_src and "connect" in runner_src, "runner missing SWD connect")
    _require("0x02E076A0" in f"0x{OTP_ENC_KEY_ADDR:08X}", "OTP address must be GP-OTP 0x02E076A0")

    sample_qdir = "/var/empty/enc-hil-runner"
    remote_auto = _build_remote_star_command(
        sample_qdir, base_hil.DEFAULT_UART, star_bench_sh=None, bench_held=False
    )
    _require("sudo -n python3" in remote_auto, "remote command missing sudo -n python3")
    _require("scripts/hil/bench.sh" in remote_auto, "remote command missing bench.sh auto-wrap")

    remote_explicit = _build_remote_star_command(
        sample_qdir,
        base_hil.DEFAULT_UART,
        star_bench_sh="/home/user/ra8-firmware/scripts/hil/bench.sh",
        bench_held=False,
    )
    _require(
        "/home/user/ra8-firmware/scripts/hil/bench.sh" in remote_explicit,
        "remote command missing explicit --star-bench-sh",
    )

    remote_held = _build_remote_star_command(
        sample_qdir, base_hil.DEFAULT_UART, star_bench_sh=None, bench_held=True
    )
    _require("bench.sh" not in remote_held, "remote command must not double-wrap when bench held")


def run_selftest(repo_root: Path) -> None:
    """Verify MRAM bounds guard, OTP write rejection, runner syntax, and HIL verifiers offline."""
    with tempfile.TemporaryDirectory() as td:
        tdir = Path(td)
        _, _, good_pk = enc_emu.provision_ephemeral_dev_key(repo_root, tdir, prefix="st_good")
        _, _, wrong_pk = enc_emu.provision_ephemeral_dev_key(repo_root, tdir, prefix="st_wrong")

    fixture = enc_emu.build_fixture(repo_root, good_pk, wrong_pk)
    body_len = len(fixture.plaintext_body)

    # Confirm MRAM bounds guard accepts encrypted Slot A and rejects GP-OTP key address.
    slot_hex = []
    for seg_addr, seg_bytes in enc_emu.build_encrypted_slot_segments(
        enc_emu.SLOT_A_BASE, enc_emu.DEFAULT_SEQ, fixture.good_encrypted
    ):
        slot_hex.extend(base_hil.segments_to_ihex(seg_addr, seg_bytes))
    slot_hex.append(":00000001FF")
    ranges = base_hil.validate_mram_only_hex("\n".join(slot_hex) + "\n")
    _require(len(ranges) == _MIN_TRAILING_RECORDS, f"expected 2 slot ranges, got {ranges!r}")

    otp_bad = "\n".join([*base_hil.segments_to_ihex(OTP_ENC_KEY_ADDR, b"\x55" * 64), ":00000001FF"])
    try:
        base_hil.validate_mram_only_hex(otp_bad)
    except ValueError:
        pass
    else:
        msg = "validate_mram_only_hex failed to reject Extra-MRAM OTP decryption key write"
        raise RuntimeError(msg)

    otp_baseline = [0xB6AFA8A1 + idx for idx in range(OTP_ENC_KEY_WORDS)]
    pre_otp_jlink = _format_jlink_mem32(OTP_ENC_KEY_ADDR, otp_baseline)

    good_uart = (
        "ra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\r\n"
        "dfu-bootloader: enc-key provisioned (dev)\r\n"
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000\r\n"
        f"{enc_emu.PAYLOAD_BANNER_TEXT}\r\n"
    )
    good_jlink = (
        _format_jlink_mem32(enc_emu.MARKER_ADDR, [enc_emu.ENCRYPTED_MARKER])
        + _format_jlink_mem32(
            enc_emu.RUN_BASE, _bytes_to_u32_words(fixture.plaintext_body, enc_emu.DUMP_WORDS)
        )
        + _format_jlink_mem32(
            enc_emu.SLOT_A_BASE, _bytes_to_u32_words(fixture.good_encrypted, enc_emu.DUMP_WORDS)
        )
        + _format_jlink_mem32(
            enc_emu.SLOT_A_BASE + body_len,
            [enc_emu.ENVELOPE_MAGIC, enc_emu.ENVELOPE_VERSION, enc_emu.ENVELOPE_FLAGS, body_len],
        )
        + pre_otp_jlink
    )
    verify_good_hil_transcript(good_uart, good_jlink, fixture)
    verify_otp_unchanged(pre_otp_jlink, good_jlink, "selftest-good")

    mutated_otp = list(otp_baseline)
    mutated_otp[0] ^= 0x00000001
    try:
        verify_otp_unchanged(
            pre_otp_jlink, _format_jlink_mem32(OTP_ENC_KEY_ADDR, mutated_otp), "selftest-mutated"
        )
    except RuntimeError:
        pass
    else:
        msg = "verify_otp_unchanged failed to reject mutated GP-OTP snapshot"
        raise RuntimeError(msg)

    drop_uart = (
        "ra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\r\n"
        "dfu-bootloader: enc-key provisioned (dev)\r\n"
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000\r\n"
        "dfu-bootloader: no bootable slot -- entering DFU\r\n"
        "dfu-bootloader: DFU device up on USB-FS, awaiting DFU_DNLOAD...\r\n"
    )
    drop_jlink = (
        _format_jlink_mem32(enc_emu.MARKER_ADDR, [0])
        + _format_jlink_mem32(enc_emu.RUN_BASE, [0] * enc_emu.DUMP_WORDS)
        + pre_otp_jlink
    )
    verify_dfu_drop_hil_transcript(drop_uart, drop_jlink, "selftest-wrong-key")
    verify_otp_unchanged(pre_otp_jlink, drop_jlink, "selftest-wrong-key")
    _selftest_runner_generation()
    print(
        "selftest PASS: encrypted HEX MRAM guard, GP-OTP invariance, star runner, and verifiers OK."
    )


def main(argv: list[str] | None = None) -> int:
    """Parse CLI arguments and run offline selftest, ELF build, or EK-RA8D2 encrypted DFU HIL."""
    repo_root = enc_emu.find_repo_root()
    ap = argparse.ArgumentParser(
        description="Verify encrypted dfu_bootloader boot, MRAM ciphertext, and DFU drop on HIL."
    )
    ap.add_argument("--mode", choices=("selftest", "hil", "build-elf"), default="selftest")
    ap.add_argument(
        "--build-elf-only",
        action="store_true",
        help="provision an ephemeral dev key and build dfu_bootloader.elf into --out-dir only",
    )
    ap.add_argument(
        "--out-dir",
        type=Path,
        default=None,
        help="output directory for --mode build-elf / --build-elf-only artifacts",
    )
    ap.add_argument(
        "--bootloader",
        type=Path,
        default=None,
        help="optional prebuilt dev-key dfu_bootloader.elf (requires --device-pubkey)",
    )
    ap.add_argument(
        "--device-pubkey",
        type=Path,
        default=None,
        help="device P-256 public key (PEM or 65B raw) matching --bootloader",
    )
    ap.add_argument(
        "--build-dir",
        type=Path,
        default=None,
        help="optional CMake build dir when auto-building dev-key dfu_bootloader",
    )
    ap.add_argument(
        "--build-type",
        default="RelWithDebInfo",
        choices=("RelWithDebInfo", "Release"),
    )
    ap.add_argument("--key", type=Path, default=None, help="optional RoT private PEM key")
    ap.add_argument("--img-version", type=int, default=enc_emu.DEFAULT_IMG_VERSION)
    ap.add_argument("--hil-root", type=Path, default=base_hil.DEFAULT_HIL_ROOT)
    ap.add_argument(
        "--star-bench-sh",
        default=None,
        help="optional path to bench.sh on star (auto-detected when local --hil-root lacks it)",
    )
    ap.add_argument("--star-host", default="star")
    ap.add_argument("--uart", default=base_hil.DEFAULT_UART)
    ap.add_argument("--jlink-sn", default=base_hil.DEFAULT_JLINK_SN)
    ap.add_argument("--jlink-device", default=base_hil.DEFAULT_JLINK_DEVICE)
    ap.add_argument("--timeout", type=int, default=30)
    args = ap.parse_args(argv)

    if args.build_elf_only or args.mode == "build-elf":
        build_dev_key_artifacts(args, repo_root)
        return 0

    if args.mode == "selftest":
        run_selftest(repo_root)
        return 0

    run_hil_bench(args, repo_root)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
