//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_gpio_write/toggle/read and ra8_pfs_set_drive_strength
//! (RA8FW-763), moved out of gpio. Logic is in internal/gpio_pins.zig.
//! Claim/init, peripheral routing, IRQ attach and the pin interface stay
//! in gpio and call these symbols.

const std = @import("std");
const common = @import("../hal_common.zig");
const gp = @import("../internal/gpio_pins.zig");

const tag = "GPIO";
const ok = common.ok;
const err_invalid_port: u16 = 0x206;
const err_invalid_pin: u16 = 0x207;
const level_low: u8 = 0;
const level_high: u8 = 1;

const Hw = common.AbsMmio;

fn errOf(s: gp.Status) u16 {
    return switch (s) {
        .ok => ok,
        .invalid_port => err_invalid_port,
        .invalid_pin => err_invalid_pin,
    };
}

pub fn ra8_gpio_write(pin: u16, level: u8) u16 {
    const p = switch (gp.decode(pin)) {
        .pin => |v| v,
        .err => |e| return errOf(e),
    };
    const hw = Hw{};
    hw.write32(gp.portReg(p.port, gp.off_pcntr3), gp.writeValue(p, level == level_high));
    return ok;
}

pub fn ra8_gpio_toggle(pin: u16) u16 {
    const p = switch (gp.decode(pin)) {
        .pin => |v| v,
        .err => |e| return errOf(e),
    };
    const hw = Hw{};
    const pcntr1 = hw.read32(gp.portReg(p.port, gp.off_pcntr1));
    hw.write32(gp.portReg(p.port, gp.off_pcntr3), gp.toggleValue(p, pcntr1));
    return ok;
}

pub fn ra8_gpio_read(pin: u16, out_level: ?*u8) u16 {
    const out = out_level orelse {
        common.logError(tag, "out_level must not be nullptr");
        return common.err_null_ptr;
    };
    const p = switch (gp.decode(pin)) {
        .pin => |v| v,
        .err => |e| return errOf(e),
    };
    const hw = Hw{};
    out.* = if (gp.levelOf(p, hw.read32(gp.portReg(p.port, gp.off_pcntr2)))) level_high else level_low;
    return ok;
}

/// HUM 20.2.4: a DSCR-only update does not retouch PSEL, so no PMR dance.
pub fn ra8_pfs_set_drive_strength(pin: u16, dscr: u8) u16 {
    const p = switch (gp.decode(pin)) {
        .pin => |v| v,
        .err => |e| return errOf(e),
    };
    const hw = Hw{};
    const addr = gp.pfsAddr(p);
    gp.unlock(hw);
    hw.write32(addr, gp.withDscr(hw.read32(addr), dscr));
    gp.lock(hw);
    common.logInfoVal(tag, "pin drive strength", pin);
    return ok;
}

/// Atomically set bits in `set_mask` (POSR) and clear bits in `clear_mask` (PORR)
/// on `PORTn.PCNTR3` in a single 32-bit MMIO write (HUM Ch 19.2.3).
pub fn ra8_gpio_port_write_masked(port: u8, set_mask: u16, clear_mask: u16) u16 {
    if (port > gp.port_max) return err_invalid_port;
    const hw = Hw{};
    hw.write32(gp.portReg(port, gp.off_pcntr3), gp.portWriteMaskedValue(set_mask, clear_mask));
    return ok;
}

/// Read all 16 input pin levels (`PIDR`, low half of `PORTn.PCNTR2`) on `port`.
pub fn ra8_gpio_port_read(port: u8, out_mask: ?*u16) u16 {
    const out = out_mask orelse return common.nullPtr(tag, "out_mask must not be nullptr");
    if (port > gp.port_max) return err_invalid_port;
    const hw = Hw{};
    out.* = @truncate(hw.read32(gp.portReg(port, gp.off_pcntr2)));
    return ok;
}

test "direct gpio_pins port write/read validates port range and PORT9 PCNTR3 address" {
    try std.testing.expectEqual(err_invalid_port, ra8_gpio_port_write_masked(15, 0x00FF, 0x0000));
    var val: u16 = 0;
    try std.testing.expectEqual(err_invalid_port, ra8_gpio_port_read(15, &val));
    try std.testing.expectEqual(common.err_null_ptr, ra8_gpio_port_read(0, null));
    try std.testing.expectEqual(@as(usize, 0x4040_0128), gp.portReg(9, gp.off_pcntr3));
}
