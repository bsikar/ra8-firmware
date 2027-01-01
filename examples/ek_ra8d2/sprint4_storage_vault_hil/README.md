# sprint4_storage_vault_hil

Physical `star-hil` bench test app verifying Sprint 4 storage and vault fixes on
EK-RA8D2 (`RA8FW-2666`):
1. FAT32 `AtomicFileWriter` create, power-loss orphan reclamation, and readback check.
2. `fw_secure_app` wrapped persistent vault store, simulated reboot reload,
   challenge digest equality, and 1-bit tamper rejection.

- Expected PASS banner: `sprint4_storage_vault_hil: ALL PASS`
- Expected FAIL patterns: `FAIL`, `HardFault`, `TIMEOUT`
- Required SW4 profile: `default`
