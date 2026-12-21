//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the clean-room gzip member decoder (`test_unarch_gzip.c`).

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const unarch = @import("fw_unarch");
const ua = unarch.c_abi;

const MZ_CRC32_INIT: c_ulong = 0;
const TDEFL_DEFAULT_MAX_PROBES: c_int = 128;
extern fn fw_deflate_crc32(crc: c_ulong, ptr: ?[*]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn fw_deflate_mem(pOut_buf: ?*anyopaque, out_buf_len: usize, pSrc_buf: ?*const anyopaque, src_buf_len: usize, flags: c_int) callconv(.c) usize;

const k_tg_off_extra: usize = 10;
const k_tg_len_fname: usize = 9;
const k_tg_len_unterm: usize = 6;

const k_t_magic_b0: u8 = 0x1F;
const k_t_magic_b1: u8 = 0x8B;
const k_t_magic_wrong: u8 = 0x50;
const k_t_method_wrong: u8 = 9;
const k_t_hdr_fixed: usize = 10;
const k_t_hdr_fixed_p1: usize = 11;
const k_t_byte_mask: u8 = 0xFF;
const k_t_trailing_junk: u8 = 0xA5;

const k_t_payload_small: usize = 64;
const k_t_payload_mid: usize = 256;
const k_t_output_cap: u64 = 1024;

const k_tg_member_cap: usize = 96 * 1024;
const k_tg_arena: usize = 128 * 1024;
const k_tg_payload: usize = 8 * 1024;
const k_tg_zeros: usize = 64 * 1024;
const k_tg_longname: usize = 3000;
const k_tg_lcg_seed: u32 = 0xC0FFEE01;
const k_tg_lcg_mul: u32 = 1103515245;
const k_tg_lcg_add: u32 = 12345;

var s_member: [k_tg_member_cap]u8 = undefined;
var s_arena: [k_tg_arena]u8 = undefined;
var s_payload: [k_tg_zeros]u8 = undefined;

fn tgFill(dst: []u8) void {
    var s: u32 = k_tg_lcg_seed;
    for (dst) |*b| {
        s = (k_tg_lcg_mul *% s) +% k_tg_lcg_add;
        b.* = @truncate((s >> 16) & k_t_byte_mask);
    }
}

fn tgAppendOptionalFields(flg: u8, offset: *usize) !void {
    try testing.expect(offset.* < s_member.len);
    var off = offset.*;
    if ((flg & 0x04) != 0) {
        s_member[off] = 4;
        off += 1;
        s_member[off] = 0;
        off += 1;
        @memcpy(s_member[off..][0..4], "EXTR");
        off += 4;
    }
    if ((flg & 0x08) != 0) {
        @memcpy(s_member[off..][0..k_tg_len_fname], "name.tar\x00");
        off += k_t_method_wrong;
    }
    if ((flg & 0x10) != 0) {
        @memcpy(s_member[off..][0..8], "comment\x00");
        off += 8;
    }
    if ((flg & 0x02) != 0) {
        const hc: u32 = @as(u32, @truncate(fw_deflate_crc32(MZ_CRC32_INIT, &s_member, off))) & 0xFFFF;
        s_member[off] = @truncate(hc & k_t_byte_mask);
        off += 1;
        s_member[off] = @truncate((hc >> 8) & k_t_byte_mask);
        off += 1;
    }
    offset.* = off;
}

fn tgBuild(payload: []const u8, flg: u8) !usize {
    var off: usize = 0;
    s_member[off] = k_t_magic_b0;
    off += 1;
    s_member[off] = k_t_magic_b1;
    off += 1;
    s_member[off] = 8;
    off += 1;
    s_member[off] = flg;
    off += 1;
    @memset(s_member[off..][0..6], 0);
    off += 6;
    try tgAppendOptionalFields(flg, &off);
    const comp = fw_deflate_mem(
        &s_member[off],
        s_member.len - off - 8,
        if (payload.len == 0) &s_payload else payload.ptr,
        payload.len,
        @intCast(TDEFL_DEFAULT_MAX_PROBES),
    );
    try testing.expect(comp > 0);
    off += comp;
    const crc: u32 = @truncate(fw_deflate_crc32(
        MZ_CRC32_INIT,
        if (payload.len == 0) &s_payload else payload.ptr,
        payload.len,
    ));
    const n32: u32 = @truncate(payload.len);
    for (0..4) |i| {
        const shift: u5 = @intCast(8 * i);
        s_member[off + i] = @truncate((crc >> shift) & k_t_byte_mask);
        s_member[off + 4 + i] = @truncate((n32 >> shift) & k_t_byte_mask);
    }
    return off + 8;
}

fn tgUnwrap(buf: []const u8, lim: ?*const fw_core.decomp.Limits, out_len: *usize) fw_core.err.ra8_err_t {
    var mem: unarch.Mem = .{ .base = buf.ptr, .len = buf.len };
    return ua.unarch_gzip_unwrap(
        ua.unarch_mem_read,
        &mem,
        @intCast(buf.len),
        &s_arena,
        s_arena.len,
        lim,
        out_len,
    );
}

fn assertHostileVariableHeaders(got: *usize) !void {
    var tiny: [16]u8 = @splat(0);
    tiny[0] = k_t_magic_b0;
    tiny[1] = k_t_magic_b1;
    tiny[2] = 8;
    tiny[3] = 0x08;
    @memset(tiny[k_tg_off_extra..][0..k_tg_len_unterm], 'n');
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), tgUnwrap(&tiny, null, got));

    const big = &s_member;
    @memset(big, 0);
    big[0] = k_t_magic_b0;
    big[1] = k_t_magic_b1;
    big[2] = 8;
    big[3] = 0x08;
    @memset(big[k_tg_off_extra..][0..k_tg_longname], 'n');
    big[k_t_hdr_fixed + k_tg_longname] = 0;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed),
        tgUnwrap(big[0 .. 10 + k_tg_longname + 1], null, got),
    );

    var fx: [16]u8 = @splat(0);
    fx[0] = k_t_magic_b0;
    fx[1] = k_t_magic_b1;
    fx[2] = 8;
    fx[3] = 0x04;
    fx[k_t_hdr_fixed] = k_t_byte_mask;
    fx[k_t_hdr_fixed_p1] = 0x00;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), tgUnwrap(&fx, null, got));
}

test "gzip: magic probe + argument guards" {
    const sig = [_]u8{ 0x1F, 0x8B };
    try testing.expect(!ua.unarch_gzip_magic(null, 2));
    try testing.expect(!ua.unarch_gzip_magic(&sig, 1));
    try testing.expect(ua.unarch_gzip_magic(&sig, 2));
    const bad1 = [_]u8{ 0x1E, 0x8B };
    try testing.expect(!ua.unarch_gzip_magic(&bad1, 2));
    const bad2 = [_]u8{ 0x1F, 0x8C };
    try testing.expect(!ua.unarch_gzip_magic(&bad2, 2));

    var got: usize = 1;
    var mem: unarch.Mem = .{ .base = &s_member, .len = 32 };
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_gzip_unwrap(null, &mem, 32, &s_arena, 8, null, &got),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_gzip_unwrap(ua.unarch_mem_read, &mem, 32, null, 8, null, &got),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_gzip_unwrap(ua.unarch_mem_read, &mem, 32, &s_arena, 8, null, null),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_gzip_unwrap(ua.unarch_mem_read, &mem, 0, &s_arena, 8, null, &got),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_gzip_unwrap(ua.unarch_mem_read, &mem, 32, &s_arena, 0, null, &got),
    );
    var bad = fw_core.decomp.defaultLimits();
    bad.max_iterations = 0;
    const len = try tgBuild(s_payload[0..16], 0);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_arg), tgUnwrap(s_member[0..len], &bad, &got));
}

test "gzip: honest members decode" {
    tgFill(s_payload[0..k_tg_payload]);
    var got: usize = 0;

    var len = try tgBuild(s_payload[0..k_tg_payload], 0);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), tgUnwrap(s_member[0..len], null, &got));
    try testing.expectEqual(k_tg_payload, got);
    try testing.expectEqualSlices(u8, s_payload[0..got], s_arena[0..got]);

    len = try tgBuild(s_payload[0..k_tg_payload], k_t_magic_b0);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), tgUnwrap(s_member[0..len], null, &got));
    try testing.expectEqual(k_tg_payload, got);
    try testing.expectEqualSlices(u8, s_payload[0..got], s_arena[0..got]);

    len = try tgBuild(s_payload[0..0], 0);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), tgUnwrap(s_member[0..len], null, &got));
    try testing.expectEqual(@as(usize, 0), got);
}

test "gzip: hostile headers rejected" {
    var got: usize = 1;
    const len = try tgBuild(s_payload[0..k_t_payload_small], 0x02);

    var save = s_member[0];
    s_member[0] = k_t_magic_wrong;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_supported), tgUnwrap(s_member[0..len], null, &got));
    try testing.expectEqual(@as(usize, 0), got);
    s_member[0] = save;

    save = s_member[2];
    s_member[2] = k_t_method_wrong;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_supported), tgUnwrap(s_member[0..len], null, &got));
    s_member[2] = save;

    save = s_member[3];
    s_member[3] |= 0x20;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_supported), tgUnwrap(s_member[0..len], null, &got));
    s_member[3] = save;

    s_member[k_t_hdr_fixed] ^= k_t_byte_mask;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_checksum_mismatch), tgUnwrap(s_member[0..len], null, &got));
    s_member[k_t_hdr_fixed] ^= k_t_byte_mask;

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), tgUnwrap(s_member[0..6], null, &got));
    try assertHostileVariableHeaders(&got);
}

test "gzip: hostile bodies + trailers rejected" {
    tgFill(s_payload[0..k_t_payload_mid]);
    var got: usize = 1;
    const len = try tgBuild(s_payload[0..k_t_payload_mid], 0);

    const save = s_member[10];
    s_member[k_t_hdr_fixed] = 0x06;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), tgUnwrap(s_member[0..len], null, &got));
    try testing.expectEqual(@as(usize, 0), got);
    s_member[k_t_hdr_fixed] = save;

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), tgUnwrap(s_member[0 .. len - 20], null, &got));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), tgUnwrap(s_member[0 .. len - 4], null, &got));

    s_member[len - 8] ^= k_t_byte_mask;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_checksum_mismatch), tgUnwrap(s_member[0..len], null, &got));
    s_member[len - 8] ^= k_t_byte_mask;

    s_member[len - 1] ^= k_t_byte_mask;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_checksum_mismatch), tgUnwrap(s_member[0..len], null, &got));
    s_member[len - 1] ^= k_t_byte_mask;

    s_member[len] = k_t_trailing_junk;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), tgUnwrap(s_member[0 .. len + 1], null, &got));

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), tgUnwrap(s_member[0..len], null, &got));
    try testing.expectEqual(@as(usize, 256), got);
}

test "gzip: policy bounds fire" {
    var got: usize = 1;

    @memset(s_payload[0..k_tg_zeros], 0);
    var len = try tgBuild(s_payload[0..k_tg_zeros], 0);
    var lim = fw_core.decomp.defaultLimits();
    lim.max_ratio = 2;
    lim.ratio_grace_bytes = 16;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_ratio), tgUnwrap(s_member[0..len], &lim, &got));
    try testing.expectEqual(@as(usize, 0), got);

    lim = fw_core.decomp.defaultLimits();
    lim.max_output_bytes = k_t_output_cap;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_output_cap), tgUnwrap(s_member[0..len], &lim, &got));

    tgFill(s_payload[0..k_tg_payload]);
    len = try tgBuild(s_payload[0..k_tg_payload], 0);
    lim = fw_core.decomp.defaultLimits();
    lim.max_iterations = 2;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_iterations), tgUnwrap(s_member[0..len], &lim, &got));

    var mem: unarch.Mem = .{ .base = &s_member, .len = len };
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_no_mem),
        ua.unarch_gzip_unwrap(ua.unarch_mem_read, &mem, @intCast(len), &s_arena, 1024, null, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);
}
