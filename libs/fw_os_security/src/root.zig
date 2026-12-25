//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public umbrella for `fw_os_security`: zero-dependency pure-Zig TrustZone
//! key-slot policy manager, Ed25519 + SHA-256 `.fwapp` and OTA verifier, and
//! dual-copy CRC-32 + Ed25519-signed boot manifest library.

const std = @import("std");

pub const keystore = @import("keystore.zig");
pub const fwapp_verify = @import("fwapp_verify.zig");
pub const secure_boot_meta = @import("secure_boot_meta.zig");

// Top-level ergonomic re-exports.
pub const KeyStoreError = keystore.KeyStoreError;
pub const EpochError = keystore.EpochError;
pub const KeyPurpose = keystore.KeyPurpose;
pub const SecurityDomain = keystore.SecurityDomain;
pub const CallerContext = keystore.CallerContext;
pub const KeyHandle = keystore.KeyHandle;
pub const KeyInfo = keystore.KeyInfo;
pub const KeyStore = keystore.KeyStore;
pub const EpochSlot = keystore.EpochSlot;
pub const EpochStore = keystore.EpochStore;

pub const VerifyError = fwapp_verify.VerifyError;
pub const SigningDomain = fwapp_verify.SigningDomain;
pub const DomainMask = fwapp_verify.DomainMask;
pub const KeyEntry = fwapp_verify.KeyEntry;
pub const KeyRing = fwapp_verify.KeyRing;
pub const RevocationList = fwapp_verify.RevocationList;
pub const VerificationReceipt = fwapp_verify.VerificationReceipt;
pub const ArtifactVerifier = fwapp_verify.ArtifactVerifier;
pub const FwappVerifierBinding = fwapp_verify.FwappVerifierBinding;
pub const OtaVerifierBinding = fwapp_verify.OtaVerifierBinding;

pub const BootMetaError = secure_boot_meta.BootMetaError;
pub const BootCopy = secure_boot_meta.BootCopy;
pub const OtaSlot = secure_boot_meta.OtaSlot;
pub const SemVer = secure_boot_meta.SemVer;
pub const OtaBootMeta = secure_boot_meta.OtaBootMeta;
pub const SignedBootManifest = secure_boot_meta.SignedBootManifest;
pub const LoadResult = secure_boot_meta.LoadResult;
pub const TrialAuditResult = secure_boot_meta.TrialAuditResult;
pub const DualBootMetaStore = secure_boot_meta.DualBootMetaStore;

test "fw_os_security umbrella references all declarations" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(keystore);
    std.testing.refAllDecls(fwapp_verify);
    std.testing.refAllDecls(secure_boot_meta);
}
