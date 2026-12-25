//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public umbrella for `fw_os_security`: zero-dependency pure-Zig TrustZone
//! key-slot policy manager, Ed25519 + SHA-256 `.fwapp` and OTA verifier,
//! dual-copy CRC-32 + Ed25519-signed boot manifest store, XChaCha20-Poly1305
//! encrypted credential store, and SHA-256 hash-chained security audit log.

const std = @import("std");

pub const keystore = @import("keystore.zig");
pub const fwapp_verify = @import("fwapp_verify.zig");
pub const secure_boot_meta = @import("secure_boot_meta.zig");
pub const encrypted_store = @import("encrypted_store.zig");
pub const audit_log = @import("audit_log.zig");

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

pub const SecretStoreError = encrypted_store.SecretStoreError;
pub const EntropySource = encrypted_store.EntropySource;
pub const EncryptedEntry = encrypted_store.EncryptedEntry;
pub const EncryptedSecretStore = encrypted_store.EncryptedSecretStore;

pub const AuditEventKind = audit_log.AuditEventKind;
pub const AuditSeverity = audit_log.AuditSeverity;
pub const AuditEntry = audit_log.AuditEntry;
pub const ChainVerification = audit_log.ChainVerification;
pub const AuditLog = audit_log.AuditLog;
pub const SecurityAuditLog = audit_log.SecurityAuditLog;

test "fw_os_security umbrella references all declarations" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(keystore);
    std.testing.refAllDecls(fwapp_verify);
    std.testing.refAllDecls(secure_boot_meta);
    std.testing.refAllDecls(encrypted_store);
    std.testing.refAllDecls(audit_log);
}
