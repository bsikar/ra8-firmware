//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Extended unit tests for the HAL WDT driver covering additional paths.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_u8_unset: u8 = 0xFF;
const t_count_unset: u16 = 0xFFFF;
const t_wdtsr_refresh: u16 = 0x0100;

const valid_cfg: ht.Ra8WdtCfg = .{
    .timeout = ht.ra8_wdt_timeout_16384,
    .clock_div = ht.ra8_wdt_clkdiv_8192,
    .window_start = ht.ra8_wdt_window_start_100,
    .window_end = ht.ra8_wdt_window_end_0,
    .on_expiry = ht.ra8_wdt_on_expiry_reset,
    .stop_in_sleep = ht.ra8_wdt_sleep_keep_count,
};

var sub_count: u32 = 0;

fn stubSub(ctx: ?*anyopaque, mask: u16) void {
    _ = ctx;
    _ = mask;
    sub_count += 1;
}

test "ra8_wdt_init null cfg rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_wdt_init(null));
}

test "ra8_wdt_init bad clock_div rejected" {
    mocks.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.clock_div = @as(ht.Ra8WdtClockDiv, 0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_init bad timeout rejected" {
    mocks.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.timeout = @as(ht.Ra8WdtTimeoutSel, t_u8_unset);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_init with on_expiry=nmi ok" {
    mocks.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.on_expiry = ht.ra8_wdt_on_expiry_nmi;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_init stop_in_sleep variant ok" {
    mocks.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.stop_in_sleep = ht.ra8_wdt_sleep_stop_count;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_deinit ok" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_init(&valid_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_deinit());
}

test "ra8_wdt_refresh_for valid instance" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_refresh_for(@as(soc.wdt.Ra8WdtInstance, 0)));
}

test "ra8_wdt_refresh_for oob instance rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_wdt_refresh_for(@as(soc.wdt.Ra8WdtInstance, soc.wdt.ra8_wdt_instance_count)),
    );
}

test "ra8_wdt_get_counter null rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_wdt_get_counter(null));
}

test "ra8_wdt_get_counter reads CNTVAL field" {
    mocks.ra8_fake_mmap_reset();
    soc.wdt.ra8_wdt().*.WDTSR = t_wdtsr_refresh;
    var cnt: u16 = t_count_unset;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_get_counter(&cnt));
    try std.testing.expectEqual(@as(u16, 0x0100) & @as(u16, soc.wdt.ra8_wdt_sr_cnt_mask), cnt);
}

test "ra8_wdt_clear_status_blocking bad mask rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_wdt_clear_status_blocking(0x0001));
}

test "ra8_wdt_clear_status_blocking mask=none returns ok" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_clear_status_blocking(@as(u16, ht.ra8_wdt_status_none)));
}

test "ra8_wdt_clear_status_blocking already clear returns ok" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_wdt_clear_status_blocking(@as(u16, ht.ra8_wdt_status_underflow)),
    );
}

test "ra8_wdt_clear_status_blocking stuck status times out" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    const reg = soc.wdt.ra8_wdt();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.*.WDTSR));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.direct.ra8_wdt_clear_status_blocking(@as(u16, ht.ra8_wdt_status_underflow)),
    );
    mocks.ra8_fake_mmio_reset();
}

test "ra8_wdt_timeout_cycles_get all valid selectors" {
    var cycles: u16 = 0;
    const cases = [_]struct { sel: ht.Ra8WdtTimeoutSel, expected: u16 }{
        .{ .sel = ht.ra8_wdt_timeout_1024, .expected = @as(u16, soc.wdt.ra8_wdt_cycles_1024) },
        .{ .sel = ht.ra8_wdt_timeout_4096, .expected = @as(u16, soc.wdt.ra8_wdt_cycles_4096) },
        .{ .sel = ht.ra8_wdt_timeout_8192, .expected = @as(u16, soc.wdt.ra8_wdt_cycles_8192) },
        .{ .sel = ht.ra8_wdt_timeout_16384, .expected = @as(u16, soc.wdt.ra8_wdt_cycles_16384) },
    };
    for (cases) |tc| {
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_timeout_cycles_get(tc.sel, &cycles));
        try std.testing.expectEqual(tc.expected, cycles);
    }
}

test "ra8_wdt_timeout_cycles_get null rejected" {
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_wdt_timeout_cycles_get(ht.ra8_wdt_timeout_1024, null));
}

test "ra8_wdt_timeout_cycles_get invalid selector rejected" {
    var cycles: u16 = 0;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_wdt_timeout_cycles_get(@as(ht.Ra8WdtTimeoutSel, 0xFF), &cycles),
    );
}

test "ra8_wdt_pclkb_divisor all valid dividers" {
    var div: u16 = 0;
    const cases = [_]struct { clkdiv: ht.Ra8WdtClockDiv, expected: u16 }{
        .{ .clkdiv = ht.ra8_wdt_clkdiv_4, .expected = @as(u16, soc.wdt.ra8_wdt_div_value_4) },
        .{ .clkdiv = ht.ra8_wdt_clkdiv_64, .expected = @as(u16, soc.wdt.ra8_wdt_div_value_64) },
        .{ .clkdiv = ht.ra8_wdt_clkdiv_128, .expected = @as(u16, soc.wdt.ra8_wdt_div_value_128) },
        .{ .clkdiv = ht.ra8_wdt_clkdiv_512, .expected = @as(u16, soc.wdt.ra8_wdt_div_value_512) },
        .{ .clkdiv = ht.ra8_wdt_clkdiv_2048, .expected = @as(u16, soc.wdt.ra8_wdt_div_value_2048) },
        .{ .clkdiv = ht.ra8_wdt_clkdiv_8192, .expected = @as(u16, soc.wdt.ra8_wdt_div_value_8192) },
    };
    for (cases) |tc| {
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_pclkb_divisor(tc.clkdiv, &div));
        try std.testing.expectEqual(tc.expected, div);
    }
}

test "ra8_wdt_pclkb_divisor null rejected" {
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_wdt_pclkb_divisor(ht.ra8_wdt_clkdiv_8192, null));
}

test "ra8_wdt_pclkb_divisor invalid rejected" {
    var div: u16 = 0;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_wdt_pclkb_divisor(@as(ht.Ra8WdtClockDiv, 0xFF), &div),
    );
}

test "ra8_wdt_total_pclkb_cycles null rejected" {
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_wdt_total_pclkb_cycles(ht.ra8_wdt_timeout_1024, ht.ra8_wdt_clkdiv_4, null),
    );
}

test "ra8_wdt_total_pclkb_cycles computes product" {
    var total: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_wdt_total_pclkb_cycles(ht.ra8_wdt_timeout_1024, ht.ra8_wdt_clkdiv_4, &total),
    );
    const expected: u32 = @as(u32, soc.wdt.ra8_wdt_cycles_1024) * @as(u32, soc.wdt.ra8_wdt_div_value_4);
    try std.testing.expectEqual(expected, total);
}

test "ra8_wdt_total_pclkb_cycles bad sel propagated" {
    var total: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_wdt_total_pclkb_cycles(@as(ht.Ra8WdtTimeoutSel, 0xFF), ht.ra8_wdt_clkdiv_4, &total),
    );
}

test "ra8_wdt_total_pclkb_cycles bad div propagated" {
    var total: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_wdt_total_pclkb_cycles(ht.ra8_wdt_timeout_1024, @as(ht.Ra8WdtClockDiv, 0xFF), &total),
    );
}

test "ra8_wdt_subscribe null fn rejected" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();
    var slot: u8 = t_u8_unset;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_wdt_subscribe(null, null, &slot));
}

test "ra8_wdt_subscribe and subscriber_count" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();
    sub_count = 0;

    var slot1: u8 = t_u8_unset;
    var slot2: u8 = t_u8_unset;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot1));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot2));
    try std.testing.expect(slot1 != slot2);
    try std.testing.expect(hal.direct.ra8_wdt_subscriber_count() >= 2);
}

test "ra8_wdt_unsubscribe free slot returns not_found" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();
    try std.testing.expectEqual(fw_core.err.not_found, hal.direct.ra8_wdt_unsubscribe(1));
}

test "ra8_wdt_unsubscribe oob slot rejected" {
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_wdt_unsubscribe(@as(u8, ht.ra8_wdt_max_subs)));
}

test "ra8_wdt_subscribe/unsubscribe round-trip" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();

    var slot: u8 = t_u8_unset;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot));
    try std.testing.expect(slot < @as(u8, ht.ra8_wdt_max_subs));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_unsubscribe(slot));
    try std.testing.expectEqual(fw_core.err.not_found, hal.direct.ra8_wdt_unsubscribe(slot));
}

test "ra8_wdt_subscribe table full returns no_mem" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();

    const non_legacy: usize = @as(usize, ht.ra8_wdt_max_subs) - 1;
    for (0..non_legacy) |_| {
        var slot: u8 = t_u8_unset;
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot));
    }

    var overflow: u8 = t_u8_unset;
    try std.testing.expectEqual(fw_core.err.no_mem, hal.direct.ra8_wdt_subscribe(stubSub, null, &overflow));
}

test "ra8_wdt_enter_stop / ra8_wdt_exit_stop" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_enter_stop());
    try std.testing.expectEqual(@as(u8, soc.wdt.ra8_wdt_cstpr_slcstp), soc.wdt.ra8_wdt().*.WDTCSTPR);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_exit_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.wdt.ra8_wdt().*.WDTCSTPR);
}

test "ra8_wdt_install_nmi / ra8_wdt_uninstall_nmi" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_install_nmi());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_uninstall_nmi());
}

test "wdt1 init_for, status_for, clear_for, blocking W0C clear_for, and counter_for target WDT1" {
    mocks.ra8_fake_mmap_reset();
    const reg0 = soc.wdt.ra8_wdt_for(soc.wdt.ra8_wdt0);
    const reg1 = soc.wdt.ra8_wdt_for(soc.wdt.ra8_wdt1);
    const cfg: hal.direct.wdt_ctrl.Cfg = .{
        .timeout = ht.ra8_wdt_timeout_16384,
        .clock_div = ht.ra8_wdt_clkdiv_8192,
        .window_start = ht.ra8_wdt_window_start_100,
        .window_end = ht.ra8_wdt_window_end_0,
        .on_expiry = ht.ra8_wdt_on_expiry_reset,
        .stop_in_sleep = ht.ra8_wdt_sleep_keep_count,
    };

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.wdt_ctrl.ra8_wdt_init_for(soc.wdt.ra8_wdt1, &cfg));
    try std.testing.expectEqual(@as(u8, soc.wdt.ra8_wdt_refresh_b), reg1.*.WDTRR);
    try std.testing.expectEqual(@as(u8, 0), reg0.*.WDTRR);
    try std.testing.expect(reg1.*.WDTCR != 0);
    try std.testing.expectEqual(@as(u16, 0), reg0.*.WDTCR);

    reg1.*.WDTSR = @as(u16, ht.ra8_wdt_status_underflow) | 0x0234;
    var mask: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.wdt_ctrl.ra8_wdt_get_status_for(soc.wdt.ra8_wdt1, &mask));
    try std.testing.expectEqual(@as(u16, ht.ra8_wdt_status_underflow), mask);

    var cnt: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.wdt_ctrl.ra8_wdt_get_counter_for(soc.wdt.ra8_wdt1, &cnt));
    try std.testing.expectEqual(@as(u16, 0x0234), cnt);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.wdt_ctrl.ra8_wdt_clear_status_blocking_for(soc.wdt.ra8_wdt1, ht.ra8_wdt_status_underflow),
    );
    // W0C-safe: writes 0 to UNDFF and 1 to REFEF so concurrent REFEF is never wiped.
    try std.testing.expectEqual(@as(u16, ht.ra8_wdt_status_refresh), reg1.*.WDTSR);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.wdt_ctrl.ra8_wdt_clear_status_for(soc.wdt.ra8_wdt1));
    try std.testing.expectEqual(@as(u16, 0), reg1.*.WDTSR);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.wdt_ctrl.ra8_wdt_init_for(2, &cfg));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.wdt_ctrl.ra8_wdt_get_status_for(2, &mask));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.wdt_ctrl.ra8_wdt_clear_status_for(2));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.wdt_ctrl.ra8_wdt_clear_status_blocking_for(2, ht.ra8_wdt_status_underflow));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.wdt_ctrl.ra8_wdt_get_counter_for(2, &cnt));
}
