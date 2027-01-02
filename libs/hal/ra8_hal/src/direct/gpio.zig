//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the rest of the GPIO driver (RA8FW-767), which replaces
//! gpio: pin init, peripheral routing, external IRQ attach/detach and
//! the default pin interface. Pin-level ops are in gpio_pins.zig and
//! ra8_gpio_release in forwarders.zig. Logic is in internal/gpio_pins.zig.

const std = @import("std");
const common = @import("../hal_common.zig");
const gp = @import("../internal/gpio_pins.zig");

const tag = "GPIO";
const ok = common.ok;

const IcuCfg = extern struct { sense: u8, filter_div: u8, filter_en: bool };

/// Mirror of ra8_gpio_irq_cfg_t.
pub const IrqCfg = extern struct { pull: u8, sense: u8, filter_div: u8, filter_en: bool, priority: u8 };

pub const Handler = *const fn (?*anyopaque) void;

const ra8_pin_validator_claim = common.pinClaim;
const ra8_pin_validator_release = common.pinRelease;
inline fn ra8_icu_configure_irq_pin(_p0: u8, _p1: *const IcuCfg) u16 {
    const target = @import("icu.zig").ra8_icu_configure_irq_pin;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_isr_register(_p0: u16, _p1: Handler, _p2: ?*anyopaque, _p3: u8, _p4: ?*u16) u16 {
    const target = @import("../isr.zig").ra8_isr_register;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_isr_unregister(_p0: u16) u16 {
    const target = @import("../isr.zig").ra8_isr_unregister;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
const ra8_gpio_write = @import("gpio_pins.zig").ra8_gpio_write;
const ra8_gpio_read = @import("gpio_pins.zig").ra8_gpio_read;
const ra8_gpio_toggle = @import("gpio_pins.zig").ra8_gpio_toggle;
const ra8_gpio_release = @import("forwarders.zig").ra8_gpio_release;

const icu_off = IcuCfg{ .sense = 0, .filter_div = 0, .filter_en = false };

const Hw = common.AbsMmio;

const Decoded = union(enum) { pin: gp.Pin, err: u16 };

fn decode(pin: u16) Decoded {
    return switch (gp.decode(pin)) {
        .pin => |p| .{ .pin = p },
        .err => |e| .{ .err = if (e == .invalid_port) 0x206 else 0x207 },
    };
}

/// Range check, then claim for `owner`; returns the decoded pin or an error.
fn claim(pin: u16, owner: [:0]const u8) Decoded {
    const d = decode(pin);
    if (d == .err) return d;
    const err = ra8_pin_validator_claim(pin, owner.ptr);
    if (err != ok) return .{ .err = err };
    return d;
}

fn initPin(pin: u16, value: u32, msg: [:0]const u8) u16 {
    const p = switch (claim(pin, tag)) {
        .pin => |v| v,
        .err => |e| {
            common.logErrorVal(tag, "claim failed", e);
            return e;
        },
    };
    gp.program(Hw{}, gp.pfsAddr(p), &.{value});
    common.logInfoVal(tag, msg, pin);
    return ok;
}

pub fn ra8_gpio_output_init(pin: u16, init_level: u8) u16 {
    return initPin(pin, gp.outputValue(init_level == 1), "output init pin");
}

pub fn ra8_gpio_input_init(pin: u16, pull: u8) u16 {
    return initPin(pin, gp.inputValue(pull), "input init pin");
}

pub const PeripheralOpts = gp.PeripheralOpts;

pub fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: ?[*:0]const u8) u16 {
    const who = owner orelse return common.nullPtr(tag, "owner must not be nullptr");
    const d = decode(pin);
    if (d == .err) return d.err;
    const err = ra8_pin_validator_claim(pin, who);
    if (err != ok) {
        common.logErrorVal(tag, "peripheral claim failed", err);
        return err;
    }
    const steps = gp.routeSteps(psel);
    gp.program(Hw{}, gp.pfsAddr(d.pin), &steps);
    common.logInfoVal(tag, "peripheral route pin", pin);
    return ok;
}

/// Configure `(port, pin)` as an analog input (`ASEL = 1`, `PMR = 0`, `PDR = 0`, `PCR = 0`).
pub fn ra8_pfs_set_analog(port: u8, pin: u8) u16 {
    if (port > gp.port_max) return 0x206;
    if (pin > gp.pin_max) return 0x207;
    const p = gp.Pin{ .port = port, .bit = pin };
    gp.program(Hw{}, gp.pfsAddr(p), &.{gp.analogValue()});
    common.logInfoVal(tag, "analog pin", gp.encodePin(port, pin));
    return ok;
}

/// Route `(port, pin)` to peripheral `psel` with optional `NCODR` (open-drain),
/// `PCR` (pull-up), and `DSCR` (drive-strength) flags using the HUM 20.2.4 safe sequence.
pub fn ra8_pfs_set_peripheral_ex(port: u8, pin: u8, psel: u8, opts: PeripheralOpts) u16 {
    if (port > gp.port_max) return 0x206;
    if (pin > gp.pin_max) return 0x207;
    const p = gp.Pin{ .port = port, .bit = pin };
    const steps = gp.routeStepsEx(psel, opts);
    gp.program(Hw{}, gp.pfsAddr(p), &steps);
    common.logInfoVal(tag, "peripheral route ex pin", gp.encodePin(port, pin));
    return ok;
}

/// Claim packed `pin` (`(port << 8) | bit`) for `owner` and route to peripheral `psel`
/// with optional `NCODR` / `PCR` / `DSCR` flags.
pub fn ra8_pfs_route_peripheral_ex(pin: u16, psel: u8, opts: PeripheralOpts, owner: ?[*:0]const u8) u16 {
    const who = owner orelse return common.nullPtr(tag, "owner must not be nullptr");
    const d = decode(pin);
    if (d == .err) return d.err;
    const err = ra8_pin_validator_claim(pin, who);
    if (err != ok) {
        common.logErrorVal(tag, "peripheral claim failed", err);
        return err;
    }
    const steps = gp.routeStepsEx(psel, opts);
    gp.program(Hw{}, gp.pfsAddr(d.pin), &steps);
    common.logInfoVal(tag, "peripheral route ex pin", pin);
    return ok;
}

pub fn ra8_gpio_attach_irq(pin: u16, irq_num: u8, cfg: ?*const IrqCfg, handler: ?Handler, ctx: ?*anyopaque) u16 {
    const c = cfg orelse return common.nullPtr(tag, "cfg must not be nullptr");
    const h = handler orelse return common.nullPtr(tag, "handler must not be nullptr");
    if (irq_num > gp.irq_num_max) return common.err_invalid_arg;
    var err = ra8_gpio_input_init(pin, c.pull);
    if (err != ok) return err;
    const icu = IcuCfg{ .sense = c.sense, .filter_div = c.filter_div, .filter_en = c.filter_en };
    err = ra8_icu_configure_irq_pin(irq_num, &icu);
    if (err != ok) {
        _ = ra8_pin_validator_release(pin);
        return err;
    }
    err = ra8_isr_register(gp.irqEvent(irq_num), h, ctx, c.priority, null);
    if (err != ok) {
        _ = ra8_icu_configure_irq_pin(irq_num, &icu_off);
        _ = ra8_pin_validator_release(pin);
        return err;
    }
    common.logInfoVal(tag, "attach irq pin", pin);
    return ok;
}

pub fn ra8_gpio_detach_irq(pin: u16, irq_num: u8) u16 {
    if (irq_num > gp.irq_num_max) return common.err_invalid_arg;
    const err = ra8_isr_unregister(gp.irqEvent(irq_num));
    if (err != ok) return err;
    _ = ra8_icu_configure_irq_pin(irq_num, &icu_off);
    _ = ra8_pin_validator_release(pin);
    common.logInfoVal(tag, "detach irq pin", pin);
    return ok;
}

// ---- Default pin interface (ra8_pin_interface_t) -----------------------

pub const PinInterface = extern struct {
    output_init: ?*const fn (?*anyopaque, u16, u8) u16 = null,
    input_init: ?*const fn (?*anyopaque, u16, u8) u16 = null,
    write: ?*const fn (?*anyopaque, u16, u8) u16 = null,
    read: ?*const fn (?*anyopaque, u16, ?*u8) u16 = null,
    toggle: ?*const fn (?*anyopaque, u16) u16 = null,
    release: ?*const fn (?*anyopaque, u16) u16 = null,
    ctx: ?*anyopaque = null,
};

fn ifOutputInit(_: ?*anyopaque, pin: u16, level: u8) u16 {
    return ra8_gpio_output_init(pin, level);
}
fn ifInputInit(_: ?*anyopaque, pin: u16, pull: u8) u16 {
    return ra8_gpio_input_init(pin, pull);
}
fn ifWrite(_: ?*anyopaque, pin: u16, level: u8) u16 {
    return ra8_gpio_write(pin, level);
}
fn ifRead(_: ?*anyopaque, pin: u16, out: ?*u8) u16 {
    return ra8_gpio_read(pin, out);
}
fn ifToggle(_: ?*anyopaque, pin: u16) u16 {
    return ra8_gpio_toggle(pin);
}
fn ifRelease(_: ?*anyopaque, pin: u16) u16 {
    return ra8_gpio_release(pin);
}

pub const default_pin_interface: PinInterface = .{
    .output_init = ifOutputInit,
    .input_init = ifInputInit,
    .write = ifWrite,
    .read = ifRead,
    .toggle = ifToggle,
    .release = ifRelease,
    .ctx = null,
};

pub fn ra8_pin_interface_default() *const PinInterface {
    return &default_pin_interface;
}

test "direct gpio PFS analog and extended peripheral routing range checks" {
    try std.testing.expectEqual(@as(u16, 0x206), ra8_pfs_set_analog(15, 0));
    try std.testing.expectEqual(@as(u16, 0x207), ra8_pfs_set_analog(0, 16));
    try std.testing.expectEqual(@as(u16, 0x206), ra8_pfs_set_peripheral_ex(15, 0, 0x07, .{}));
    try std.testing.expectEqual(@as(u16, 0x207), ra8_pfs_set_peripheral_ex(0, 16, 0x07, .{ .open_drain = true }));
    try std.testing.expectEqual(common.err_null_ptr, ra8_pfs_route_peripheral_ex(0x0401, 0x07, .{}, null));
    try std.testing.expectEqual(@as(u16, 0x206), ra8_pfs_route_peripheral_ex(0x0F00, 0x07, .{}, "I2C"));
    try std.testing.expectEqual(@as(u16, 0x207), ra8_pfs_route_peripheral_ex(0x0410, 0x07, .{}, "I2C"));
}
