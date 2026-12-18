// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_clock_profile.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

fn chipIndexOf(kind: c.fw_clock_module_kind_t, index: u8) !u8 {
    var chip = std.mem.zeroes(c.fw_clock_module_t);
    const module: c.fw_clock_module_t = .{ .kind = kind, .index = index };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_clock_profile_to_chip(module, &chip));
    try std.testing.expectEqual(kind, chip.kind);
    return chip.index;
}

fn assertUnwired(kind: c.fw_clock_module_kind_t, index: u8) !void {
    var chip = std.mem.zeroes(c.fw_clock_module_t);
    const module: c.fw_clock_module_t = .{ .kind = kind, .index = index };
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_board_clock_profile_to_chip(module, &chip));
}

test "board clock profile: uart is the four wired SCI channels" {
    try std.testing.expectEqual(@as(u8, 4), c.ra8_board_clock_profile_count(c.k_fw_clock_module_uart));
    try std.testing.expectEqual(@as(u8, 0), try chipIndexOf(c.k_fw_clock_module_uart, 0));
    try std.testing.expectEqual(@as(u8, 2), try chipIndexOf(c.k_fw_clock_module_uart, 1));
    try std.testing.expectEqual(@as(u8, 7), try chipIndexOf(c.k_fw_clock_module_uart, 2));
    try std.testing.expectEqual(@as(u8, 8), try chipIndexOf(c.k_fw_clock_module_uart, 3));
}

test "board clock profile: uart stops at the wired count" {
    try assertUnwired(c.k_fw_clock_module_uart, 4);
    try assertUnwired(c.k_fw_clock_module_uart, 9);
    try assertUnwired(c.k_fw_clock_module_uart, 255);
}

test "board clock profile: i2c 0 is chip IIC1" {
    try std.testing.expectEqual(@as(u8, 1), c.ra8_board_clock_profile_count(c.k_fw_clock_module_i2c));
    try std.testing.expectEqual(@as(u8, 1), try chipIndexOf(c.k_fw_clock_module_i2c, 0));
    try assertUnwired(c.k_fw_clock_module_i2c, 1);
}

test "board clock profile: single-instance kinds pass through" {
    try std.testing.expectEqual(@as(u8, 0), try chipIndexOf(c.k_fw_clock_module_core, 0));
    try std.testing.expectEqual(@as(u8, 0), try chipIndexOf(c.k_fw_clock_module_sdhost, 0));
    try std.testing.expectEqual(@as(u8, 0), try chipIndexOf(c.k_fw_clock_module_camera, 0));
    try std.testing.expectEqual(@as(u8, 0), try chipIndexOf(c.k_fw_clock_module_display, 0));
    try std.testing.expectEqual(@as(u8, 0), try chipIndexOf(c.k_fw_clock_module_ethernet, 0));
    try std.testing.expectEqual(@as(u8, 0), try chipIndexOf(c.k_fw_clock_module_memory, 0));
}

test "board clock profile: single-instance kinds refuse a second" {
    try assertUnwired(c.k_fw_clock_module_core, 1);
    try assertUnwired(c.k_fw_clock_module_sdhost, 1);
    try assertUnwired(c.k_fw_clock_module_camera, 1);
    try assertUnwired(c.k_fw_clock_module_display, 1);
    try assertUnwired(c.k_fw_clock_module_ethernet, 1);
    try assertUnwired(c.k_fw_clock_module_memory, 1);
}

test "board clock profile: unwired kinds are refused" {
    try assertUnwired(c.k_fw_clock_module_spi, 0);
    try assertUnwired(c.k_fw_clock_module_can, 0);
    try assertUnwired(c.k_fw_clock_module_adc, 0);
    try assertUnwired(c.k_fw_clock_module_dac, 0);
    try assertUnwired(c.k_fw_clock_module_usb, 0);
    try assertUnwired(c.k_fw_clock_module_timer, 0);
    try assertUnwired(c.k_fw_clock_module_pwm, 0);
    try assertUnwired(c.k_fw_clock_module_dma, 0);
    try assertUnwired(c.k_fw_clock_module_rtc, 0);
    try assertUnwired(c.k_fw_clock_module_watchdog, 0);
    try assertUnwired(c.k_fw_clock_module_crypto, 0);
}

test "board clock profile: count agrees with translation" {
    var k: u32 = 0;
    while (k < c.K_FW_CLOCK_MODULE_KIND_COUNT) : (k += 1) {
        const kind: c.fw_clock_module_kind_t = @intCast(k);
        const count = c.ra8_board_clock_profile_count(kind);
        var i: u8 = 0;
        while (i < count) : (i += 1) {
            var chip = std.mem.zeroes(c.fw_clock_module_t);
            const module: c.fw_clock_module_t = .{ .kind = kind, .index = i };
            try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_clock_profile_to_chip(module, &chip));
        }
        try assertUnwired(kind, count);
    }
}

test "board clock profile: kind bounds" {
    try assertUnwired(c.k_fw_clock_module_none, 0);
    try std.testing.expectEqual(@as(u8, 0), c.ra8_board_clock_profile_count(c.k_fw_clock_module_none));
    try assertUnwired(c.K_FW_CLOCK_MODULE_KIND_COUNT, 0);
    try std.testing.expectEqual(
        @as(u8, 0),
        c.ra8_board_clock_profile_count(c.K_FW_CLOCK_MODULE_KIND_COUNT),
    );
}

test "board clock profile: null output is refused" {
    const module: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_clock_profile_to_chip(module, null));
}

test "board clock profile: bind" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_clock_profile_bind(null));
    var clk = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_clock_profile_bind(&clk));
    var present: bool = false;
    const console: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 3 };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_has_module(&clk, console, &present));
    try std.testing.expect(present);
    const can0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_can, .index = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_has_module(&clk, can0, &present));
    try std.testing.expect(!present);
}

test "board clock profile: shared handle matches a hand-bound one" {
    var mine = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_clock_profile_bind(&mine));

    const shared = c.ra8_board_clock();
    try std.testing.expect(shared != null);
    try std.testing.expect(shared.*.bound);
    try std.testing.expectEqual(mine.iface, shared.*.iface);
    try std.testing.expectEqual(mine.ctx, shared.*.ctx);

    var present: bool = false;
    var present_2: bool = false;
    const mikrobus: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 2 };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_has_module(&mine, mikrobus, &present));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_has_module(shared, mikrobus, &present_2));
    try std.testing.expect(present);
    try std.testing.expectEqual(present, present_2);
}

test "board clock profile: acquisition is idempotent" {
    const first = c.ra8_board_clock();
    const second = c.ra8_board_clock();
    try std.testing.expect(first != null);
    try std.testing.expectEqual(first, second);
    try std.testing.expect(first.*.bound);

    var present: bool = false;
    const core: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_core, .index = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_has_module(second, core, &present));
    try std.testing.expect(present);
}
