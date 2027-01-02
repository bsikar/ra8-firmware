//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `common` peripheral register definitions and MMIO accessors.

pub const Ra8Port = u8;
pub const ra8_port_0: Ra8Port = 0;
pub const ra8_port_1: Ra8Port = 1;
pub const ra8_port_2: Ra8Port = 2;
pub const ra8_port_3: Ra8Port = 3;
pub const ra8_port_4: Ra8Port = 4;
pub const ra8_port_5: Ra8Port = 5;
pub const ra8_port_6: Ra8Port = 6;
pub const ra8_port_7: Ra8Port = 7;
pub const ra8_port_8: Ra8Port = 8;
pub const ra8_port_9: Ra8Port = 9;
pub const ra8_port_10: Ra8Port = 10;
pub const ra8_port_11: Ra8Port = 11;
pub const ra8_port_12: Ra8Port = 12;
pub const ra8_port_13: Ra8Port = 13;
pub const ra8_port_14: Ra8Port = 14;
pub const ra8_port_count: Ra8Port = 15;
pub const ra8_port_max: Ra8Port = 14;

pub const Ra8Pin = u8;
pub const ra8_pin_0: Ra8Pin = 0;
pub const ra8_pin_1: Ra8Pin = 1;
pub const ra8_pin_2: Ra8Pin = 2;
pub const ra8_pin_3: Ra8Pin = 3;
pub const ra8_pin_4: Ra8Pin = 4;
pub const ra8_pin_5: Ra8Pin = 5;
pub const ra8_pin_6: Ra8Pin = 6;
pub const ra8_pin_7: Ra8Pin = 7;
pub const ra8_pin_8: Ra8Pin = 8;
pub const ra8_pin_9: Ra8Pin = 9;
pub const ra8_pin_10: Ra8Pin = 10;
pub const ra8_pin_11: Ra8Pin = 11;
pub const ra8_pin_12: Ra8Pin = 12;
pub const ra8_pin_13: Ra8Pin = 13;
pub const ra8_pin_14: Ra8Pin = 14;
pub const ra8_pin_15: Ra8Pin = 15;
pub const ra8_pin_count: Ra8Pin = 16;
pub const ra8_pin_max: Ra8Pin = 15;

pub const Ra8PortPin = u16;
pub const ra8_pin_none: Ra8PortPin = 0xFFFF;
pub const ra8_pin_led1: Ra8PortPin = 0x0600;
pub const ra8_pin_led2: Ra8PortPin = 0x0303;
pub const ra8_pin_led3: Ra8PortPin = 0x0A07;
pub const ra8_pin_lcd_reset_l: Ra8PortPin = 0x0606;
pub const ra8_pin_lcd_blen: Ra8PortPin = 0x050E;

pub const Ra8PinDir = u8;
pub const ra8_dir_input: Ra8PinDir = 0;
pub const ra8_dir_output: Ra8PinDir = 1;

pub const Ra8Level = u8;
pub const ra8_level_low: Ra8Level = 0;
pub const ra8_level_high: Ra8Level = 1;

pub const Ra8PinPull = u8;
pub const ra8_pull_none: Ra8PinPull = 0;
pub const ra8_pull_up: Ra8PinPull = 1;
pub const ra8_pull_down: Ra8PinPull = 2;

pub const Ra8PinDrive = u8;
pub const ra8_drive_low: Ra8PinDrive = 0;
pub const ra8_drive_medium: Ra8PinDrive = 1;
pub const ra8_drive_high: Ra8PinDrive = 2;
pub const ra8_drive_highest: Ra8PinDrive = 3;

/// Supported Renesas RA devices in this repository.
/// `ra8d2` and `ra8p1` share the dual-core RA8 register map (HUM R01UH1065EJ /
/// R01UH1064EJ0130); `ra8e1` and `ra4t1` differ on offsets such as MSTPE27,
/// SYSC PRCR, and ICU IELSR.
pub const Ra8Device = enum {
    ra8d2,
    ra8p1,
    ra8e1,
    ra4t1,
};

pub inline fn supportsRa8d2Map(dev: Ra8Device) bool {
    return dev == .ra8d2 or dev == .ra8p1;
}

pub inline fn assertRa8d2Map(comptime dev: Ra8Device, comptime feature: []const u8) void {
    if (!supportsRa8d2Map(dev)) {
        @compileError(feature ++ " is RA8D2/RA8P1-only and invalid on RA8E1/RA4T1");
    }
}

/// IDAU bit[28]=1 offset separating Secure (`0x40xx_xxxx`) and Non-secure
/// (`0x50xx_xxxx`) peripheral register aliases.
pub const ra8_periph_ns_alias_offset: usize = 0x1000_0000;

/// Return the Non-secure IDAU alias (`+0x1000_0000`) of a Secure peripheral address.
pub inline fn ra8_periph_ns_addr(secure_addr: usize) usize {
    return secure_addr | ra8_periph_ns_alias_offset;
}

/// Select the Secure or Non-secure alias of a peripheral base address.
pub inline fn ra8_periph_base(secure_addr: usize, ns: bool) usize {
    return if (ns) ra8_periph_ns_addr(secure_addr) else secure_addr;
}
