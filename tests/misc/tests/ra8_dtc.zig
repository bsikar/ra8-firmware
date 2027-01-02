// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_dtc`.

const std = @import("std");
const err_mod = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const dtc_regs_bytes: usize = 0x30;

const dtc_probe_sts_c: u16 = 0xBEAD;
const dtc_probe_sts_b: u16 = 0xBEEF;
const dtc_probe_sts_a: u16 = 0xCAFE;

const ra8_dtc_test_vector_addr: usize = 0x22000400;
const ra8_dtc_test_vector_addr2: usize = 0x22000800;

comptime {
    if (@sizeOf(soc.dtc.RDtcRegs) != dtc_regs_bytes) {
        @compileError("RDtcRegs must be 48 bytes (FSP R_DTC_Type)");
    }
    if (@sizeOf(soc.dtc.RDtcXferInfo) != 16) {
        @compileError("RDtcXferInfo must be 16 bytes (HUM 18.2)");
    }
}

var dtc_cb_count: u32 = 0;
var dtc_cb_last_mask: u16 = 0;

fn stubDtcCb(ctx: ?*anyopaque, mask: u16) void {
    _ = ctx;
    dtc_cb_count += 1;
    dtc_cb_last_mask = mask;
}

const dtc_bad_block_units: u16 = 257;
const dtc_slot_past_end: u16 = 96;
const dtc_max_block_units: u16 = 255;
const dtc_block_units: u16 = 4;
const dtc_normal_units: u16 = 7;
const dtc_block_count: u16 = 2;
const dtc_block_count_b: u16 = 3;
const dtc_unwritten_cra: u16 = 0xA5A5;
const dtc_free_slot: u16 = 5;

const dtc_mr_block_word_inc: u32 = 0xA8000000;
const dtc_mr_normal_byte_dst_inc: u32 = 0x00080000;
const dtc_mr_normal_half_both_inc: u32 = 0x18080000;

var dtc_src_buf: [4]u32 = @splat(0);
var dtc_dst_buf: [4]u32 = @splat(0);
var dtc_vectors: hal.dtc.VectorTable = .{ .entry = @splat(0) };

fn dtcRegs() *volatile soc.dtc.RDtcRegs {
    return @ptrCast(soc.dtc.ra8_dtc());
}

fn baseCfg() hal.dtc.Cfg {
    return .{
        .src = &dtc_src_buf,
        .dst = &dtc_dst_buf,
        .src_mode = hal.dtc.addr_inc,
        .dst_mode = hal.dtc.addr_inc,
        .unit = hal.dtc.unit_word,
        .mode = hal.dtc.mode_normal,
        .unit_count = dtc_normal_units,
        .block_count = 0,
    };
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    dtc_cb_count = 0;
    dtc_cb_last_mask = 0;
}

test "dtc init null vector" {
    prep();
    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_init(null));
}

test "dtc init happy" {
    prep();

    const vec: ?*anyopaque = @ptrFromInt(ra8_dtc_test_vector_addr);
    const err = hal.dtc.ra8_dtc_init(vec);
    try std.testing.expectEqual(err_mod.ok, err);

    const reg = dtcRegs();
    try std.testing.expectEqual(@as(u8, 0), reg.DTCCR);
    try std.testing.expectEqual(@as(u8, 0), reg.DTCST);
    try std.testing.expectEqual(@as(u32, ra8_dtc_test_vector_addr), reg.DTCVBR);
}

test "dtc enable then disable" {
    prep();

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_enable());
    const reg = dtcRegs();
    try std.testing.expectEqual(@as(u8, soc.dtc.ra8_dtcst_dtcst_msk), reg.DTCST);

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_disable());
    try std.testing.expectEqual(@as(u8, 0), reg.DTCST);
}

test "dtc deinit" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_init(@ptrFromInt(ra8_dtc_test_vector_addr)));
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_deinit());
    const reg = dtcRegs();
    try std.testing.expectEqual(@as(u32, 0), reg.DTCVBR);
}

test "dtc reconfigure" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_init(@ptrFromInt(ra8_dtc_test_vector_addr)));
    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_reconfigure(null));

    try std.testing.expectEqual(
        err_mod.ok,
        hal.dtc.ra8_dtc_reconfigure(@ptrFromInt(ra8_dtc_test_vector_addr2)),
    );
    const reg = dtcRegs();
    try std.testing.expectEqual(@as(u32, ra8_dtc_test_vector_addr2), reg.DTCVBR);
    try std.testing.expectEqual(@as(u8, 0), reg.DTCST);
    try std.testing.expectEqual(@as(u8, soc.dtc.ra8_dtccr_rrs_enable), reg.DTCCR);
}

test "dtc status read + clear" {
    prep();

    const reg = dtcRegs();
    reg.DTCSTS = dtc_probe_sts_c;
    var mask: u16 = 0;
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_get_status(&mask));
    try std.testing.expectEqual(@as(u16, 0xBEAD), mask);

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_clear_status(0x00FF));
    try std.testing.expectEqual(@as(u16, 0xBEAD & ~@as(u16, 0x00FF)), reg.DTCSTS);

    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_get_status(null));
}

test "dtc attach + dispatch" {
    prep();

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_attach_handler(stubDtcCb, @ptrFromInt(0xD0)));
    const reg = dtcRegs();
    reg.DTCSTS = dtc_probe_sts_a;
    hal.dtc.ra8_dtc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), dtc_cb_count);
    try std.testing.expectEqual(@as(u16, 0xCAFE), dtc_cb_last_mask);

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_attach_handler(null, null));
    reg.DTCSTS = dtc_probe_sts_b;
    hal.dtc.ra8_dtc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), dtc_cb_count);
}

test "dtc power transition" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_init(@ptrFromInt(ra8_dtc_test_vector_addr)));
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_enter_stop());
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_exit_stop());
}

test "dtc describe guards" {
    prep();

    var ti: hal.dtc.TiSlot = .{ .ti = .{} };
    const cfg = baseCfg();

    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_describe(null, &ti));
    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_describe(&cfg, null));

    var no_src = baseCfg();
    no_src.src = null;
    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_describe(&no_src, &ti));

    var no_dst = baseCfg();
    no_dst.dst = null;
    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_describe(&no_dst, &ti));

    var bad_mode = baseCfg();
    bad_mode.mode = @as(u8, 0x1);
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&bad_mode, &ti));

    var bad_unit = baseCfg();
    bad_unit.unit = @as(u8, 0x3);
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&bad_unit, &ti));

    var bad_src = baseCfg();
    bad_src.src_mode = @as(u8, 0x1);
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&bad_src, &ti));

    var bad_dst = baseCfg();
    bad_dst.dst_mode = @as(u8, 0x3);
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&bad_dst, &ti));
}

test "dtc describe counts" {
    prep();

    var ti: hal.dtc.TiSlot = .{ .ti = .{} };

    const normal = baseCfg();
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_describe(&normal, &ti));
    try std.testing.expectEqual(dtc_normal_units, ti.ti.CRA);
    try std.testing.expectEqual(@as(u16, 0), ti.ti.CRB);

    var block = baseCfg();
    block.mode = hal.dtc.mode_block;
    block.unit_count = dtc_block_units;
    block.block_count = dtc_block_count;
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_describe(&block, &ti));
    try std.testing.expectEqual(@as(u16, 0x0404), ti.ti.CRA);
    try std.testing.expectEqual(dtc_block_count, ti.ti.CRB);

    block.unit_count = dtc_max_block_units;
    block.block_count = 1;
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_describe(&block, &ti));
    try std.testing.expectEqual(@as(u16, 0xFFFF), ti.ti.CRA);

    block.unit_count = @intCast(hal.dtc.block_units_max);
    block.block_count = dtc_block_count_b;
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_describe(&block, &ti));
    try std.testing.expectEqual(@as(u16, 0x0000), ti.ti.CRA);
    try std.testing.expectEqual(dtc_block_count_b, ti.ti.CRB);

    ti.ti.CRA = dtc_unwritten_cra;

    var zero_units = baseCfg();
    zero_units.unit_count = 0;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&zero_units, &ti));

    var normal_with_blocks = baseCfg();
    normal_with_blocks.block_count = 1;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&normal_with_blocks, &ti));

    var block_zero_size = baseCfg();
    block_zero_size.mode = hal.dtc.mode_block;
    block_zero_size.unit_count = 0;
    block_zero_size.block_count = 1;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&block_zero_size, &ti));

    var block_too_big = baseCfg();
    block_too_big.mode = hal.dtc.mode_block;
    block_too_big.unit_count = dtc_bad_block_units;
    block_too_big.block_count = 1;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&block_too_big, &ti));

    var block_zero_count = baseCfg();
    block_zero_count.mode = hal.dtc.mode_block;
    block_zero_count.unit_count = dtc_block_units;
    block_zero_count.block_count = 0;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_describe(&block_zero_count, &ti));

    try std.testing.expectEqual(dtc_unwritten_cra, ti.ti.CRA);
}

test "dtc describe MR encoding" {
    prep();

    var ti: hal.dtc.TiSlot = .{ .ti = .{} };

    var block = baseCfg();
    block.mode = hal.dtc.mode_block;
    block.unit = hal.dtc.unit_word;
    block.src_mode = hal.dtc.addr_inc;
    block.dst_mode = hal.dtc.addr_fixed;
    block.unit_count = dtc_block_units;
    block.block_count = dtc_block_count;
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_describe(&block, &ti));
    try std.testing.expectEqual(dtc_mr_block_word_inc, ti.ti.MR);

    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&dtc_src_buf))), ti.ti.SAR);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&dtc_dst_buf))), ti.ti.DAR);

    var dst_inc = baseCfg();
    dst_inc.unit = hal.dtc.unit_byte;
    dst_inc.src_mode = hal.dtc.addr_fixed;
    dst_inc.dst_mode = hal.dtc.addr_inc;
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_describe(&dst_inc, &ti));
    try std.testing.expectEqual(dtc_mr_normal_byte_dst_inc, ti.ti.MR);

    var both_inc = baseCfg();
    both_inc.unit = hal.dtc.unit_half;
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_describe(&both_inc, &ti));
    try std.testing.expectEqual(dtc_mr_normal_half_both_inc, ti.ti.MR);
}

test "dtc bind_activation guards" {
    prep();
    _ = hal.dtc.ra8_dtc_deinit();

    var ti: hal.dtc.TiSlot = .{ .ti = .{} };
    const cfg = baseCfg();

    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_bind_activation(0, null, &ti));
    try std.testing.expectEqual(err_mod.null_ptr, hal.dtc.ra8_dtc_bind_activation(0, &cfg, null));

    try std.testing.expectEqual(err_mod.invalid_state, hal.dtc.ra8_dtc_bind_activation(0, &cfg, &ti));

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc_init(&dtc_vectors.entry));
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_isr_init());

    try std.testing.expectEqual(
        err_mod.invalid_arg,
        hal.dtc.ra8_dtc_bind_activation(dtc_slot_past_end, &cfg, &ti),
    );

    var bad = baseCfg();
    bad.unit_count = 0;
    try std.testing.expectEqual(
        err_mod.invalid_arg,
        hal.dtc.ra8_dtc_bind_activation(dtc_free_slot, &bad, &ti),
    );
    try std.testing.expectEqual(@as(u32, 0), dtc_vectors.entry[dtc_free_slot]);

    try std.testing.expectEqual(
        err_mod.not_found,
        hal.dtc.ra8_dtc_bind_activation(dtc_free_slot, &cfg, &ti),
    );
    try std.testing.expectEqual(
        @as(u32, @truncate(@intFromPtr(&ti.ti))),
        dtc_vectors.entry[dtc_free_slot],
    );
}

test "CPU1 DTC1 targets 0x4000_AC80 and MSTPA23 independently of DTC0" {
    prep();

    const reg0 = soc.dtc.ra8_dtc();
    const reg1 = soc.dtc.ra8_dtc1();
    try std.testing.expectEqual(@as(usize, 0x4000_AC00), @intFromPtr(reg0));
    try std.testing.expectEqual(@as(usize, 0x4000_AC80), @intFromPtr(reg1));
    try std.testing.expectEqual(@as(?usize, 0x4000_AC80), hal.dtc.baseAddrFor(1));
    try std.testing.expectEqual(@as(?u16, soc.mstp.ra8_mstp_dmac1_dtc1), hal.dtc.mstpIdFor(1));

    var dtc1_vectors: hal.dtc.VectorTable = .{ .entry = @splat(0) };
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc1_init(&dtc1_vectors.entry));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&dtc1_vectors.entry))), reg1.DTCVBR);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&dtc1_vectors.entry))), reg1.DTCVBR_SEC);
    try std.testing.expectEqual(@as(u32, 0), reg0.DTCVBR);

    var ti: hal.dtc.TiSlot = .{ .ti = .{} };
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_isr_init());
    const cfg = baseCfg();
    try std.testing.expectEqual(err_mod.not_found, hal.dtc.ra8_dtc1_bind_activation(dtc_free_slot, &cfg, &ti));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&ti.ti))), dtc1_vectors.entry[dtc_free_slot]);

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc1_enable());
    try std.testing.expectEqual(@as(u8, soc.dtc.ra8_dtcst_dtcst_msk), reg1.DTCST);
    try std.testing.expectEqual(@as(u8, 0), reg0.DTCST);

    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc1_attach_handler(stubDtcCb, null));
    reg1.DTCSTS = dtc_probe_sts_a;
    hal.dtc.ra8_dtc1_dispatch();
    try std.testing.expectEqual(@as(u32, 1), dtc_cb_count);
    try std.testing.expectEqual(dtc_probe_sts_a, dtc_cb_last_mask);
    try std.testing.expectEqual(@as(u16, 0), reg1.DTCSTS);

    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_unit_init(2, &dtc1_vectors.entry));
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_unit_enable(2));
    try std.testing.expectEqual(err_mod.invalid_arg, hal.dtc.ra8_dtc_unit_disable(2));
    try std.testing.expectEqual(err_mod.ok, hal.dtc.ra8_dtc1_deinit());
    try std.testing.expectEqual(@as(u32, 0), reg1.DTCVBR_SEC);
}
