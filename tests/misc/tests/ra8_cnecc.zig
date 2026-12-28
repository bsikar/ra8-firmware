// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_cnecc`.

const std = @import("std");
const c = @import("misc_part1_api");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const cnecc_counter_seed: u32 = 9;
const cnecc_addr_high_bits: u32 = 0xFFFFFC00;

const ra8_cnecc_test_inst_first: u8 = 0;
const ra8_cnecc_test_inst_last: u8 = 1;
const ra8_cnecc_test_inst_bad: u8 = 2;
const ra8_cnecc_test_inst_huge: u8 = 200;
const ra8_cnecc_test_addr_a: u16 = 0x123;
const ra8_cnecc_test_addr_b: u16 = 0x2AB;
const ra8_cnecc_test_addr_over: u16 = 0x500;

var cb_count: u32 = 0;
var cb_last_instance: u8 = 0;
var cb_last_is_2bit: bool = false;
var cb_last_addr: u16 = 0;
var cb_last_ctx: ?*anyopaque = null;

fn zeroCneccStatus() hal.cnecc.Status {
    return .{
        .raw_ctl = 0,
        .raw_tmc = 0,
        .reserved0 = 0,
        .one_bit_count = 0,
        .two_bit_count = 0,
        .overflow_count = 0,
        .last_addr = 0,
        .err_present = false,
        .err_1bit = false,
        .err_2bit = false,
        .overflow = false,
        .addr_is_1bit = false,
        .addr_is_2bit = false,
        .judgment_active = false,
        .correct_enabled = false,
        .irq1_enabled = false,
        .irq2_enabled = false,
        .test_mode = false,
        .reserved1 = false,
    };
}

fn stubCneccCb(ctx: ?*anyopaque, instance: u8, is_2bit: bool, err_addr: u16) callconv(.c) void {
    cb_count += 1;
    cb_last_instance = instance;
    cb_last_is_2bit = is_2bit;
    cb_last_addr = err_addr;
    cb_last_ctx = ctx;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_isr_init();
    cb_count = 0;
    cb_last_instance = 0;
    cb_last_is_2bit = false;
    cb_last_addr = 0;
    cb_last_ctx = null;
}

fn makeDefaultCfg() hal.cnecc.Config {
    return .{
        .instances = .{
            .{ .correct_1bit = true, .irq_1bit = true, .irq_2bit = true, .enable = true },
            .{ .correct_1bit = true, .irq_1bit = true, .irq_2bit = true, .enable = true },
        },
    };
}

test "cnecc init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_init(null));
}

test "cnecc init propagates MSTP timeout" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.cnecc.ra8_cnecc_init(&cfg));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));
}

test "cnecc init happy" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    var i: u8 = ra8_cnecc_test_inst_first;
    while (i <= ra8_cnecc_test_inst_last) : (i += 1) {
        const reg = soc.cnecc.ra8_cnecc(i);
        try std.testing.expect(reg != null);
        try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf) != 0);
        try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1edic) != 0);
        try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec2edic) != 0);
        try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1ecp);
        try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_emca_unlock, reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_emca);
        try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_test_disable, reg.?.EC710TMC);
    }
}

test "cnecc init no correction, no irqs" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.instances[0].correct_1bit = false;
    cfg.instances[0].irq_1bit = false;
    cfg.instances[0].irq_2bit = false;
    cfg.instances[1].correct_1bit = false;
    cfg.instances[1].irq_1bit = false;
    cfg.instances[1].irq_2bit = false;

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    const reg = soc.cnecc.ra8_cnecc(ra8_cnecc_test_inst_first);
    try std.testing.expect(reg != null);
    try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1ecp) != 0);
    try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1edic);
    try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec2edic);
    try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf) != 0);
}

test "cnecc init with judgment disabled" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.instances[0].enable = false;
    cfg.instances[1].enable = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    var i: u8 = ra8_cnecc_test_inst_first;
    while (i <= ra8_cnecc_test_inst_last) : (i += 1) {
        const reg = soc.cnecc.ra8_cnecc(i);
        try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf);
    }
}

test "cnecc enable/disable instance bounds" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_enable_instance(ra8_cnecc_test_inst_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_disable_instance(ra8_cnecc_test_inst_huge));
}

test "cnecc enable/disable per-instance toggles ECERVF" {
    prep();
    var cfg = makeDefaultCfg();
    cfg.instances[0].enable = false;
    cfg.instances[1].enable = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_enable_instance(ra8_cnecc_test_inst_first));
    const r0 = soc.cnecc.ra8_cnecc(ra8_cnecc_test_inst_first).?;
    const r1 = soc.cnecc.ra8_cnecc(ra8_cnecc_test_inst_last).?;
    try std.testing.expect((r0.*.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf) != 0);
    try std.testing.expectEqual(@as(u32, 0), r1.*.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf);
    try std.testing.expectEqual(soc.cnecc.k_ra8_cnecc_mask_emca_unlock, r0.*.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_emca);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_disable_instance(ra8_cnecc_test_inst_first));
    try std.testing.expectEqual(@as(u32, 0), r0.*.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf);
}

test "cnecc set_irq_enables" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.cnecc.ra8_cnecc_set_irq_enables(ra8_cnecc_test_inst_bad, true, true),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_set_irq_enables(ra8_cnecc_test_inst_first, false, true),
    );
    const reg = soc.cnecc.ra8_cnecc(ra8_cnecc_test_inst_first);
    try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1edic);
    try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec2edic) != 0);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_set_irq_enables(ra8_cnecc_test_inst_first, true, false),
    );
    try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1edic) != 0);
    try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec2edic);
    try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf) != 0);
}

test "cnecc set_correction_permission" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.cnecc.ra8_cnecc_set_correction_permission(ra8_cnecc_test_inst_bad, true),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_set_correction_permission(ra8_cnecc_test_inst_last, false),
    );
    const reg = soc.cnecc.ra8_cnecc(ra8_cnecc_test_inst_last);
    try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1ecp) != 0);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.cnecc.ra8_cnecc_set_correction_permission(ra8_cnecc_test_inst_last, true),
    );
    try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1ecp);
}

test "cnecc get_status null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_get_status(ra8_cnecc_test_inst_first, null));
}

test "cnecc get_status bad instance" {
    prep();
    var s = zeroCneccStatus();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_get_status(ra8_cnecc_test_inst_bad, &s));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_get_status(ra8_cnecc_test_inst_huge, &s));
}

test "cnecc get_status decodes flags" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    const reg = soc.cnecc.ra8_cnecc(ra8_cnecc_test_inst_first);
    try std.testing.expect(reg != null);
    reg.?.EC710CTL = soc.cnecc.k_ra8_cnecc_mask_ecer1f | soc.cnecc.k_ra8_cnecc_mask_ecsedf0 |
        soc.cnecc.k_ra8_cnecc_mask_ecervf | soc.cnecc.k_ra8_cnecc_mask_ec1edic |
        soc.cnecc.k_ra8_cnecc_mask_ecemf;
    reg.?.EC710EAD0 = ra8_cnecc_test_addr_a;

    var s = zeroCneccStatus();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_status(ra8_cnecc_test_inst_first, &s));
    try std.testing.expect(s.err_present);
    try std.testing.expect(s.err_1bit);
    try std.testing.expect(!s.err_2bit);
    try std.testing.expect(!s.overflow);
    try std.testing.expect(s.addr_is_1bit);
    try std.testing.expect(!s.addr_is_2bit);
    try std.testing.expect(s.judgment_active);
    try std.testing.expect(s.correct_enabled);
    try std.testing.expect(s.irq1_enabled);
    try std.testing.expect(!s.irq2_enabled);
    try std.testing.expect(!s.test_mode);
    try std.testing.expectEqual(ra8_cnecc_test_addr_a, s.last_addr);

    reg.?.EC710CTL = soc.cnecc.k_ra8_cnecc_mask_ecer2f | soc.cnecc.k_ra8_cnecc_mask_ecdedf0 |
        soc.cnecc.k_ra8_cnecc_mask_ecovff | soc.cnecc.k_ra8_cnecc_mask_ecervf |
        soc.cnecc.k_ra8_cnecc_mask_ec1ecp | soc.cnecc.k_ra8_cnecc_mask_ec2edic;
    reg.?.EC710EAD0 = ra8_cnecc_test_addr_b;

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_status(ra8_cnecc_test_inst_first, &s));
    try std.testing.expect(!s.err_1bit);
    try std.testing.expect(s.err_2bit);
    try std.testing.expect(s.overflow);
    try std.testing.expect(!s.addr_is_1bit);
    try std.testing.expect(s.addr_is_2bit);
    try std.testing.expect(!s.correct_enabled);
    try std.testing.expect(s.irq2_enabled);
    try std.testing.expectEqual(ra8_cnecc_test_addr_b, s.last_addr);
}

test "cnecc get_status masks ECEAD to 10 bits" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    const reg = soc.cnecc.ra8_cnecc(ra8_cnecc_test_inst_first);
    reg.?.EC710EAD0 = ra8_cnecc_test_addr_over | cnecc_addr_high_bits;
    var s = zeroCneccStatus();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_status(ra8_cnecc_test_inst_first, &s));
    try std.testing.expectEqual(@as(u16, @truncate(ra8_cnecc_test_addr_over & soc.cnecc.k_ra8_cnecc_mask_ecead)), s.last_addr);
    try std.testing.expect(s.last_addr <= soc.cnecc.k_ra8_cnecc_ead_max);
}

test "cnecc get_counters" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    var counters: hal.cnecc.Counters = .{
        .one_bit_count = 1,
        .two_bit_count = 2,
        .overflow_count = 3,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_get_counters(ra8_cnecc_test_inst_first, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_get_counters(ra8_cnecc_test_inst_bad, &counters));

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_counters(ra8_cnecc_test_inst_first, &counters));
    try std.testing.expectEqual(@as(u32, 0), counters.one_bit_count);
    try std.testing.expectEqual(@as(u32, 0), counters.two_bit_count);
    try std.testing.expectEqual(@as(u32, 0), counters.overflow_count);
}

test "cnecc reset_counters" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_handler(stubCneccCb, null));

    hal.cnecc.ra8_cnecc_dispatch(ra8_cnecc_test_inst_first, false, ra8_cnecc_test_addr_a);
    hal.cnecc.ra8_cnecc_dispatch(ra8_cnecc_test_inst_first, true, ra8_cnecc_test_addr_b);
    hal.cnecc.ra8_cnecc_dispatch_overflow(ra8_cnecc_test_inst_first);

    var before: hal.cnecc.Counters = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_counters(ra8_cnecc_test_inst_first, &before));
    try std.testing.expectEqual(@as(u32, 1), before.one_bit_count);
    try std.testing.expectEqual(@as(u32, 1), before.two_bit_count);
    try std.testing.expectEqual(@as(u32, 1), before.overflow_count);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_reset_counters(ra8_cnecc_test_inst_huge));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_reset_counters(ra8_cnecc_test_inst_first));

    var after: hal.cnecc.Counters = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_get_counters(ra8_cnecc_test_inst_first, &after));
    try std.testing.expectEqual(@as(u32, 0), after.one_bit_count);
    try std.testing.expectEqual(@as(u32, 0), after.two_bit_count);
    try std.testing.expectEqual(@as(u32, 0), after.overflow_count);
}

test "cnecc bbr mirror tracks dispatch + reset" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_attach_handler(stubCneccCb, null));

    var bbr0: hal.cnecc.Counters = .{
        .one_bit_count = cnecc_counter_seed,
        .two_bit_count = cnecc_counter_seed,
        .overflow_count = cnecc_counter_seed,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_set_counter_mirror(ra8_cnecc_test_inst_huge, &bbr0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_set_counter_mirror(ra8_cnecc_test_inst_first, &bbr0));
    try std.testing.expectEqual(@as(u32, 0), bbr0.one_bit_count);

    hal.cnecc.ra8_cnecc_dispatch(ra8_cnecc_test_inst_first, false, ra8_cnecc_test_addr_a);
    hal.cnecc.ra8_cnecc_dispatch(ra8_cnecc_test_inst_first, true, ra8_cnecc_test_addr_a);
    hal.cnecc.ra8_cnecc_dispatch_overflow(ra8_cnecc_test_inst_first);
    try std.testing.expectEqual(@as(u32, 1), bbr0.one_bit_count);
    try std.testing.expectEqual(@as(u32, 1), bbr0.two_bit_count);
    try std.testing.expectEqual(@as(u32, 1), bbr0.overflow_count);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_reset_counters(ra8_cnecc_test_inst_first));
    try std.testing.expectEqual(@as(u32, 0), bbr0.one_bit_count);
    try std.testing.expectEqual(@as(u32, 0), bbr0.two_bit_count);
    try std.testing.expectEqual(@as(u32, 0), bbr0.overflow_count);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_set_counter_mirror(ra8_cnecc_test_inst_first, null));
    hal.cnecc.ra8_cnecc_dispatch(ra8_cnecc_test_inst_first, false, ra8_cnecc_test_addr_a);
    try std.testing.expectEqual(@as(u32, 0), bbr0.one_bit_count);
}
