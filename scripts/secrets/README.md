# scripts/secrets

Everything here touches key material. The dividing line that governs the whole
directory:

Nothing in this directory contains a secret, and nothing in it may. Values
arrive from stdin or from operator-owned credential files stored outside the
checkout (mode `0600`).

## Root of Trust

`rot_provision.sh` and `rot_keystore.py` handle the firmware signing key. See
the module docstrings; key storage and backup details belong with your local
key-management records, never in git.

## Encrypted DFU Device Decryption Key and Image Encryption

`dfu_enc_key_provision.py` generates or loads a NIST P-256 device decryption
keypair and emits the public key (for image-encryption tooling) alongside the
64-byte CRC32-sealed Extra-MRAM / OTP binary record, Intel HEX, or opt-in
development C header (all private outputs mode `0600`). Run
`python3 scripts/secrets/dfu_enc_key_provision.py selftest` to verify the
format and permissions contract locally.

`dfu_image_encrypt.py` encrypts and decrypts DFU and Non-Secure images with
AES-128-CTR and an authenticated 148-byte `R8EN` ECIES-P256 key-wrap envelope
while keeping the `ROT1` ECDSA-P256 signature over the plaintext body. It is
used by `stage_slot_image.py` and `sign_and_merge.py` when `--encrypt-pubkey`
is supplied. Run `python3 scripts/secrets/dfu_image_encrypt.py selftest` to
verify the round-trip contract locally.
