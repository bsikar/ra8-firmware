//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP hash, HMAC, OTP/OEM BL counter, key vault, key wrap/unwrap, KDF, and DOTF
//! routing. Replaces `ra8_rsip_asym.c`; guarded behind `off_target || insecure_stub_crypto`.

pub const rsip = @import("rsip.zig");

fn hashSize(alg: u32) u32 {
    return switch (alg) {
        1, 5, 0x11 => 28,
        2, 6, 0x12 => 32,
        3, 0x13 => 48,
        4, 0x14 => 64,
        0x18, 0x19 => 1,
        else => 0,
    };
}

pub fn hash(hw: anytype, guarded: bool, alg: u32, msg_opt: ?[*]const u8, msg_len: u32, digest_opt: ?[*]u8, digest_len: u32) u16 {
    const digest = digest_opt orelse {
        hw.logErr("digest must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (msg_opt == null and msg_len != 0) return rsip.err_null_ptr;
    const needed = hashSize(alg);
    if (needed == 0) return rsip.err_invalid_arg;
    if (alg != 0x18 and alg != 0x19 and digest_len < needed) return rsip.err_invalid_arg;
    hw.write32(rsip.off_hash_ctrl, alg);
    if (msg_len > 0) rsip.pushBytesToPort(hw, rsip.off_hash_data_in, msg_opt.?, msg_len);
    const wait_err = rsip.waitBit(hw, rsip.off_hash_status, rsip.mask_isr_done);
    if (wait_err != rsip.ok) return wait_err;
    const to_read = if (alg == 0x18 or alg == 0x19) digest_len else needed;
    rsip.asymPull(hw, rsip.off_hash_digest, digest, to_read);
    hw.write32(rsip.off_hash_status, hw.read32(rsip.off_hash_status) & ~rsip.mask_isr_done);
    return rsip.ok;
}

pub fn hmac(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, msg_opt: ?[*]const u8, msg_len: u32, mac_opt: ?[*]u8, mac_len: u32) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const mac = mac_opt orelse {
        hw.logErr("mac must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (msg_opt == null and msg_len != 0) return rsip.err_null_ptr;
    const spec: struct { alg: u32, needed: u32 } = switch (key.alg) {
        rsip.oem_cmd_hmac_sha224 => .{ .alg = 1, .needed = 28 },
        rsip.oem_cmd_hmac_sha256 => .{ .alg = 2, .needed = 32 },
        rsip.oem_cmd_hmac_sha384 => .{ .alg = 3, .needed = 48 },
        rsip.oem_cmd_hmac_sha512 => .{ .alg = 4, .needed = 64 },
        rsip.oem_cmd_hmac_sha512_224 => .{ .alg = 5, .needed = 28 },
        rsip.oem_cmd_hmac_sha512_256 => .{ .alg = 6, .needed = 32 },
        else => return rsip.err_invalid_arg,
    };
    if (mac_len < spec.needed) return rsip.err_invalid_arg;
    hw.write32(rsip.off_hash_hmac, key.alg);
    rsip.loadHandle(hw, key);
    return hash(hw, guarded, spec.alg, msg_opt, msg_len, mac, spec.needed);
}

pub fn oemBlVerGet(hw: anytype, guarded: bool, out_opt: ?*u32) u16 {
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    out.* = hw.read32(rsip.off_oem_bl_ver);
    return rsip.ok;
}

pub fn oemBlVerInc(hw: anytype, guarded: bool) u16 {
    if (!guarded) return rsip.err_not_supported;
    if (hw.read32(rsip.off_oem_bl_lock) != 0) return rsip.err_invalid_state;
    hw.write32(rsip.off_oem_bl_inc, 1);
    hw.write32(rsip.off_oem_bl_ver, hw.read32(rsip.off_oem_bl_ver) +% 1);
    return rsip.ok;
}

pub fn oemBlVerLock(hw: anytype, guarded: bool) u16 {
    if (!guarded) return rsip.err_not_supported;
    hw.write32(rsip.off_oem_bl_lock, 1);
    return rsip.ok;
}

fn kvOp(hw: anytype, op: u32, slot: u8) u16 {
    hw.write32(rsip.off_kv_slot, slot);
    hw.write32(rsip.off_kv_ctrl, op);
    hw.write32(rsip.off_mbox_op, op);
    return rsip.complete(hw, rsip.mask_isr_kv_done);
}

pub fn kvRead(hw: anytype, guarded: bool, slot: u8, out_opt: ?[*]u8) u16 {
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (slot >= 16) return rsip.err_invalid_arg;
    const err = kvOp(hw, 1, slot);
    if (err != rsip.ok) return err;
    for (0..16) |w| rsip.unpackLe(hw.read32(rsip.off_kv_data), out + w * 4);
    return rsip.ok;
}

pub fn kvWrite(hw: anytype, guarded: bool, slot: u8, in_opt: ?[*]const u8) u16 {
    const in = in_opt orelse {
        hw.logErr("in must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (slot >= 16) return rsip.err_invalid_arg;
    for (0..16) |w| hw.write32(rsip.off_kv_data, rsip.packLe(in + w * 4));
    return kvOp(hw, 2, slot);
}

pub fn kvErase(hw: anytype, guarded: bool, slot: u8) u16 {
    if (!guarded) return rsip.err_not_supported;
    if (slot >= 16) return rsip.err_invalid_arg;
    return kvOp(hw, 3, slot);
}

pub fn kvCount(hw: anytype, guarded: bool, out_opt: ?*u32) u16 {
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    out.* = hw.read32(rsip.off_kv_count);
    return rsip.ok;
}

fn kwStageKek(hw: anytype, kek: *const rsip.Handle, iv: [*]const u8) void {
    hw.write32(rsip.off_kw_kek, kek.alg);
    rsip.pushHandleBody(hw, kek);
    rsip.pushIvLanes(hw, rsip.off_kw_iv0, iv, 16);
}

pub fn keyWrap(hw: anytype, guarded: bool, kek_opt: ?*const rsip.Handle, iv_opt: ?[*]const u8, src_opt: ?*const rsip.Handle, blob_opt: ?[*]u8) u16 {
    const kek = kek_opt orelse {
        hw.logErr("kek must not be nullptr");
        return rsip.err_null_ptr;
    };
    const blob = blob_opt orelse {
        hw.logErr("blob must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const iv = iv_opt orelse {
        hw.logErr("iv must not be nullptr");
        return rsip.err_null_ptr;
    };
    const src = src_opt orelse {
        hw.logErr("src must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (rsip.aesAlgByte(kek.alg) == 0) return rsip.err_invalid_arg;
    kwStageKek(hw, kek, iv);
    hw.write32(rsip.off_kw_handle, src.alg);
    var w: u32 = 0;
    while (w < src.body_words and w < 260) : (w += 1) hw.write32(rsip.off_kw_blob_in, src.body[w]);
    hw.write32(rsip.off_kw_ctrl, 1);
    hw.write32(rsip.off_mbox_op, 1);
    const err = rsip.complete(hw, rsip.mask_isr_done);
    if (err != rsip.ok) return err;
    for (0..16) |k| rsip.unpackLe(hw.read32(rsip.off_kw_blob_out), blob + k * 4);
    return rsip.ok;
}

pub fn keyUnwrap(hw: anytype, guarded: bool, kek_opt: ?*const rsip.Handle, iv_opt: ?[*]const u8, blob_opt: ?[*]const u8, dest_opt: ?*rsip.Handle) u16 {
    const kek = kek_opt orelse {
        hw.logErr("kek must not be nullptr");
        return rsip.err_null_ptr;
    };
    const dest = dest_opt orelse {
        hw.logErr("dest must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const iv = iv_opt orelse {
        hw.logErr("iv must not be nullptr");
        return rsip.err_null_ptr;
    };
    const blob = blob_opt orelse {
        hw.logErr("blob must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (rsip.aesAlgByte(kek.alg) == 0) return rsip.err_invalid_arg;
    kwStageKek(hw, kek, iv);
    for (0..16) |w| hw.write32(rsip.off_kw_blob_in, rsip.packLe(blob + w * 4));
    hw.write32(rsip.off_kw_ctrl, 2);
    hw.write32(rsip.off_mbox_op, 2);
    const err = rsip.complete(hw, rsip.mask_isr_done);
    if (err != rsip.ok) return err;
    dest.alg = hw.read32(rsip.off_kw_handle);
    const words = rsip.handleWordsFor(dest.alg);
    if (words == 0) return rsip.err_hw_error;
    dest.body_words = words;
    var w: u32 = 0;
    while (w < words and w < 260) : (w += 1) dest.body[w] = hw.read32(rsip.off_kw_blob_out);
    rsip.zeroHandleTail(dest, words);
    return rsip.ok;
}

pub fn kdf(hw: anytype, guarded: bool, op: u32, ikm_opt: ?*const rsip.Handle, label_opt: ?[*]const u8, label_len: u32, salt_opt: ?[*]const u8, salt_len: u32, out_len: u32, out_opt: ?*rsip.Handle) u16 {
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (label_opt == null and label_len != 0) return rsip.err_null_ptr;
    if (salt_opt == null and salt_len != 0) return rsip.err_null_ptr;
    if (out_len == 0) return rsip.err_invalid_arg;
    if ((op == 0x10 or op == 0x11 or op == 0x12) and ikm_opt == null) return rsip.err_null_ptr;
    hw.write32(rsip.off_kdf_ctrl, op);
    hw.write32(rsip.off_kdf_len, out_len);
    if (ikm_opt) |ikm| {
        hw.write32(rsip.off_kdf_ikm, ikm.alg);
        rsip.pushHandleBody(hw, ikm);
    }
    if (label_len > 0) rsip.pushBytesToPort(hw, rsip.off_kdf_label, label_opt.?, label_len);
    if (salt_len > 0) rsip.pushBytesToPort(hw, rsip.off_kdf_salt, salt_opt.?, salt_len);
    hw.write32(rsip.off_mbox_op, op);
    const err = rsip.complete(hw, rsip.mask_isr_kdf_done);
    if (err != rsip.ok) return err;
    out.alg = hw.read32(rsip.off_kdf_out);
    out.body_words = rsip.handle_words_hmac_sha256;
    for (0..rsip.handle_words_hmac_sha256) |w| out.body[w] = hw.read32(rsip.off_kdf_out);
    rsip.zeroHandleTail(out, rsip.handle_words_hmac_sha256);
    return rsip.ok;
}

pub fn dotfRoute(hw: anytype, guarded: bool, which: u8, slot: u8, on: bool) u16 {
    if (!guarded) return rsip.err_not_supported;
    if (which > 1) return rsip.err_invalid_arg;
    if (on and slot >= 16) return rsip.err_invalid_arg;
    const off: u16 = if (which == 0) rsip.off_dotf0_ctrl else rsip.off_dotf1_ctrl;
    const word: u32 = if (on) (@as(u32, slot) << 16) | 1 else 0;
    hw.write32(off, word);
    return rsip.ok;
}

const std = @import("std");
const asym = @This();

const MockHw = struct {
    bl_ver: u32 = 1,
    bl_lock: u32 = 0,
    dotf0: u32 = 0,
    hash_ctrl: u32 = 0,
    digest_reads: u32 = 0,

    pub fn read32(self: *MockHw, off: u16) u32 {
        if (off == rsip.off_hash_digest) {
            self.digest_reads += 1;
            return 0xA1A2_A3A4;
        }
        return switch (off) {
            rsip.off_oem_bl_ver => self.bl_ver,
            rsip.off_oem_bl_lock => self.bl_lock,
            rsip.off_isr => rsip.mask_isr_kdf_done | rsip.mask_isr_kv_done | rsip.mask_isr_done,
            rsip.off_hash_status => rsip.mask_isr_done,
            rsip.off_mbox_ret => 0,
            rsip.off_kw_handle => rsip.oem_cmd_aes128,
            else => 0x55,
        };
    }
    pub fn write32(self: *MockHw, off: u16, val: u32) void {
        if (off == rsip.off_oem_bl_ver) self.bl_ver = val;
        if (off == rsip.off_oem_bl_lock) self.bl_lock = val;
        if (off == rsip.off_dotf0_ctrl) self.dotf0 = val;
        if (off == rsip.off_hash_ctrl) self.hash_ctrl = val;
    }
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "asym unguarded fails closed; guarded KV/BL/DOTF/KDF run" {
    var hw = MockHw{};
    var ver: u32 = 0;
    try std.testing.expectEqual(rsip.err_not_supported, asym.oemBlVerGet(&hw, false, &ver));
    try std.testing.expectEqual(@as(u16, 0), asym.oemBlVerInc(&hw, true));
    try std.testing.expectEqual(@as(u32, 2), hw.bl_ver);
    try std.testing.expectEqual(@as(u16, 0), asym.oemBlVerLock(&hw, true));
    try std.testing.expectEqual(rsip.err_invalid_state, asym.oemBlVerInc(&hw, true));
    try std.testing.expectEqual(rsip.err_not_supported, asym.dotfRoute(&hw, false, 0, 3, true));
    try std.testing.expectEqual(@as(u16, 0), asym.dotfRoute(&hw, true, 0, 3, true));
    try std.testing.expectEqual(@as(u32, (3 << 16) | 1), hw.dotf0);
}

test "hmac routes each HMAC key algorithm to its matching hash algorithm and length" {
    const cases = [_]struct { key_alg: u32, hash_alg: u32, bytes: u32 }{
        .{ .key_alg = rsip.oem_cmd_hmac_sha224, .hash_alg = 1, .bytes = 28 },
        .{ .key_alg = rsip.oem_cmd_hmac_sha256, .hash_alg = 2, .bytes = 32 },
        .{ .key_alg = rsip.oem_cmd_hmac_sha384, .hash_alg = 3, .bytes = 48 },
        .{ .key_alg = rsip.oem_cmd_hmac_sha512, .hash_alg = 4, .bytes = 64 },
        .{ .key_alg = rsip.oem_cmd_hmac_sha512_224, .hash_alg = 5, .bytes = 28 },
        .{ .key_alg = rsip.oem_cmd_hmac_sha512_256, .hash_alg = 6, .bytes = 32 },
    };
    const msg = "abc";
    for (cases) |c| {
        var hw = MockHw{};
        var key = rsip.Handle{ .alg = c.key_alg, .body_words = 8 };
        var mac: [64]u8 = @splat(0);
        try std.testing.expectEqual(rsip.ok, asym.hmac(&hw, true, &key, msg, msg.len, &mac, c.bytes));
        try std.testing.expectEqual(c.hash_alg, hw.hash_ctrl);
        try std.testing.expectEqual(c.bytes / 4, hw.digest_reads);
        try std.testing.expectEqual(@as(u8, 0xA4), mac[c.bytes - 4]);
    }
}
