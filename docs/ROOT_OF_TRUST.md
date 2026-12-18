# Root-of-Trust Signing Key

The root-of-trust (RoT) signing key is the single anchor of the secure-boot
chain: `scripts/secrets/rot_sign.py sign` signs every launched image with the **private**
key, and the device trusts only images that verify against the **public** key
provisioned into `libs/ra8_rot/src/internal/rot.zig` (`s_rot_root_pubkey`). Lose the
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
