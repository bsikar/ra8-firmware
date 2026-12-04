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
