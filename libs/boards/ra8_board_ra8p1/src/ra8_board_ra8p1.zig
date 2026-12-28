//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig implementation of the RA8P1 board-support layer, forwarding to
//! `internal/*` policy modules, `BoardHooks`, and `ra8_hal`.
//!
//! Ring 5 / BSP, World S. This layer never touches an MCU register itself;
//! `ra8_gpio_*`, `ra8_pfs_route_peripheral`, `ra8_icu_configure_irq_pin` and
//! `ra8_sci_*` carry every register write, and each of those HAL entry points
//! carries its own RA8P1-identical HUM citation (chip HUM R01UH1064EJ).

const console_mod = @import("internal/console.zig");
const hooks = @import("internal/hooks.zig");
const identity = @import("internal/identity.zig");
const pins = @import("internal/pins.zig");
const sci_hal = @import("internal/sci_hal.zig");
const vocab = @import("internal/vocab.zig");

const Err = vocab.Err;
pub const ErrCode = vocab.ErrCode;
const Level = vocab.Level;
const Pull = vocab.Pull;

const hal_abi = @import("ra8_hal").abi;
const IcuIrqCfg = hooks.IcuIrqCfg;

fn ra8_gpio_output_init(pin: u16, init_level: u8) ErrCode {
    if (hooks.get().gpio_output_init) |cb| return cb(pin, init_level);
    return hal_abi.ra8_gpio_output_init(pin, init_level);
}
fn ra8_gpio_input_init(pin: u16, pull: u8) ErrCode {
    if (hooks.get().gpio_input_init) |cb| return cb(pin, pull);
    return hal_abi.ra8_gpio_input_init(pin, pull);
}
fn ra8_gpio_write(pin: u16, level: u8) ErrCode {
    if (hooks.get().gpio_write) |cb| return cb(pin, level);
    return hal_abi.ra8_gpio_write(pin, level);
}
fn ra8_gpio_read(pin: u16, out_level: *u8) ErrCode {
    if (hooks.get().gpio_read) |cb| return cb(pin, out_level);
    return hal_abi.ra8_gpio_read(pin, out_level);
}
fn ra8_gpio_toggle(pin: u16) ErrCode {
    if (hooks.get().gpio_toggle) |cb| return cb(pin);
    return hal_abi.ra8_gpio_toggle(pin);
}
fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: *const IcuIrqCfg) ErrCode {
    if (hooks.get().icu_configure_irq_pin) |cb| return cb(irq_num, cfg);
    return hal_abi.ra8_icu_configure_irq_pin(irq_num, cfg);
}
fn ra8_isr_register(event: u16, handler: hooks.IsrHandler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) ErrCode {
    if (hooks.get().isr_register) |cb| return cb(event, handler, ctx, priority, out_slot);
    return hal_abi.ra8_isr_register(event, handler, ctx, priority, out_slot);
}

/// ICU encodings the switch IRQ uses: falling edge, filter sampled at PCLKB.
const IcuMode = struct {
    const irqmd_falling: u8 = 0;
    const fclksel_pclkb: u8 = 0;
};

/// Default ISR priority matching the RA8 ISR HAL.
const isr_prio_default: u8 = 8;

/// `ra8_board_info_t`.
pub const BoardInfo = extern struct {
    name: [*:0]const u8,
    doc_rev: [*:0]const u8,
    mcu: [*:0]const u8,
};

pub const board_name: [*:0]const u8 = identity.Board.name;
pub const board_doc_rev: [*:0]const u8 = identity.Board.doc_rev;
pub const board_mcu: [*:0]const u8 = identity.Board.mcu;

pub fn getInfo(out: ?*BoardInfo) ErrCode {
    const info = out orelse return Err.invalid_arg;
    info.* = .{
        .name = board_name,
        .doc_rev = board_doc_rev,
        .mcu = board_mcu,
    };
    return Err.ok;
}

pub fn ledPin(led: u8, out_pin: ?*u16) ErrCode {
    const slot = out_pin orelse return Err.invalid_arg;
    slot.* = pins.ledPin(led) orelse return Err.invalid_arg;
    return Err.ok;
}

pub fn ledInit(led: u8) ErrCode {
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_output_init(pin, Level.low);
}

pub fn ledOn(led: u8) ErrCode {
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_write(pin, Level.high);
}

pub fn ledOff(led: u8) ErrCode {
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_write(pin, Level.low);
}

pub fn ledToggle(led: u8) ErrCode {
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_toggle(pin);
}

pub fn swPin(sw: u8, out_pin: ?*u16) ErrCode {
    const slot = out_pin orelse return Err.invalid_arg;
    slot.* = pins.swPin(sw) orelse return Err.invalid_arg;
    return Err.ok;
}

pub fn swInit(sw: u8) ErrCode {
    const pin = pins.swPin(sw) orelse return Err.invalid_arg;
    return ra8_gpio_input_init(pin, Pull.up);
}

pub fn swRead(sw: u8, out_pressed: ?*u8) ErrCode {
    const slot = out_pressed orelse return Err.invalid_arg;
    const pin = pins.swPin(sw) orelse return Err.invalid_arg;

    var level: u8 = Level.high;
    const err = ra8_gpio_read(pin, &level);
    // GCOVR_EXCL_LINE -- static board pins cannot fail validation
    if (err != Err.ok) return err;

    slot.* = @intFromBool(pins.pressed(level));
    return Err.ok;
}

pub fn swAttachIrq(
    sw: u8,
    cb: hooks.IsrHandler,
    ctx: ?*anyopaque,
) ErrCode {
    const handler = cb orelse return Err.invalid_arg;
    const irq_num = pins.swIrqNum(sw) orelse return Err.invalid_arg;

    // Step 1: falling-edge detection so a press (active-low) latches the
    // IRQCR channel; the digital filter samples at PCLKB to debounce contact
    // bounce (HUM R01UH1064EJ Ch 14 "Interrupt Controller Unit").
    const cfg = IcuIrqCfg{
        .sense = IcuMode.irqmd_falling,
        .filter_div = IcuMode.fclksel_pclkb,
        .filter_en = true,
    };
    const icu_err = ra8_icu_configure_irq_pin(irq_num, &cfg);
    // GCOVR_EXCL_LINE -- IRQ12/13 are well inside the 32-channel limit
    if (icu_err != Err.ok) return icu_err;

    // Step 2: route the channel's ELC event through an IELSR slot and enable
    // the matching NVIC line. SW1 -> IRQ13, SW2 -> IRQ12 (provisional).
    const event = pins.swEvent(sw) orelse return Err.invalid_arg;
    return ra8_isr_register(event, handler, ctx, isr_prio_default, null);
}

var console: console_mod.Console(sci_hal) = .{};

pub fn consoleInit(baud: u32) ErrCode {
    return console.init(baud);
}

pub fn consoleWrite(data: ?[*]const u8, len: usize) ErrCode {
    return console.write(data, len);
}

pub fn consoleRead(out: ?[*]u8, cap: usize, out_len: ?*usize) ErrCode {
    return console.read(out, cap, out_len);
}

pub fn consoleFlush() ErrCode {
    return console.flush();
}

test "ra8_board_ra8p1 pure-Zig impl dispatches through BoardHooks" {
    const std = @import("std");
    const Fake = struct {
        var toggled: u16 = 0;
        fn toggle(pin: u16) ErrCode {
            toggled = pin;
            return Err.ok;
        }
    };
    hooks.reset();
    defer hooks.reset();
    hooks.set(.{ .gpio_toggle = &Fake.toggle });
    try std.testing.expectEqual(Err.ok, ledToggle(0));
    try std.testing.expectEqual(pins.ledPin(0).?, Fake.toggled);
}
