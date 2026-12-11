//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The default-deny rule the launch gate rests on, in one place so it cannot
//! drift between the gates that use it.

/// `ra8_err_t` success. The type is a C23 `enum : uint16_t`, so this is the
/// ABI value.
pub const ok: u16 = 0;

/// Whether a gate's verdict permits the launch to continue.
///
/// Only an exact success passes. Anything else denies, including a code this
/// build has never heard of: a verdict that cannot be recognised is a
/// verdict that cannot be trusted.
pub fn passed(verdict: u16) bool {
    return verdict == ok;
}

/// How the launch gate applies the anti-rollback floor during launch.
pub const FloorPolicy = enum {
    verify_and_commit,
    verify_no_commit,
};

/// Trial launches verify the existing anti-rollback floor without advancing
/// it, preserving revertability until the trial image confirms.
pub fn floorPolicyForLaunch(is_trial: bool) FloorPolicy {
    return if (is_trial) .verify_no_commit else .verify_and_commit;
}

/// Fixed DFU slot and trailer geometry shared with `ra8_dfu.h` and `ra8_dfu_decrypt.h`.
pub const Layout = struct {
    pub const slot_img_max: u32 = 0x0006_EFE0;
    pub const envelope_bytes: u32 = 148;
    pub const rot_trailer_bytes: u32 = 116;
    pub const run_base: usize = 0x2202_0000;
};

/// Image trailer classification returned by `ra8_dfu_enc_classify_image`.
pub const ImageKind = struct {
    pub const unknown: u8 = 0;
    pub const plaintext: u8 = 1;
    pub const encrypted: u8 = 2;
};

/// Whether an encrypted signed image (`[ciphertext][R8EN][ROT1]`) fits inside
/// one 444 KiB DFU staging slot without overlapping the 32-byte slot header.
pub fn encryptedSlotFits(img_len: u32) bool {
    const overhead: u32 = Layout.envelope_bytes + Layout.rot_trailer_bytes;
    return img_len > 0 and img_len <= (Layout.slot_img_max - overhead);
}
