//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_dmac driver (Direct Memory Access Controller).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_dmac_ctx_token_small: i32 = 7;
const k_dmac_ctx_token_wide: i32 = 0xABCD;

const k_ra8_dmac_test_src: u32 = 0x22000100;
const k_ra8_dmac_test_dst: u32 = 0x22000200;
const k_ra8_dmac_test_count: u16 = 0x0040;
const k_ra8_dmac_test_enable: u8 = 0x01;
const k_ra8_dmac_test_poll_limit: u32 = 64;

const k_ra8_dmac_test_channel_valid: u8 = 0;
const k_ra8_dmac_test_channel_last: u8 = 7;
const k_ra8_dmac_test_channel_bad: u8 = 8;

var s_dmac_full_count: u32 = 0;
var s_dmac_half_count: u32 = 0;
var s_dmac_last_ctx: ?*anyopaque = null;

fn internalStubDmacFullCb(ctx: ?*anyopaque) callconv(.c) void {
    s_dmac_full_count += 1;
    s_dmac_last_ctx = ctx;
}

fn internalStubDmacHalfCb(ctx: ?*anyopaque) callconv(.c) void {
    s_dmac_half_count += 1;
    s_dmac_last_ctx = ctx;
}

fn internalPrepDmacExt() void {
    c.ra8_fake_mmap_reset();
    s_dmac_full_count = 0;
    s_dmac_half_count = 0;
    s_dmac_last_ctx = null;
    _ = c.ra8_dmac_attach_callback(k_ra8_dmac_test_channel_valid, null, null);
    _ = c.ra8_dmac_attach_half_complete_handler(k_ra8_dmac_test_channel_valid, null, null);
}

test "dmac start null cfg" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dmac_start(k_ra8_dmac_test_channel_valid, null));
}

test "dmac start bad channel" {
    c.ra8_fake_mmap_reset();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_dmac_start(k_ra8_dmac_test_channel_bad, &cfg));
}

test "dmac start happy both inc" {
    c.ra8_fake_mmap_reset();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start(k_ra8_dmac_test_channel_valid, &cfg));

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(k_ra8_dmac_test_src, reg.?.*.DMSAR);
    try std.testing.expectEqual(k_ra8_dmac_test_dst, reg.?.*.DMDAR);
    try std.testing.expectEqual(@as(u32, k_ra8_dmac_test_count), reg.?.*.DMCRA);
    try std.testing.expectEqual(k_ra8_dmac_test_enable, reg.?.*.DMCNT);
}

test "dmac start no src inc" {
    c.ra8_fake_mmap_reset();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_byte,
        .src_inc = false,
        .dst_inc = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start(k_ra8_dmac_test_channel_valid, &cfg));
}

test "dmac start no dst inc" {
    c.ra8_fake_mmap_reset();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_half,
        .src_inc = true,
        .dst_inc = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start(k_ra8_dmac_test_channel_valid, &cfg));
}

test "dmac start neither inc" {
    c.ra8_fake_mmap_reset();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_byte,
        .src_inc = false,
        .dst_inc = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start(k_ra8_dmac_test_channel_last, &cfg));
}

test "dmac stop happy" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_stop(k_ra8_dmac_test_channel_valid));

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u8, 0), reg.?.*.DMCNT);
}

test "dmac stop bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_dmac_stop(k_ra8_dmac_test_channel_bad));
}

test "dmac start_repeat sets MD=01b" {
    internalPrepDmacExt();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
        .repeat_area = c.k_ra8_dmac_repeat_area_dest,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start_repeat(k_ra8_dmac_test_channel_valid, &cfg));

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    const md: u16 = (reg.?.*.DMTMD & c.k_ra8_dmtmd_md_mask) >> @intCast(c.k_ra8_dmtmd_md_pos);
    try std.testing.expectEqual(c.k_ra8_dmtmd_md_repeat, md);
}

test "dmac start_repeat null cfg" {
    internalPrepDmacExt();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dmac_start_repeat(k_ra8_dmac_test_channel_valid, null));
}

test "dmac start_block sets MD=10b and DMCRB" {
    internalPrepDmacExt();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
        .block_count = 4,
        .repeat_area = c.k_ra8_dmac_repeat_area_src,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start_block(k_ra8_dmac_test_channel_valid, &cfg));

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    const md: u16 = (reg.?.*.DMTMD & c.k_ra8_dmtmd_md_mask) >> @intCast(c.k_ra8_dmtmd_md_pos);
    try std.testing.expectEqual(c.k_ra8_dmtmd_md_block, md);
    try std.testing.expectEqual(@as(u32, 4 | (4 << 16)), reg.?.*.DMCRB);
}

test "dmac start_block rejects block_count=0" {
    internalPrepDmacExt();
    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_word,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dmac_start_block(k_ra8_dmac_test_channel_valid, &cfg));
}

test "dmac set_address_mode writes SM/DM" {
    internalPrepDmacExt();

    const cfg: c.ra8_dmac_config_t = .{
        .src = k_ra8_dmac_test_src,
        .dst = k_ra8_dmac_test_dst,
        .count = k_ra8_dmac_test_count,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start(k_ra8_dmac_test_channel_valid, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dmac_set_address_mode(k_ra8_dmac_test_channel_valid, c.k_ra8_dmac_addr_decrement, c.k_ra8_dmac_addr_offset),
    );

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    const sm: u16 = (reg.?.*.DMAMD & c.k_ra8_dmamd_sm_mask) >> @intCast(c.k_ra8_dmamd_sm_pos);
    const dm: u16 = (reg.?.*.DMAMD & c.k_ra8_dmamd_dm_mask) >> @intCast(c.k_ra8_dmamd_dm_pos);
    try std.testing.expectEqual(@as(u16, c.k_ra8_dmac_addr_decrement), sm);
    try std.testing.expectEqual(@as(u16, c.k_ra8_dmac_addr_offset), dm);
}

test "dmac set_address_mode rejects invalid args" {
    internalPrepDmacExt();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dmac_set_address_mode(k_ra8_dmac_test_channel_valid, 0x77, c.k_ra8_dmac_addr_fixed),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_dmac_set_address_mode(k_ra8_dmac_test_channel_bad, c.k_ra8_dmac_addr_fixed, c.k_ra8_dmac_addr_fixed),
    );
}

test "dmac half-complete handler dispatches" {
    internalPrepDmacExt();
    var sentinel: i32 = k_dmac_ctx_token_small;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dmac_attach_half_complete_handler(k_ra8_dmac_test_channel_valid, internalStubDmacHalfCb, &sentinel),
    );
    c.ra8_dmac_dispatch_half(k_ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u32, 1), s_dmac_half_count);
    try std.testing.expect(s_dmac_last_ctx == @as(?*anyopaque, @ptrCast(&sentinel)));

    c.ra8_dmac_dispatch_half(k_ra8_dmac_test_channel_bad);
    try std.testing.expectEqual(@as(u32, 1), s_dmac_half_count);

    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_dmac_attach_half_complete_handler(k_ra8_dmac_test_channel_bad, internalStubDmacHalfCb, null),
    );
}

test "dmac per-channel callback dispatches" {
    internalPrepDmacExt();
    var sentinel: i32 = k_dmac_ctx_token_wide;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dmac_attach_callback(k_ra8_dmac_test_channel_valid, internalStubDmacFullCb, &sentinel),
    );
    c.ra8_dmac_dispatch(k_ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u32, 1), s_dmac_full_count);
    try std.testing.expect(s_dmac_last_ctx == @as(?*anyopaque, @ptrCast(&sentinel)));

    c.ra8_dmac_dispatch(k_ra8_dmac_test_channel_bad);
    try std.testing.expectEqual(@as(u32, 1), s_dmac_full_count);

    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_dmac_attach_callback(k_ra8_dmac_test_channel_bad, internalStubDmacFullCb, null),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_attach_callback(k_ra8_dmac_test_channel_valid, null, null));
    c.ra8_dmac_dispatch(k_ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u32, 1), s_dmac_full_count);
}

test "dmac set_address_mode MC/DC: src>dec || dest>dec" {
    internalPrepDmacExt();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dmac_set_address_mode(k_ra8_dmac_test_channel_valid, c.k_ra8_dmac_addr_fixed, c.k_ra8_dmac_addr_fixed),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dmac_set_address_mode(k_ra8_dmac_test_channel_valid, 99, c.k_ra8_dmac_addr_fixed),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dmac_set_address_mode(k_ra8_dmac_test_channel_valid, c.k_ra8_dmac_addr_fixed, 99),
    );
}

test "dmac MC/DC: mode_disables_dts OR" {
    try std.testing.expect(!c.priv_ra8_dmac_internal_mode_disables_dts(
        c.k_ra8_dmac_mode_normal,
        c.k_ra8_dmac_mode_repeat_block,
        c.k_ra8_dmac_mode_repeat,
    ));
    try std.testing.expect(c.priv_ra8_dmac_internal_mode_disables_dts(
        c.k_ra8_dmac_mode_normal,
        c.k_ra8_dmac_mode_repeat_block,
        c.k_ra8_dmac_mode_normal,
    ));
    try std.testing.expect(c.priv_ra8_dmac_internal_mode_disables_dts(
        c.k_ra8_dmac_mode_normal,
        c.k_ra8_dmac_mode_repeat_block,
        c.k_ra8_dmac_mode_repeat_block,
    ));
}

test "dmac MC/DC: dmint_extra_irq AND" {
    try std.testing.expect(!c.priv_ra8_dmac_internal_dmint_extra_irq(
        false,
        c.k_ra8_dmac_mode_repeat_block,
        c.k_ra8_dmac_mode_normal,
    ));
    try std.testing.expect(c.priv_ra8_dmac_internal_dmint_extra_irq(
        true,
        c.k_ra8_dmac_mode_repeat_block,
        c.k_ra8_dmac_mode_normal,
    ));
    try std.testing.expect(!c.priv_ra8_dmac_internal_dmint_extra_irq(
        true,
        c.k_ra8_dmac_mode_repeat_block,
        c.k_ra8_dmac_mode_repeat_block,
    ));
}

test "dmac software_trigger sets DMREQ.SWREQ" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_software_trigger(k_ra8_dmac_test_channel_valid));

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expect((reg.?.*.DMREQ & c.k_ra8_dmreq_swreq_mask) != 0);

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_dmac_software_trigger(k_ra8_dmac_test_channel_bad));
}

test "dmac is_active mirrors DMSTS.ACT" {
    c.ra8_fake_mmap_reset();

    var active: bool = true;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dmac_is_active(k_ra8_dmac_test_channel_valid, null));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_dmac_is_active(k_ra8_dmac_test_channel_bad, &active));

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);

    reg.?.*.DMSTS = 0;
    active = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_is_active(k_ra8_dmac_test_channel_valid, &active));
    try std.testing.expect(!active);

    reg.?.*.DMSTS = c.k_ra8_dmsts_act_mask;
    active = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_is_active(k_ra8_dmac_test_channel_valid, &active));
    try std.testing.expect(active);
}

test "dmac wait_idle polls DMSTS.ACT" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_dmac(k_ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);

    reg.?.*.DMSTS = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_wait_idle(k_ra8_dmac_test_channel_valid, k_ra8_dmac_test_poll_limit));

    reg.?.*.DMSTS = c.k_ra8_dmsts_act_mask;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_dmac_wait_idle(k_ra8_dmac_test_channel_valid, k_ra8_dmac_test_poll_limit));

    reg.?.*.DMSTS = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_dmac_wait_idle(k_ra8_dmac_test_channel_valid, 0));

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_dmac_wait_idle(k_ra8_dmac_test_channel_bad, k_ra8_dmac_test_poll_limit));
}
