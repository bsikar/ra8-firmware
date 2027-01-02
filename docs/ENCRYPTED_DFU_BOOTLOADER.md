# Encrypted DFU Bootloader Architecture and Key Provisioning

This note records the cryptographic design, device key-storage architecture,
and 128 KiB MRAM flash budget for encrypted application images loaded by
`examples/ek_ra8d2/dfu_bootloader`.

## 1. Context and Threat Model

`dfu_bootloader` occupies the immutable first 128 KiB of Secure code-MRAM
(`0x02000000..0x0201FFFF`) and already enforces:

- **Authenticity and integrity:** `ROT1` trailer verification (`SHA-256` +
  `ECDSA-P256` via `ra8_rot_verify_image` in `libs/security/ra8_rot`, backed by
  `tf-psa-crypto` `p256-m`).
- **Rollback protection:** Monotonic hardware Secure Anti-Rollback Counter
  (`ARC_SEC` at `0x02F27E00`, 64-bit, values `0..64`, via
  `ra8_flash_arc_read` / `ra8_flash_arc_increment`) checked before copy-to-run
  launch (`ra8_rot_antirollback_verify` /
  `ra8_rot_antirollback_verify_no_commit`).
- **Brick-safe recovery:** Dual 444 KiB A/B staging slots (`0x02020000`,
  `0x0208F000`), torn-write-safe `RA8B` ping-pong boot state (`0x020FE000`),
  and WDT0 trial/revert.

Without payload encryption, application binaries remain plaintext over USB-DFU
and at rest inside the A/B MRAM staging slots. Encrypted DFU closes this gap
by protecting firmware confidentiality in transit and at rest when the target
MCU runs in a locked Device Lifecycle Management state (`OEM_LOCKED` /
`DBGAUTH0 = 0`, see `libs/hal/ra8_hal/src/dlm.zig`).

## 2. Cryptographic Scheme Decision

**Decision:** Adopt **AES-128-CTR over the image body with a per-image
symmetric key wrapped by ECIES-P256** (MCUboot-style hybrid encryption).

### 2.1 Construction

For each encrypted DFU release image:

1. **Plaintext signature (`ROT1`):** The release host signs the plaintext image
   body FIRST using `tools/ra8_dfu_tool` (`scripts/ci/ra8_dfu_tool.sh rot-sign`), producing the standard
   116-byte `ROT1` trailer (`SHA-256(plaintext_body)` and
   `ECDSA-P256(SHA-256(u32le(img_version) || digest))`). Keeping `ROT1` over
   the plaintext ensures the bootloader verifies the exact bytes it will
   execute in SRAM and keeps the `ROT1` format identical for plaintext and
   encrypted builds.
2. **Per-image symmetric key:** The release host generates a fresh random
   128-bit content encryption key `K_img` and a 12-byte random nonce `N_img`,
   forming the 16-byte initial AES-CTR counter block
   `nonce_iv = N_img || 0x00000000` (big-endian 32-bit block counter).
3. **Body encryption:** The image body is encrypted with `AES-128-CTR` using
   `K_img` and `nonce_iv`, yielding `ciphertext_body` of identical length
   (`len(ciphertext_body) == len(plaintext_body) == body_len`). Only the
   forward AES block cipher is required on both host and bootloader (CTR mode
   never needs AES inverse-key schedules).
4. **Authenticated ECIES-P256 key wrap (`R8EN` envelope):**
   - Generate an ephemeral NIST P-256 keypair `(d_e, Q_e)`.
   - Compute `Z = ECDH(d_e, Q_dev)` (32-byte big-endian x-coordinate) against
     the device's provisioned P-256 public key `Q_dev` (`0x04 || X || Y`, 65
     bytes, SEC1 v2 Sec 2.3.3).
   - Derive wrapping and MAC keys via RFC 5869 `HKDF-SHA256`:
     `K_enc (16 B) || K_mac (32 B) = HKDF-SHA256(salt = "", ikm = Z, info = "ra8-dfu-ecies-p256-v1", L = 48)`.
   - Wrap the content key: `wrapped_key = AES-128-CTR(K_enc, iv = 0^16, K_img)`.
   - Pack the 116-byte envelope prefix
     `(magic || version || flags || body_len || Q_e || reserved[3] || nonce_iv || wrapped_key)`
     and authenticate the entire prefix:
     `mac_tag = HMAC-SHA256(K_mac, envelope_bytes[0..116))`.
   - Emit the 148-byte `R8EN` envelope immediately after `ciphertext_body`,
     followed immediately by the plaintext-signed 116-byte `ROT1` trailer.
5. **Bootloader verify-and-decrypt order:**
   At boot, `dfu_bootloader` inspects the 4-byte magic at `slot_base + img_len`:
   - `0x524F5431` (`"ROT1"`): plaintext signed image (existing path).
   - `0x5238454E` (`"R8EN"`): encrypted signed image:
     1. Validate `R8EN` structural fields (`magic`, `version`, `flags`,
        `body_len == img_len`, `reserved == 0`, uncompressed `Q_e` on P-256,
        `nonce_iv[12..16) == 0`) and `ROT1` trailer header at
        `slot_base + img_len + 148`.
     2. Load `d_dev` via `ra8_dfu_enc_key_load()`, compute `Z = ECDH(d_dev, Q_e)`,
        and derive `K_enc || K_mac` via `HKDF-SHA256`.
     3. Verify `mac_tag == HMAC-SHA256(K_mac, envelope[0..116))` in constant
        time; a wrong device key or tampered envelope fails fast **before**
        unwrapping `K_img` or writing to SRAM.
     4. Unwrap `K_img = AES-128-CTR(K_enc, iv = 0^16, wrapped_key)` and decrypt
        `[slot_base, slot_base + img_len)` directly into the SRAM copy-to-run
        window (`k_ra8_dfu_run_base`, `0x22020000`).
     5. Scrub `d_dev`, `Z`, `K_enc`, `K_mac`, and `K_img` from Secure RAM
        immediately after decryption.
     6. Run `ra8_rot_verify_image()` over the decrypted plaintext in SRAM using
        the `ROT1` trailer at `slot_base + img_len + 148`, then check/commit
        anti-rollback on `ROT1.img_version`. On any failure, zeroize the SRAM
        window `[k_ra8_dfu_run_base, k_ra8_dfu_run_base + img_len)` and deny
        launch.

### 2.2 Rationale vs. Device-Unique Symmetric PSK

| Criterion | ECIES-P256 + AES-128-CTR (Chosen) | Device-Unique Symmetric PSK |
|---|---|---|
| Build / CI secret exposure | Build hosts hold only public keys (`Q_dev`); compromising CI leaks zero decryption secrets. | Build/release infrastructure must hold raw device secret keys or wrap every release through an online HSM. |
| Primitive reuse in `dfu_bootloader` | Reuses NIST P-256 (`p256-m`) and `SHA-256` already linked for `ROT1` ECDSA verification. | Adds AES only, but forces symmetric key distribution and HSM custody for every build. |
| Nonce / key reuse safety | Fresh ephemeral `(d_e, Q_e)` and fresh per-image `K_img` per build; no cross-image CTR keystream reuse. | Reusing a static device PSK makes nonce uniqueness across independent builds a fatal single point of failure. |
| Fleet & re-key ergonomics | Supports per-device or per-fleet public keys identically with standard OpenSSL / PEM tooling. | Requires per-device secret database lookups during release packaging. |

### 2.3 Canonical Binary Wire Format (`R8EN` Envelope and Slot Layout)

All multi-byte integer fields are **little-endian**. Every struct field is
naturally aligned with zero implicit compiler padding.

#### Image / Slot Layouts

- **Plaintext signed image (unchanged):**
  `[ plaintext_body (body_len B) ] [ ROT1 trailer (116 B) ]`
- **Encrypted signed image:**
  `[ ciphertext_body (body_len B) ] [ R8EN envelope (148 B) ] [ ROT1 trailer (116 B) ]`
- **DFU slot header (`ra8_dfu_img_hdr_t` at `slot_base + 0x0006EFE0`):**
  `img_len = body_len` (32-byte aligned), `img_crc32 = CRC32(slot_base[0..img_len))`
  (covers the ciphertext stored in MRAM), `entry = 0x22020000`. Total staged
  content `body_len + 148 + 116` must not exceed `k_ra8_dfu_hdr_offset`
  (`0x0006EFE0`).

Placing `R8EN` at `slot_base + body_len` ensures an unmodified plaintext-only
verifier sees `0x5238454E != 0x524F5431` and fails closed immediately, and
eliminates stale-MRAM ambiguity when a plaintext image replaces a same-length
encrypted image.

#### 148-Byte `R8EN` Envelope Layout

| Offset | Size | Field | Value / Contract |
|---:|---:|---|---|
| 0 | 4 | `magic` | `0x5238454E` (ASCII `"R8EN"`, little-endian bytes `4E 45 38 52`) |
| 4 | 4 | `version` | `1` |
| 8 | 4 | `flags` | `0x00000001` (`ECIES-P256 + AES-128-CTR`; unknown bits forbidden) |
| 12 | 4 | `body_len` | Encrypted/plaintext body length in bytes (`1 .. 0x00100000`) |
| 16 | 65 | `ephem_pubkey` | Ephemeral NIST P-256 public key `Q_e` (`0x04 \|\| X(32) \|\| Y(32)`) |
| 81 | 3 | `reserved` | Explicit alignment padding; must be `{0x00, 0x00, 0x00}` |
| 84 | 16 | `nonce_iv` | AES-128-CTR initial counter block: `N_img (12 B) \|\| 0x00000000 (4 B)` |
| 100 | 16 | `wrapped_key` | `AES-128-CTR(K_enc, iv = 0^16, K_img)` |
| 116 | 32 | `mac_tag` | `HMAC-SHA256(K_mac, envelope_bytes[0..116))` |

Total size: `148` bytes (`37 * 4` bytes), keeping the following `ROT1` trailer
strictly 4-byte aligned on Cortex-M85.

```c
typedef struct {
  uint32_t magic;            /* 0x5238454EU ("R8EN")                          */
  uint32_t version;          /* 1U                                            */
  uint32_t flags;            /* 0x00000001U (ECIES-P256 + AES-128-CTR)        */
  uint32_t body_len;         /* Ciphertext / plaintext body length in bytes   */
  uint8_t  ephem_pubkey[65]; /* Ephemeral P-256 Q_e (0x04 || X || Y)          */
  uint8_t  reserved[3];      /* Explicit padding; must be zero                */
  uint8_t  nonce_iv[16];     /* 12-byte nonce N_img || 0x00000000             */
  uint8_t  wrapped_key[16];  /* AES-128-CTR(K_enc, 0^16, K_img)               */
  uint8_t  mac_tag[32];      /* HMAC-SHA256(K_mac, bytes[0..116))             */
} ra8_dfu_enc_envelope_t;
```

Deterministic interop golden vectors pinning `d_dev`, `Q_dev`, `d_e`, `Q_e`,
`Z`, `K_enc`, `K_mac`, `K_img`, `nonce_iv`, `wrapped_key`, `mac_tag`, the full
148-byte `R8EN` envelope, and plaintext/ciphertext bytes live in
`tools/ra8_dfu_tool/tests/dfu_tool.zig` and `libs/security/ra8_rot/src/internal/dfu_decrypt.zig`.

## 3. Device Decryption Key Storage Architecture

**Decision:** Route all bootloader key reads through a bounded **RSIP key-slot
abstraction backed by Secure Extra-MRAM OTP and an opt-in development
fallback** (`libs/security/ra8_rot/src/enc_key.zig`, implemented in
`libs/security/ra8_rot/src/internal/enc_key.zig` and `libs/security/ra8_rot/src/enc_key.zig`).

### 3.1 Three-Tier Resolution Contract

`ra8_dfu_enc_key_load()` resolves the device P-256 decryption key in strict
priority order through the injected `ra8_dfu_enc_key_provider_t` seam:

1. **RSIP hardware key-slot backend (`k_ra8_dfu_enc_backend_rsip_slot`):**
   Primary seam targeting RSIP-E50D wrapped ECC private keys where the raw
   scalar never enters CPU RAM. Because RA8D2 HUM Ch 52 does not publish a raw
   register-level RSIP ECC command interface, the default RSIP callback
   currently fails closed with `k_ra8_err_not_supported` and advances to OTP.
   Enabling procedural RSIP key injection later requires only binding this
   callback without changing bootloader callers.
2. **Secure Extra-MRAM OTP record (`k_ra8_dfu_enc_backend_otp`):**
   Production silicon fallback storing a 64-byte CRC32-sealed record
   (`ra8_dfu_enc_key_record_t`, two 32-byte MRAM program pages) at
   `k_ra8_dfu_enc_extra_mram_addr` (`0x02E076A0`, offset `0x00A0` from
   `k_ra8_flash_extra_start = 0x02E07600`, inside General Purpose OTP
   `0x02E076A0..0x02E076FF`, HUM Ch 59.7.4.5 Table 59.15 p 3593 and
   Ch 7.2.25 p 297).
3. **Opt-in development fallback (`k_ra8_dfu_enc_backend_dev_key`):**
   Evaluated ONLY when `provider->allow_dev == 1` and `provider->read_dev` is
   non-NULL. `ra8_dfu_enc_key_default_provider()` permanently sets
   `allow_dev = 0` and `read_dev = NULL`.

### 3.2 Extra-MRAM Placement Map

The decryption key record sits strictly inside the 96-byte General Purpose OTP
window (`0x02E076A0..0x02E076FF`, 6 x 16 B units), strictly clear of
`FSBLCTRL0` (`0x02E07600`), the unmapped hole (`0x02E07700..0x02E176FF`),
`k_ra8_flash_extra_locked_start` (`0x02E17700`), and `ARC_SEC` (`0x02F27E00`):

| Extra-MRAM Address | Offset | Size | Owner (HUM Rev. 1.30 Table 59.15 p 3593) |
|---|---|---|---|
| `0x02E07600..0x02E0760F` | `0x0000` | 16 B | FSBL setting (`FSBLCTRL0` / OTP-with-ECC; do not rewrite at runtime -- DFU anti-rollback lives in hardware `ARC_SEC` at `0x02F27E00`) |
| `0x02E07610..0x02E0769F` | `0x0010` | 144 B | Measurement report / code certificate start address |
| `0x02E076A0..0x02E076DF` | `0x00A0` | 64 B | **DFU device decryption key record (`ra8_dfu_enc_key_record_t`, GPOTP0..GPOTP15)** |
| `0x02E076E0..0x02E076FF` | `0x00E0` | 32 B | Remaining General Purpose OTP (`GPOTP16..GPOTP23`) |
| `0x02E07700..0x02E176FF` | `0x0100` | 64 KiB | Unmapped address hole (BusFaults on read) |

### 3.3 Security Invariants

- **TrustZone and SWD isolation:** Extra-MRAM (`0x02E07000..0x02E17FFF`) is
  mapped Secure-only (`{World: S}`). Non-Secure payloads cannot read
  `0x02E076A0` across the SAU/IDAU boundary, and closing debug ports via
  `DBGAUTH0 = 0` / DLM `OEM_LOCKED` (`libs/hal/ra8_hal/src/dlm.zig`, gated by `-Ddlm-lockdown-opt-in=true` per the Production SKU Release Gate in `docs/ROOT_OF_TRUST.md`) blocks external SWD readout.
- **No DFU erase overlap:** Application DFU writes target only Slot A
  (`0x02020000`) and Slot B (`0x0208F000`), so the provisioned decryption key
  survives updates and rollbacks untouched.
- **Fail-closed on corruption:** A corrupted CRC, bad magic, unsupported
  version, invalid flags, or out-of-range P-256 scalar in RSIP or OTP storage
  fails closed immediately and NEVER falls back to a development key. Only
  genuinely blank storage (all-`0xFF` or all-`0x00`) reports
  `k_ra8_err_not_found`.
- **Curve-order validation:** Every loaded 32-byte big-endian private scalar
  `d` is verified to satisfy `1 <= d < n` (NIST P-256 group order `n`),
  rejecting all-zero, all-`0xFF`, and `d >= n`.
- **One-time OTP write guard:** `ra8_dfu_enc_key_provision_otp()` verifies the
  target 64-byte Extra-MRAM slot reads all-`0xFF` before writing and returns
  `k_ra8_err_exists` if already programmed.
- **Mandatory RAM zeroization:** Every transient key buffer inside
  `enc_key.zig` is scrubbed via `std.crypto.secureZero`, and callers scrub
  their `ra8_dfu_enc_key_slot_t` via `ra8_dfu_enc_key_zeroize()` before
  returning or launching the payload.
- **Provisioning tool discipline:** `tools/ra8_ci_tools` (`dfu-enc-key`)
  creates all private artifacts (`--priv-pem`, `--otp-bin`, `--otp-hex`,
  `--dev-key-c`) with mode `0600`, public artifacts (`--pubkey-pem`,
  `--pubkey-bin`) with mode `0644`, refuses overwrite without `--force`, and
  never prints private scalar bytes to stdout.

## 4. 128 KiB Bootloader Flash Budget Accounting

`dfu_bootloader` is hard-capped to `MRAM_LENGTH 128K` (`131,072` bytes) and
pins `.min_build_type = .relwithdebinfo` in
`build/app_table.zig` (and `examples/ek_ra8d2/dfu_bootloader/app.zon`).

### 4.1 Historical Measured Baselines and Key-Slot Delta (pre-Zig-migration reference)

| Configuration | Compiler Flags | Baseline MRAM | With Key-Slot Read | Delta | Remaining Headroom |
|---|---|---:|---:|---:|---:|
| `Release` | `-Os` | 77,168 B (58.87%) | **79,664 B (60.78%)** | +2,496 B | **51,408 B (50.20 KiB)** |
| `RelWithDebInfo` (min shipping) | `-Og -g` | 86,324 B (65.86%) | **88,824 B (67.77%)** | +2,500 B | **42,248 B (41.26 KiB)** |
| `Debug` | `-O0 -g3` | 121,476 B (92.68%) | ~123,976 B (~94.59%) | ~+2,500 B | ~7,096 B (~6.93 KiB) |

### 4.2 Projected Option A Decryption Pipeline Overhead

To preserve wide margin inside the 128 KiB bank, the decryption path MUST keep
`libs/security/fw_crypto/` (Zig P-256 + SHA-256 + AES-128-CTR)
minimal -- reusing P-256 and SHA-256 without pulling in multi-curve
ECP/bignum, PK wrappers, or ASN.1 layers:

| Component | Implementation Strategy | Projected Flash Overhead |
|---|---|---:|
| Key-slot abstraction + OTP read + boot probe | Already linked (`libs/security/ra8_rot`, measured above) | 2,496 B (measured) |
| ECIES-P256 ECDH (`Z = ECDH(d_dev, Q_e)`) | `p256-m` (`PSA_WANT_ALG_ECDH` / `p256_ecdh_shared_secret`, reuses existing P-256 point math) | 1,500 -- 2,500 B |
| `HKDF-SHA256` + `HMAC-SHA256` | Compact RFC 5869 + RFC 2104 over existing `ra8_rsip_sha256` / compact Zig SHA-256 | 1,500 -- 2,500 B |
| `AES-128-CTR` stream cipher | Compact forward-only AES-128 (encrypt key schedule + 16-byte CTR counter) | 2,000 -- 3,500 B |
| Encrypted envelope parser + streaming copy-to-run decryptor | Decrypt-on-copy into `k_ra8_dfu_run_base` (`libs/security/ra8_rot_launch` + `libs/security/ra8_dfu`) | 2,000 -- 3,000 B |
| **Total additional decryption pipeline** | | **7,000 -- 11,500 B** |

### 4.3 Total Projected `dfu_bootloader.elf` MRAM Footprint

| Configuration | Current MRAM (with key slot) | Projected Final MRAM | % of 128 KiB | Projected Headroom |
|---|---:|---:|---:|---:|
| `Release` (`-Os`) | 79,664 B | **86,664 -- 91,164 B** | **66.1% -- 69.6%** | **39.9 -- 44.4 KiB** |
| `RelWithDebInfo` (`-Og -g`) | 88,824 B | **95,824 -- 100,324 B** | **73.1% -- 76.5%** | **30.7 -- 35.2 KiB** |

**Budget conclusion:** Both `Release` and `RelWithDebInfo` stay comfortably
below the 128 KiB bank limit with >30 KiB of remaining headroom. Because
unoptimized `-O0` `Debug` has only ~7 KiB left after the key-slot probe,
`dfu_bootloader` retains its pinned `.min_build_type = .relwithdebinfo` policy
and keeps the crypto primitives strictly scoped to P-256, `SHA-256`,
and `AES-128-CTR` in Zig.

## 5. Related Files

- `libs/security/ra8_rot/src/enc_key.zig` -- C ABI for key-slot loading, validation, provisioning, and zeroization
- `libs/security/ra8_rot/src/internal/enc_key.zig` -- pure P-256 scalar bounds, CRC32, and record logic
- `libs/security/ra8_rot/src/enc_key.zig` -- C ABI adapter and Extra-MRAM / RSIP provider seam
- `tools/ra8_ci_tools/src/dfu_enc_key.zig` -- host key generation, OTP binary/HEX sealing, and verification CLI (`scripts/ci/ra8_ci_tools.sh dfu-enc-key`)
- `tools/ra8_dfu_tool/` -- Zig `keygen`, `rot-sign`, `rot-verify`, ECIES-P256 + AES-128-CTR `encrypt`/`decrypt`, and `stage-slot` CLI (`scripts/ci/ra8_dfu_tool.sh`)
- `examples/ek_ra8d2/dfu_bootloader/scripts/stage_slot_image.py` -- DFU slot stager with `--encrypt-pubkey`
- `examples/ek_ra8d2/secure_boot_ns_hil/scripts/sign_and_merge.py` -- NS signer/merger with `--encrypt-pubkey`
- `docs/ROOT_OF_TRUST.md` -- signing key ceremony and trust boundaries
- `docs/formats/ROT1.md` -- signed image trailer format specification
