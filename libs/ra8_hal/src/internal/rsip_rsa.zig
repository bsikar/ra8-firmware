//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP RSA sign/verify/encrypt/decrypt. Guarded behind `off_target || insecure_stub_crypto`.

pub const rsip = @import("rsip.zig");

fn modBytes(size: u16) u32 {
    return switch (size) {
        1024, 2048, 3072, 4096 => @as(u32, size) / 8,
        else => 0,
    };
}

fn rsaDispatch(hw: anytype, key: *const rsip.Handle, size: u16, pad: u32, in: [*]const u8, in_len: u32, op: u32) u16 {
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_rsa_size, size);
    hw.write32(rsip.off_asym_arg, pad);
    rsip.asymPush(hw, rsip.off_asym_msg_in, in, in_len);
    hw.write32(rsip.off_asym_ctrl, op);
    hw.write32(rsip.off_mbox_op, op);
    return rsip.complete(hw, rsip.mask_isr_asym_done);
}

pub fn sign(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, size: u16, digest_opt: ?[*]const u8, digest_len: u32, sig_opt: ?[*]u8) u16 {
    const key = key_opt orelse {
        hw.logErr("rsa_sign: key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig = sig_opt orelse {
        hw.logErr("rsa_sign: signature must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const digest = digest_opt orelse {
        hw.logErr("digest must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig_len = modBytes(size);
    if (sig_len == 0) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_rsa_size, size);
    rsip.asymPush(hw, rsip.off_asym_msg_in, digest, digest_len);
    hw.write32(rsip.off_asym_ctrl, 1);
    hw.write32(rsip.off_mbox_op, 1);
    const err = rsip.complete(hw, rsip.mask_isr_asym_done);
    if (err != rsip.ok) return err;
    rsip.asymPull(hw, rsip.off_asym_sig_out, sig, sig_len);
    return rsip.ok;
}

pub fn verify(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, size: u16, digest_opt: ?[*]const u8, digest_len: u32, sig_opt: ?[*]const u8) u16 {
    const key = key_opt orelse {
        hw.logErr("rsa_verify: key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig = sig_opt orelse {
        hw.logErr("rsa_verify: signature must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const digest = digest_opt orelse {
        hw.logErr("digest must not be nullptr");
        return rsip.err_null_ptr;
    };
    const sig_len = modBytes(size);
    if (sig_len == 0) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_asym_rsa_size, size);
    rsip.asymPush(hw, rsip.off_asym_msg_in, digest, digest_len);
    rsip.asymPush(hw, rsip.off_asym_sig_in, sig, sig_len);
    hw.write32(rsip.off_asym_ctrl, 2);
    hw.write32(rsip.off_mbox_op, 2);
    return rsip.complete(hw, rsip.mask_isr_asym_done);
}

pub fn encrypt(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, size: u16, pad: u32, pt_opt: ?[*]const u8, pt_len: u32, ct_opt: ?[*]u8) u16 {
    const key = key_opt orelse {
        hw.logErr("rsa_encrypt: key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const ct = ct_opt orelse {
        hw.logErr("rsa_encrypt: ciphertext must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const pt = pt_opt orelse {
        hw.logErr("plaintext must not be nullptr");
        return rsip.err_null_ptr;
    };
    const mbytes = modBytes(size);
    if (mbytes == 0 or (pad != 1 and pad != 2) or pt_len == 0 or pt_len > mbytes) return rsip.err_invalid_arg;
    const err = rsaDispatch(hw, key, size, pad, pt, pt_len, 3);
    if (err != rsip.ok) return err;
    rsip.asymPull(hw, rsip.off_asym_sig_out, ct, mbytes);
    return rsip.ok;
}

pub fn decrypt(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, size: u16, pad: u32, ct_opt: ?[*]const u8, pt_opt: ?[*]u8, pt_cap: u32, rec_opt: ?*u32) u16 {
    const key = key_opt orelse {
        hw.logErr("rsa_decrypt: key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const pt = pt_opt orelse {
        hw.logErr("rsa_decrypt: plaintext must not be nullptr");
        return rsip.err_null_ptr;
    };
    const rec_out = rec_opt orelse {
        hw.logErr("rsa_decrypt: recovered_len must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const ct = ct_opt orelse {
        hw.logErr("ciphertext must not be nullptr");
        return rsip.err_null_ptr;
    };
    const mbytes = modBytes(size);
    if (mbytes == 0 or (pad != 1 and pad != 2)) return rsip.err_invalid_arg;
    const err = rsaDispatch(hw, key, size, pad, ct, mbytes, 4);
    if (err != rsip.ok) return err;
    const recovered = hw.read32(rsip.off_asym_arg);
    if (recovered > pt_cap) return rsip.err_invalid_arg;
    rsip.asymPull(hw, rsip.off_asym_sig_out, pt, recovered);
    rec_out.* = recovered;
    return rsip.ok;
}

// --- tests ---

const std = @import("std");
const rsa = @This();

const MockHw = struct {
    pub fn read32(_: *MockHw, off: u16) u32 {
        return switch (off) {
            rsip.off_isr => rsip.mask_isr_asym_done,
            rsip.off_mbox_ret => 0,
            rsip.off_asym_arg => 8,
            else => 0xAA,
        };
    }
    pub fn write32(_: *MockHw, _: u16, _: u32) void {}
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "rsa fails closed when unguarded and runs guarded sign/decrypt" {
    var hw = MockHw{};
    const key: rsip.Handle = .{ .alg = rsip.oem_cmd_rsa2048_priv, .body_words = 132 };
    const dig: [32]u8 = @splat(1);
    var out: [256]u8 = @splat(0);
    var rec: u32 = 0;
    try std.testing.expectEqual(rsip.err_not_supported, rsa.sign(&hw, false, &key, 2048, &dig, 32, &out));
    try std.testing.expectEqual(@as(u16, 0), rsa.sign(&hw, true, &key, 2048, &dig, 32, &out));
    try std.testing.expectEqual(@as(u16, 0), rsa.decrypt(&hw, true, &key, 2048, 1, &out, &out, 256, &rec));
    try std.testing.expectEqual(@as(u32, 8), rec);
}
