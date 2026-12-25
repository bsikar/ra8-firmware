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

## Verification

```sh
zig fmt --check src tests build.zig build.zig.zon
zig build test
zig build freestanding-check
```
