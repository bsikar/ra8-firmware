//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Extended unit tests for the HAL WDT driver covering additional paths.

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const t_u8_unset: u8 = 0xFF;
const t_count_unset: u16 = 0xFFFF;
const t_wdtsr_refresh: u16 = 0x0100;

const valid_cfg: c.Ra8WdtCfg = .{
    .timeout = c.k_ra8_wdt_timeout_16384,
    .clock_div = c.k_ra8_wdt_clkdiv_8192,
    .window_start = c.k_ra8_wdt_window_start_100,
    .window_end = c.k_ra8_wdt_window_end_0,
    .on_expiry = c.k_ra8_wdt_on_expiry_reset,
    .stop_in_sleep = c.k_ra8_wdt_sleep_keep_count,
};

var sub_count: u32 = 0;

fn stubSub(ctx: ?*anyopaque, mask: u16) callconv(.c) void {
    _ = ctx;
    _ = mask;
    sub_count += 1;
}

test "ra8_wdt_init null cfg rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_wdt_init(null));
}

test "ra8_wdt_init bad clock_div rejected" {
    c.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.clock_div = @as(c.Ra8WdtClockDiv, 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_init bad timeout rejected" {
    c.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.timeout = @as(c.Ra8WdtTimeoutSel, t_u8_unset);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_init with on_expiry=nmi ok" {
    c.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.on_expiry = c.k_ra8_wdt_on_expiry_nmi;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_init stop_in_sleep variant ok" {
    c.ra8_fake_mmap_reset();
    var cfg = valid_cfg;
    cfg.stop_in_sleep = c.k_ra8_wdt_sleep_stop_count;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_init(&cfg));
}

test "ra8_wdt_deinit ok" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_init(&valid_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_deinit());
}

test "ra8_wdt_refresh_for valid instance" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_refresh_for(@as(c.Ra8WdtInstance, 0)));
}

test "ra8_wdt_refresh_for oob instance rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_wdt_refresh_for(@as(c.Ra8WdtInstance, c.k_ra8_wdt_instance_count)),
    );
}

test "ra8_wdt_get_counter null rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_wdt_get_counter(null));
}

test "ra8_wdt_get_counter reads CNTVAL field" {
    c.ra8_fake_mmap_reset();
    c.ra8_wdt().*.WDTSR = t_wdtsr_refresh;
    var cnt: u16 = t_count_unset;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_get_counter(&cnt));
    try std.testing.expectEqual(@as(u16, 0x0100) & @as(u16, c.k_ra8_wdt_sr_cnt_mask), cnt);
}

test "ra8_wdt_clear_status_blocking bad mask rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_wdt_clear_status_blocking(0x0001));
}

test "ra8_wdt_clear_status_blocking mask=none returns ok" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_clear_status_blocking(@as(u16, c.k_ra8_wdt_status_none)));
}

test "ra8_wdt_clear_status_blocking already clear returns ok" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_wdt_clear_status_blocking(@as(u16, c.k_ra8_wdt_status_underflow)),
    );
}

test "ra8_wdt_clear_status_blocking stuck status times out" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    const reg = c.ra8_wdt();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.WDTSR));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        hal.direct.ra8_wdt_clear_status_blocking(@as(u16, c.k_ra8_wdt_status_underflow)),
    );
    c.ra8_fake_mmio_reset();
}

test "ra8_wdt_timeout_cycles_get all valid selectors" {
    var cycles: u16 = 0;
    const cases = [_]struct { sel: c.Ra8WdtTimeoutSel, expected: u16 }{
        .{ .sel = c.k_ra8_wdt_timeout_1024, .expected = @as(u16, c.k_ra8_wdt_cycles_1024) },
        .{ .sel = c.k_ra8_wdt_timeout_4096, .expected = @as(u16, c.k_ra8_wdt_cycles_4096) },
        .{ .sel = c.k_ra8_wdt_timeout_8192, .expected = @as(u16, c.k_ra8_wdt_cycles_8192) },
        .{ .sel = c.k_ra8_wdt_timeout_16384, .expected = @as(u16, c.k_ra8_wdt_cycles_16384) },
    };
    for (cases) |tc| {
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_timeout_cycles_get(tc.sel, &cycles));
        try std.testing.expectEqual(tc.expected, cycles);
    }
}

test "ra8_wdt_timeout_cycles_get null rejected" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_wdt_timeout_cycles_get(c.k_ra8_wdt_timeout_1024, null));
}

test "ra8_wdt_timeout_cycles_get invalid selector rejected" {
    var cycles: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_wdt_timeout_cycles_get(@as(c.Ra8WdtTimeoutSel, 0xFF), &cycles),
    );
}

test "ra8_wdt_pclkb_divisor all valid dividers" {
    var div: u16 = 0;
    const cases = [_]struct { clkdiv: c.Ra8WdtClockDiv, expected: u16 }{
        .{ .clkdiv = c.k_ra8_wdt_clkdiv_4, .expected = @as(u16, c.k_ra8_wdt_div_value_4) },
        .{ .clkdiv = c.k_ra8_wdt_clkdiv_64, .expected = @as(u16, c.k_ra8_wdt_div_value_64) },
        .{ .clkdiv = c.k_ra8_wdt_clkdiv_128, .expected = @as(u16, c.k_ra8_wdt_div_value_128) },
        .{ .clkdiv = c.k_ra8_wdt_clkdiv_512, .expected = @as(u16, c.k_ra8_wdt_div_value_512) },
        .{ .clkdiv = c.k_ra8_wdt_clkdiv_2048, .expected = @as(u16, c.k_ra8_wdt_div_value_2048) },
        .{ .clkdiv = c.k_ra8_wdt_clkdiv_8192, .expected = @as(u16, c.k_ra8_wdt_div_value_8192) },
    };
    for (cases) |tc| {
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_pclkb_divisor(tc.clkdiv, &div));
        try std.testing.expectEqual(tc.expected, div);
    }
}

test "ra8_wdt_pclkb_divisor null rejected" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_wdt_pclkb_divisor(c.k_ra8_wdt_clkdiv_8192, null));
}

test "ra8_wdt_pclkb_divisor invalid rejected" {
    var div: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_wdt_pclkb_divisor(@as(c.Ra8WdtClockDiv, 0xFF), &div),
    );
}

test "ra8_wdt_total_pclkb_cycles null rejected" {
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_wdt_total_pclkb_cycles(c.k_ra8_wdt_timeout_1024, c.k_ra8_wdt_clkdiv_4, null),
    );
}

test "ra8_wdt_total_pclkb_cycles computes product" {
    var total: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_wdt_total_pclkb_cycles(c.k_ra8_wdt_timeout_1024, c.k_ra8_wdt_clkdiv_4, &total),
    );
    const expected: u32 = @as(u32, c.k_ra8_wdt_cycles_1024) * @as(u32, c.k_ra8_wdt_div_value_4);
    try std.testing.expectEqual(expected, total);
}

test "ra8_wdt_total_pclkb_cycles bad sel propagated" {
    var total: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_wdt_total_pclkb_cycles(@as(c.Ra8WdtTimeoutSel, 0xFF), c.k_ra8_wdt_clkdiv_4, &total),
    );
}

test "ra8_wdt_total_pclkb_cycles bad div propagated" {
    var total: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_wdt_total_pclkb_cycles(c.k_ra8_wdt_timeout_1024, @as(c.Ra8WdtClockDiv, 0xFF), &total),
    );
}

test "ra8_wdt_subscribe null fn rejected" {
    c.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();
    var slot: u8 = t_u8_unset;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_wdt_subscribe(null, null, &slot));
}

test "ra8_wdt_subscribe and subscriber_count" {
    c.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();
    sub_count = 0;

    var slot1: u8 = t_u8_unset;
    var slot2: u8 = t_u8_unset;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot1));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot2));
    try std.testing.expect(slot1 != slot2);
    try std.testing.expect(hal.direct.ra8_wdt_subscriber_count() >= 2);
}

test "ra8_wdt_unsubscribe free slot returns not_found" {
    c.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_found, hal.direct.ra8_wdt_unsubscribe(1));
}

test "ra8_wdt_unsubscribe oob slot rejected" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_wdt_unsubscribe(@as(u8, c.k_ra8_wdt_max_subs)));
}

test "ra8_wdt_subscribe/unsubscribe round-trip" {
    c.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();

    var slot: u8 = t_u8_unset;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot));
    try std.testing.expect(slot < @as(u8, c.k_ra8_wdt_max_subs));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_unsubscribe(slot));
    try std.testing.expectEqual(c.k_ra8_err_not_found, hal.direct.ra8_wdt_unsubscribe(slot));
}

test "ra8_wdt_subscribe table full returns no_mem" {
    c.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_wdt_deinit();

    const non_legacy: usize = @as(usize, c.k_ra8_wdt_max_subs) - 1;
    for (0..non_legacy) |_| {
        var slot: u8 = t_u8_unset;
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_subscribe(stubSub, null, &slot));
    }

    var overflow: u8 = t_u8_unset;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, hal.direct.ra8_wdt_subscribe(stubSub, null, &overflow));
}

test "ra8_wdt_enter_stop / ra8_wdt_exit_stop" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_enter_stop());
    try std.testing.expectEqual(@as(u8, c.k_ra8_wdt_cstpr_slcstp), c.ra8_wdt().*.WDTCSTPR);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_exit_stop());
    try std.testing.expectEqual(@as(u8, 0), c.ra8_wdt().*.WDTCSTPR);
}

test "ra8_wdt_install_nmi / ra8_wdt_uninstall_nmi" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_install_nmi());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_uninstall_nmi());
}
