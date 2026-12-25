//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP symmetric cipher + key installation (AES, ChaCha20, Poly1305, OEM).
//! Stub path runs only when `guarded` (`off_target || insecure_stub_crypto`)
//! is true; freestanding production builds fail closed with `err_not_supported`.

pub const rsip = @import("rsip.zig");

fn pushData(hw: anytype, in: [*]const u8, len: u32) void {
    var i: u32 = 0;
    var lane: u8 = 0;
    while (len - i >= 4) {
        hw.write32(rsip.off_data_in0 + @as(u16, lane) * 4, rsip.packLe(in + i));
        i += 4;
        lane = (lane + 1) & 3;
    }
    if (i < len) {
        var tail: u32 = 0;
        var b: u32 = 0;
        const rem = len - i;
        while (b < rem) : (b += 1) tail |= @as(u32, in[i + b]) << @intCast(b * 8);
        hw.write32(rsip.off_data_in0 + @as(u16, lane) * 4, tail);
    }
}

fn pullData(hw: anytype, out: [*]u8, len: u32) void {
    var i: u32 = 0;
    var lane: u8 = 0;
    while (len - i >= 4) {
        rsip.unpackLe(hw.read32(rsip.off_data_out0 + @as(u16, lane) * 4), out + i);
        i += 4;
        lane = (lane + 1) & 3;
    }
    if (i < len) {
        const word = hw.read32(rsip.off_data_out0 + @as(u16, lane) * 4);
        var b: u32 = 0;
        const rem = len - i;
        while (b < rem) : (b += 1) out[i + b] = @truncate(word >> @intCast(b * 8));
    }
}

fn oemInstall(hw: anytype, cmd: u32, iv_opt: ?[*]const u8, src_opt: ?[*]const u8, src_len: u32, out: *rsip.Handle) u16 {
    const words = rsip.handleWordsFor(cmd);
    if (words == 0) return rsip.err_invalid_arg;
    hw.write32(rsip.off_oem_ctrl, cmd);
    hw.write32(rsip.off_oem_arg, src_len);
    if (iv_opt) |iv| {
        for (0..4) |w| hw.write32(rsip.off_oem_iv, rsip.packLe(iv + w * 4));
    }
    if (src_opt) |src| pushData(hw, src, src_len);
    hw.write32(rsip.off_mbox_op, cmd);
    const err = rsip.complete(hw, rsip.mask_isr_done);
    if (err != rsip.ok) return err;
    out.alg = cmd;
    out.body_words = words;
    var w: u32 = 0;
    while (w < words and w < 260) : (w += 1) out.body[w] = hw.read32(rsip.off_key_stage);
    rsip.zeroHandleTail(out, words);
    return rsip.ok;
}

pub fn installPlain(hw: anytype, guarded: bool, cmd: u32, expected_len: u32, key_opt: ?[*]const u8, out_opt: ?*rsip.Handle) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    return oemInstall(hw, cmd, null, key, expected_len, out);
}

pub fn hmacInstallPlain(hw: anytype, guarded: bool, alg: u32, key_opt: ?[*]const u8, key_len: u32, out_opt: ?*rsip.Handle) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (key_len == 0) return rsip.err_invalid_arg;
    switch (alg) {
        rsip.oem_cmd_hmac_sha224, rsip.oem_cmd_hmac_sha256, rsip.oem_cmd_hmac_sha384, rsip.oem_cmd_hmac_sha512, rsip.oem_cmd_hmac_sha512_224, rsip.oem_cmd_hmac_sha512_256 => {},
        else => return rsip.err_invalid_arg,
    }
    return oemInstall(hw, alg, null, key, key_len, out);
}

pub fn oemInstallPublic(hw: anytype, guarded: bool, cmd: u32, iv_opt: ?[*]const u8, blob_opt: ?[*]const u8, blob_len: u32, out_opt: ?*rsip.Handle) u16 {
    const blob = blob_opt orelse {
        hw.logErr("oem_blob must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const iv = iv_opt orelse {
        hw.logErr("iv must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (cmd == rsip.oem_cmd_invalid or blob_len == 0) return rsip.err_invalid_arg;
    return oemInstall(hw, cmd, iv, blob, blob_len, out);
}

pub fn aesCipher(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, mode: u8, dir: u8, iv_opt: ?[*]const u8, in_opt: ?[*]const u8, out_opt: ?[*]u8, len: u32) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const in = in_opt orelse {
        hw.logErr("in must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (mode == 3 or mode == 4) return rsip.err_invalid_arg;
    if ((mode == 0 or mode == 1 or mode == 6) and (len & 15) != 0) return rsip.err_invalid_arg;
    const alg_byte = rsip.aesAlgByte(key.alg);
    if (alg_byte == 0) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    if (iv_opt) |iv| rsip.pushIvLanes(hw, rsip.off_sym_iv0, iv, 16);
    const cmd: u32 = (@as(u32, dir) << 16) | (@as(u32, mode) << 8) | alg_byte;
    hw.write32(rsip.off_sym_ctrl, cmd);
    pushData(hw, in, len);
    hw.write32(rsip.off_mbox_op, cmd);
    const err = rsip.complete(hw, rsip.mask_isr_done);
    if (err != rsip.ok) return err;
    pullData(hw, out, len);
    return rsip.ok;
}

fn aeadRun(hw: anytype, key: *const rsip.Handle, alg_byte: u8, mode: u8, dir: u8, iv: [*]const u8, aad_opt: ?[*]const u8, aad_len: u32, in: [*]const u8, out: [*]u8, in_len: u32, tag: [*]u8) u16 {
    rsip.loadHandle(hw, key);
    rsip.pushIvLanes(hw, rsip.off_sym_iv0, iv, 12);
    hw.write32(rsip.off_sym_aad_len, aad_len);
    hw.write32(rsip.off_sym_pt_len, in_len);
    if (aad_opt) |aad| {
        if (aad_len > 0) rsip.pushBytesToPort(hw, rsip.off_sym_aad_in, aad, aad_len);
    }
    if (dir == 1) {
        for (0..4) |w| hw.write32(rsip.off_sym_tag, rsip.packLe(tag + w * 4));
    }
    const cmd: u32 = (@as(u32, dir) << 16) | (@as(u32, mode) << 8) | alg_byte;
    hw.write32(rsip.off_sym_ctrl, cmd);
    pushData(hw, in, in_len);
    hw.write32(rsip.off_mbox_op, cmd);
    const err = rsip.complete(hw, rsip.mask_isr_done);
    if (err != rsip.ok) return err;
    pullData(hw, out, in_len);
    if (dir == 0) {
        for (0..4) |w| rsip.unpackLe(hw.read32(rsip.off_sym_tag), tag + w * 4);
    }
    return rsip.ok;
}

pub fn aesAead(hw: anytype, guarded: bool, mode: u8, key_opt: ?*const rsip.Handle, dir: u8, iv_opt: ?[*]const u8, aad_opt: ?[*]const u8, aad_len: u32, in_opt: ?[*]const u8, out_opt: ?[*]u8, in_len: u32, tag_opt: ?[*]u8) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const tag = tag_opt orelse {
        hw.logErr("tag must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const iv = iv_opt orelse {
        hw.logErr("iv must not be nullptr");
        return rsip.err_null_ptr;
    };
    const in = in_opt orelse {
        hw.logErr("in must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    const alg_byte = rsip.aesAlgByte(key.alg);
    if (alg_byte == 0) return rsip.err_invalid_arg;
    return aeadRun(hw, key, alg_byte, mode, dir, iv, aad_opt, aad_len, in, out, in_len, tag);
}

pub fn chacha20(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, dir: u8, nonce_opt: ?[*]const u8, counter: u32, in_opt: ?[*]const u8, out_opt: ?[*]u8, len: u32) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const nonce = nonce_opt orelse {
        hw.logErr("nonce must not be nullptr");
        return rsip.err_null_ptr;
    };
    const in = in_opt orelse {
        hw.logErr("in must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (key.alg != rsip.oem_cmd_chacha20) return rsip.err_invalid_arg;
    rsip.loadHandle(hw, key);
    hw.write32(rsip.off_sym_iv0, counter);
    hw.write32(rsip.off_sym_iv0 + 4, rsip.packLe(nonce));
    hw.write32(rsip.off_sym_iv0 + 8, rsip.packLe(nonce + 4));
    hw.write32(rsip.off_sym_iv0 + 12, rsip.packLe(nonce + 8));
    const cmd: u32 = (@as(u32, dir) << 16) | (1 << 8) | 4;
    hw.write32(rsip.off_sym_ctrl, cmd);
    pushData(hw, in, len);
    hw.write32(rsip.off_mbox_op, cmd);
    const err = rsip.complete(hw, rsip.mask_isr_done);
    if (err != rsip.ok) return err;
    pullData(hw, out, len);
    return rsip.ok;
}

pub fn chacha20Poly1305(hw: anytype, guarded: bool, key_opt: ?*const rsip.Handle, dir: u8, nonce_opt: ?[*]const u8, aad_opt: ?[*]const u8, aad_len: u32, in_opt: ?[*]const u8, out_opt: ?[*]u8, in_len: u32, tag_opt: ?[*]u8) u16 {
    const key = key_opt orelse {
        hw.logErr("key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const tag = tag_opt orelse {
        hw.logErr("tag must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const nonce = nonce_opt orelse {
        hw.logErr("nonce must not be nullptr");
        return rsip.err_null_ptr;
    };
    const in = in_opt orelse {
        hw.logErr("in must not be nullptr");
        return rsip.err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("out must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (key.alg != rsip.oem_cmd_chacha20) return rsip.err_invalid_arg;
    return aeadRun(hw, key, 4, 3, dir, nonce, aad_opt, aad_len, in, out, in_len, tag);
}

pub fn poly1305(hw: anytype, guarded: bool, otk_opt: ?[*]const u8, msg_opt: ?[*]const u8, msg_len: u32, tag_opt: ?[*]u8) u16 {
    const otk = otk_opt orelse {
        hw.logErr("one_time_key must not be nullptr");
        return rsip.err_null_ptr;
    };
    const tag = tag_opt orelse {
        hw.logErr("tag must not be nullptr");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    if (msg_opt == null and msg_len != 0) return rsip.err_null_ptr;
    for (0..rsip.handle_words_chacha20) |w| {
        hw.write32(rsip.off_key_stage, if (w < 8) rsip.packLe(otk + w * 4) else 0);
    }
    hw.write32(rsip.off_sym_ctrl, 5);
    if (msg_opt) |msg| {
        if (msg_len > 0) pushData(hw, msg, msg_len);
    }
    hw.write32(rsip.off_mbox_op, 5);
    const err = rsip.complete(hw, rsip.mask_isr_done);
    if (err != rsip.ok) return err;
    for (0..4) |w| rsip.unpackLe(hw.read32(rsip.off_sym_tag), tag + w * 4);
    return rsip.ok;
}

const std = @import("std");
const cph = @This();

const MockHw = struct {
    pub fn read32(_: *MockHw, off: u16) u32 {
        if (off == rsip.off_isr) return rsip.mask_isr_done;
        if (off == rsip.off_mbox_ret) return 0;
        return 0x11223344;
    }
    pub fn write32(_: *MockHw, _: u16, _: u32) void {}
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "unguarded production mode fails closed, guarded stub runs" {
    var hw = MockHw{};
    const key: [16]u8 = @splat(0xAA);
    var handle: rsip.Handle = .{};
    try std.testing.expectEqual(rsip.err_not_supported, cph.installPlain(&hw, false, rsip.oem_cmd_aes128, 16, &key, &handle));
    try std.testing.expectEqual(@as(u16, 0), cph.installPlain(&hw, true, rsip.oem_cmd_aes128, 16, &key, &handle));
    try std.testing.expectEqual(@as(u32, 8), handle.body_words);

    var out: [16]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, cph.aesCipher(&hw, false, &handle, 0, 0, null, &key, &out, 16));
    try std.testing.expectEqual(@as(u16, 0), cph.aesCipher(&hw, true, &handle, 0, 0, null, &key, &out, 16));
    try std.testing.expectEqual(rsip.err_invalid_arg, cph.aesCipher(&hw, true, &handle, 3, 0, null, &key, &out, 16));
}

test "poly1305 handles null empty message, rejects null non-empty, and processes tail bytes" {
    var hw = MockHw{};
    const otk: [32]u8 = @splat(0x55);
    var tag: [16]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_null_ptr, cph.poly1305(&hw, true, &otk, null, 5, &tag));
    try std.testing.expectEqual(rsip.ok, cph.poly1305(&hw, true, &otk, null, 0, &tag));
    const msg = [_]u8{ 1, 2, 3, 4, 5 };
    try std.testing.expectEqual(rsip.ok, cph.poly1305(&hw, true, &otk, &msg, msg.len, &tag));
}
