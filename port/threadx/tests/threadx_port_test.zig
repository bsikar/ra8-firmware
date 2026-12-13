//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `port/threadx` Zig glue (`tx_systick_ready`, `tx_systick_retune`).

const std = @import("std");
const ready = @import("tx_systick_ready");
const retune = @import("tx_systick_retune");

// Stub external symbols used by `tx_systick_retune.zig` so the Zig unit test
// executable links standalone without `ra8_core` / `libs/if`.
var stub_rate_err: u16 = 0;
var stub_rate_hz: u32 = 1_000_000_000;
var stub_reload_err: u16 = 0;
var stub_last_reload: u32 = 0;

export fn fw_clock_rate_for(
    _: ?*const retune.Clock,
    _: retune.ClockModule,
    out_hz: ?*u32,
) callconv(.c) u16 {
    if (stub_rate_err != 0) return stub_rate_err;
    if (out_hz) |p| p.* = stub_rate_hz;
    return 0;
}

export fn ra8_systick_set_reload(reload: u32) callconv(.c) u16 {
    if (stub_reload_err != 0) return stub_reload_err;
    stub_last_reload = reload;
    return 0;
}

export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_info_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) callconv(.c) void {}

test "tx_systick_ready defaults to zero" {
    try std.testing.expectEqual(@as(u32, 0), ready.g_ra8_threadx_systick_ready);
}

test "reload_for validates inputs and 24-bit ceiling" {
    var reload: u32 = 0xDEAD_BEEF;
    try std.testing.expectEqual(@as(u16, 0x504), retune.ra8_threadx_systick_reload_for(1_000_000_000, 1000, null));
    try std.testing.expectEqual(@as(u16, 0x103), retune.ra8_threadx_systick_reload_for(0, 1000, &reload));
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), reload);
    try std.testing.expectEqual(@as(u16, 0x103), retune.ra8_threadx_systick_reload_for(1_000_000_000, 0, &reload));
    try std.testing.expectEqual(@as(u16, 0x103), retune.ra8_threadx_systick_reload_for(500, 1000, &reload));
    try std.testing.expectEqual(@as(u16, 0x208), retune.ra8_threadx_systick_reload_for(16_777_218, 1, &reload));
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), reload);

    try std.testing.expectEqual(@as(u16, 0), retune.ra8_threadx_systick_reload_for(1_000_000_000, 1000, &reload));
    try std.testing.expectEqual(@as(u32, 999_999), reload);
}

test "clock_bind and systick_retune happy and error paths" {
    try std.testing.expectEqual(@as(u16, 0x10F), retune.ra8_threadx_systick_retune());
    try std.testing.expectEqual(@as(u16, 0x504), retune.ra8_threadx_clock_bind(null));

    const unbound = retune.Clock{ .iface = null, .ctx = null, .bound = false };
    try std.testing.expectEqual(@as(u16, 0x10F), retune.ra8_threadx_clock_bind(&unbound));

    const bound = retune.Clock{ .iface = null, .ctx = null, .bound = true };
    try std.testing.expectEqual(@as(u16, 0), retune.ra8_threadx_clock_bind(&bound));

    stub_rate_err = 0;
    stub_rate_hz = 8_000_000;
    stub_reload_err = 0;
    stub_last_reload = 0;
    try std.testing.expectEqual(@as(u16, 0), retune.ra8_threadx_systick_retune());
    try std.testing.expectEqual(@as(u32, 7_999), stub_last_reload);
}
