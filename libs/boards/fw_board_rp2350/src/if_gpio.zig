//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RP2350 GPIO HAL adapter implementing the neutral `libs/core/if` `fw_if_api.gpio`
//! interface (SIO + IO_BANK0 + PADS_BANK0, pins 0..29) (RA8FW-1829).

const std = @import("std");
const builtin = @import("builtin");
const fw_if_api = @import("fw_if_api");

const core = fw_if_api.err;
const gpio = fw_if_api.gpio;

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

/// RP2350A bank-0 GPIO count (GPIO0..GPIO29; GPIO25 is Pico 2 LED).
pub const pin_count: usize = 30;
pub const led_pin: u16 = 25;

/// RP2350 GPIO register bases (RP2350 Datasheet Ch. 3.1 / Ch. 9.11).
pub const regs = struct {
    pub const io_bank0_base: usize = 0x4002_8000;
    pub const pads_bank0_base: usize = 0x4003_8000;
    pub const sio_base: usize = 0xD000_0000;

    pub const sio_gpio_in: usize = sio_base + 0x004;
    pub const sio_gpio_out_set: usize = sio_base + 0x018;
    pub const sio_gpio_out_clr: usize = sio_base + 0x020;
    pub const sio_gpio_oe_set: usize = sio_base + 0x038;
    pub const sio_gpio_oe_clr: usize = sio_base + 0x040;

    /// IO_BANK0 GPIOx_CTRL funcsel = 5 (SIO).
    pub const funcsel_sio: u32 = 5;
    /// PADS_BANK0 bits: IE (bit 6), PUE (bit 3), PDE (bit 2), OD (bit 7), ISO (bit 8).
    pub const pad_ie: u32 = 1 << 6;
    pub const pad_pue: u32 = 1 << 3;
    pub const pad_pde: u32 = 1 << 2;
    pub const pad_drive_4ma: u32 = 1 << 4;

    pub fn ioCtrlAddr(pin: u16) usize {
        return io_bank0_base + 4 + @as(usize, pin) * 8;
    }

    pub fn padCtrlAddr(pin: u16) usize {
        return pads_bank0_base + 4 + @as(usize, pin) * 4;
    }
};

/// Compute the RP2350 `PADS_BANK0` register word for a neutral `gpio.PinCfg`.
fn encodePadConfig(cfg: gpio.PinCfg) u32 {
    var val: u32 = regs.pad_ie | regs.pad_drive_4ma;
    if (cfg.pull == gpio.Pull.up) {
        val |= regs.pad_pue;
    } else if (cfg.pull == gpio.Pull.down) {
        val |= regs.pad_pde;
    }
    return val;
}

pub const PinMode = enum(u8) {
    unconfigured = 0,
    input = 1,
    output = 2,
};

/// Caller-owned RP2350 GPIO controller state. On host targets (or when
/// `hardware_mmio == false`) reads and writes operate against the shadow
/// registers so every adapter path is deterministically host-testable.
pub const Controller = struct {
    modes: [pin_count]PinMode = @splat(.unconfigured),
    shadow_pad_cfg: [pin_count]u32 = @splat(0),
    shadow_out: u32 = 0,
    shadow_in: u32 = 0,
    hardware_mmio: bool = is_cortex_m33,

    pub fn init(hardware_mmio: bool) Controller {
        return .{ .hardware_mmio = hardware_mmio and is_cortex_m33 };
    }

    pub fn bind(self: *Controller, out: *gpio.Gpio) core.Err {
        return gpio.bind(out, &vtable, self);
    }

    pub fn configurePin(self: *Controller, pin: u16, cfg: gpio.PinCfg) core.Err {
        if (pin >= pin_count) return core.err_not_found;
        if (cfg.pull >= gpio.Pull.count) return core.err_invalid_arg;
        const mode: PinMode = switch (cfg.direction) {
            gpio.Direction.input => .input,
            gpio.Direction.output => .output,
            else => return core.err_invalid_arg,
        };

        const pad_word = encodePadConfig(cfg);
        self.shadow_pad_cfg[pin] = pad_word;
        self.modes[pin] = mode;

        if (self.hardware_mmio) {
            const bit: u32 = @as(u32, 1) << @intCast(pin);
            @as(*volatile u32, @ptrFromInt(regs.padCtrlAddr(pin))).* = pad_word;
            @as(*volatile u32, @ptrFromInt(regs.ioCtrlAddr(pin))).* = regs.funcsel_sio;
            if (mode == .output) {
                @as(*volatile u32, @ptrFromInt(regs.sio_gpio_oe_set)).* = bit;
            } else {
                @as(*volatile u32, @ptrFromInt(regs.sio_gpio_oe_clr)).* = bit;
            }
        }
        return core.ok;
    }

    pub fn writePin(self: *Controller, pin: u16, value: bool) core.Err {
        if (pin >= pin_count) return core.err_not_found;
        if (self.modes[pin] != .output) return core.err_invalid_state;

        const bit: u32 = @as(u32, 1) << @intCast(pin);
        if (value) {
            self.shadow_out |= bit;
            self.shadow_in |= bit;
            if (self.hardware_mmio) {
                @as(*volatile u32, @ptrFromInt(regs.sio_gpio_out_set)).* = bit;
            }
        } else {
            self.shadow_out &= ~bit;
            self.shadow_in &= ~bit;
            if (self.hardware_mmio) {
                @as(*volatile u32, @ptrFromInt(regs.sio_gpio_out_clr)).* = bit;
            }
        }
        return core.ok;
    }

    pub fn readPin(self: *const Controller, pin: u16, out_value: ?*bool) core.Err {
        const dst = out_value orelse return core.err_invalid_arg;
        if (pin >= pin_count) return core.err_not_found;
        if (self.modes[pin] == .unconfigured) return core.err_invalid_state;

        const bit: u32 = @as(u32, 1) << @intCast(pin);
        const raw = if (self.hardware_mmio)
            @as(*volatile u32, @ptrFromInt(regs.sio_gpio_in)).*
        else
            self.shadow_in;
        dst.* = (raw & bit) != 0;
        return core.ok;
    }
};

fn ifaceConfigure(ctx: ?*anyopaque, pin: u16, cfg: gpio.PinCfg) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.configurePin(pin, cfg);
}

fn ifaceWrite(ctx: ?*anyopaque, pin: u16, value: bool) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.writePin(pin, value);
}

fn ifaceRead(ctx: ?*anyopaque, pin: u16, out_value: ?*bool) callconv(.c) core.Err {
    const ctrl: *const Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.readPin(pin, out_value);
}

pub const vtable: gpio.Iface = .{
    .configure = &ifaceConfigure,
    .write = &ifaceWrite,
    .read = &ifaceRead,
};

test "RP2350 GPIO adapter binds to fw_if_api.gpio and enforces pin state" {
    var ctrl = Controller.init(false);
    var handle: gpio.Gpio = .{ .iface = null, .ctx = null, .bound = false };
    try std.testing.expectEqual(core.ok, ctrl.bind(&handle));

    // Unconfigured pin write fails.
    try std.testing.expectEqual(core.err_invalid_state, gpio.write(&handle, led_pin, true));
    // Out-of-range pin fails with not_found.
    try std.testing.expectEqual(
        core.err_not_found,
        gpio.configure(&handle, 40, .{ .direction = gpio.Direction.output, .pull = gpio.Pull.none }),
    );

    // Configure LED pin as output, drive high and read back.
    try std.testing.expectEqual(
        core.ok,
        gpio.configure(&handle, led_pin, .{ .direction = gpio.Direction.output, .pull = gpio.Pull.none }),
    );
    try std.testing.expectEqual(core.ok, gpio.write(&handle, led_pin, true));
    var level = false;
    try std.testing.expectEqual(core.ok, gpio.read(&handle, led_pin, &level));
    try std.testing.expect(level);

    // Configure input with pull-up and verify pad register encoding.
    try std.testing.expectEqual(
        core.ok,
        gpio.configure(&handle, 2, .{ .direction = gpio.Direction.input, .pull = gpio.Pull.up }),
    );
    try std.testing.expect((ctrl.shadow_pad_cfg[2] & regs.pad_pue) != 0);
    try std.testing.expectEqual(core.err_invalid_state, gpio.write(&handle, 2, true));
}

test "inline gpio encodePadConfig encodes pull-up, pull-down, and floating pads" {
    const none_word = encodePadConfig(.{ .direction = gpio.Direction.input, .pull = gpio.Pull.none });
    const up_word = encodePadConfig(.{ .direction = gpio.Direction.input, .pull = gpio.Pull.up });
    const down_word = encodePadConfig(.{ .direction = gpio.Direction.input, .pull = gpio.Pull.down });
    try std.testing.expectEqual(regs.pad_ie | regs.pad_drive_4ma, none_word);
    try std.testing.expectEqual(none_word | regs.pad_pue, up_word);
    try std.testing.expectEqual(none_word | regs.pad_pde, down_word);
}
