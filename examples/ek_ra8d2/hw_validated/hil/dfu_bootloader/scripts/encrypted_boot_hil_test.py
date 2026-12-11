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
   plaintext vector table, and Slot A MRAM ``0x0202_0000`` still holds the
   exact ciphertext plus ``R8EN`` envelope header.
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
        --mode hil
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

OTP_ENC_KEY_ADDR = 0x02E0_7840
_MIN_TRAILING_RECORDS = 2


def _require(cond: bool, msg: str) -> None:
    """Raise RuntimeError with ``msg`` when ``cond`` is false."""
    if not cond:
        raise RuntimeError(msg)


def _bytes_to_u32_words(blob: bytes, count: int) -> list[int]:
    """Unpack the first ``count`` little-endian u32 words from ``blob``."""
    return list(struct.unpack_from(f"<{count}I", blob, 0))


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
        objcopy = shutil.which("arm-none-eabi-objcopy") or "arm-none-eabi-objcopy"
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
    segments = enc_emu.build_encrypted_slot_segments(
        enc_emu.SLOT_A_BASE,
        enc_emu.DEFAULT_SEQ,
        enc_signed_slot,
    )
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
        "import os, select, subprocess, tempfile, threading, time\n"
        "from pathlib import Path\n"
        f"PORT = {args.uart!r}\n"
        f"CASES = {cases!r}\n"
        f"TIMEOUT = {float(args.timeout)!r}\n"
        f"JLINK = ['JLinkExe', '-USB', {args.jlink_sn!r}, '-Device', {args.jlink_device!r}, "
        "'-If', 'SWD', '-Speed', '1000', '-AutoConnect', '1', '-ExitOnError', '1']\n"
        "subprocess.run(['stty', '-F', PORT, '115200', 'raw', '-echo'], check=True)\n"
        "with tempfile.TemporaryDirectory() as td:\n"
        "    tdir = Path(td)\n"
        "    for idx, (name, hex_text, stop_tok, mem_reads) in enumerate(CASES):\n"
        "        hex_file = tdir / f'case_{idx}_{name}.hex'\n"
        "        run_cmd = tdir / f'run_{idx}.jlink'\n"
        "        post_cmd = tdir / f'post_{idx}.jlink'\n"
        "        hex_file.write_text(hex_text, encoding='ascii')\n"
        "        run_cmd.write_text(f'r\\nerase\\nloadfile {hex_file}\\nr\\ng\\nq\\n')\n"
        "        post_lines = ['h']\n"
        "        for addr, count in mem_reads:\n"
        "            post_lines.append(f'mem32 0x{addr:08X} {count}')\n"
        "        post_lines.append('q')\n"
        "        post_cmd.write_text('\\n'.join(post_lines) + '\\n')\n"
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
        "        flash = subprocess.run(JLINK + ['-CommandFile', str(run_cmd)], "
        "capture_output=True, text=True, check=False)\n"
        "        print(flash.stdout)\n"
        "        if flash.returncode != 0:\n"
        "            stop_ev.set()\n"
        "            t.join(timeout=1.0)\n"
        "            fd.close()\n"
        "            raise SystemExit(flash.returncode)\n"
        "        deadline = time.monotonic() + TIMEOUT\n"
        "        stop_bytes = stop_tok.encode('ascii')\n"
        "        while time.monotonic() < deadline:\n"
        "            joined = b''.join(chunks)\n"
        "            if stop_bytes in joined:\n"
        "                time.sleep(0.4)\n"
        "                break\n"
        "            dfu_tok = b'awaiting DFU_DNLOAD'\n"
        "            if stop_bytes != dfu_tok and dfu_tok in joined:\n"
        "                break\n"
        "            time.sleep(0.2)\n"
        "        stop_ev.set()\n"
        "        t.join(timeout=1.0)\n"
        "        fd.close()\n"
        "        post = subprocess.run(JLINK + ['-CommandFile', str(post_cmd)], "
        "capture_output=True, text=True, check=True)\n"
        "        print(f'===ENC_HIL_JLINK_BEGIN:{name}===')\n"
        "        print(post.stdout)\n"
        "        print(f'===ENC_HIL_JLINK_END:{name}===')\n"
        "        print(f'===ENC_HIL_UART_BEGIN:{name}===')\n"
        "        print(b''.join(chunks).decode('utf-8', errors='replace'))\n"
        "        print(f'===ENC_HIL_UART_END:{name}===')\n"
    )


def _extract_case_block(text: str, kind: str, name: str) -> str:
    """Extract UART or J-Link capture text for one named HIL case."""
    begin = f"===ENC_HIL_{kind}_BEGIN:{name}==="
    end = f"===ENC_HIL_{kind}_END:{name}==="
    pat = re.compile(rf"{re.escape(begin)}\r?\n(.*?){re.escape(end)}", re.DOTALL)
    match = pat.search(text)
    if match is None:
        msg = f"missing capture delimiter {begin}"
        raise RuntimeError(msg)
    return match.group(1)


def _execute_star_cases(
    args: argparse.Namespace,
    cases: list[tuple[str, str, str, list[tuple[int, int]]]],
) -> str:
    """Upload the multi-case runner to ``star`` and run inside ``bench.sh`` if present."""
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
        star_cmd = [ssh_bin, "-n", args.star_host, f"python3 {qdir}/runner.py"]
        bench_sh = args.hil_root / "scripts" / "hil" / "bench.sh"
        if bench_sh.is_file() and not os.environ.get("RA8_BENCH_HELD"):
            cmd = [
                "/bin/bash",
                "-p",
                str(bench_sh),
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
                    (OTP_ENC_KEY_ADDR, 4),
                ],
            ),
            (
                "wrong_key",
                fixture.wrong_key_encrypted,
                "awaiting DFU_DNLOAD",
                [
                    (enc_emu.MARKER_ADDR, 1),
                    (enc_emu.RUN_BASE, enc_emu.DUMP_WORDS),
                ],
            ),
            (
                "tampered_ciphertext",
                fixture.tampered_encrypted,
                "awaiting DFU_DNLOAD",
                [
                    (enc_emu.MARKER_ADDR, 1),
                    (enc_emu.RUN_BASE, enc_emu.DUMP_WORDS),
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

    verify_good_hil_transcript(
        _extract_case_block(combined, "UART", "good_boot"),
        _extract_case_block(combined, "JLINK", "good_boot"),
        fixture,
    )
    verify_dfu_drop_hil_transcript(
        _extract_case_block(combined, "UART", "wrong_key"),
        _extract_case_block(combined, "JLINK", "wrong_key"),
        "wrong-key",
    )
    verify_dfu_drop_hil_transcript(
        _extract_case_block(combined, "UART", "tampered_ciphertext"),
        _extract_case_block(combined, "JLINK", "tampered_ciphertext"),
        "tampered-ciphertext",
    )
    print(
        "HIL PASS: encrypted Slot A booted (MRAM stayed ciphertext at rest), "
        "wrong-key and tampered-ciphertext images scrubbed SRAM and dropped cleanly to DFU."
    )


def _format_jlink_mem32(base_addr: int, words: list[int]) -> str:
    """Format synthetic J-Link ``mem32`` output lines for offline self-test."""
    lines: list[str] = []
    for off in range(0, len(words), 4):
        chunk = " ".join(f"{w:08X}" for w in words[off : off + 4])
        lines.append(f"{base_addr + off * 4:08X} = {chunk}")
    return "\n".join(lines) + "\n"


def run_selftest(repo_root: Path) -> None:
    """Verify MRAM bounds guard, OTP write rejection, and HIL transcript verifiers offline."""
    with tempfile.TemporaryDirectory() as td:
        tdir = Path(td)
        _, _, good_pk = enc_emu.provision_ephemeral_dev_key(repo_root, tdir, prefix="st_good")
        _, _, wrong_pk = enc_emu.provision_ephemeral_dev_key(repo_root, tdir, prefix="st_wrong")

    fixture = enc_emu.build_fixture(repo_root, good_pk, wrong_pk)
    body_len = len(fixture.plaintext_body)

    # Confirm MRAM bounds guard accepts encrypted Slot A and rejects Extra-MRAM OTP key address.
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
    )
    verify_good_hil_transcript(good_uart, good_jlink, fixture)

    drop_uart = (
        "ra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\r\n"
        "dfu-bootloader: enc-key provisioned (dev)\r\n"
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000\r\n"
        "dfu-bootloader: no bootable slot -- entering DFU\r\n"
        "dfu-bootloader: DFU device up on USB-FS, awaiting DFU_DNLOAD...\r\n"
    )
    drop_jlink = _format_jlink_mem32(enc_emu.MARKER_ADDR, [0]) + _format_jlink_mem32(
        enc_emu.RUN_BASE, [0] * enc_emu.DUMP_WORDS
    )
    verify_dfu_drop_hil_transcript(drop_uart, drop_jlink, "selftest-wrong-key")
    print(
        "selftest PASS: encrypted HEX MRAM guard, OTP rejection, and HIL transcript verifiers OK."
    )


def main(argv: list[str] | None = None) -> int:
    """Parse CLI arguments and run offline selftest or EK-RA8D2 encrypted DFU HIL."""
    repo_root = enc_emu.find_repo_root()
    ap = argparse.ArgumentParser(
        description="Verify encrypted dfu_bootloader boot, MRAM ciphertext, and DFU drop on HIL."
    )
    ap.add_argument("--mode", choices=("selftest", "hil"), default="selftest")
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
    ap.add_argument("--star-host", default="star")
    ap.add_argument("--uart", default=base_hil.DEFAULT_UART)
    ap.add_argument("--jlink-sn", default=base_hil.DEFAULT_JLINK_SN)
    ap.add_argument("--jlink-device", default=base_hil.DEFAULT_JLINK_DEVICE)
    ap.add_argument("--timeout", type=int, default=30)
    args = ap.parse_args(argv)

    if args.mode == "selftest":
        run_selftest(repo_root)
        return 0

    run_hil_bench(args, repo_root)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
