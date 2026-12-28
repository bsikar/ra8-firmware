//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dependency-injection hooks seam (`BoardHooks`) for `ra8_board_ra8p1`.
//!
//! Allows host unit tests and board adapters to override GPIO, ICU/ISR, CGC,
//! PFS, and SCI operations without link-time symbol interposition. Any `null`
//! field falls back to the real `ra8_hal` ABI.

const std = @import("std");
const vocab = @import("vocab.zig");

pub const ErrCode = vocab.ErrCode;

/// ICU pin interrupt configuration matching `ra8_icu_irq_cfg_t`.
pub const IcuIrqCfg = extern struct {
    sense: u8,
    filter_div: u8,
    filter_en: bool,
};

/// SCI UART configuration matching `ra8_sci_cfg_t`.
pub const SciCfg = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
    pclk_hz: u32,
};

pub const IsrHandler = ?*const fn (?*anyopaque) callconv(.c) void;

/// Injectable HAL/board hooks for RA8P1 board services.
pub const BoardHooks = extern struct {
    gpio_output_init: ?*const fn (u16, u8) callconv(.c) ErrCode = null,
    gpio_input_init: ?*const fn (u16, u8) callconv(.c) ErrCode = null,
    gpio_write: ?*const fn (u16, u8) callconv(.c) ErrCode = null,
    gpio_read: ?*const fn (u16, *u8) callconv(.c) ErrCode = null,
    gpio_toggle: ?*const fn (u16) callconv(.c) ErrCode = null,
    icu_configure_irq_pin: ?*const fn (u8, *const IcuIrqCfg) callconv(.c) ErrCode = null,
    isr_register: ?*const fn (u16, IsrHandler, ?*anyopaque, u8, ?*u16) callconv(.c) ErrCode = null,
    cgc_get_clock_hz: ?*const fn (u8, *u32) callconv(.c) ErrCode = null,
    pfs_route_peripheral: ?*const fn (u16, u8, [*:0]const u8) callconv(.c) ErrCode = null,
    sci_init: ?*const fn (u8, *const SciCfg) callconv(.c) ErrCode = null,
    sci_write_polling: ?*const fn (u8, [*]const u8, u32) callconv(.c) ErrCode = null,
    sci_getc_polling: ?*const fn (u8, *u8) callconv(.c) ErrCode = null,
    sci_flush: ?*const fn (u8) callconv(.c) ErrCode = null,
};

var active_hooks: BoardHooks = .{};

pub fn set(next: BoardHooks) void {
    active_hooks = next;
}

pub fn get() BoardHooks {
    return active_hooks;
}

pub fn reset() void {
    active_hooks = .{};
}

test "ra8_board_ra8p1 BoardHooks set/get/reset round-trip" {
    const Fake = struct {
        var last_pin: u16 = 0;
        fn toggle(pin: u16) callconv(.c) ErrCode {
            last_pin = pin;
            return vocab.Err.ok;
        }
    };

    reset();
    defer reset();
    try std.testing.expectEqual(@as(?*const fn (u16) callconv(.c) ErrCode, null), get().gpio_toggle);

    set(.{ .gpio_toggle = &Fake.toggle });
    try std.testing.expectEqual(vocab.Err.ok, get().gpio_toggle.?(0x0404));
    try std.testing.expectEqual(@as(u16, 0x0404), Fake.last_pin);

    reset();
    try std.testing.expectEqual(@as(?*const fn (u16) callconv(.c) ErrCode, null), get().gpio_toggle);
}
