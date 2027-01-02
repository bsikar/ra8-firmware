# FWAP -- The `.fwapp` Signed Module Container (Format v3)

**Magic:** `[4]u8{ 'F', 'W', 'A', 'P' }` (`0x46 0x57 0x41 0x50` on disk) &nbsp;|&nbsp;
**Library:** `libs/os/fw_app` &nbsp;|&nbsp;
**Producer:** `fwapp_pack` (`libs/os/fw_app/tools/fwapp_pack.zig`) &nbsp;|&nbsp;
**Size:** 224-byte header (format v3 only), then the module payload

---

## 1. Synopsis

A third-party app reaches the RA8 as a `.fwapp` file: a canonical 224-byte v3
header (`format_version = 3`) followed by a RTOS module image and optional
16x16 2-bit grayscale icon. Legacy v1 (160-byte) and v2 (168-byte) containers
are retired and explicitly rejected by both `appimg.parse` (`Error.Validation`)
and `package_v3.parseWithLimits` (`Error.UnsupportedFormat`).

Before any of the image is trusted, the loader settles four things:

1. **Is this a supported v3 image for this firmware?** Magic (`FWAP`),
   `format_version == 3`, `flags`, and `abi_major`/`abi_minor` against the
   firmware's syscall table (see [APP_API.md](../APP_API.md) and
   [APP_SDK.md](../APP_SDK.md)).
2. **What may it reach?** A 64-bit capability bitmask (`capabilities`) the app
   declares and the host grants or refuses.
3. **Is the payload intact?** A 32-byte SHA-256 digest (`payload_sha256`) over
   the entire payload (`code || data [|| icon]`).
4. **Who built it?** An Ed25519 signature over `header[0..160] || payload`,
   checked against a pinned public key.

---

## 2. Wire format (Format v3, 224 bytes, little-endian, zero padding)

| Offset | Size | Field | Rule |
|-------:|-----:|-------|------|
| `0x00` | 4 | `magic` | Exact 4-byte ASCII `[4]u8{ 'F', 'W', 'A', 'P' }` (`0x46 0x57 0x41 0x50` on disk) |
| `0x04` | 4 | `format_version` | `3` (all other values rejected) |
| `0x08` | 2 | `abi_major` | `1 ..= fw_app.abi_major` (`3`, unified across `appimg`, `package_v3`, and `fw_app`) |
| `0x0A` | 2 | `abi_minor` | If `abi_major == host.abi_major`, `<= fw_app.abi_minor` (`0`) |
| `0x0C` | 2 | `app_version_major` | Semantic app version major |
| `0x0E` | 2 | `app_version_minor` | Semantic app version minor |
| `0x10` | 2 | `app_version_patch` | Semantic app version patch |
| `0x12` | 2 | `flags` | Bitmask of `Flags.known` (`pic_code = 0x1`, `xip_capable = 0x2`, `debug_build = 0x4`) |
| `0x14` | 4 | `entry_offset` | `< code_size` |
| `0x18` | 4 | `code_size` | `1 ..= segment_max` |
| `0x1C` | 4 | `data_size` | `0 ..= segment_max` |
| `0x20` | 4 | `bss_size` | Zero-initialized RAM bytes |
| `0x24` | 4 | `stack_size` | `0x400 ..= segment_max` |
| `0x28` | 4 | `ram_cap_bytes` | RAM budget ceiling (`>= data_size + bss_size + stack_size`) |
| `0x2C` | 4 | `flash_cap_bytes` | Flash budget ceiling (`>= code_size + data_size`) |
| `0x30` | 8 | `capabilities` | 64-bit capability mask; only bits in `0xFFFF` permitted |
| `0x38` | 32 | `app_id` | NUL-terminated inside the field, non-empty, zero padded |
| `0x58` | 32 | `display_name` | NUL-terminated inside the field, zero padded |
| `0x78` | 4 | `icon_offset` | Byte offset into payload (`0` if none; `>= code_size + data_size`) |
| `0x7C` | 4 | `icon_length` | `64` (16x16 2-bit grayscale) or `0` |
| `0x80` | 32 | `payload_sha256` | SHA-256 over `file[0xE0 .. 0xE0 + payload_len]` |
| `0xA0` | 64 | `signature` | Ed25519 `R || S` over `file[0x00 .. 0xA0] || file[0xE0 .. 0xE0 + payload_len]`, not all zero |
| `0xE0` | `code_size` | code | The module binary |
| `0xE0 + code_size` | `data_size` | data | Initialized data, if any |
| `0xE0 + icon_offset` | `icon_length` | icon | 16x16 2-bit packed grayscale icon (if `icon_length > 0`) |

The signed message is always:
`file[0x00 .. 0xA0] || file[0xE0 .. 0xE0 + payload_len]`

`appimg.Header` (`libs/os/fw_app/src/internal/appimg.zig`) and `package_v3.HeaderV3`
(`libs/os/fw_app/src/internal/package_v3.zig`) are asserted at compile time to share
this exact 224-byte layout and `signature_offset = 160` (`0xA0`).

`payload_sha256` is retained in the 224-byte header alongside the Ed25519 signature over
`header[0..0xA0] || payload` so consumers (`parseWithLimits`, flash/SD readback checks) can
verify payload integrity without running Ed25519 curve math and fast-fail tampered payloads
before signature verification. During packing, `package_v3.packInto` validates the header
with `parseHeaderWithLimits` so the payload is only SHA-256 hashed once.

---

## 3. Algorithms

### Producing (`fwapp_pack` / `package_v3.packInto`)

```
fwapp_pack [--icon ICON_FILE] SEED_FILE APP_ID DISPLAY_NAME CAPABILITIES MODULE.bin OUT.fwapp
```

1. Validate optional 64-byte icon file if `--icon` is passed.
2. Read the `RMOD` module preamble (`fw_app` `module_pack.preamble.read`) for `entry_offset`, `stack_size`, and length.
3. Populate the 224-byte v3 header (`magic = "FWAP"`, `format_version = 3`, `abi_major = 3`, `ram_cap_bytes`, `flash_cap_bytes`, identity, capabilities, icon metadata).
4. Lay out `header || code || data [|| icon]`, compute `payload_sha256`, and validate with `appimg.parse`.
5. Sign `file[0x00 .. 0xA0] || file[0xE0 .. 0xE0 + payload_len]` with deterministic RFC 8032 Ed25519 and write the 64-byte signature at `0xA0`.

### Admitting (`appimg_verify.verify` / `package_v3.verify`)

1. Parse and validate the 224-byte v3 header (reject non-v3 formats, bad magic, unknown flags/capabilities, bad identity, unsupported ABI, out-of-range sizes, short buffers).
2. Check declared capabilities against the host's granted bitmask (`AccessDenied` if withheld).
3. Refuse all-zero signatures before calling crypto.
4. Verify `payload_sha256` against SHA-256 of the payload (`BadSignature` / `HashMismatch` on mismatch).
5. Verify Ed25519 signature over `header[0..0xA0] || payload` under the pinned key. Only `.good` admits.

---

## 4. Failure modes

| Refusal | `ra8_err_t` | Cause |
|---------|-------------|-------|
| `ShortImage` | `invalid_size` | Buffer shorter than 224-byte v3 header or declared payload |
| `Validation` | `validation_failed` | Bad magic, non-v3 `format_version` (including retired v1/v2), unknown flag or capability bit, invalid `app_id`/`display_name`, invalid icon metadata, all-zero signature, or malformed grant |
| `Unsupported` | `not_supported` | `abi_major`/`abi_minor` above this firmware, or no Ed25519 backend |
| `OutOfRange` | `out_of_range` | Segment size outside caps, stack `< 1 KiB`, invalid icon size/overlap, or `entry_offset >= code_size` |
| `AccessDenied` | `access_denied` | App declares a capability the host withheld |
| `BadSignature` | `crc_mismatch` | `payload_sha256` mismatch or Ed25519 signature verification failed |
