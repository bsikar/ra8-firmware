//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP key injection / wrapped key validation (`ra8_rsip_key_injection.c`).
//! Guarded behind `off_target || insecure_stub_crypto`.

pub const rsip = @import("rsip.zig");

pub const wrapped_type_bytes: u32 = 4;
pub const wrapped_mgmt_info_bytes: u32 = 16;
pub const wrapped_mac_bytes: u32 = 16;
pub const wrapped_max_payload: u32 = 600;
const wrapped_max_total: u32 = 636;

const wrapped_type_aes: u32 = 0xD1D2_D3D4;
pub const wrapped_type_rsa_pub: u32 = 0xE1E2_E3E4;
const wrapped_type_ecc_pub: u32 = 0xF1F2_F3F4;
pub const wrapped_type_ecc_priv: u32 = 0xF5F6_F7F8;

const ki_seed: u64 = 0x9E37_79B9_7F4A_7C15;
const ki_mul: u64 = 0x2545_F491_4F6C_DD1D;

fn xorshift(state: u64) u64 {
    var x = state;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    return x *% ki_mul;
}

fn mixByte(state: u64, b: u8) u64 {
    return xorshift(state ^ b);
}

fn computeMac(buf: []const u8, mac_out: *[wrapped_mac_bytes]u8) void {
    var state = ki_seed;
    for (buf) |byte| state = mixByte(state, byte);
    for (mac_out) |*slot| {
        state = xorshift(state);
        slot.* = @truncate(state);
    }
}

fn fillMgmtInfo(mgmt: *[wrapped_mgmt_info_bytes]u8, raw: []const u8) void {
    var state = ki_seed ^ @as(u32, @intCast(raw.len));
    for (raw) |byte| state = mixByte(state, byte);
    for (mgmt) |*slot| {
        state = xorshift(state);
        slot.* = @truncate(state);
    }
}

fn pack(dst: *[wrapped_max_total]u8, tag_val: u32, payload: []const u8) void {
    @memset(dst, 0);
    rsip.unpackLe(tag_val, dst);
    fillMgmtInfo(dst[4..][0..wrapped_mgmt_info_bytes], payload);
    @memcpy(dst[20..][0..payload.len], payload);
    const mac_off = wrapped_max_total - wrapped_mac_bytes;
    var mac: [wrapped_mac_bytes]u8 = undefined;
    computeMac(dst[0..mac_off], &mac);
    @memcpy(dst[mac_off..][0..wrapped_mac_bytes], &mac);
}

pub fn injectAes(hw: anytype, guarded: bool, buf_opt: ?[*]u8, raw_opt: ?[*]const u8, key_bits: u16) u16 {
    const buf = buf_opt orelse {
        hw.logErr("inject_aes: installed_key_buf");
        return rsip.err_null_ptr;
    };
    const raw = raw_opt orelse {
        hw.logErr("inject_aes: raw_key");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const key_len: u32 = switch (key_bits) {
        128 => 16,
        192 => 24,
        256 => 32,
        else => return rsip.err_invalid_arg,
    };
    pack(buf[0..wrapped_max_total], wrapped_type_aes, raw[0..key_len]);
    return rsip.ok;
}

pub fn injectRsa(hw: anytype, guarded: bool, buf_opt: ?[*]u8, mod_opt: ?[*]const u8, exp_opt: ?[*]const u8, size: u16) u16 {
    const buf = buf_opt orelse {
        hw.logErr("inject_rsa: installed_key_buf");
        return rsip.err_null_ptr;
    };
    const mod_p = mod_opt orelse {
        hw.logErr("inject_rsa: raw_modulus");
        return rsip.err_null_ptr;
    };
    const exp_p = exp_opt orelse {
        hw.logErr("inject_rsa: raw_exponent");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const mod_bytes: u32 = switch (size) {
        1024 => 128,
        2048 => 256,
        3072 => 384,
        4096 => 512,
        else => return rsip.err_invalid_arg,
    };
    const exp_bytes: u32 = 4;
    if (mod_bytes + exp_bytes > wrapped_max_payload) return rsip.err_invalid_arg;
    var payload: [wrapped_max_payload]u8 = @splat(0);
    for (0..mod_bytes) |i| payload[i] = mod_p[i];
    for (0..exp_bytes) |i| payload[mod_bytes + i] = exp_p[i];
    pack(buf[0..wrapped_max_total], wrapped_type_rsa_pub, payload[0 .. mod_bytes + exp_bytes]);
    return rsip.ok;
}

pub fn injectEcc(hw: anytype, guarded: bool, buf_opt: ?[*]u8, curve: u8, raw_opt: ?[*]const u8, is_private: bool) u16 {
    const buf = buf_opt orelse {
        hw.logErr("inject_ecc: installed_key_buf");
        return rsip.err_null_ptr;
    };
    const raw = raw_opt orelse {
        hw.logErr("inject_ecc: raw_priv_or_pub");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const lens: struct { priv: u32, pub_l: u32 } = switch (curve) {
        2, 5, 9 => .{ .priv = 32, .pub_l = 64 },
        3, 6 => .{ .priv = 48, .pub_l = 96 },
        4, 7 => .{ .priv = 66, .pub_l = 132 },
        8 => .{ .priv = 32, .pub_l = 32 },
        else => return rsip.err_invalid_arg,
    };
    const len = if (is_private) lens.priv else lens.pub_l;
    const tag_val = if (is_private) wrapped_type_ecc_priv else wrapped_type_ecc_pub;
    pack(buf[0..wrapped_max_total], tag_val, raw[0..len]);
    return rsip.ok;
}

pub fn validate(hw: anytype, guarded: bool, buf_opt: ?[*]const u8, expected_type: u32) u16 {
    const buf = buf_opt orelse {
        hw.logErr("key_validate: installed_key_buf");
        return rsip.err_null_ptr;
    };
    if (!guarded) return rsip.err_not_supported;
    const tag_val = rsip.packLe(buf);
    if (tag_val != expected_type) return rsip.err_invalid_arg;
    const mac_off = wrapped_max_total - wrapped_mac_bytes;
    var mac: [wrapped_mac_bytes]u8 = @splat(0);
    computeMac(buf[0..mac_off], &mac);
    return if (hw.ctEqual(buf + mac_off, &mac, wrapped_mac_bytes)) rsip.ok else rsip.err_hw_error;
}

const std = @import("std");
const ki = @This();

const MockHw = struct {
    pub fn ctEqual(_: *MockHw, a: [*]const u8, b: [*]const u8, len: usize) bool {
        var diff: u8 = 0;
        for (0..len) |i| diff |= a[i] ^ b[i];
        return diff == 0;
    }
    pub fn logErr(_: *MockHw, _: [:0]const u8) void {}
};

test "key_injection fails closed when unguarded and roundtrips wrapped AES/ECC keys" {
    var hw = MockHw{};
    const raw: [16]u8 = @splat(0x5A);
    var wrapped: [ki.wrapped_max_total]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, ki.injectAes(&hw, false, &wrapped, &raw, 128));
    try std.testing.expectEqual(@as(u16, 0), ki.injectAes(&hw, true, &wrapped, &raw, 128));
    try std.testing.expectEqual(rsip.err_not_supported, ki.validate(&hw, false, &wrapped, ki.wrapped_type_aes));
    try std.testing.expectEqual(@as(u16, 0), ki.validate(&hw, true, &wrapped, ki.wrapped_type_aes));
    try std.testing.expectEqual(rsip.err_invalid_arg, ki.validate(&hw, true, &wrapped, ki.wrapped_type_ecc_pub));
    wrapped[635] ^= 1;
    try std.testing.expectEqual(rsip.err_hw_error, ki.validate(&hw, true, &wrapped, ki.wrapped_type_aes));
}
