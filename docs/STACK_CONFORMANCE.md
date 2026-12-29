# RA8 Pure-Zig Firmware Stack Conformance & Hardening Matrix

> **Milestone 3 Reference (`RA8FW-1708` / `RA8FW-1758`).**
> Authoritative summary of RFC conformance, protocol/kernel hardening,
> adversarial resilience, fault-injection coverage, and honest HIL status across
> the pure-Zig RA8 firmware stack (`bsikar/ra8-firmware`).

---

## 1. Repository-Wide Hardening Invariants

All Milestone 3 firmware stacks adhere to the following repository gates:

| Invariant | Policy | Enforcement |
|---|---|---|
| Language purity | **100% first-party Zig** (`0` `.c`/`.h`, `0` `@import("c")`, `0` `*_abi.zig`/`*_shim.zig`) | `scripts/checks/check_language_ledger.py` |
| Production file size | `<= 1,000` lines above the first col-0 `test` block (no `pub` below it) | `scripts/checks/check_file_size.py` |
| Formatting & headers | `zig fmt --check`, SPDX MIT + copyright header on every source/test file | `zig fmt --check` |
| Freestanding readiness | Zero heap allocation on embedded hot paths; Cortex-M85 & Cortex-M33 cross-compile checks | `zig build arm-check` / `check-freestanding` / `freestanding-check` |
| Hardware honesty | Physical silicon measurements are never fabricated; unmeasured bench items are explicitly tagged **Pending Physical EK-RA8D2 HIL** | Code provenance enums + Section 9 matrix |

---

## 2. Subsystem Conformance & Hardening Coverage

### 2.1 Pure-Zig Native Fuzzing (`RA8FW-1709..1717`)

- **Paths:** `tests/fuzz/`, `tests/zig_host/fuzz_tests.zig`, `scripts/checks/run_fuzz.sh`, `docs/FUZZING.md`
- **Engine:** Pure-Zig `std.testing.fuzz` / `zig build test --fuzz`.
- **Target surface:**
  - `fw_tls`: TLS 1.3 record framing, handshake messages, extensions, X.509/ASN.1 DER (`RA8FW-1711`).
  - `ra8_tcpip`: Ethernet, ARP, IPv4, ICMP, UDP, TCP, DHCP, DNS, HTTP parsers (`RA8FW-1712`).
  - `ra8_usb_core`: SETUP packets, descriptors, MSC BOT/SCSI, CDC, HID, DFU (`RA8FW-1713`).
  - `ra8_ble_host`: HCI packets, L2CAP signaling, ATT PDUs, GATT, SMP (`RA8FW-1714`).
  - Media/book codecs: `fw_deflate`, `fw_xz`, `fw_webp`, `fw_imgdec`, `fw_ttf`, `fw_reflow`, `fw_epub` (`RA8FW-1715`).
  - Storage/transport/NPU: `ra8_wear_level`, `fw_fs`, `ra8_c6proto`, `fw_npu` FlatBuffer/Vela parsers (`RA8FW-1716`).
- **CI replay:** Minimized seed corpora under `tests/fuzz/corpus/` replayed deterministically by `scripts/checks/run_fuzz.sh` (`RA8FW-1717`).

### 2.2 TLS 1.3 & PSA Cryptography (`RA8FW-1718..1726`)

- **Paths:** `libs/security/fw_tls/`, `libs/security/fw_crypto/`
- **Standards & RFCs:** RFC 8446 (TLS 1.3), RFC 5280 (X.509v3 PKIX), RFC 7301 (ALPN), RFC 7748 (X25519), RFC 8032 (Ed25519), RFC 8439 (ChaCha20-Poly1305), NIST SP 800-38D (AES-GCM), FIPS 180-4 (SHA-256/384).
- **Hardening deliverables:**
  - Wycheproof-style edge-case vector suite for AES-GCM, ChaCha20-Poly1305, X25519, P-256, Ed25519, and SHA-256/384 (`RA8FW-1719`).
  - X.509v3 chain verification covering BasicConstraints, KeyUsage, EKU, NameConstraints, and SAN matching (`RA8FW-1720`).
  - Mutual TLS (mTLS) client certificate & `CertificateVerify` with PSA/RSIP key-binding interface (`RA8FW-1721`).
  - Session resumption (`NewSessionTicket` + PSK binder) and ALPN negotiation (`RA8FW-1722`).
  - `KeyUpdate`, `HelloRetryRequest`, and fragmented record/handshake edge-case tests (`RA8FW-1723`).
  - Interop harness targeting OpenSSL 3.x / Go `crypto/tls` (`RA8FW-1724`, gracefully skipped if host lacks tool).
  - Constant-time MAC/padding/scalar path audit using `std.crypto.timing_safe.eql` (`RA8FW-1725`).
  - 1,000-session SW-emulated endurance suite (`RA8FW-1726`; physical RSIP hardware crypto + EK-RA8D2 HIL remains **Pending Physical Hardware**).

### 2.3 TCP/IP & Application Protocols (`RA8FW-1727..1735`)

<img src="diagrams/networking.svg" alt="Networking coupling map: fw_tls, ra8_tcpip, fw_wifi, fw_c6link, and ra8_c6proto boundaries" width="100%">

- **Paths:** `libs/net/ra8_tcpip/`
- **Standards & RFCs:**
  - Transport: RFC 793 / RFC 9293 (TCP), RFC 5681 / RFC 6582 / RFC 9438 (NewReno/CUBIC congestion control), RFC 2018 (SACK), RFC 7323 (Window Scaling & PAWS timestamps) (`RA8FW-1728`).
  - IPv6: RFC 8200 (IPv6), RFC 4443 (ICMPv6), RFC 4861 (NDP), RFC 4862 (SLAAC), RFC 3596 (DNS AAAA) (`RA8FW-1730`).
  - Application layer: RFC 9112 (HTTP/1.1 keep-alive, chunked transfer, range requests, redirects, pluggable TLS transport -- `RA8FW-1731`), RFC 6455 (WebSocket client & server framing -- `RA8FW-1732`), OASIS MQTT 3.1.1 / 5.0 (QoS 0/1/2, keep-alive, LWT -- `RA8FW-1733`), RFC 6762 (mDNS), RFC 6763 (DNS-SD), RFC 4330 (SNTP) (`RA8FW-1734`).
- **Torture & resilience:**
  - Impaired-link virtual TCP torture suite covering loss, reordering, duplication, MTU blackholes, and resets (`RA8FW-1729`).
  - Network pool exhaustion, SYN-flood, and malformed-packet resilience stress suite (`RA8FW-1735`).

### 2.4 USB Core, PAL & Device/Host Classes (`RA8FW-1736..1742`)

- **Paths:** `libs/drivers/ra8_usb_core/`, `libs/drivers/ra8_usb_pal/`
- **Standards:** USB 2.0 Specification (Chapter 9), USB CDC-ACM 1.2, USB MSC BOT/SCSI, USB DFU 1.1, USB HID 1.11, USB Audio Class 2.0 (Audio20), USB/IP v1.1.1.
- **Hardening deliverables:**
  - USB-IF Chapter 9 state-machine conformance: `DeviceQualifierDesc`, alt-setting endpoint reconfiguration, EP0/endpoint HALT STALL recovery, suspend/remote-wakeup signaling (inline `ch9_conformance_tests` in `libs/drivers/ra8_usb_core/src/device/stack.zig`, `RA8FW-1737`).
  - Composite device descriptor builder & collision validator with CDC-ACM + MSC-BOT + DFU 1.1 concurrent routing (inline `composite_cdc_msc_dfu_tests` in `libs/drivers/ra8_usb_core/src/device/composite.zig`, `RA8FW-1738`).
  - UAC 2.0 isochronous audio streaming with `ClockSourceDesc`, Feature Unit controls, and FS 10.14 / HS 16.16 async feedback (inline `device_uac2_tests` in `libs/drivers/ra8_usb_core/src/device/uac2_audio.zig`, `RA8FW-1739`).
  - HID device & host support for Keyboard, Media/Consumer-Control (`0x0C`), and Vendor HID (`0xFF00`) (inline `hid_classes_tests` in `libs/drivers/ra8_usb_core/src/host/hid.zig`, `RA8FW-1740`).
  - 2-tier cascaded Host Hub driver with suspend/resume, over-current fault recovery, and 200-cycle hot-plug/unplug stress covering >127 address wraparound (inline `host_hub_stress_tests` in `libs/drivers/ra8_usb_core/src/sim/virtual_hub.zig`, `RA8FW-1741`).
  - Virtual-bus bulk/isoc throughput & USB/IP v1.1.1 EIL suite (inline `eil_throughput_tests` in `libs/drivers/ra8_usb_core/src/sim/usbip.zig`, `RA8FW-1742`; live external `vhci_hcd` TCP attach depends on external emulator/host kernel).

### 2.5 BLE Host Stack (`RA8FW-1743..1749`)

- **Paths:** `libs/net/ra8_ble_host/`
- **Standards:** Bluetooth Core Specification v5.x (HCI, L2CAP, SMP LESC, ATT, GATT, GAP Dual-Role & Privacy).
- **Hardening deliverables:**
  - SMP LE Secure Connections (P-256 ECDH, Numeric Comparison / Passkey / Just Works) & persistent bonding store (`RA8FW-1744`).
  - ATT MTU exchange, signed writes, prepare/execute long writes, and pipelined notifications/indications (`RA8FW-1745`).
  - Declarative GATT Server table builder & GATT Client service/characteristic discovery (`RA8FW-1746`).
  - Concurrent Central + Peripheral dual-role connection-parameter updates & RPA privacy rotation (`RA8FW-1747`).
  - Virtual-HCI two-peer conformance & packet-drop/disconnect torture suite (`RA8FW-1748`).
  - Virtual `ra8_c6proto` HCI bridge harness (`RA8FW-1749`; live physical ESP32-C6 radio interop on EK-RA8D2 remains **Pending Physical Hardware**).

### 2.6 RTOS Kernel, MPU Isolation, Dual-Core IPC & Latency Harness (`RA8FW-1750..1753, 1756`)

- **Paths:** `libs/os/fw_rtos/`
- **Hardening deliverables:**
  - **Priority Inheritance & Deadlock/Starvation (`RA8FW-1751`):**
    - Fixed transitive PI unwind across `blocked_on_mutex` chains on waiter timeout, thread termination, and dynamic `setPriority`, and added N-thread mutex wait-graph cycle detection (`wouldDeadlockMutex`) in `libs/os/fw_rtos/src/scheduler.zig`.
    - Verified by inline unit tests in `libs/os/fw_rtos/src/scheduler.zig`: 6-level transitive PI chain boost & timeout unwind, waiter-termination unwind, 2-node AB-BA & 3-node deadlock cycle rejection, recursive mutex PI, equal-priority round-robin starvation freedom across 2,000 ticks, and a 10,000-op deterministic PRNG soak asserting global PI and acyclic-wait-graph invariants.
  - **MPU User-Module Fault Containment (`RA8FW-1752`):**
    - Added freestanding PMSAv8 `RBAR`/`RLAR` access evaluator, `PSPLIM` stack-overflow checker, and module quarantine controller in `libs/os/fw_rtos/src/fault_contain.zig`.
    - Verified by inline unit tests in `libs/os/fw_rtos/src/fault_contain.zig`: stack overflow/underflow quarantine with sibling & kernel survival, illegal SCB/MPU/Secure/shared-SRAM/ungranted-MMIO/peer-module/W^X/XN trapping, deadlock-free mutex auto-release on module crash, and a 10,000-iteration deterministic SVC syscall fuzzer.
  - **Dual-Core CPU0 (M85) <-> CPU1 (M33) Lock-Free IPC (`RA8FW-1753`):**
    - Added cache-line-aligned (`align(32)`), freestanding, acquire/release + `dmb ish` `SpscRing`, `IpcFrame` (CRC-32), and bidirectional `DualCoreChannel` with coalesced doorbells in `libs/os/fw_rtos/src/ipc_ring.zig`.
    - Verified by inline unit tests in `libs/os/fw_rtos/src/ipc_ring.zig`: 32-bit index wraparound (`0xFFFF_FFFF -> 0`), multi-threaded 100,000-frame full-duplex CPU0<->CPU1 linearizability stress, and a 20,000-step interrupt-storm soak with nested ISRs, spurious doorbells, ring saturation backpressure, and `fw_rtos` scheduler wakeups.
  - **IRQ Latency & Context-Switch Characterization (`RA8FW-1756`):**
    - Added freestanding DWT `CYCCNT` (`0xE000_1004`) + host-clock characterization harness in `libs/os/fw_rtos/src/perf_harness.zig`.
    - Characterizes 7 paths (context switch, PMSAv8 MPU table compile, uncontended mutex, PI boost+unwind, ISR semaphore wakeup, SysTick O(1) wheel, SPSC IPC round-trip) with min/p50/p95/p99/max/mean + 8-bucket power-of-2 histograms matching `ra8-emulator` NVIC buckets.
    - Explicitly tags `hil_status = .ek_ra8d2_silicon_hil_pending` -- physical EK-RA8D2 silicon DWT `CYCCNT` capture is **Pending Physical Hardware**.
  - **ARMv8-M Cross-Compilation:** `zig build arm-check -j1` verified for both `cortex_m85` and `cortex_m33` (`thumb-freestanding-eabihf`).

### 2.7 Flash Power-Cut, Wear-Leveling & ENOSPC (`RA8FW-1754..1755`)

- **Paths:** `libs/drivers/ra8_wear_level/`
- **Hardening deliverables:**
  - **10,000+ Deterministic Power-Cut Fault Injector (`RA8FW-1754`):**
    - Inline `power_cut_10k_tests` in `libs/drivers/ra8_wear_level/src/root.zig` sweeps **10,900+ distinct flash write/erase cut points** (6,200+ NOR + 4,200+ NAND + 500+ crash-consistent superblock/COW FS transactions over `BlockBackend`) across `.cut_before`, `.torn_prefix` (varying byte fractions), and `.torn_erase` modes, verifying atomic pre/post state, zero sector resurrection, zero NAND out-of-order writes, zero factory-bad erases, and forward writability after cold remount.
  - **Wear-Leveling Uniformity, BBT Retirement & ENOSPC Recovery (`RA8FW-1755`):**
    - Inline `wear_bbt_enospc_tests` in `libs/drivers/ra8_wear_level/src/wear.zig` verifies hot/cold asymmetric wear balancing (`CV < 0.15` NOR across 1,500 hot overwrites; `CV < 0.20` NAND across 600 rewrites), progressive factory + runtime bad-block retirement with persistent BBT across cold reboots, and 100%-full `Error.NoFreeSpace` / `Error.OutOfRange` handling with full capacity recovery after sector release + remount.

### 2.8 Adversarial Media & Book Resilience (`RA8FW-1757`)

- **Paths:** `libs/codecs/fw_imgdec/`, `libs/codecs/fw_webp/` (`fw_reflow` moved to `bsikar/ra8-dap-ereader`)
- **Hardening deliverables:**
  - **`fw_imgdec` (inline adversarial OOM tests in `libs/codecs/fw_imgdec/src/codec/root.zig`):**
    - Spec-valid RFC 1950/1951 DEFLATE zip bomb (>150x expansion from <1 KiB input) tested directly and embedded in PNG `IDAT`, verifying bounded memory and `DestinationTooSmall` rejection.
    - Huge-header dimension bombs across PNG (`0x7FFF_FFFF^2`), JPEG (`65535^2`), BMP (`0x7FFF_0000 x -0x7FFF_0000` + offset overflow), and GIF (`65535^2` + bad LZW code size).
    - Exhaustive tight-scratch OOM sweep (`0..32 KiB`) over PNG & Baseline/Progressive JPEG verifying `error.OutOfScratch`, strict `scratch.offset == 0` rewind, and clean subsequent full decode.
  - **`fw_webp` (inline adversarial OOM tests in `libs/codecs/fw_webp/src/core/root.zig`):**
    - Huge `VP8X` (`16,777,216^2`), `VP8L` (`16,384^2`), `VP8` (`16,383^2`), and `RIFF` `0xFFFF_FFFF` length-overflow bombs.
    - VP8L recursive transform flood & corrupt lossless `ALPH` payload rejection.
    - Tight-scratch OOM sweep (`0..8 KiB`) across all golden fixtures verifying zero scratch leaks and clean subsequent decode.
  - **`fw_reflow` (`fw_reflow/tests/reflow_adversarial_oom.zig` in `bsikar/ra8-dap-ereader`):**
    - Deeply nested XHTML (500 and 2,000 nested `<div>` levels) with zero stack overflow and clean reset recovery.
    - XML Billion-Laughs `<!ENTITY>` expansion & malformed numeric entity floods (`&#x10FFFF;`, `&#999999999999999999;`, 64 KiB entity stream).
    - Static pool saturation (256 KiB unbroken text payload, 10,000 `<a>` link flood) with exact bounds preservation and clean recovery.
    - CSS 4,000-rule flood, 64-level descendant selectors, extreme numeric sanitization, and adversarial SVG `viewBox` + 2,000-command `<path>` stress.

---

## 3. Verification & Hardware-in-the-Loop (HIL) Honesty Matrix

| Area | Host Unit / Torture / Soak | Freestanding ARMv8-M Build | Emulator EIL | Physical EK-RA8D2 HIL |
|---|---|---|---|---|
| `tests/fuzz/` native Zig fuzzing | Verified (`std.testing.fuzz` + seed replay) | N/A (host harness) | N/A | N/A |
| `fw_tls` & `fw_crypto` | Verified (Wycheproof, X.509, mTLS, 1k SW sessions) | Verified | Applicable | **Pending Physical Hardware** (RSIP silicon endurance) |
| `ra8_tcpip` | Verified (TCP/IPv6/HTTP/WS/MQTT/mDNS/SNTP torture) | Verified | Applicable | **Pending Physical Hardware** (on-board Eth/Wi-Fi soak) |
| `ra8_usb_core` & `ra8_usb_pal` | Verified (Ch9, Composite, UAC2, HID, 2-tier Hub, USB/IP) | Verified (`check-freestanding`) | Virtual-bus verified; `vhci_hcd` emulator-dependent | **Pending Physical Hardware** (USB-IF electrical/host attach) |
| `ra8_ble_host` | Verified (LESC, ATT/GATT, dual-role, virtual HCI) | Verified | Applicable (`ra8_c6proto` virtual) | **Pending Physical Hardware** (live ESP32-C6 radio on EK-RA8D2) |
| `fw_rtos` | Verified (10k PI soak, 10k SVC fuzz, 100k IPC, 20k IRQ storm) | Verified (`arm-check` M85 + M33) | DWT `CYCCNT` ready | **Pending Physical Hardware** (silicon DWT `CYCCNT` capture) |
| `ra8_wear_level` | Verified (10,900+ power-cut points, WL CV, BBT, ENOSPC) | Verified (`lx_nor_driver_ra8_xspi`) | Applicable | **Pending Physical Hardware** (OSPI NOR flash power-cycle bench) |
| `fw_imgdec`, `fw_webp`, `fw_reflow` | Verified (zip bombs, huge headers, deep HTML, OOM sweeps) | Verified (`freestanding-check` / `check-freestanding`) | Applicable | **Pending Physical Hardware** (e-ink reader long-soak bench) |

---

## 4. Reproducible Verification Commands

Run single-threaded (`-j1`) inside each standalone package directory:

```bash
# RTOS kernel, PI/deadlock soak, MPU torture, dual-core IPC, perf harness, M85/M33 arm-check
(cd libs/os/fw_rtos && zig build test -j1 && zig build arm-check -j1)

# Flash 10,900+ power-cut sweep, wear-leveling uniformity, BBT retirement, ENOSPC recovery
(cd libs/drivers/ra8_wear_level && zig build test -j1)

# Adversarial media & book OOM resilience suites
(cd libs/codecs/fw_imgdec && zig build test -j1 && zig build freestanding-check -j1)
(cd libs/codecs/fw_webp && zig build test -j1 && zig build check-freestanding -j1)
# fw_reflow moved to bsikar/ra8-dap-ereader

# Repository-wide formatting, file-size, comment, and pure-Zig ledger gates
zig fmt --check libs/os/fw_rtos libs/drivers/ra8_wear_level libs/codecs/fw_imgdec libs/codecs/fw_webp
python3 scripts/checks/check_file_size.py libs/os/fw_rtos libs/drivers/ra8_wear_level libs/codecs/fw_imgdec libs/codecs/fw_webp
python3 scripts/checks/check_language_ledger.py
```

## EK-RA8D2 Silicon HIL (`RA8FW-1726` / `RA8FW-1756`, 2026-12-19)

Validated on `star` EK-RA8D2 (`001086567198`, 1 GHz):

- **`fw_tls_endurance_hil` (`RA8FW-1726`)**: `TLS_METRIC|cpu_hz=1000000000|sessions=1000|mss=1460|cyccnt=226035598|cyc_per_session=226035` (`226.0 us/session`, `PASS`)
- **`fw_rtos_latency_hil` (`RA8FW-1756`)**: `context_switch` p50=`121` cyc, `mpu_module_switch` p50=`628` cyc, `mutex_uncontended` p50=`190` cyc, `mutex_pi_boost_unwind` p50=`982` cyc, `isr_sem_wakeup` p50=`206` cyc, `systick_wheel` p50=`55` cyc, `ipc_ring_roundtrip` p50=`40` cyc (`PASS`)
