// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const rsip_off = ra8_regs.rsip.offsets;
const rsip_fld = ra8_regs.rsip.fields;

const t_hmac_block_len: usize = 64;
const t_hmac_ipad_byte: u8 = 0x36;
const t_hmac_opad_byte: u8 = 0x5C;
const t_key_short_len: usize = 20;
const t_key_long_len: usize = 131;
const t_key_short_byte: u8 = 0x0B;
const t_key_long_byte: u8 = 0xAA;

const ra8_rsip_test_trng_bytes: u32 = 32;
const ra8_rsip_test_msg_bytes: u32 = 8;
const ra8_rsip_test_invalid_len: u32 = 5;
const ra8_rsip_test_isr_garbage: u32 = 0x40000000;
const ra8_rsip_test_bist_polls: u32 = 3;
const ra8_rsip_test_kat_chunk: usize = 1000;
const ra8_rsip_test_kat_repeats: usize = 1000;

var test_isr_count: u32 = 0;
var test_isr_last: u32 = 0;

fn internalStubRsipCb(_: ?*anyopaque, isr: u32) callconv(.c) void {
    test_isr_count +%= 1;
    test_isr_last = isr;
}

fn internalPrep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
    test_isr_count = 0;
    test_isr_last = 0;
}

fn internalPrepRunning() !void {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
}

fn internalHmacRefPrepareKey(key: []const u8, prepared: *[t_hmac_block_len]u8) !void {
    var prep_ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    var prep_h: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&prep_ctx));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&prep_ctx, key.ptr, @intCast(key.len)));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_final(&prep_ctx, &prep_h));
    @memcpy(prepared[0..32], &prep_h);
}

fn internalHmacRefCompute(prepared: *const [t_hmac_block_len]u8, data: []const u8, expect: *[32]u8) !void {
    var ipad: [t_hmac_block_len]u8 = undefined;
    var opad: [t_hmac_block_len]u8 = undefined;
    for (0..t_hmac_block_len) |i| {
        ipad[i] = prepared[i] ^ t_hmac_ipad_byte;
        opad[i] = prepared[i] ^ t_hmac_opad_byte;
    }
    var inner: [32]u8 = @splat(0);
    var inner_ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&inner_ctx));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&inner_ctx, &ipad, 64));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&inner_ctx, data.ptr, @intCast(data.len)));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_final(&inner_ctx, &inner));

    var outer_ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&outer_ctx));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&outer_ctx, &opad, 64));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&outer_ctx, &inner, 32));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_final(&outer_ctx, expect));
}

test "rsip init happy" {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_mask_ctrl_enable), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_ctrl).*);
    var status: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_get_status(&status));
    try testing.expect((status & @as(u32, rsip_fld.ra8_rsip_mask_status_bistok)) == 0);
}

test "rsip init bist timeout" {
    internalPrep();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), mocks.ra8_fake_mmio_fail_wait(rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_status)));
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_init_failed), hal.abi.ra8_rsip_init(&cfg));
    mocks.ra8_fake_mmio_reset();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
}

test "rsip init bist late pass" {
    internalPrep();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), mocks.ra8_fake_mmio_satisfy_after(rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_status), ra8_rsip_test_bist_polls));
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_mask_ctrl_enable), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_ctrl).*);
}

test "rsip init skip bist" {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = false };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    var status: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_get_status(&status));
    try testing.expect((status & @as(u32, rsip_fld.ra8_rsip_mask_status_bistok)) == 0);
}

test "rsip init null cfg" {
    internalPrep();
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_init(null));
}

test "rsip deinit" {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_deinit());
    try testing.expectEqual(@as(u32, 0), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_ctrl).*);
}

test "rsip trng read fail-closed" {
    internalPrep();
    var buf: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), hal.abi.ra8_rsip_trng_read(&buf, ra8_rsip_test_trng_bytes));
    try testing.expectEqual(@as(u8, 0x00), buf[0]);
    try testing.expectEqual(@as(u8, 0x00), buf[31]);
}

test "rsip trng arg check" {
    internalPrep();
    var buf: [8]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_trng_read(null, ra8_rsip_test_trng_bytes));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_trng_read(&buf, 0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_trng_read(&buf, ra8_rsip_test_invalid_len));
}

test "rsip sha256 happy" {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    const msg = [8]u8{ 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h' };
    var digest: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256(&msg, ra8_rsip_test_msg_bytes, &digest));
    try testing.expectEqual(@as(u8, 0x9C), digest[0]);
    try testing.expectEqual(@as(u8, 0x56), digest[1]);
    try testing.expectEqual(@as(u8, 0xCC), digest[2]);
    try testing.expectEqual(@as(u8, 0x51), digest[3]);
    try testing.expectEqual(@as(u8, 0xAB), digest[31]);
}

test "rsip sha256 partial tail" {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = false };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    const msg = [5]u8{ 0x01, 0x02, 0x03, 0x04, 0x05 };
    var digest: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256(&msg, 5, &digest));
    try testing.expectEqual(@as(u8, 0x74), digest[0]);
    try testing.expectEqual(@as(u8, 0xF8), digest[1]);
    try testing.expectEqual(@as(u8, 0x1F), digest[2]);
    try testing.expectEqual(@as(u8, 0xE1), digest[3]);
    try testing.expectEqual(@as(u8, 0xD0), digest[31]);
}

test "rsip sha256 null" {
    internalPrep();
    var out: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256(null, 4, &out));
    const msg = [1]u8{0};
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256(&msg, 1, null));
}

test "rsip status clear" {
    internalPrep();
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_isr).* = @intCast(rsip_fld.ra8_rsip_mask_isr_done);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_clear_status(rsip_fld.ra8_rsip_mask_isr_done));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_clear_status(ra8_rsip_test_isr_garbage));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_clear_status(0));
    var status: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_get_status(null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_get_status(&status));
}

test "rsip attach dispatch" {
    internalPrep();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_attach_handler(internalStubRsipCb, @ptrFromInt(0xDEAD)));

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_isr).* = @intCast(rsip_fld.ra8_rsip_mask_isr_rnd);
    hal.abi.ra8_rsip_dispatch();
    try testing.expectEqual(@as(u32, 1), test_isr_count);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_mask_isr_rnd), test_isr_last);

    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_mask_isr_rnd), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_isr).*);
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_isr).* = 0;
    hal.abi.ra8_rsip_dispatch();
    try testing.expectEqual(@as(u32, 1), test_isr_count);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_attach_handler(null, null));
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_isr).* = @intCast(rsip_fld.ra8_rsip_mask_isr_done);
    hal.abi.ra8_rsip_dispatch();
    try testing.expectEqual(@as(u32, 1), test_isr_count);
}

test "rsip power transition" {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_enter_stop());
    try testing.expectEqual(@as(u32, 0), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_ctrl).*);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_exit_stop());
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_mask_ctrl_enable), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_ctrl).*);
}

test "rsip exit stop bist timeout" {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_enter_stop());
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), mocks.ra8_fake_mmio_fail_wait(rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_status)));
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_init_failed), hal.abi.ra8_rsip_exit_stop());
}

test "rsip sha256 incremental empty" {
    try internalPrepRunning();
    var ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    var digest: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&ctx));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_final(&ctx, &digest));
    try testing.expectEqual(@as(u8, 0xE3), digest[0]);
    try testing.expectEqual(@as(u8, 0xB0), digest[1]);
    try testing.expectEqual(@as(u8, 0xC4), digest[2]);
    try testing.expectEqual(@as(u8, 0x42), digest[3]);
    try testing.expectEqual(@as(u8, 0x55), digest[31]);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_state), hal.abi.ra8_rsip_sha256_final(&ctx, &digest));
}

test "rsip sha256 incremental abc split" {
    try internalPrepRunning();
    var ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    var digest: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&ctx));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&ctx, "ab", 2));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&ctx, "c", 1));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_final(&ctx, &digest));
    try testing.expectEqual(@as(u8, 0xBA), digest[0]);
    try testing.expectEqual(@as(u8, 0x78), digest[1]);
    try testing.expectEqual(@as(u8, 0x16), digest[2]);
    try testing.expectEqual(@as(u8, 0xBF), digest[3]);
    try testing.expectEqual(@as(u8, 0xAD), digest[31]);
}

test "rsip sha256 incremental million-a" {
    try internalPrepRunning();
    const local_expected = [32]u8{
        0xCD, 0xC7, 0x6E, 0x5C, 0x99, 0x14, 0xFB, 0x92, 0x81, 0xA1, 0xC7, 0xE2, 0x84, 0xD7, 0x3E, 0x67,
        0xF1, 0x80, 0x9A, 0x48, 0xA4, 0x97, 0x20, 0x0E, 0x04, 0x6D, 0x39, 0xCC, 0xC7, 0x11, 0x2C, 0xD0,
    };
    const input: [ra8_rsip_test_kat_chunk]u8 = @splat('a');
    var ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    var digest: [local_expected.len]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&ctx));
    for (0..ra8_rsip_test_kat_repeats) |_| {
        try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&ctx, &input, input.len));
    }
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_final(&ctx, &digest));
    try testing.expectEqualSlices(u8, &local_expected, &digest);
}

test "rsip sha256 incremental arg check" {
    try internalPrepRunning();
    var ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    var digest: [32]u8 = @splat(0);
    const data: [4]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256_init(null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256_update(null, &data, 4));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256_final(null, &digest));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256_final(&ctx, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_state), hal.abi.ra8_rsip_sha256_update(&ctx, &data, 4));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&ctx));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256_update(&ctx, null, 4));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&ctx, null, 0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_final(&ctx, &digest));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&ctx));
    ctx.total_bytes = std.math.maxInt(u64);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), hal.abi.ra8_rsip_sha256_update(&ctx, &data, 1));
    try testing.expectEqual(std.math.maxInt(u64), ctx.total_bytes);
}

test "rsip hmac sha256 incremental rfc4231 case 1" {
    try internalPrepRunning();
    const key: [t_key_short_len]u8 = @splat(t_key_short_byte);
    const data = [8]u8{ 'H', 'i', ' ', 'T', 'h', 'e', 'r', 'e' };
    var ctx: hal.rsip.HmacSha256Ctx = std.mem.zeroInit(hal.rsip.HmacSha256Ctx, .{});
    var mac: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_init(&ctx, &key, key.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_update(&ctx, &data, data.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_final(&ctx, &mac));
    try testing.expectEqual(@as(u8, 0xB0), mac[0]);
    try testing.expectEqual(@as(u8, 0x34), mac[1]);
    try testing.expectEqual(@as(u8, 0x4C), mac[2]);
    try testing.expectEqual(@as(u8, 0x61), mac[3]);
    try testing.expectEqual(@as(u8, 0xF7), mac[31]);
}

test "rsip hmac sha256 incremental oversized key" {
    try internalPrepRunning();
    const key: [t_key_long_len]u8 = @splat(t_key_long_byte);
    const data = [4]u8{ 'T', 'e', 's', 't' };

    var prepared: [t_hmac_block_len]u8 = @splat(0);
    try internalHmacRefPrepareKey(&key, &prepared);
    var expect: [32]u8 = @splat(0);
    try internalHmacRefCompute(&prepared, &data, &expect);

    var ctx: hal.rsip.HmacSha256Ctx = std.mem.zeroInit(hal.rsip.HmacSha256Ctx, .{});
    var mac: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_init(&ctx, &key, key.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_update(&ctx, &data, data.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_final(&ctx, &mac));
    try testing.expectEqualSlices(u8, &expect, &mac);
}

test "rsip hmac sha256 incremental arg check" {
    try internalPrepRunning();
    var ctx: hal.rsip.HmacSha256Ctx = std.mem.zeroInit(hal.rsip.HmacSha256Ctx, .{});
    const key: [16]u8 = @splat(0);
    const data: [4]u8 = @splat(0);
    var mac: [32]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_sha256_init(null, &key, 16));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_sha256_init(&ctx, null, 16));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_init(&ctx, null, 0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_final(&ctx, &mac));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_sha256_update(null, &data, 4));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_sha256_final(null, &mac));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_sha256_final(&ctx, null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_state), hal.abi.ra8_rsip_hmac_sha256_update(&ctx, &data, 4));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_state), hal.abi.ra8_rsip_hmac_sha256_final(&ctx, &mac));
}

test "rsip sha256 abc known-answer" {
    try internalPrepRunning();
    const msg = [3]u8{ 'a', 'b', 'c' };
    var d: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256(&msg, 3, &d));
    try testing.expectEqual(@as(u8, 0xBA), d[0]);
    try testing.expectEqual(@as(u8, 0x78), d[1]);
    try testing.expectEqual(@as(u8, 0x16), d[2]);
    try testing.expectEqual(@as(u8, 0xBF), d[3]);
    try testing.expectEqual(@as(u8, 0xAD), d[31]);
}

test "rsip sha256_update MC/DC: data==null && len!=0" {
    try internalPrepRunning();
    var ctx: hal.rsip.Sha256Ctx = std.mem.zeroInit(hal.rsip.Sha256Ctx, .{});
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_init(&ctx));
    const buf: [8]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&ctx, &buf, 8));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_sha256_update(&ctx, null, 0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_sha256_update(&ctx, null, 8));
}

test "rsip hmac_sha256_init MC/DC: key==null && key_len!=0" {
    try internalPrepRunning();
    var ctx: hal.rsip.HmacSha256Ctx = std.mem.zeroInit(hal.rsip.HmacSha256Ctx, .{});
    const key = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_init(&ctx, &key, 4));
    var ctx2: hal.rsip.HmacSha256Ctx = std.mem.zeroInit(hal.rsip.HmacSha256Ctx, .{});
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_init(&ctx2, null, 0));
    var ctx3: hal.rsip.HmacSha256Ctx = std.mem.zeroInit(hal.rsip.HmacSha256Ctx, .{});
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_sha256_init(&ctx3, null, 4));
}

test "rsip backend selection" {
    internalPrep();
    try testing.expectEqual(@as(u8, 1), hal.abi.ra8_rsip_get_backend(1));
    try testing.expectEqual(@as(u8, 0), hal.abi.ra8_rsip_get_backend(0));
    try testing.expectEqual(@as(u8, @as(u8, 0)), hal.abi.ra8_rsip_get_backend(@as(u8, 2)));
    try testing.expectEqual(@as(u8, @as(u8, 0)), hal.abi.ra8_rsip_get_backend(@as(u8, 3)));

    try testing.expectEqualStrings("software", std.mem.sliceTo(hal.abi.ra8_rsip_backend_name(@as(u8, 1)), 0));
    try testing.expectEqualStrings("hardware", std.mem.sliceTo(hal.abi.ra8_rsip_backend_name(@as(u8, 2)), 0));
    try testing.expectEqualStrings("unsupported", std.mem.sliceTo(hal.abi.ra8_rsip_backend_name(@as(u8, 0)), 0));
}
