// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_dfu_program.c`.

const std = @import("std");
const c = @import("c");
const soc = @import("soc_ra8");
const dfu_boot = @import("ra8_dfu_boot");
const ra8_bundle = @import("ra8_bundle");
const ra8_upd_pl = @import("ra8_update_pipeline");

const k_dfu_pattern_stride: u8 = 7;
const k_dfu_image_bytes: usize = 64;
const k_dfu_flip_mask: u8 = 0xFF;

const k_test_img_len: u32 = 0x00000100;
const k_test_seq: u32 = 0x00000005;
const k_test_off_bad: u32 = 0x00000001;

fn fillPattern(buf: []u8) void {
    for (buf, 0..) |*byte, i| {
        byte.* = @truncate((i * k_dfu_pattern_stride) + 3);
    }
}

fn fakeMarkProgramReady() void {
    const mrcps: *volatile u8 = @ptrCast(soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)));
    mrcps.* = @intCast(soc.flash.k_ra8_mrcps_mask_abufemp);
}

test "ra8_dfu: slot addressing" {
    try std.testing.expectEqual(@as(usize, c.k_ra8_dfu_slot_a_base), c.ra8_dfu_slot_base(c.k_ra8_dfu_slot_a));
    try std.testing.expectEqual(@as(usize, c.k_ra8_dfu_slot_b_base), c.ra8_dfu_slot_base(c.k_ra8_dfu_slot_b));
    try std.testing.expectEqual(@as(usize, 0), c.ra8_dfu_slot_base(c.k_ra8_dfu_slot_none));
    try std.testing.expectEqual(c.k_ra8_dfu_slot_b, c.ra8_dfu_other_slot(c.k_ra8_dfu_slot_a));
    try std.testing.expectEqual(c.k_ra8_dfu_slot_a, c.ra8_dfu_other_slot(c.k_ra8_dfu_slot_b));
}

test "ra8_dfu: program round-trip + verify" {
    var img: [k_test_img_len]u8 = undefined;
    fillPattern(&img);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_prepare(c.k_ra8_dfu_slot_b));
    fakeMarkProgramReady();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_image(c.k_ra8_dfu_slot_b, 0, &img, k_test_img_len));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_b, k_test_img_len, k_test_seq),
    );

    try std.testing.expect(c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_verify(c.k_ra8_dfu_slot_b));

    const mut: [*]u8 = @ptrFromInt(c.k_ra8_dfu_slot_b_base);
    try std.testing.expectEqualSlices(u8, &img, mut[0..k_test_img_len]);

    var h = std.mem.zeroes(c.ra8_dfu_img_hdr_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_read_header(c.k_ra8_dfu_slot_b, &h));
    try std.testing.expectEqual(@as(u32, c.k_ra8_dfu_hdr_magic), h.magic);
    try std.testing.expectEqual(k_test_seq, h.seq);
    try std.testing.expectEqual(k_test_img_len, h.img_len);
    try std.testing.expectEqual(@as(u32, c.k_ra8_dfu_run_base), h.entry);

    var seq: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_slot_seq(c.k_ra8_dfu_slot_b, &seq));
    try std.testing.expectEqual(k_test_seq, seq);

    mut[0] ^= k_dfu_flip_mask;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_dfu_program_verify(c.k_ra8_dfu_slot_b));
    try std.testing.expect(!c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_b));
}

test "ra8_dfu: program guards (MC/DC)" {
    var buf: [k_dfu_image_bytes]u8 = undefined;
    fillPattern(&buf);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_prepare(c.k_ra8_dfu_slot_a));
    fakeMarkProgramReady();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, 0, &buf, c.k_ra8_dfu_page_size),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, 0, &buf, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, 0, &buf, c.k_ra8_dfu_page_size + 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, k_test_off_bad, &buf, c.k_ra8_dfu_page_size),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, 0, null, c.k_ra8_dfu_page_size),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_none, 0, &buf, c.k_ra8_dfu_page_size),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, c.k_ra8_dfu_img_max, &buf, c.k_ra8_dfu_page_size),
    );

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_a, 0, 1));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_a, c.k_ra8_dfu_img_max + c.k_ra8_dfu_page_size, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_a, c.k_ra8_dfu_page_size + 1, 1),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_none, 32, 1));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dfu_read_header(c.k_ra8_dfu_slot_a, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dfu_program_verify(c.k_ra8_dfu_slot_none));
}

test "ra8_dfu: internal_write_secure arg guard (MC/DC)" {
    var buf: [c.k_ra8_dfu_page_size]u8 = undefined;
    fillPattern(&buf);
    const addr: usize = c.k_ra8_dfu_slot_a_base;

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        dfu_boot.program.priv_dfu_write_secure(addr, null, c.k_ra8_dfu_page_size),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, dfu_boot.program.priv_dfu_write_secure(addr, &buf, 0));
}

test "ra8_dfu: slot_valid length-bound (MC/DC)" {
    const base: usize = c.k_ra8_dfu_slot_a_base;

    var img: [k_test_img_len]u8 = undefined;
    fillPattern(&img);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_prepare(c.k_ra8_dfu_slot_a));
    fakeMarkProgramReady();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, 0, &img, k_test_img_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_a, k_test_img_len, k_test_seq));
    try std.testing.expect(c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_a));

    var hdr = std.mem.zeroes(c.ra8_dfu_img_hdr_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_read_header(c.k_ra8_dfu_slot_a, &hdr));
    const hdr_dst: [*]u8 = @ptrFromInt(base + @as(usize, c.k_ra8_dfu_hdr_offset));

    var h0 = hdr;
    h0.img_len = 0;
    @memcpy(hdr_dst[0..@sizeOf(c.ra8_dfu_img_hdr_t)], std.mem.asBytes(&h0));
    try std.testing.expect(!c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_a));

    var hbig = hdr;
    hbig.img_len = c.k_ra8_dfu_img_max + c.k_ra8_dfu_page_size;
    @memcpy(hdr_dst[0..@sizeOf(c.ra8_dfu_img_hdr_t)], std.mem.asBytes(&hbig));
    try std.testing.expect(!c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_a));

    var hunal = hdr;
    hunal.img_len = c.k_ra8_dfu_page_size + 1;
    @memcpy(hdr_dst[0..@sizeOf(c.ra8_dfu_img_hdr_t)], std.mem.asBytes(&hunal));
    try std.testing.expect(!c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_a));
}

const TestDfuBundleCtx = struct {
    acc: u32 = 0,
    len: u32 = 0,
    reject_sig: bool = false,
    floor: u32 = 0,
    floor_commits: u32 = 0,
};

fn testDfuShaInit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const bctx: *TestDfuBundleCtx = @ptrCast(@alignCast(ctx.?));
    bctx.acc = 0x811C9DC5;
    bctx.len = 0;
    return c.k_ra8_ok;
}

fn testDfuShaUpdate(ctx: ?*anyopaque, data: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    const bctx: *TestDfuBundleCtx = @ptrCast(@alignCast(ctx.?));
    for (0..len) |i| {
        bctx.acc ^= data[i];
        bctx.acc *%= 0x01000193;
        bctx.len += 1;
    }
    return c.k_ra8_ok;
}

fn testDfuShaFinal(ctx: ?*anyopaque, out32: [*c]u8) callconv(.c) c.ra8_err_t {
    const bctx: *const TestDfuBundleCtx = @ptrCast(@alignCast(ctx.?));
    var i: u32 = 0;
    while (i < ra8_upd_pl.sha256_bytes) : (i += 1) {
        const shift: u5 = @intCast((i % 4) * 8);
        out32[i] = @truncate((bctx.acc >> shift) ^ (bctx.len + i));
    }
    return c.k_ra8_ok;
}

fn testDfuEcdsa(
    ctx: ?*anyopaque,
    pubkey: u32,
    digest32: [*c]const u8,
    sig: [*c]const u8,
    sig_len: u32,
) callconv(.c) c.ra8_err_t {
    const bctx: *const TestDfuBundleCtx = @ptrCast(@alignCast(ctx.?));
    _ = digest32;
    _ = sig;
    if (pubkey != 0xA8D2 or sig_len != ra8_bundle.sig_slot_bytes or bctx.reject_sig) {
        return c.k_ra8_err_validation_failed;
    }
    return c.k_ra8_ok;
}

fn testDfuReadFloor(ctx: ?*anyopaque, out_floor: [*c]u32) callconv(.c) c.ra8_err_t {
    const bctx: *const TestDfuBundleCtx = @ptrCast(@alignCast(ctx.?));
    out_floor[0] = bctx.floor;
    return c.k_ra8_ok;
}

fn testDfuCommitFloor(ctx: ?*anyopaque, new_floor: u32) callconv(.c) c.ra8_err_t {
    const bctx: *TestDfuBundleCtx = @ptrCast(@alignCast(ctx.?));
    if (new_floor > bctx.floor) {
        bctx.floor = new_floor;
    }
    bctx.floor_commits += 1;
    return c.k_ra8_ok;
}

test "ra8_dfu: RA8U bundle verify, unwrap, and deferred floor" {
    var payload: [k_test_img_len]u8 = undefined;
    fillPattern(&payload);

    const pay_off: u32 = ra8_bundle.header_bytes + ra8_bundle.desc_bytes + ra8_bundle.sig_slot_bytes;
    const total: u32 = pay_off + k_test_img_len;
    var container: [pay_off + k_test_img_len]u8 = @splat(0);

    var bctx: TestDfuBundleCtx = .{ .floor = 1 };
    const hdr: ra8_bundle.Header = .{
        .magic = ra8_bundle.magic,
        .format_version = ra8_bundle.format_version,
        .header_bytes = ra8_bundle.header_bytes,
        .bundle_version = 5,
        .image_count = 1,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = ra8_bundle.sig_slot_bytes,
        .reserved = 0,
    };
    var desc: ra8_bundle.ImageDesc = .{
        .sha256 = @splat(0),
        .target = @backingInt(ra8_bundle.Target.ra8_app),
        .format = @backingInt(ra8_bundle.PayloadFmt.rot1_img),
        .flags = 0,
        .image_version = 5,
        .compat_proto_ver = 1,
        .offset = pay_off,
        .size = k_test_img_len,
        .reserved0 = 0,
        .reserved1 = 0,
    };
    _ = testDfuShaInit(&bctx);
    _ = testDfuShaUpdate(&bctx, &payload, k_test_img_len);
    _ = testDfuShaFinal(&bctx, &desc.sha256);

    @memcpy(container[0..@sizeOf(ra8_bundle.Header)], std.mem.asBytes(&hdr));
    @memcpy(
        container[ra8_bundle.header_bytes..][0..@sizeOf(ra8_bundle.ImageDesc)],
        std.mem.asBytes(&desc),
    );
    @memset(
        container[ra8_bundle.header_bytes + ra8_bundle.desc_bytes ..][0..ra8_bundle.sig_slot_bytes],
        0x5A,
    );
    @memcpy(container[pay_off..][0..k_test_img_len], &payload);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_set_bundle_hooks(null, 0, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_prepare(c.k_ra8_dfu_slot_b));
    fakeMarkProgramReady();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_b, 0, &container, 64),
    );

    const crypto: c.ra8_dfu_bundle_crypto_t = .{
        .sha256_init = testDfuShaInit,
        .sha256_update = testDfuShaUpdate,
        .sha256_final = testDfuShaFinal,
        .ecdsa_verify = testDfuEcdsa,
        .ctx = &bctx,
    };
    const rb: c.ra8_dfu_bundle_rollback_t = .{
        .read_floor = testDfuReadFloor,
        .commit_floor = testDfuCommitFloor,
        .ctx = &bctx,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_set_bundle_hooks(&crypto, 0xA8D2, &rb));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_prepare(c.k_ra8_dfu_slot_b));
    fakeMarkProgramReady();
    var off: u32 = 0;
    while (off < total) {
        const rem = total - off;
        const step = if (rem >= 64) 64 else rem;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_dfu_program_image(c.k_ra8_dfu_slot_b, off, container[off..].ptr, step),
        );
        off += step;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_b, total, 9));
    try std.testing.expect(c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_verify(c.k_ra8_dfu_slot_b));

    const slot_b_bytes: [*]const u8 = @ptrFromInt(c.k_ra8_dfu_slot_b_base);
    try std.testing.expectEqualSlices(u8, &payload, slot_b_bytes[0..k_test_img_len]);
    try std.testing.expectEqual(@as(u32, 0), bctx.floor_commits);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_erase_all());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, 3, false, 9));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_confirm());
    try std.testing.expectEqual(@as(u32, 1), bctx.floor_commits);
    try std.testing.expectEqual(@as(u32, 5), bctx.floor);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_erase_all());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_set_bundle_hooks(null, 0, null));
}
