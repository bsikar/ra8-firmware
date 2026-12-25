//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP ECC (ECDSA, EdDSA, ECDH) guarded stub + fail-closed production path.

pub const rsip = @import("rsip.zig");

fn curveBytes(curve: u8) u32 {
    return switch (curve) {
        0 => 24,
        1 => 28,
        2, 5, 8, 9 => 32,
        3, 6 => 48,
        7 => 64,
        4 => 66,
        else => 0,
    };
}

pub fn ecdsaSign(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, curve: u8, digest_opt: ?[*]const u8, digest_len: u32, sig_opt: ?[*]u8) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig = sig_opt orelse {
        hw.logErr("signature must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const digest = digest_opt orelse {
        hw.logErr("digest must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (curve == 8) return rsip.err_invalid_arg;
    const cbytes = curveBytes(curve);
    if (cbytes == 0) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_curve, curve);
    rsip.asymPush(hw, rsip.off_asym_msg_in, digest, digest_len);
    hw.write32(rsip.off_asym_ctrl, 5);
    hw.write32(rsip.off_mbox_op, 5);
    const err = rsip.complete(hw, rsip.mask_isr_asym_done);
    if (err != rsip.ok) return err;
    rsip.asymPull(hw, rsip.off_asym_sig_out, sig, cbytes * 2);
    return rsip.ok;
}

pub fn ecdsaVerify(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, curve: u8, digest_opt: ?[*]const u8, digest_len: u32, sig_opt: ?[*]const u8) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig = sig_opt orelse {
        hw.logErr("signature must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const digest = digest_opt orelse {
        hw.logErr("digest must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (curve == 8) return rsip.err_invalid_arg;
    const cbytes = curveBytes(curve);
    if (cbytes == 0) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_curve, curve);
    rsip.asymPush(hw, rsip.off_asym_msg_in, digest, digest_len);
    rsip.asymPush(hw, rsip.off_asym_sig_in, sig, cbytes * 2);
    hw.write32(rsip.off_asym_ctrl, 6);
    hw.write32(rsip.off_mbox_op, 6);
    return rsip.complete(hw, rsip.mask_isr_asym_done);
}

pub fn eddsaSign(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, msg_opt: ?[*]const u8, msg_len: u32, sig_opt: ?[*]u8) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig = sig_opt orelse {
        hw.logErr("signature must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (msg_opt == null and msg_len != 0) return rsip.err_null_ptr;
    if (key.alg != rsip.oem_cmd_ecc_ed25519_priv) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_curve, 8);
    if (msg_len > 0) {
        const msg = msg_opt orelse return rsip.err_null_ptr;
        rsip.asymPush(hw, rsip.off_asym_msg_in, msg, msg_len);
    }
    hw.write32(rsip.off_asym_ctrl, 9);
    hw.write32(rsip.off_mbox_op, 9);
    const err = rsip.complete(hw, rsip.mask_isr_asym_done);
    if (err != rsip.ok) return err;
    rsip.asymPull(hw, rsip.off_asym_sig_out, sig, 64);
    return rsip.ok;
}

pub fn eddsaVerify(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, msg_opt: ?[*]const u8, msg_len: u32, sig_opt: ?[*]const u8) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig = sig_opt orelse {
        hw.logErr("signature must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (msg_opt == null and msg_len != 0) return rsip.err_null_ptr;
    if (key.alg != rsip.oem_cmd_ecc_ed25519_priv) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_curve, 8);
    if (msg_len > 0) {
        const msg = msg_opt orelse return rsip.err_null_ptr;
        rsip.asymPush(hw, rsip.off_asym_msg_in, msg, msg_len);
    }
    rsip.asymPush(hw, rsip.off_asym_sig_in, sig, 64);
    hw.write32(rsip.off_asym_ctrl, 0xA);
    hw.write32(rsip.off_mbox_op, 0xA);
    return rsip.complete(hw, rsip.mask_isr_asym_done);
}

pub fn ecdhCompute(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, curve: u8, px_opt: ?[*]const u8, py_opt: ?[*]const u8, out_opt: ?*rsip.Handle) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const px = px_opt orelse {
        hw.logErr("peer_x must not be nullptr");
        return rsip.err_null_ptr;
    };
    const py = py_opt orelse {
        hw.logErr("peer_y must not be nullptr");
        return rsip.err_null_ptr;
    };
    const cbytes = curveBytes(curve);
    if (cbytes == 0) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_curve, curve);
    rsip.asymPush(hw, rsip.off_asym_pub_x, px, cbytes);
    rsip.asymPush(hw, rsip.off_asym_pub_y, py, cbytes);
    hw.write32(rsip.off_asym_ctrl, 7);
    hw.write32(rsip.off_mbox_op, 7);
    const err = rsip.complete(hw, rsip.mask_isr_asym_done);
    if (err != rsip.ok) return err;
    out.alg = rsip.oem_cmd_hmac_sha256;
    out.body_words = rsip.handle_words_hmac_sha256;
    for (0..rsip.handle_words_hmac_sha256) |w| out.body[w] = hw.read32(rsip.off_asym_shared);
    rsip.zeroHandleTail(out, rsip.handle_words_hmac_sha256);
    return rsip.ok;
}

const std = @import("std");
const ecc = @This();

const MockHw = struct {
    pub fn read32(_: *MockHw, off: u16) u32 {
        if (off == rsip.off_isr) return rsip.mask_isr_asym_done;
        if (off == rsip.off_mbox_ret) return 0;
        return 0x42;
    }
    pub fn write32(_: *MockHw, _: u16, _: u32) void {}
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "ecc fails closed when unguarded and signs/verifies when guarded" {
    var hw = MockHw{};
    const key: rsip.Handle = .{ .alg = rsip.oem_cmd_ecc_ed25519_priv, .body_words = 12 };
    const dig: [32]u8 = @splat(1);
    var sig: [64]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, ecc.ecdsaSign(&hw, false, &key, 2, &dig, 32, &sig));
    try std.testing.expectEqual(rsip.err_invalid_arg, ecc.ecdsaSign(&hw, true, &key, 8, &dig, 32, &sig));
    try std.testing.expectEqual(@as(u16, 0), ecc.eddsaSign(&hw, true, &key, &dig, 32, &sig));
    try std.testing.expectEqual(@as(u16, 0), ecc.eddsaVerify(&hw, true, &key, &dig, 32, &sig));
}

test "eddsa rejects null msg with nonzero len and allows empty msg" {
    var hw = MockHw{};
    const key: rsip.Handle = .{ .alg = rsip.oem_cmd_ecc_ed25519_priv, .body_words = 12 };
    var sig: [64]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_null_ptr, ecc.eddsaSign(&hw, true, &key, null, 4, &sig));
    try std.testing.expectEqual(rsip.err_null_ptr, ecc.eddsaVerify(&hw, true, &key, null, 4, &sig));
    try std.testing.expectEqual(rsip.ok, ecc.eddsaSign(&hw, true, &key, null, 0, &sig));
    try std.testing.expectEqual(rsip.ok, ecc.eddsaVerify(&hw, true, &key, null, 0, &sig));
}
