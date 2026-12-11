# Encrypted DFU Bootloader Architecture and Key Provisioning

This note records the cryptographic design, device key-storage architecture,
and 128 KiB MRAM flash budget for encrypted application images loaded by
`examples/ek_ra8d2/hw_validated/hil/dfu_bootloader`.

## 1. Context and Threat Model

`dfu_bootloader` occupies the immutable first 128 KiB of Secure code-MRAM
(`0x02000000..0x0201FFFF`) and already enforces:

- **Authenticity and integrity:** `ROT1` trailer verification (`SHA-256` +
  `ECDSA-P256` via `ra8_rot_verify_image` in `libs/ra8_rot`, backed by
  `tf-psa-crypto` `p256-m`).
- **Rollback protection:** Monotonic Extra-MRAM counter (`0x02E07600`) checked
  before copy-to-run launch (`ra8_rot_antirollback_verify` /
  `ra8_rot_antirollback_verify_no_commit`).
- **Brick-safe recovery:** Dual 444 KiB A/B staging slots (`0x02020000`,
  `0x0208F000`), torn-write-safe `RA8B` ping-pong boot state (`0x020FE000`),
  and WDT0 trial/revert.

Without payload encryption, application binaries remain plaintext over USB-DFU
and at rest inside the A/B MRAM staging slots. Encrypted DFU closes this gap
by protecting firmware confidentiality in transit and at rest when the target
MCU runs in a locked Device Lifecycle Management state (`OEM_LOCKED` /
`DBGAUTH0 = 0`, see `libs/ra8_hal/inc/ra8_dlm.h`).

## 2. Cryptographic Scheme Decision

**Decision:** Adopt **AES-128-CTR over the image body with a per-image
symmetric key wrapped by ECIES-P256** (MCUboot-style hybrid encryption).

### 2.1 Construction

For each encrypted DFU release image:

1. **Per-image symmetric key:** The release host generates a fresh random
   128-bit content encryption key `K_img` and a 12-byte random nonce `N_img`.
2. **Body encryption:** The image body is encrypted with `AES-128-CTR` using
   `K_img` and initial 16-byte counter block `N_img || 0x00000000` (big-endian
   32-bit block counter). Only the forward AES block cipher is required on
   both host and bootloader (CTR mode never needs AES inverse-key schedules).
3. **Key wrapping (ECIES-P256):**
   - Generate an ephemeral NIST P-256 keypair `(d_e, Q_e)`.
   - Compute `Z = ECDH(d_e, Q_dev)` against the device's provisioned P-256
     public key `Q_dev` (`0x04 || X || Y`, 65 bytes, SEC1 v2 Sec 2.3.3).
   - Derive wrapping keys via `HKDF-SHA256`:
     `K_enc (16 B) || K_mac (32 B) = HKDF-SHA256(salt = "", ikm = Z, info = "ra8-dfu-ecies-p256-v1", L = 48)`.
   - Wrap the content key: `C_key = AES-128-CTR(K_enc, iv = 0^16, K_img)`.
   - Authenticate the wrapped key: `Tag_key = HMAC-SHA256(K_mac, C_key)`.
   - Emit the ECIES key-exchange envelope `(Q_e || C_key || Tag_key || N_img)`
     alongside the encrypted body.
4. **Authenticate-then-decrypt order:** The `ROT1` ECDSA-P256 signature covers
   the ciphertext and encryption envelope (Encrypt-then-Sign). At boot,
   `dfu_bootloader` verifies the `ROT1` signature and anti-rollback version
   **before** reading the device decryption key or unwrapping `K_img`, then
   decrypts the image body directly into the SRAM copy-to-run window
   (`k_ra8_dfu_run_base`, `0x22020000`) and scrubs all transient key material
   from Secure RAM before jumping. Rejecting unauthenticated ciphertext up
   front eliminates chosen-ciphertext and ECDH oracle attacks.

### 2.2 Rationale vs. Device-Unique Symmetric PSK

| Criterion | ECIES-P256 + AES-128-CTR (Chosen) | Device-Unique Symmetric PSK |
|---|---|---|
| Build / CI secret exposure | Build hosts hold only public keys (`Q_dev`); compromising CI leaks zero decryption secrets. | Build/release infrastructure must hold raw device secret keys or wrap every release through an online HSM. |
| Primitive reuse in `dfu_bootloader` | Reuses NIST P-256 (`p256-m`) and `SHA-256` already linked for `ROT1` ECDSA verification. | Adds AES only, but forces symmetric key distribution and HSM custody for every build. |
| Nonce / key reuse safety | Fresh ephemeral `(d_e, Q_e)` and fresh per-image `K_img` per build; no cross-image CTR keystream reuse. | Reusing a static device PSK makes nonce uniqueness across independent builds a fatal single point of failure. |
| Fleet & re-key ergonomics | Supports per-device or per-fleet public keys identically with standard OpenSSL / PEM tooling. | Requires per-device secret database lookups during release packaging. |

## 3. Device Decryption Key Storage Architecture

**Decision:** Route all bootloader key reads through a bounded **RSIP key-slot
abstraction backed by Secure Extra-MRAM OTP and an opt-in development
fallback** (`libs/ra8_dfu/inc/ra8_dfu_enc_key.h`, implemented in
`libs/ra8_rot/src/internal/enc_key.zig` and `libs/ra8_rot/src/enc_key_abi.zig`).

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
   `k_ra8_dfu_enc_extra_mram_addr` (`0x02E07840`, offset `0x0240` from
   `k_ra8_flash_extra_start = 0x02E07600`, HUM Ch 59.7.4.5 Table 59.15 p 3592).
3. **Opt-in development fallback (`k_ra8_dfu_enc_backend_dev_key`):**
   Evaluated ONLY when `provider->allow_dev == 1` and `provider->read_dev` is
   non-NULL. `ra8_dfu_enc_key_default_provider()` permanently sets
   `allow_dev = 0` and `read_dev = NULL`.

### 3.2 Extra-MRAM Placement Map

The decryption key record sits clear of every existing Extra-MRAM consumer and
well below `k_ra8_flash_extra_locked_start` (`0x02E17700`):

| Extra-MRAM Address | Offset | Size | Owner |
|---|---|---|---|
| `0x02E07600..0x02E0763F` | `0x0000` | 64 B | DFU anti-rollback counter (`libs/ra8_rot`) |
| `0x02E07640..0x02E077BF` | `0x0040` | 384 B | `ra8_devcfg` two-copy per-device config (`libs/ra8_devcfg`) |
| `0x02E07800..0x02E0781F` | `0x0200` | 32 B | Standalone `ra8_epd_cal` VCOM record (`libs/ra8_epd_cal`) |
| `0x02E07840..0x02E0787F` | `0x0240` | 64 B | **DFU device decryption key record (`ra8_dfu_enc_key_record_t`)** |

### 3.3 Security Invariants

- **TrustZone and SWD isolation:** Extra-MRAM (`0x02E07000..0x02E17FFF`) is
  mapped Secure-only (`{World: S}`). Non-Secure payloads cannot read
  `0x02E07840` across the SAU/IDAU boundary, and closing debug ports via
  `DBGAUTH0 = 0` / DLM `OEM_LOCKED` (`ra8_dlm.h`) blocks external SWD readout.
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
  `enc_key_abi.zig` is scrubbed via `std.crypto.secureZero`, and callers scrub
  their `ra8_dfu_enc_key_slot_t` via `ra8_dfu_enc_key_zeroize()` before
  returning or launching the payload.
- **Provisioning tool discipline:** `scripts/secrets/dfu_enc_key_provision.py`
  uses only Python stdlib plus `openssl`, creates all private artifacts
  (`--priv-pem`, `--otp-bin`, `--otp-hex`, `--dev-key-c`) atomically with mode
  `0600`, refuses overwrite without `--force`, and never prints private scalar
  bytes to stdout.

## 4. 128 KiB Bootloader Flash Budget Accounting

`dfu_bootloader` is hard-capped to `MRAM_LENGTH 128K` (`131,072` bytes) and
pins `.min_build_type = .relwithdebinfo` in
`tests/zig_build_graph/app_table_tail.zig`.

### 4.1 Measured Baselines and Key-Slot Delta (`arm-none-eabi-gcc 15.2.1`)

| Configuration | Compiler Flags | Baseline MRAM | With Key-Slot Read | Delta | Remaining Headroom |
|---|---|---:|---:|---:|---:|
| `Release` | `-Os` | 77,168 B (58.87%) | **79,664 B (60.78%)** | +2,496 B | **51,408 B (50.20 KiB)** |
| `RelWithDebInfo` (min shipping) | `-Og -g` | 86,324 B (65.86%) | **88,824 B (67.77%)** | +2,500 B | **42,248 B (41.26 KiB)** |
| `Debug` | `-O0 -g3` | 121,476 B (92.68%) | ~123,976 B (~94.59%) | ~+2,500 B | ~7,096 B (~6.93 KiB) |

### 4.2 Projected Option A Decryption Pipeline Overhead

To preserve wide margin inside the 128 KiB bank, the decryption path MUST keep
`examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/inc/tf_psa_crypto_config_dfu.h`
minimal -- reusing `p256-m` and `SHA-256` without pulling in multi-curve
`ecp`/`bignum`, `MBEDTLS_PK_*`, or `MBEDTLS_ASN1_*`:

| Component | Implementation Strategy | Projected Flash Overhead |
|---|---|---:|
| Key-slot abstraction + OTP read + boot probe | Already linked (`libs/ra8_rot`, measured above) | 2,496 B (measured) |
| ECIES-P256 ECDH (`Z = ECDH(d_dev, Q_e)`) | `p256-m` (`PSA_WANT_ALG_ECDH` / `p256_ecdh_shared_secret`, reuses existing P-256 point math) | 1,500 -- 2,500 B |
| `HKDF-SHA256` + `HMAC-SHA256` | Compact RFC 5869 + RFC 2104 over existing `ra8_rsip_sha256` / `MBEDTLS_SHA256_SMALLER` | 1,500 -- 2,500 B |
| `AES-128-CTR` stream cipher | Compact forward-only AES-128 (encrypt key schedule + 16-byte CTR counter) | 2,000 -- 3,500 B |
| Encrypted envelope parser + streaming copy-to-run decryptor | Decrypt-on-copy into `k_ra8_dfu_run_base` (`libs/ra8_rot_launch` + `libs/ra8_dfu`) | 2,000 -- 3,000 B |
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
and keeps `tf_psa_crypto_config_dfu.h` strictly scoped to `p256-m`, `SHA-256`,
and `AES-128-CTR`.

## 5. Related Files

- `libs/ra8_dfu/inc/ra8_dfu_enc_key.h` -- C ABI for key-slot loading, validation, provisioning, and zeroization
- `libs/ra8_rot/src/internal/enc_key.zig` -- pure P-256 scalar bounds, CRC32, and record logic
- `libs/ra8_rot/src/enc_key_abi.zig` -- C ABI adapter and Extra-MRAM / RSIP provider seam
- `scripts/secrets/dfu_enc_key_provision.py` -- host key generation, OTP binary/HEX sealing, and verification CLI
- `docs/ROOT_OF_TRUST.md` -- signing key ceremony and trust boundaries
- `docs/formats/ROT1.md` -- signed image trailer format specification
