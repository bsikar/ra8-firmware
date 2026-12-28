//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_dmac driver (Direct Memory Access Controller).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const dmac_ctx_token_small: i32 = 7;
const dmac_ctx_token_wide: i32 = 0xABCD;

const ra8_dmac_test_src: u32 = 0x22000100;
const ra8_dmac_test_dst: u32 = 0x22000200;
const ra8_dmac_test_count: u16 = 0x0040;
const ra8_dmac_test_enable: u8 = 0x01;
const ra8_dmac_test_poll_limit: u32 = 64;

const ra8_dmac_test_channel_valid: u8 = 0;
const ra8_dmac_test_channel_last: u8 = 7;
const ra8_dmac_test_channel_bad: u8 = 8;

var dmac_full_count: u32 = 0;
var dmac_half_count: u32 = 0;
var dmac_last_ctx: ?*anyopaque = null;

fn stubDmacFullCb(ctx: ?*anyopaque) callconv(.c) void {
    dmac_full_count += 1;
    dmac_last_ctx = ctx;
}

fn stubDmacHalfCb(ctx: ?*anyopaque) callconv(.c) void {
    dmac_half_count += 1;
    dmac_last_ctx = ctx;
}

fn prepDmacExt() void {
    mocks.ra8_fake_mmap_reset();
    dmac_full_count = 0;
    dmac_half_count = 0;
    dmac_last_ctx = null;
    _ = hal.direct.ra8_dmac_attach_callback(ra8_dmac_test_channel_valid, null, null);
    _ = hal.direct.ra8_dmac_attach_half_complete_handler(ra8_dmac_test_channel_valid, null, null);
}

test "dmac start null cfg" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_dmac_start(ra8_dmac_test_channel_valid, null));
}

test "dmac start bad channel" {
    mocks.ra8_fake_mmap_reset();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_dmac_start(ra8_dmac_test_channel_bad, &cfg));
}

test "dmac start happy both inc" {
    mocks.ra8_fake_mmap_reset();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_start(ra8_dmac_test_channel_valid, &cfg));

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(ra8_dmac_test_src, reg.?.*.DMSAR);
    try std.testing.expectEqual(ra8_dmac_test_dst, reg.?.*.DMDAR);
    try std.testing.expectEqual(@as(u32, ra8_dmac_test_count), reg.?.*.DMCRA);
    try std.testing.expectEqual(ra8_dmac_test_enable, reg.?.*.DMCNT);
}

test "dmac start no src inc" {
    mocks.ra8_fake_mmap_reset();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_byte,
        .src_inc = false,
        .dst_inc = true,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_start(ra8_dmac_test_channel_valid, &cfg));
}

test "dmac start no dst inc" {
    mocks.ra8_fake_mmap_reset();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_half,
        .src_inc = true,
        .dst_inc = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_start(ra8_dmac_test_channel_valid, &cfg));
}

test "dmac start neither inc" {
    mocks.ra8_fake_mmap_reset();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_byte,
        .src_inc = false,
        .dst_inc = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_start(ra8_dmac_test_channel_last, &cfg));
}

test "dmac stop happy" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_stop(ra8_dmac_test_channel_valid));

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u8, 0), reg.?.*.DMCNT);
}

test "dmac stop bad channel" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_dmac_stop(ra8_dmac_test_channel_bad));
}

test "dmac start_repeat sets MD=01b" {
    prepDmacExt();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
        .repeat_area = ht.ra8_dmac_repeat_area_dest,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_start_repeat(ra8_dmac_test_channel_valid, &cfg));

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    const md: u16 = (reg.?.*.DMTMD & soc.dmac.ra8_dmtmd_md_mask) >> @intCast(soc.dmac.ra8_dmtmd_md_pos);
    try std.testing.expectEqual(soc.dmac.ra8_dmtmd_md_repeat, md);
}

test "dmac start_repeat null cfg" {
    prepDmacExt();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_dmac_start_repeat(ra8_dmac_test_channel_valid, null));
}

test "dmac start_block sets MD=10b and DMCRB" {
    prepDmacExt();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
        .block_count = 4,
        .repeat_area = ht.ra8_dmac_repeat_area_src,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_start_block(ra8_dmac_test_channel_valid, &cfg));

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    const md: u16 = (reg.?.*.DMTMD & soc.dmac.ra8_dmtmd_md_mask) >> @intCast(soc.dmac.ra8_dmtmd_md_pos);
    try std.testing.expectEqual(soc.dmac.ra8_dmtmd_md_block, md);
    try std.testing.expectEqual(@as(u32, 4 | (4 << 16)), reg.?.*.DMCRB);
}

test "dmac start_block rejects block_count=0" {
    prepDmacExt();
    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_word,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_dmac_start_block(ra8_dmac_test_channel_valid, &cfg));
}

test "dmac set_address_mode writes SM/DM" {
    prepDmacExt();

    const cfg: hal.dmac.Config = .{
        .src = ra8_dmac_test_src,
        .dst = ra8_dmac_test_dst,
        .count = ra8_dmac_test_count,
        .width = ht.ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_start(ra8_dmac_test_channel_valid, &cfg));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_dmac_set_address_mode(ra8_dmac_test_channel_valid, ht.ra8_dmac_addr_decrement, ht.ra8_dmac_addr_offset),
    );

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    const sm: u16 = (reg.?.*.DMAMD & soc.dmac.ra8_dmamd_sm_mask) >> @intCast(soc.dmac.ra8_dmamd_sm_pos);
    const dm: u16 = (reg.?.*.DMAMD & soc.dmac.ra8_dmamd_dm_mask) >> @intCast(soc.dmac.ra8_dmamd_dm_pos);
    try std.testing.expectEqual(@as(u16, ht.ra8_dmac_addr_decrement), sm);
    try std.testing.expectEqual(@as(u16, ht.ra8_dmac_addr_offset), dm);
}

test "dmac set_address_mode rejects invalid args" {
    prepDmacExt();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_dmac_set_address_mode(ra8_dmac_test_channel_valid, 0x77, ht.ra8_dmac_addr_fixed),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_dmac_set_address_mode(ra8_dmac_test_channel_bad, ht.ra8_dmac_addr_fixed, ht.ra8_dmac_addr_fixed),
    );
}

test "dmac half-complete handler dispatches" {
    prepDmacExt();
    var sentinel: i32 = dmac_ctx_token_small;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_dmac_attach_half_complete_handler(ra8_dmac_test_channel_valid, stubDmacHalfCb, &sentinel),
    );
    hal.direct.ra8_dmac_dispatch_half(ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u32, 1), dmac_half_count);
    try std.testing.expect(dmac_last_ctx == @as(?*anyopaque, @ptrCast(&sentinel)));

    hal.direct.ra8_dmac_dispatch_half(ra8_dmac_test_channel_bad);
    try std.testing.expectEqual(@as(u32, 1), dmac_half_count);

    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_dmac_attach_half_complete_handler(ra8_dmac_test_channel_bad, stubDmacHalfCb, null),
    );
}

test "dmac per-channel callback dispatches" {
    prepDmacExt();
    var sentinel: i32 = dmac_ctx_token_wide;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_dmac_attach_callback(ra8_dmac_test_channel_valid, stubDmacFullCb, &sentinel),
    );
    hal.direct.ra8_dmac_dispatch(ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u32, 1), dmac_full_count);
    try std.testing.expect(dmac_last_ctx == @as(?*anyopaque, @ptrCast(&sentinel)));

    hal.direct.ra8_dmac_dispatch(ra8_dmac_test_channel_bad);
    try std.testing.expectEqual(@as(u32, 1), dmac_full_count);

    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_dmac_attach_callback(ra8_dmac_test_channel_bad, stubDmacFullCb, null),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_attach_callback(ra8_dmac_test_channel_valid, null, null));
    hal.direct.ra8_dmac_dispatch(ra8_dmac_test_channel_valid);
    try std.testing.expectEqual(@as(u32, 1), dmac_full_count);
}

test "dmac set_address_mode MC/DC: src>dec || dest>dec" {
    prepDmacExt();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_dmac_set_address_mode(ra8_dmac_test_channel_valid, ht.ra8_dmac_addr_fixed, ht.ra8_dmac_addr_fixed),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_dmac_set_address_mode(ra8_dmac_test_channel_valid, 99, ht.ra8_dmac_addr_fixed),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_dmac_set_address_mode(ra8_dmac_test_channel_valid, ht.ra8_dmac_addr_fixed, 99),
    );
}

test "dmac MC/DC: mode_disables_dts OR" {
    try std.testing.expect(!hal.helpers.dmac.modeDisablesDts(
        ht.ra8_dmac_mode_normal,
        ht.ra8_dmac_mode_repeat_block,
        ht.ra8_dmac_mode_repeat,
    ));
    try std.testing.expect(hal.helpers.dmac.modeDisablesDts(
        ht.ra8_dmac_mode_normal,
        ht.ra8_dmac_mode_repeat_block,
        ht.ra8_dmac_mode_normal,
    ));
    try std.testing.expect(hal.helpers.dmac.modeDisablesDts(
        ht.ra8_dmac_mode_normal,
        ht.ra8_dmac_mode_repeat_block,
        ht.ra8_dmac_mode_repeat_block,
    ));
}

test "dmac MC/DC: dmint_extra_irq AND" {
    try std.testing.expect(!hal.helpers.dmac.dmintExtraIrq(
        false,
        ht.ra8_dmac_mode_repeat_block,
        ht.ra8_dmac_mode_normal,
    ));
    try std.testing.expect(hal.helpers.dmac.dmintExtraIrq(
        true,
        ht.ra8_dmac_mode_repeat_block,
        ht.ra8_dmac_mode_normal,
    ));
    try std.testing.expect(!hal.helpers.dmac.dmintExtraIrq(
        true,
        ht.ra8_dmac_mode_repeat_block,
        ht.ra8_dmac_mode_repeat_block,
    ));
}

test "dmac software_trigger sets DMREQ.SWREQ" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_software_trigger(ra8_dmac_test_channel_valid));

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expect((reg.?.*.DMREQ & soc.dmac.ra8_dmreq_swreq_mask) != 0);

    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_dmac_software_trigger(ra8_dmac_test_channel_bad));
}

test "dmac is_active mirrors DMSTS.ACT" {
    mocks.ra8_fake_mmap_reset();

    var active: bool = true;

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_dmac_is_active(ra8_dmac_test_channel_valid, null));
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_dmac_is_active(ra8_dmac_test_channel_bad, &active));

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);

    reg.?.*.DMSTS = 0;
    active = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_is_active(ra8_dmac_test_channel_valid, &active));
    try std.testing.expect(!active);

    reg.?.*.DMSTS = soc.dmac.ra8_dmsts_act_mask;
    active = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_is_active(ra8_dmac_test_channel_valid, &active));
    try std.testing.expect(active);
}

test "dmac wait_idle polls DMSTS.ACT" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.dmac.ra8_dmac(ra8_dmac_test_channel_valid);
    try std.testing.expect(reg != null);

    reg.?.*.DMSTS = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dmac_wait_idle(ra8_dmac_test_channel_valid, ra8_dmac_test_poll_limit));

    reg.?.*.DMSTS = soc.dmac.ra8_dmsts_act_mask;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_dmac_wait_idle(ra8_dmac_test_channel_valid, ra8_dmac_test_poll_limit));

    reg.?.*.DMSTS = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_dmac_wait_idle(ra8_dmac_test_channel_valid, 0));

    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_dmac_wait_idle(ra8_dmac_test_channel_bad, ra8_dmac_test_poll_limit));
}
