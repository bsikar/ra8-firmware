// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_cnecc_isr.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ra8_cnecc_test_inst_first: u8 = 0;
const k_ra8_cnecc_test_inst_last: u8 = 1;
const k_ra8_cnecc_test_inst_bad: u8 = 2;
const k_ra8_cnecc_test_inst_huge: u8 = 200;
const k_ra8_cnecc_test_addr_a: u16 = 0x123;
const k_ra8_cnecc_test_addr_b: u16 = 0x2AB;
const k_ra8_cnecc_test_prio: u8 = 5;
const k_ra8_cnecc_test_prio_bad: u8 = 200;

const k_ra8_cnecc_test_subst_a: u32 = 0xDEADBEEF;
const k_ra8_cnecc_test_subst_b: u32 = 0x55AA55AA;

var s_cb_count: u32 = 0;
var s_cb_last_instance: u8 = 0;
var s_cb_last_is_2bit: bool = false;
var s_cb_last_addr: u16 = 0;
var s_cb_last_ctx: ?*anyopaque = null;

fn stubCneccCb(ctx: ?*anyopaque, instance: u8, is_2bit: bool, err_addr: u16) callconv(.c) void {
    s_cb_count += 1;
    s_cb_last_instance = instance;
    s_cb_last_is_2bit = is_2bit;
    s_cb_last_addr = err_addr;
    s_cb_last_ctx = ctx;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_isr_init();
    s_cb_count = 0;
    s_cb_last_instance = 0;
    s_cb_last_is_2bit = false;
    s_cb_last_addr = 0;
    s_cb_last_ctx = null;
}

fn makeDefaultCfg() hal.cnecc.Config {
    return .{
        .instances = .{
            .{ .correct_1bit = true, .irq_1bit = true, .irq_2bit = true, .enable = true },
            .{ .correct_1bit = true, .irq_1bit = true, .irq_2bit = true, .enable = true },
        },
    };
}

test "cnecc clear_status writes clear mask" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    const reg = soc.cnecc.ra8_cnecc(k_ra8_cnecc_test_inst_first);
    try std.testing.expect(reg != null);
    reg.?.EC710CTL = soc.cnecc.k_ra8_cnecc_mask_ecer2f | soc.cnecc.k_ra8_cnecc_mask_ecdedf0;
    reg.?.EC710EAD0 = k_ra8_cnecc_test_addr_a;

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_clear_status(k_ra8_cnecc_test_inst_first));
    try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_clear_all, reg.?.EC710CTL);
}

test "cnecc clear_status bad instance" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_clear_status(k_ra8_cnecc_test_inst_bad));
}

test "cnecc attach null handler" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_attach_handler(null, null));
}

test "cnecc dispatch drops bad instance" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_handler(stubCneccCb, null));
    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_test_inst_bad, false, 0);
    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_test_inst_huge, true, 0);
    hal.cnecc.ra8_cnecc_dispatch_overflow(k_ra8_cnecc_test_inst_huge);
    try std.testing.expectEqual(@as(u32, 0), s_cb_count);
}

test "cnecc dispatch invokes callback" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));
    const expected_ctx: ?*anyopaque = @ptrFromInt(0xC0FFEE);
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_handler(stubCneccCb, expected_ctx));

    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_test_inst_first, false, k_ra8_cnecc_test_addr_a);
    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_test_inst_first, true, k_ra8_cnecc_test_addr_b);
    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_test_inst_last, true, k_ra8_cnecc_test_addr_b);

    try std.testing.expectEqual(@as(u32, 3), s_cb_count);
    try std.testing.expectEqual(k_ra8_cnecc_test_inst_last, s_cb_last_instance);
    try std.testing.expect(s_cb_last_is_2bit);
    try std.testing.expectEqual(k_ra8_cnecc_test_addr_b, s_cb_last_addr);
    try std.testing.expectEqual(expected_ctx, s_cb_last_ctx);

    var s0 = std.mem.zeroes(hal.cnecc.Status);
    var s1 = std.mem.zeroes(hal.cnecc.Status);
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_status(k_ra8_cnecc_test_inst_first, &s0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_status(k_ra8_cnecc_test_inst_last, &s1));
    try std.testing.expectEqual(@as(u32, 1), s0.one_bit_count);
    try std.testing.expectEqual(@as(u32, 1), s0.two_bit_count);
    try std.testing.expectEqual(@as(u32, 0), s1.one_bit_count);
    try std.testing.expectEqual(@as(u32, 1), s1.two_bit_count);
}

test "cnecc inject_fault writes HUM 42.3.2 sequence" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_inject_fault(k_ra8_cnecc_test_inst_first, null));
    const req: hal.cnecc.Inject = .{
        .substitute = k_ra8_cnecc_test_subst_a,
        .one_bit_flip = true,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_inject_fault(k_ra8_cnecc_test_inst_huge, &req));

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_inject_fault(k_ra8_cnecc_test_inst_first, &req));
    const reg = soc.cnecc.ra8_cnecc(k_ra8_cnecc_test_inst_first);
    try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_test_subst, reg.?.EC710TMC);
    try std.testing.expectEqual(k_ra8_cnecc_test_subst_a, reg.?.EC710TED);

    const other = soc.cnecc.ra8_cnecc(k_ra8_cnecc_test_inst_last).?;
    try std.testing.expectEqual(@as(u32, 0), other.*.EC710TED);

    const req2: hal.cnecc.Inject = .{
        .substitute = k_ra8_cnecc_test_subst_b,
        .one_bit_flip = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_inject_fault(k_ra8_cnecc_test_inst_last, &req2));
    try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_test_subst, other.*.EC710TMC);
    try std.testing.expectEqual(k_ra8_cnecc_test_subst_b, other.*.EC710TED);
}

test "cnecc test_mode_disable + test_mode_active" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_test_mode_disable(k_ra8_cnecc_test_inst_huge));
    var active: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_test_mode_active(k_ra8_cnecc_test_inst_first, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_test_mode_active(k_ra8_cnecc_test_inst_huge, &active));

    const req: hal.cnecc.Inject = .{
        .substitute = k_ra8_cnecc_test_subst_a,
        .one_bit_flip = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_inject_fault(k_ra8_cnecc_test_inst_first, &req));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_test_mode_active(k_ra8_cnecc_test_inst_first, &active));
    try std.testing.expect(active);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_test_mode_disable(k_ra8_cnecc_test_inst_first));
    const reg = soc.cnecc.ra8_cnecc(k_ra8_cnecc_test_inst_first);
    try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_test_disable, reg.?.EC710TMC);
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_test_mode_active(k_ra8_cnecc_test_inst_first, &active));
    try std.testing.expect(!active);
}

test "cnecc attach_isr bad priority" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_attach_isr(k_ra8_cnecc_test_prio_bad));
}

test "cnecc attach_isr routes CAN0/CAN1 MRAM_ERI" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_handler(stubCneccCb, null));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_isr(k_ra8_cnecc_test_prio));

    var s0: u16 = c.k_ra8_isr_slot_none;
    var s1: u16 = c.k_ra8_isr_slot_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_lookup_slot(soc.elc.k_ra8_elc_event_can0_mram_eri, &s0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_lookup_slot(soc.elc.k_ra8_elc_event_can1_mram_eri, &s1));
    try std.testing.expect(s0 != c.k_ra8_isr_slot_none);
    try std.testing.expect(s1 != c.k_ra8_isr_slot_none);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_detach_isr());
    var s0_after: u16 = c.k_ra8_isr_slot_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_lookup_slot(soc.elc.k_ra8_elc_event_can0_mram_eri, &s0_after));
    try std.testing.expectEqual(c.k_ra8_isr_slot_none, s0_after);
}

test "cnecc isr_handler dispatches faults and clears flags" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_handler(stubCneccCb, null));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_isr(k_ra8_cnecc_test_prio));

    const reg = soc.cnecc.ra8_cnecc(k_ra8_cnecc_test_inst_last);
    reg.?.EC710CTL = soc.cnecc.k_ra8_cnecc_mask_ecer2f | soc.cnecc.k_ra8_cnecc_mask_ecdedf0 |
        soc.cnecc.k_ra8_cnecc_mask_ecovff | soc.cnecc.k_ra8_cnecc_mask_ecervf;
    reg.?.EC710EAD0 = k_ra8_cnecc_test_addr_b;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_irq_fire(soc.elc.k_ra8_elc_event_can1_mram_eri));

    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(k_ra8_cnecc_test_inst_last, s_cb_last_instance);
    try std.testing.expect(s_cb_last_is_2bit);
    try std.testing.expectEqual(k_ra8_cnecc_test_addr_b, s_cb_last_addr);
    try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_clear_all, reg.?.EC710CTL);

    const reg0 = soc.cnecc.ra8_cnecc(k_ra8_cnecc_test_inst_first).?;
    reg0.*.EC710CTL = soc.cnecc.k_ra8_cnecc_mask_ecer1f | soc.cnecc.k_ra8_cnecc_mask_ecsedf0 |
        soc.cnecc.k_ra8_cnecc_mask_ecervf;
    reg0.*.EC710EAD0 = k_ra8_cnecc_test_addr_a;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_irq_fire(soc.elc.k_ra8_elc_event_can0_mram_eri));
    try std.testing.expectEqual(@as(u32, 2), s_cb_count);
    try std.testing.expectEqual(k_ra8_cnecc_test_inst_first, s_cb_last_instance);
    try std.testing.expect(!s_cb_last_is_2bit);

    var c0 = std.mem.zeroes(hal.cnecc.Counters);
    var c1 = std.mem.zeroes(hal.cnecc.Counters);
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_counters(k_ra8_cnecc_test_inst_first, &c0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_counters(k_ra8_cnecc_test_inst_last, &c1));
    try std.testing.expectEqual(@as(u32, 1), c0.one_bit_count);
    try std.testing.expectEqual(@as(u32, 0), c0.two_bit_count);
    try std.testing.expectEqual(@as(u32, 1), c1.two_bit_count);
    try std.testing.expectEqual(@as(u32, 1), c1.overflow_count);
}

test "cnecc enter_standby clears, exit_standby restores" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    const reg0 = soc.cnecc.ra8_cnecc(k_ra8_cnecc_test_inst_first).?;
    reg0.*.EC710CTL = reg0.*.EC710CTL | soc.cnecc.k_ra8_cnecc_mask_ecer1f;

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_enter_standby());
    try std.testing.expectEqual(@as(u32, 0), reg0.*.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_exit_standby());
    try std.testing.expect((reg0.*.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf) != 0);
}

test "cnecc exit_standby without init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_deinit());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.cnecc.ra8_cnecc_exit_standby());
}

test "cnecc deinit clears judgment" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_deinit());

    var i: u8 = k_ra8_cnecc_test_inst_first;
    while (i <= k_ra8_cnecc_test_inst_last) : (i += 1) {
        const reg = soc.cnecc.ra8_cnecc(i);
        try std.testing.expect(reg != null);
        try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf);
        try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_test_disable, reg.?.EC710TMC);
    }
}

test "cnecc open arms both instances with defaults" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_open());
    var i: u8 = k_ra8_cnecc_test_inst_first;
    while (i <= k_ra8_cnecc_test_inst_last) : (i += 1) {
        const reg = soc.cnecc.ra8_cnecc(i);
        try std.testing.expect(reg != null);
        try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf) != 0);
    }
}

test "cnecc compute returns deterministic CRC" {
    prep();
    const buf_a = [_]u32{ 0xDEADBEEF, 0xCAFEBABE, 0x12345678, 0x9ABCDEF0 };
    var ecc_a: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_compute(@truncate(@intFromPtr(&buf_a)), @sizeOf(@TypeOf(buf_a)), &ecc_a),
    );
    var ecc_b: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_compute(@truncate(@intFromPtr(&buf_a)), @sizeOf(@TypeOf(buf_a)), &ecc_b),
    );
    try std.testing.expectEqual(ecc_a, ecc_b);
}

test "cnecc compute rejects null out_ecc" {
    prep();
    const buf = [_]u32{0};
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.cnecc.ra8_cnecc_compute(@truncate(@intFromPtr(&buf)), @sizeOf(@TypeOf(buf)), null),
    );
}

test "cnecc compute rejects misaligned addr" {
    prep();
    var ecc: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_compute(0x1001, 16, &ecc));
}

test "cnecc compute rejects len < 4" {
    prep();
    const buf: u32 = 0;
    var ecc: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.cnecc.ra8_cnecc_compute(@truncate(@intFromPtr(&buf)), 2, &ecc),
    );
}

test "cnecc compute rejects zero addr" {
    prep();
    var ecc: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_compute(0, 16, &ecc));
}

test "cnecc verify accepts matching ecc" {
    prep();
    const buf = [_]u32{ 0x11223344, 0x55667788 };
    var ecc: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_compute(@truncate(@intFromPtr(&buf)), @sizeOf(@TypeOf(buf)), &ecc),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_verify(@truncate(@intFromPtr(&buf)), @sizeOf(@TypeOf(buf)), ecc),
    );
}

test "cnecc verify rejects mismatching ecc" {
    prep();
    const buf = [_]u32{ 0x11223344, 0x55667788 };
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        hal.cnecc.ra8_cnecc_verify(@truncate(@intFromPtr(&buf)), @sizeOf(@TypeOf(buf)), 0xBADBAD),
    );
}
