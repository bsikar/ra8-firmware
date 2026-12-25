# Low-Level Module Call Table (`fw_app_api_t`)

This document specifies the low-level trap convention, `extern` argument struct
layouts, and resident-side validation order for loadable `.fwapp` modules
(`libs/os/fw_app/src/internal/api/`).

For the full `.fwapp` v3 container header, 16-bit capability sandbox,
dual-slot installer, watchdog supervisor, status words, and complete append-only
syscall table (requests `1..25`), see [`APP_SDK.md`](APP_SDK.md) (and
[`formats/FWAP.md`](formats/FWAP.md) for wire details).

## How a Call Travels

```text
module thread                     fw_rtos SVC gate            resident image
-------------                     ----------------            --------------
Api.drawRect(rect, argb)
  -> module trap (req 6, &rect, argb, 0)
                                  SVC trap -> kernel dispatch
                                    -> module_manager_application_request(6, ...)
                                                              kernel.dispatch(backend, caller, 6, ...)
                                                                checks, then backend.fill(...)
  <- status word ---------------------------------------------
```

No kernel function pointer crosses into the module. The module only packs words
and traps; every capability, pointer, and argument check runs in the resident
image against the calling module so a module never executes kernel code under
its own MPU view.

- **Module side (`libs/os/fw_app/src/internal/api/module.zig`):** `Api(entry)`
  provides typed wrappers (also exposed via `libs/os/fw_app_sdk/src/syscall.zig`)
  returning `module.Error` on non-`ok` status words.
- **Resident side (`libs/os/fw_app/src/internal/api/kernel.zig`):**
  `kernel.dispatch(backend, caller, request, p1, p2, p3)` builds `Caller` from
  the module's admitted data/shared regions and manifest capability mask, runs
  the checks below, and dispatches into the host `Backend`.

## Core Argument Structs (Requests `1..13`)

All argument structs are `extern`, little-endian, and live in module memory
(`Word` is 32 bits on Cortex-M). Requests `14..25` and the full request/status
tables live in [`APP_SDK.md`](APP_SDK.md#6-versioned-syscall-abi-reference).

| Struct | Fields (offset on Cortex-M85) |
|--------|-------------------------------|
| `Rect` | `x u16 @0`, `y u16 @2`, `w u16 @4`, `h u16 @6` |
| `ScreenInfo` | `width u16 @0`, `height u16 @2`, `bytes_per_pixel u16 @4` (4), `reserved u16 @6` |
| `FileOpen` | `path Word @0`, `path_len u32 @4`, `flags u32 @8`, `handle u32 @12` (out) |
| `FileIo` | `handle u32 @0`, `buffer Word @4`, `len u32 @8`, `done u32 @12` (out) |
| `TouchEvent` | `kind u16 @0`, `x u16 @2`, `y u16 @4`, `button u16 @6` |

- **Open flags:** `read = 0x1`, `write = 0x2`, `create = 0x4` (with `write`:
  create or truncate). At least one of `read`/`write` must be set; unknown bits
  are refused.
- **`TouchEvent.kind`:** `press = 1`, `move = 2`, `release = 3`,
  `button_down = 4`, `button_up = 5`.
- **Input capability:** `touch_event` requires `display` (`0x0001`); a module
  without a screen region receives no touch input.

## Resident-Side Validation Order

`kernel.dispatch` refuses in strict order and stops at the first failure so a
refused call never reaches the backend:

1. **Unknown request:** Rejects any request ID outside the supported range (`0`
   is never valid).
2. **Capability:** Verifies the required bit in the caller's admitted manifest
   before reading any pointer.
3. **Pointers:** Every pointer and nested buffer must lie wholly within the
   module's data or shared region (non-null, non-wrapping, naturally aligned).
   Argument blocks are copied out of module memory before validation to prevent
   TOCTOU mutation by peer module threads; out fields are written back only
   after backend success.
4. **Arguments:** Rectangles must be non-empty and inside the module's screen
   region; `draw_image` byte length must equal `w * h * bytes_per_pixel`; words
   exceeding 32-bit bounds are refused.
5. **Paths:** `file_open` paths must be 1..96 bytes of printable ASCII split by
   single `/`, with no `.`, `..`, empty component, `\`, or `:`. The backend
   receives `/apps/<app_id>/<path>` using `app_id` from the admitted header.

## Versioning and Tests

`abi.version` matches the `.fwapp` header's `api_version_current` (pinned by a
unit test). Requests are strictly append-only: never reuse or renumber an
existing request ID. Host coverage lives in
`libs/os/fw_app/tests/app_api.zig` and
`libs/os/fw_app/tests/app_api_refusal.zig`.
