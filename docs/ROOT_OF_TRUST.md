# Root-of-Trust Signing Key

The root-of-trust (RoT) signing key is the single anchor of the secure-boot
chain: `scripts/secrets/rot_sign.py sign` signs every launched image with the **private**
key, and the device trusts only images that verify against the **public** key
provisioned into `libs/security/ra8_rot/src/internal/rot.zig` (`s_rot_root_pubkey`). Lose the
private key and no new image can be signed for the provisioned public key -- you
must re-key and re-flash.

The key is a NIST P-256 (ECDSA) keypair. The private key **never** enters git;
it lives at `~/ra8d2-rot-signing-key.pem` (0600) and, for durability + history,
in a key store (below).

## Key store: two backends

`scripts/secrets/rot_keystore.py` keeps a **versioned, tagged history** of every RoT key
so you can create new credentials whenever you want and still recover any prior
key. It picks a backend automatically (override with `--backend`):

| Backend | What it is | For whom |
|---------|-----------|----------|
| `local` | A 0700 directory (`RA8_ROT_STORE_DIR`, default `~/.config/ra8/rot`) holding one PEM per version plus `history.json`. | Standard local development and builds. |
| remote KMS | Optional external KV v2 backend configured via environment variables. | Operators with an external secrets backend. |

By default `auto` uses the local store unless an external vault backend is
configured and reachable. Every stored version is tagged with the public key's
SHA-256 fingerprint, its algorithm, when and at which commit it was created,
and a free-text note.

## Common operations

`/bin/bash -p scripts/secrets/rot_provision.sh` runs the first-time ceremony: generate a
keypair, patch the public half into the firmware, store the private half.
Everything afterwards goes through `scripts/secrets/rot_keystore.py` --
storing a key as a new version, listing the history and its tags, reporting
which backend is live, recovering an old version, and re-keying. Signing an
image is `scripts/secrets/rot_sign.py sign`. Both take `--help`, which is the authority
on their arguments.

`rekey` never loses a key: it stores the outgoing working key first, so the
history always contains every key you have ever used. After a re-key the
device must be re-flashed, because the provisioned public key changed.

Where this sits in the security cluster, and what it couples to:

<img src="diagrams/security_tz.svg" alt="Security and TrustZone coupling map: the secure app, the NSC veneers, secure boot, DFU and the PSA facade" width="100%">

## Production SKU Release Gate

Development and HIL bench builds keep two safety-critical controls relaxed by
default so shared bench hardware is not bricked or locked out:

1. **DLM debug-port lockdown (`dlm_lockdown_opt_in`):** `libs/hal/ra8_hal/src/dlm.zig`
   returns `k_ra8_err_not_supported` from `ra8_dlm_lockdown_debug_ports()` and
   `ra8_dlm_transition_recoverable()` unless `-Ddlm-lockdown-opt-in=true` is
   set at build time.
2. **Module `.fwapp` Ed25519 verification key (`ra8_nsc_appimg_pubkey`):**
   Development builds permit the public test key from
   `libs/os/fw_app/tools/test_key.zig` (`allow-test-signing-key=true` when
   `-Dproduction-build` is false). Under `-Dproduction-build`, test keys are
   disabled by default and `.ra8_nsc_appimg_pubkey` fails closed (all-zero
   unprovisioned sentinel) until a production public key is supplied.

Every shipping production SKU build **MUST** pass the full release gate:

```sh
zig build arm \
  -Dproduction-build \
  -Dbuild-type=Release \
  -Ddlm-lockdown-opt-in=true \
  -Dappimg-pubkey=<64-hex-production-ed25519-pubkey>
```

Pre-ship sign-off checklist:

- [ ] **DLM lockdown armed:** `ra8_dlm_is_opt_in_enabled()` returns `true`;
      factory provisioning transitions the part to `OEM_LOCKED` / `DBGAUTH0 = 0`
      after self-test so SWD/JTAG cannot read Extra-MRAM or SRAM secrets.
- [ ] **Production `.fwapp` signing key:** `-Dappimg-pubkey` (or factory
      patching of `.ra8_nsc_appimg_pubkey`) installs a non-blank, non-test
      Ed25519 public key; `allow-test-signing-key` is `false`.
- [ ] **Root-of-Trust P-256 key provisioned:** `scripts/secrets/rot_provision.sh`
      has patched the SKU root public key into `libs/security/ra8_rot/src/rot.zig` and
      the matching private key is stored outside git.
- [ ] **DFU device decryption key provisioned:** `scripts/secrets/dfu_enc_key_provision.py`
      has provisioned the per-device/SKU P-256 key into Extra-MRAM OTP
      (`0x02E076A0`) with no dev-key fallback (`-DRA8_PRODUCTION_BUILD`).
- [ ] **No non-CSPRNG in security paths:** `libs/core/fw_core/src/internal/freestanding/rand.zig`
      (xorshift32) is restricted exclusively to libc/non-crypto `rand()`/`srand()`
      and never imported by TLS, crypto, RoT, or nonce callers.
