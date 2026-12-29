# scripts/secrets

Everything here touches key material. The dividing line that governs the whole
directory:

Nothing in this directory contains a secret, and nothing in it may. Values
arrive from stdin or from operator-owned credential files stored outside the
checkout (mode `0600`).

## Root of Trust

`rot_provision.sh`, `rot_keystore.py`, and `rot_patch_pubkey.py` handle the
firmware signing key ceremony and versioned keystore. Image keygen, `ROT1`
signing/verification, and `R8EN` ECIES-P256 + AES-128-CTR image
encryption/decryption live in the pure-Zig host tool `tools/ra8_dfu_tool`
(invoked via `/bin/bash -p scripts/ci/ra8_dfu_tool.sh`). Run
`/bin/bash -p scripts/ci/ra8_dfu_tool.sh selftest` to verify the full round-trip
and tamper-rejection contract locally.

## Encrypted DFU Device Decryption Key

Device decryption key provisioning and 64-byte CRC32-sealed Extra-MRAM / OTP
record generation live in `tools/ra8_ci_tools` (`dfu-enc-key`, invoked via
`/bin/bash -p scripts/ci/ra8_ci_tools.sh dfu-enc-key`). Private outputs
(`--priv-pem`, `--otp-bin`, `--otp-hex`, `--dev-key-c`) are written with mode
`0600`; public outputs (`--pubkey-pem`, `--pubkey-bin`) are written with mode
`0644`. Run `/bin/bash -p scripts/ci/ra8_ci_tools.sh dfu-enc-key --selftest`
to verify the format contract locally.
