# fw_os_security

Zero-dependency pure-Zig freestanding security library for `fw_os` on
Cortex-M85 (`cpu0`): TrustZone-aware key-slot policy manager, domain-separated
Ed25519 + SHA-256 `.fwapp` and OTA verifier, and power-loss-safe dual-copy
CRC-32 + Ed25519 signed boot manifest store.

## Modules

- `src/keystore.zig`: Zero-heap TrustZone-aware `KeyStore` (opaque generational
  `KeyHandle`s, `SecurityDomain` isolation across `non_secure`/`secure_only`/
  `nsc_callable`, `KeyPurpose` bitmasks, `std.crypto.secureZero` scrubbing on
  revoke/zeroize) and monotonic CRC-32 `EpochStore` anti-rollback counter bank.
- `src/fwapp_verify.zig`: Domain-separated pure-Zig Ed25519 + SHA-256 verifier
  (`ArtifactVerifier`, `KeyRing` rotation/retirement, `RevocationList` for keys
  and digests, anti-rollback floor checks, and comptime `FwappVerifierBinding`
  / `OtaVerifierBinding` adapters matching `fw_os`).
- `src/secure_boot_meta.zig`: Power-loss-safe dual-copy A/B `DualBootMetaStore`
  and `SignedBootManifest` (CRC-32 + Ed25519 signed over `boot_manifest`
  domain, layout-compatible with `fw_os.OtaBootMeta` and `fw_os.CrashRecovery`
  trial-boot rollback).
- `src/encrypted_store.zig`: Zero-heap XChaCha20-Poly1305 AEAD encrypted
  credential store (`EncryptedSecretStore`) with monotonic nonce + CSPRNG salt,
  AAD binding `(slot, key_handle, epoch, name)`, CRC-32 monotonic persistence,
  and `std.crypto.secureZero` scrubbing for Wi-Fi PSKs and KOSync/OPDS tokens.
- `src/audit_log.zig`: Zero-heap SHA-256 hash-chained security event ring
  (`AuditLog`, `SecurityAuditLog`) recording boot, `.fwapp`, anti-rollback,
  OTA, key, tamper, and factory-reset events with wraparound chain continuity
  and full `verifyChain()` tamper detection.
- `src/device_identity.zig`: Zero-heap per-unit device identity (`DeviceIdentity`),
  irreversible factory-provisioning FSM (`unprovisioned` -> `provisioned` ->
  `production_locked`), factory CA certificate binding, and Ed25519-signed
  attestation challenge/response (`AttestationReport`) via non-exportable
  TrustZone `KeyStore` slots.
- `src/tls_pinning.zig`: Zero-heap SPKI SHA-256 certificate pinning table
  (`TlsPinTable`) with primary + backup zero-downtime pin rotation, Unix-epoch
  expiry enforcement, and mandatory fail-closed policy for `OPDS`, `KOSync`,
  and `OTA`.
- `src/ota_verify.zig`: Zero-heap Ed25519-signed OTA firmware manifest verifier
  (`OtaFirmwareManifest`, `OtaStreamVerifier`) with monotonic anti-rollback
  epoch checks, fail-closed board-ID / hardware-rev / SemVer downgrade guards,
  and incremental SHA-256 streaming image verification.
- `src/sealed_backup.zig`: Zero-heap authenticated XChaCha20-Poly1305 AEAD
  envelope framing (`'RA8B'`) for encrypted user backups with full 60-byte
  header + context-label AAD binding, device-ID & epoch policies, and
  `std.crypto.secureZero` failure scrubbing.

## Verification

```sh
zig fmt --check src tests build.zig build.zig.zon
zig build test
zig build freestanding-check
```
