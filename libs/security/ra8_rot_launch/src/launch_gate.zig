//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C membrane for `ra8_dfu_launch` and `ra8_dfu_launch_trial`: the copy-to-run
//! hand-off with the root of trust and optional decrypt-on-copy in front of it.
//!
//! Supports both unencrypted signed images (`[plaintext][ROT1]`) and encrypted
//! signed images (`[ciphertext][R8EN][ROT1]`):
//!   - Plaintext: verifies `ROT1` signature and anti-rollback over `src`, then
//!     copies to SRAM and branches.
//!   - Encrypted: authenticates the `R8EN` envelope, decrypts `[src, src + img_len)`
//!     directly into the SRAM run window (`0x22020000`, never writing plaintext to
//!     MRAM), verifies `ROT1` over the decrypted plaintext in SRAM, checks/commits
//!     anti-rollback, and branches directly to SRAM.
//!
//! Both paths default-deny: on ANY trailer, envelope, key, signature, or version
//! failure the SRAM run window is zeroized and control returns to the caller's
//! DFU fallback path.

const builtin = @import("builtin");
const gate = @import("launch_gate");

const off_target = builtin.target.os.tag != .freestanding;

const dfu_abi = @import("ra8_dfu").abi;
const rot_abi = @import("ra8_rot").abi;
const ra8_dfu_run_target_valid = dfu_abi.ra8_dfu_run_target_valid;
const ra8_dfu_launch_unverified = dfu_abi.ra8_dfu_launch_unverified;
const ra8_rot_trailer_after = rot_abi.ra8_rot_trailer_after;
const ra8_rot_verify_image = rot_abi.ra8_rot_verify_image;
const ra8_rot_trailer_image_version = rot_abi.ra8_rot_trailer_image_version;
const ra8_rot_antirollback_default_store = rot_abi.ra8_rot_antirollback_default_store;
const ra8_rot_antirollback_verify = rot_abi.ra8_rot_antirollback_verify;
const ra8_rot_antirollback_verify_no_commit = rot_abi.ra8_rot_antirollback_verify_no_commit;
const ra8_dfu_enc_classify_image = rot_abi.ra8_dfu_enc_classify_image;
const ra8_dfu_decrypt_copy_and_verify = rot_abi.ra8_dfu_decrypt_copy_and_verify;
const ra8_dfu_decrypt_zeroize = rot_abi.ra8_dfu_decrypt_zeroize;

fn checkAntiRollback(img_ver: u32, is_trial: bool) bool {
    const store = ra8_rot_antirollback_default_store();
    const arb_err = switch (gate.floorPolicyForLaunch(is_trial)) {
        .verify_and_commit => ra8_rot_antirollback_verify(store, img_ver),
        .verify_no_commit => ra8_rot_antirollback_verify_no_commit(store, img_ver),
    };
    return gate.passed(arb_err);
}

fn launchWithGate(src: usize, img_len: u32, entry: u32, is_trial: bool) void {
    if (src == 0) return;
    if (!ra8_dfu_run_target_valid(entry, img_len)) return;

    const kind = ra8_dfu_enc_classify_image(@ptrFromInt(src), img_len);

    if (kind == gate.ImageKind.plaintext) {
        // Plaintext signed image: [ body (img_len) ][ ROT1 trailer ].
        if (off_target) {
            const trailer = ra8_rot_trailer_after(@ptrFromInt(src), img_len) orelse return;
            if (!gate.passed(ra8_rot_verify_image(@ptrFromInt(src), img_len, trailer))) return;
            const img_ver = ra8_rot_trailer_image_version(trailer);
            if (!checkAntiRollback(img_ver, is_trial)) return;
            ra8_dfu_launch_unverified(src, img_len, entry);
            return;
        }
        // On target: copy body to SRAM run_base FIRST, verify ROT1 over the SRAM
        // copy (closing the TOCTOU window on writable src), zeroize on any failure.
        const run_dst: [*]u8 = @ptrFromInt(gate.Layout.run_base);
        var img_ver: u32 = 0;
        if (!gate.passed(ra8_dfu_decrypt_copy_and_verify(
            @ptrFromInt(src),
            img_len,
            run_dst,
            img_len,
            null,
            &img_ver,
        ))) {
            ra8_dfu_decrypt_zeroize(run_dst, img_len);
            return;
        }
        if (!checkAntiRollback(img_ver, is_trial)) {
            ra8_dfu_decrypt_zeroize(run_dst, img_len);
            return;
        }
        ra8_dfu_launch_unverified(gate.Layout.run_base, img_len, entry);
        return;
    }

    if (kind == gate.ImageKind.encrypted) {
        // Encrypted signed image: [ ciphertext (img_len) ][ R8EN (148 B) ][ ROT1 (116 B) ].
        if (!gate.encryptedSlotFits(img_len)) return;
        if (off_target) return;

        const run_dst: [*]u8 = @ptrFromInt(gate.Layout.run_base);
        var img_ver: u32 = 0;
        if (!gate.passed(ra8_dfu_decrypt_copy_and_verify(
            @ptrFromInt(src),
            img_len,
            run_dst,
            img_len,
            null,
            &img_ver,
        ))) {
            ra8_dfu_decrypt_zeroize(run_dst, img_len);
            return;
        }

        if (!checkAntiRollback(img_ver, is_trial)) {
            ra8_dfu_decrypt_zeroize(run_dst, img_len);
            return;
        }

        // Plaintext is already verified in SRAM at run_base; hand off directly.
        ra8_dfu_launch_unverified(gate.Layout.run_base, img_len, entry);
        return;
    }
}

pub fn launch(src: usize, img_len: u32, entry: u32) void {
    launchWithGate(src, img_len, entry, false);
}

pub fn launchTrial(src: usize, img_len: u32, entry: u32) void {
    launchWithGate(src, img_len, entry, true);
}

test "launch_gate default-denies null source, invalid target, and rollback downgrade" {
    const testing = @import("std").testing;
    launch(0, 64, 0x2202_0001);
    launchTrial(0, 64, 0x2202_0001);
    try testing.expect(checkAntiRollback(1, false));
    try testing.expect(!checkAntiRollback(0, false));
    try testing.expect(!checkAntiRollback(0, true));
    try testing.expect(checkAntiRollback(2, true));
    try testing.expect(checkAntiRollback(1, false));
}
