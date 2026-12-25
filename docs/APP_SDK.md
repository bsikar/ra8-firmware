# RA8 `.fwapp` SDK, Sandbox & Runtime Specification

This document specifies the signed `.fwapp` package format (v1/v2/v3), the capability sandbox (`libs/os/fw_rtos/src/cap_sandbox.zig`), the atomic dual-slot installer (`libs/os/fw_app/src/internal/slot_installer.zig`), watchdog supervision (`libs/os/fw_app/src/internal/watchdog_supervisor.zig`), versioned syscall ABI (`libs/os/fw_app/src/internal/syscall_abi.zig`), and the freestanding Zig App SDK (`libs/os/fw_app_sdk/`). Low-level `extern` struct byte layouts and resident-side validation precedence live in [`APP_API.md`](APP_API.md).

---

## 1. End-to-End Lifecycle

<img src="diagrams/rtos_modules.svg" alt="Loadable RTOS module lifecycle: .fwapp Ed25519 verification, capability grant, W^X MPU arena, SVC syscall gate, and IPC queue/mailbox" width="100%">

```
Zig App (libs/os/fw_app_sdk)
  -> Compile freestanding thumb-freestanding-eabihf (Cortex-M85, zero heap)
  -> Pack & Ed25519-sign into .fwapp v3 (package_v3.packInto / fwapp_pack)
  -> Upload via USB MSC 512B sectors OR Wi-Fi HTTP POST /api/v1/apps/install
  -> DualSlotInstaller verifies header, caps, RAM/stack/flash budgets, SHA-256, Ed25519
  -> Writes INACTIVE flash bank (A or B), verifies readback SHA-256, flips ping-pong CRC32C journal
  -> SandboxTable admits app (default-deny policy & quotas)
  -> WatchdogSupervisor monitors heartbeats, isolates faults, backs off / quarantines, and rolls back unconfirmed upgrades
```

All runtime components are pure freestanding Zig with zero heap allocation, zero `.c`/`.h` files, and zero `@import("c")`.

---

## 2. `.fwapp` Binary Package Format

Legacy containers (`v1`: 160-byte header; `v2`: 168-byte header with 16x16 2bpp icon) remain supported by `libs/os/fw_app/src/internal/appimg.zig` and are automatically normalized by `package_v3.parseWithLimits` / `package_v3.verify`.

### Format Revision 3 Header (`HeaderV3`, 224 bytes, little-endian, zero padding)

| Offset | Size | Field | Validation Rule |
|-------:|-----:|-------|-----------------|
| `0x00` | 4 | `magic` | `0x46574150` (`"FWAP"`) |
| `0x04` | 4 | `format_version` | `3` |
| `0x08` | 2 | `abi_major` | `1 ..= host.abi_major` (current: `3`) |
| `0x0A` | 2 | `abi_minor` | If `abi_major == host.abi_major`, `<= host.abi_minor` (current: `0`) |
| `0x0C` | 2 | `app_version_major` | Semantic app version major |
| `0x0E` | 2 | `app_version_minor` | Semantic app version minor |
| `0x10` | 2 | `app_version_patch` | Semantic app version patch |
| `0x12` | 2 | `flags` | Bitmask of `Flags.known` (`pic_code=0x1`, `xip_capable=0x2`, `debug_build=0x4`) |
| `0x14` | 4 | `entry_offset` | `< code_size` |
| `0x18` | 4 | `code_size` | `>= 1`; `code_size + data_size <= flash_cap_bytes` |
| `0x1C` | 4 | `data_size` | Initialized data bytes |
| `0x20` | 4 | `bss_size` | Zero-initialized RAM bytes |
| `0x24` | 4 | `stack_size` | `>= 1024` (`stack_min`), `<= ram_cap_bytes`, `<= platform.max_stack_bytes` |
| `0x28` | 4 | `ram_cap_bytes` | `data_size + bss_size + stack_size <= ram_cap_bytes <= platform.max_ram_bytes` |
| `0x2C` | 4 | `flash_cap_bytes` | `code_size + data_size <= flash_cap_bytes <= platform.max_flash_bytes` |
| `0x30` | 8 | `capability_mask` | 64-bit bitmask; only bits in `CapMask.known` (`0xFFFF`) permitted |
| `0x38` | 32 | `app_id` | NUL-terminated, non-empty, printable ASCII, no `/`, `\`, `:`, `.`, `..` |
| `0x58` | 32 | `display_name` | NUL-terminated ASCII label |
| `0x78` | 4 | `icon_offset` | Byte offset into payload (`>= code_size + data_size`), or `0` if none |
| `0x7C` | 4 | `icon_length` | `64` (16x16 2-bit grayscale) or `0` |
| `0x80` | 32 | `payload_sha256` | SHA-256 over the full payload (`code || data [|| icon]`) |
| `0xA0` | 64 | `signature` | Ed25519 `R || S` over `header[0..0xA0] || payload`, strictly non-zero |

### Signing & Verification Order

1. **Header & budget checks** (`parseWithLimits`): magic, version, flags, capability mask validity, identity characters, ABI version-skew check, RAM/stack/flash caps, icon bounds, and payload SHA-256 digest.
2. **Host capability policy** (`verify`): every bit in `capability_mask` must be permitted by `AdmissionPolicy.granted_caps`; withheld bits fail with `Error.AccessDenied`.
3. **Unsigned rejection**: an all-zero 64-byte signature field fails with `Error.UnsignedImage` before consulting the crypto verifier.
4. **Ed25519 verification**: verifies `signature` over the two non-contiguous runs `header[0..signature_offset]` and `payload` under the pinned 32-byte Ed25519 public key.

Zero-heap deterministic signing is provided by `package_v3.packInto(...)`, which derives a message-bound SHA-256 nonce for `Ed25519.KeyPair.signerWithBaseNonce` and requires no allocator or host RNG. Legacy v1/v2 RTOS module images can still be packed from the CLI using `fwapp_pack` (`libs/os/fw_app/tools/fwapp_pack.zig`).

---

## 3. Capability Model & Permission Sandbox

Implemented in `libs/os/fw_rtos/src/cap_sandbox.zig` (`SandboxTable`) and shared bit-for-bit with `package_v3.CapMask`.

| Bit | Mask | Name | Scope |
|----:|------|------|-------|
| 0 | `0x0001` | `display` | Screen region queries, rectangle/image draw, touch input |
| 1 | `0x0002` | `fs` (`storage`) | Sandboxed files under `/apps/<app_id>/` |
| 2 | `0x0004` | `net` (`network`) | Socket creation, outbound connect, send/recv |
| 3 | `0x0008` | `led` | Board status LED control |
| 4 | `0x0010` | `audio` | PCM/I2S stream configuration and playback/capture |
| 5 | `0x0020` | `camera` | Camera frame capture |
| 6 | `0x0040` | `ipc` | Bounded cross-app/system IPC channels |
| 7 | `0x0080` | `crypto` | PSA crypto / RNG / hash operations |
| 8 | `0x0100` | `sensors` | IMU / temperature / ambient / battery sensors |
| 9 | `0x0200` | `bluetooth` | BLE GATT / scan / advertise |
| 10 | `0x0400` | `usb` | USB CDC / HID / MSC access |
| 11 | `0x0800` | `timer_hr` | High-resolution timer / alarm |
| 12 | `0x1000` | `rtc` | Wall-clock RTC read |
| 13 | `0x2000` | `power` | Wake lock / sleep inhibit |
| 14 | `0x4000` | `clipboard` | Shared clipboard read/write |
| 15 | `0x8000` | `notifications` | System notification toasts |

### Enforcement Guarantees

- **Default-deny**: unrequested capabilities are never granted; unknown upper bits (`~0xFFFF`) fail admission.
- **Monotonic attenuation**: an app can permanently shed privileges at runtime via `cap_drop` (`SandboxTable.attenuate`); any attempt to re-add a dropped bit fails with `EscalationForbidden` / `Status.denied`.
- **Host revocation & quarantine**: the supervisor can revoke bits or quarantine an app slot immediately, blocking every subsequent operation.
- **Filesystem confinement**: every relative path is normalized into `/apps/<app_id>/<rel_path>`; `.`, `..`, leading/trailing `/`, `\`, `:`, NUL, and non-printable bytes are rejected before reaching storage, alongside per-app open-file and byte quotas.
- **Network & IPC policies**: optional TLS-only enforcement (`require_tls`), destination port allowlists, socket quotas, and 32-channel IPC bitmask filtering.
- **Audit ring**: `AuditLog(N)` records allow/deny/attenuation/revocation events in a fixed-size ring buffer.

---

## 4. Dual-Slot Installer & Upload Framing

Implemented in `libs/os/fw_app/src/internal/slot_installer.zig` over an abstract `StorageBackend` vtable (`read`, `write`, `erase_sector`, `sync`).

### Flash Layout & Power-Fail Atomicity

- Sectors `0` and `1` store ping-pong metadata journal copies (`meta_a`, `meta_b`) guarded by magic `0x4657534D` (`"FWSM"`), monotonic `generation`, and Castagnoli CRC32C.
- Each installed app owns two equal-sized banks: **Bank A** and **Bank B**.
- Upgrades erase and program only the **inactive** bank, verify full-image readback SHA-256, and then atomically commit the alternate metadata journal sector with `pending_confirm = 1`.
- If power is lost mid-write to either the inactive bank or the new metadata sector, `recover()` discards the torn sector via CRC32C and boots the previous valid generation untouched.
- After healthy runtime confirmation, `confirmActive(app_id)` clears `pending_confirm`. If the new bank faults before confirmation, `rollback(app_id)` quarantines the failing bank and flips `active_bank` back to the prior known-good bank.
- `uninstall(app_id)` commits the journal removal first and then erases both flash banks.

### Upload Transports

- **USB MSC Drop-In (`MscUploadSession`)**: ingests 512-byte sectors (or arbitrary chunks), inspects the `.fwapp` header as soon as the first 224 bytes arrive to reject bad magic or oversized payloads early, and commits into `DualSlotInstaller`.
- **Wi-Fi HTTP Upload (`HttpUploadSession`)**: incremental, zero-heap HTTP/1.1 parser for `POST /api/v1/apps/install` supporting both `Content-Length` and `Transfer-Encoding: chunked` across arbitrary TCP segment splits, plus optional `X-RA8-Sha256` verification. Returns standard status codes (`200 OK`, `400 Bad Request`, `403 Forbidden` on bad signature/policy denial, `404 Not Found`, `405 Method Not Allowed`, `413 Payload Too Large`, `507 Insufficient Storage`).

---

## 5. Watchdog Supervision & Fault Containment

Implemented in `libs/os/fw_app/src/internal/watchdog_supervisor.zig` (`WatchdogSupervisor`).

- **Heartbeat watchdog**: running apps invoke the `watchdog_checkin` syscall (request `25`) periodically; missing `heartbeat_timeout_ms` triggers `.watchdog_timeout` containment.
- **Fault containment**: immediate hardware/sandbox faults (`mpu_mem_manage`, `stack_overflow`, `bus_fault`, `usage_fault`, `hard_fault`, `cap_violation`, `panic_trap`, `oom_budget`, `abi_trap`) contain only the offending slot while healthy peer apps keep running.
- **Structured crash reports**: fixed-size `CrashReport` records stored in `CrashLog(N)` capture `timestamp_ms`, `app_id`, `fault_kind`, ARMv8-M register state (`pc`, `lr`, `sp`, `psr`, `cfsr`, `mmfar`, `bfar`, `psplim`), stack usage/limit, `restart_attempt`, `quarantined`, and `triggered_rollback`.
- **Backoff, quarantine & rollback**: restarts back off exponentially (`min(initial_backoff_ms << (attempt - 1), max_backoff_ms)`). Exceeding `max_crashes_in_window` within `crash_window_ms` quarantines the slot and invokes `on_rollback` if the app was still `pending_confirm`. Running cleanly for `healthy_reset_ms` resets the crash streak and invokes `on_confirm`.

---

## 6. Versioned Syscall ABI Reference

Defined in `libs/os/fw_app/src/internal/syscall_abi.zig` and `libs/os/fw_app/src/internal/api/types.zig`. Request numbers are strictly append-only (0 is never valid).

| # | Request | Intro ABI | Capability | Arguments (`p1`, `p2`, `p3`) |
|--:|---------|:---------:|------------|------------------------------|
| 1 | `api_version` | 1.0 | none | `() -> host_major` |
| 2 | `exit` | 1.0 | none | `(exit_code)` |
| 3 | `ticks` | 1.0 | none | `(*u32 out)` |
| 4 | `sleep` | 1.0 | none | `(ms)` |
| 5 | `screen_info` | 1.0 | `display` | `(*ScreenInfo out)` |
| 6 | `draw_rect` | 1.0 | `display` | `(*const Rect, argb)` |
| 7 | `draw_image` | 1.0 | `display` | `(*const Rect, pixels_ptr, byte_len)` |
| 8 | `file_open` | 1.0 | `fs` | `(*FileOpen)` |
| 9 | `file_read` | 1.0 | `fs` | `(*FileIo)` |
| 10 | `file_write` | 1.0 | `fs` | `(*FileIo)` |
| 11 | `file_close` | 1.0 | `fs` | `(handle)` |
| 12 | `touch_event` | 1.0 | `display` | `(*TouchEvent out)` (`no_event=8` when empty) |
| 13 | `led_set` | 2.0 | `led` | `(led_index, on)` |
| 14 | `audio_config` | 3.0 | `audio` | `(*const AudioConfig)` |
| 15 | `audio_write` | 3.0 | `audio` | `(*AudioWrite)` |
| 16 | `net_socket` | 3.0 | `net` | `(proto, *u32 handle_out)` |
| 17 | `net_connect` | 3.0 | `net` | `(*const NetConnect)` |
| 18 | `net_send` | 3.0 | `net` | `(*NetIo)` |
| 19 | `net_recv` | 3.0 | `net` | `(*NetIo)` |
| 20 | `net_close` | 3.0 | `net` | `(handle)` |
| 21 | `ipc_send` | 3.0 | `ipc` | `(*IpcMsg)` |
| 22 | `ipc_recv` | 3.0 | `ipc` | `(*IpcMsg)` |
| 23 | `camera_grab` | 3.0 | `camera` | `(*CameraFrame)` |
| 24 | `cap_drop` | 3.0 | none | `(new_mask_lo32, new_mask_hi32)` |
| 25 | `watchdog_checkin` | 3.0 | none | `(sequence_number)` |

### Status Words

`0=ok`, `1=unknown_request`, `2=denied`, `3=bad_pointer`, `4=bad_argument`, `5=not_found`, `6=io_error`, `7=no_resource`, `8=no_event`.

### Version-Skew Rules

- **Older app on newer firmware** (e.g., ABI 1.0/2.0 on a 3.0 host): admitted cleanly; frozen requests `1..13` preserve exact numbers, struct layouts, and status words.
- **Newer app on older firmware** (e.g., ABI 3.0 on a 2.0 host, or ABI 3.1 on a 3.0 host): refused at admission with `Error.UnsupportedAbi`.
- **Unsupported request at runtime**: calling any request above the host's ABI ceiling returns `Status.unknown_request` without touching any backend.

---

## 7. Building Apps with `libs/os/fw_app_sdk`

`libs/os/fw_app_sdk/` provides a zero-heap freestanding Zig SDK:

- `manifest.zig` -- `AppManifest` with compile-time validation (`validateComptime`) and `toPackSpec`.
- `syscall.zig` -- `Client(entry)` typed syscall wrappers plus ARMv8-M `targetTrap` (`svc #0`).
- `gfx.zig` -- `Canvas(Host)` immediate-mode rectangles, borders, buttons, progress bars, and built-in 3x5 bitmap font.
- `input.zig` -- `hitTest` and `GestureDetector` (tap + 4-way swipe recognition).
- `storage.zig` -- `Store(Host)` sandboxed `readAll`/`writeAll` and CRC32C-framed `saveRecord`/`loadRecord`.

### Minimal App Skeleton

```zig
const sdk = @import("fw_app_sdk");

pub const manifest: sdk.manifest.AppManifest = .{
    .app_id = "com.example.hello",
    .display_name = "Hello",
    .capabilities = sdk.manifest.Cap.display,
    .stack_size = 4096,
    .ram_cap_bytes = 16 * 1024,
    .flash_cap_bytes = 32 * 1024,
};
comptime { manifest.validateComptime(); }

pub fn step(comptime Host: type) sdk.syscall.Error!void {
    const canvas = try sdk.gfx.Canvas(Host).query();
    try canvas.clear(sdk.gfx.Color.bg_dark);
    try canvas.drawText(12, 12, "HELLO RA8", 2, sdk.gfx.Color.white);
    try Host.watchdogCheckin(1);
}
```

### Bundled Sample Apps (`libs/os/fw_app_sdk/src/apps/`)

| Sample | App ID | Capabilities | Highlights |
|--------|--------|--------------|------------|
| **Calculator** (`calculator.zig`) | `com.ra8.sdk.calculator` | `display` | 4-function i64 arithmetic, negation, backspace, clear, overflow & div-by-zero protection, 4x5 touch keypad |
| **2048** (`game_2048.zig`) | `com.ra8.sdk.game2048` | `display \| fs` | 4x4 slide/merge rules, touch swipe control, deterministic xorshift32 spawner, CRC32C high-score persistence |
| **Pomodoro** (`pomodoro.zig`) | `com.ra8.sdk.pomodoro` | `display \| led \| fs` | Work / short-break / long-break state machine, wrap-safe `ticks()` timer, progress bar, board LED alert, session persistence |
| **Hex Viewer** (`hex_viewer.zig`) | `com.ra8.sdk.hexviewer` | `display \| fs` | 8-byte hex + ASCII file view over bounded 1 KiB static buffer, swipe/button scroll, byte/u16/u32 LE cursor inspector |

---

## 8. Verification & Testing

Run the in-repo host unit, conformance, integration, and freestanding Cortex-M85 compile checks:

```bash
# Capability sandbox standalone tests
zig test libs/os/fw_rtos/src/cap_sandbox.zig

# fw_app: v1/v2/v3 package, ABI version-skew, dual-slot installer, watchdog, lifecycle integration
(cd libs/os/fw_app && zig build test -j1)

# fw_app_sdk: SDK tests, 4 sample app end-to-end tests, and Cortex-M85 freestanding build
(cd libs/os/fw_app_sdk && zig build test -j1 && zig build arm-check -j1)

# Format check
zig fmt --check libs/os/fw_app libs/os/fw_app_sdk libs/os/fw_rtos/src/cap_sandbox.zig
```

> **Note on EIL (`ra8-emulator`):** The in-repo suites in `libs/os/fw_app/tests/app_lifecycle_integration.zig` and `libs/os/fw_app_sdk/tests/samples.zig` validate full hot-load, crash isolation, permission denial, and sample-app execution deterministically on the host, while `zig build arm-check` verifies freestanding Cortex-M85 codegen. Full emulated board-image EIL execution against the external `ra8-emulator` CLI is run separately in the EIL pipeline.
