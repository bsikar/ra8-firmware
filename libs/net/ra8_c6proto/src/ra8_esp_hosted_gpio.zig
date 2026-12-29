//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Side-band GPIO, ICU interrupt, pull control, and wakeup-reason vtable slots.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");

const gpio_tag: [:0]const u8 = "eh_gpio";
const unwired_pin: u32 = 0xFFFFFFFF;
const mode_input: u32 = 0;
const mode_output: u32 = 1;
const pull_up_sel: u32 = 0;
const pull_down_sel: u32 = 1;
const row_max: usize = abi.ra8_esp_hosted_gpio_row_max;

comptime {
    std.debug.assert(mode_input == abi.H_GPIO_MODE_DEF_INPUT);
    std.debug.assert(mode_output == abi.H_GPIO_MODE_DEF_OUTPUT);
    std.debug.assert(pull_up_sel == abi.H_GPIO_PULL_UP);
    std.debug.assert(pull_down_sel == abi.H_GPIO_PULL_DOWN);
    std.debug.assert(abi.H_HS_INTR_EDGE <= abi.ra8_icu_irqmd_low);
    std.debug.assert(abi.H_DR_INTR_EDGE <= abi.ra8_icu_irqmd_low);
}

const IrqRow = struct {
    handler: ?*const fn (?*anyopaque) void = null,
    arg: ?*anyopaque = null,
    pin: abi.PortPin = 0,
    irq_num: u8 = 0,
    used: bool = false,
};

var irq_rows: [row_max]IrqRow = @splat(.{});
var pin_if_override: ?*const abi.Ra8PinInterface = null;

pub fn decodePin(gpio_port: ?*const anyopaque, gpio_num: u32) ?abi.PortPin {
    const port_idx: usize = @intFromPtr(gpio_port);
    if (gpio_num == unwired_pin or
        port_idx > abi.ra8_port_max or
        gpio_num > abi.ra8_pin_max)
    {
        return null;
    }
    const port_u16: u16 = @intCast(port_idx);
    const pin_u16: u16 = @intCast(gpio_num);
    return (port_u16 << 8) | pin_u16;
}

pub fn gpioDecodePin(
    gpio_port: ?*const anyopaque,
    gpio_num: u32,
    out_pin_opt: ?*abi.PortPin,
) bool {
    const out_pin = out_pin_opt orelse return false;
    if (decodePin(gpio_port, gpio_num)) |pin| {
        out_pin.* = pin;
        return true;
    }
    out_pin.* = 0xFFFF;
    return false;
}

pub fn gpioSetPinInterface(iface: ?*const abi.Ra8PinInterface) void {
    pin_if_override = iface;
}

pub fn gpioPinInterface() *const abi.Ra8PinInterface {
    return pin_if_override orelse abi.defaultPinInterface();
}

fn findIrqRow(pin: abi.PortPin) ?usize {
    for (irq_rows, 0..) |row, i| {
        if (row.used and row.pin == pin) return i;
    }
    return null;
}

fn allocIrqRow() ?usize {
    for (irq_rows, 0..) |row, i| {
        if (!row.used) return i;
    }
    return null;
}

fn isrTrampoline(ctx_opt: ?*anyopaque) void {
    const raw = ctx_opt orelse return;
    if (!std.mem.isAligned(@intFromPtr(raw), @alignOf(IrqRow))) return;
    const row: *const IrqRow = @ptrCast(@alignCast(raw));
    if (!row.used) return;
    if (row.handler) |cb| cb(row.arg);
}

fn attachHardware(
    pin: abi.PortPin,
    irq_num: u8,
    sense: u8,
    handler: *const fn (?*anyopaque) void,
    arg: ?*anyopaque,
) abi.Ra8Err {
    const slot = allocIrqRow() orelse return abi.no_mem;
    irq_rows[slot] = .{
        .pin = pin,
        .handler = handler,
        .arg = arg,
        .irq_num = irq_num,
        .used = true,
    };

    const cfg: abi.Ra8GpioIrqCfg = .{
        .pull = abi.ra8_pull_none,
        .sense = sense,
        .filter_div = abi.ra8_icu_fclksel_pclkb,
        .filter_en = false,
        .priority = abi.ra8_esp_hosted_gpio_irq_priority,
    };
    const err = abi.ra8_gpio_attach_irq(pin, irq_num, &cfg, isrTrampoline, &irq_rows[slot]);
    if (err != abi.ok) {
        irq_rows[slot] = .{};
        abi.ra8_log_emit_error_val(gpio_tag, "attach_irq failed", err);
    }
    return err;
}

fn configGpioImpl(gpio_port: ?*anyopaque, gpio_num: u32, mode: u32) abi.OsiError!void {
    const pin = decodePin(gpio_port, gpio_num) orelse return error.InvalidArg;
    const pif = gpioPinInterface();
    const err: abi.Ra8Err = if (mode == mode_output) blk: {
        const init_fn = pif.output_init orelse return error.Failed;
        break :blk init_fn(pif.ctx, pin, abi.H_RESET_VAL_INACTIVE);
    } else if (mode == mode_input) blk: {
        const init_fn = pif.input_init orelse return error.Failed;
        break :blk init_fn(pif.ctx, pin, abi.ra8_pull_none);
    } else return error.InvalidArg;

    try abi.osiFromRa8Err(err);
}

fn configGpio(gpio_port: ?*anyopaque, gpio_num: u32, mode: u32) i32 {
    return abi.osiResult(configGpioImpl(gpio_port, gpio_num, mode));
}

fn configGpioAsInterruptImpl(
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    intr_type: u32,
    isr_opt: ?*const fn (?*anyopaque) void,
    arg: ?*anyopaque,
) abi.OsiError!void {
    const pin = decodePin(gpio_port, gpio_num) orelse return error.InvalidArg;
    const handler = isr_opt orelse return error.InvalidArg;
    if (intr_type > abi.ra8_icu_irqmd_low) return error.InvalidArg;
    if (findIrqRow(pin) != null) return error.Failed;

    const irq_num = abi.pinIrqNum(pin);
    const sense: u8 = @intCast(intr_type);
    const err = if (irq_num == abi.ra8_esp_hosted_irq_none)
        abi.gpioEdgeRegister(pin, sense, handler, arg)
    else
        attachHardware(pin, irq_num, sense, handler, arg);

    try abi.osiFromRa8Err(err);
}

fn configGpioAsInterrupt(
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    intr_type: u32,
    isr_opt: ?*const fn (?*anyopaque) void,
    arg: ?*anyopaque,
) i32 {
    return abi.osiResult(configGpioAsInterruptImpl(gpio_port, gpio_num, intr_type, isr_opt, arg));
}

fn teardownGpioInterruptImpl(gpio_port: ?*anyopaque, gpio_num: u32) abi.OsiError!void {
    const pin = decodePin(gpio_port, gpio_num) orelse return error.InvalidArg;
    const slot = findIrqRow(pin) orelse {
        return abi.osiFromRa8Err(abi.gpioEdgeUnregister(pin));
    };
    const err = abi.ra8_gpio_detach_irq(pin, irq_rows[slot].irq_num);
    irq_rows[slot] = .{};
    try abi.osiFromRa8Err(err);
}

fn teardownGpioInterrupt(gpio_port: ?*anyopaque, gpio_num: u32) i32 {
    return abi.osiResult(teardownGpioInterruptImpl(gpio_port, gpio_num));
}

fn readGpioImpl(gpio_port: ?*anyopaque, gpio_num: u32) abi.OsiError!i32 {
    const pin = decodePin(gpio_port, gpio_num) orelse return error.InvalidArg;
    const pif = gpioPinInterface();
    const read_fn = pif.read orelse return error.Failed;
    var level: abi.Level = abi.ra8_level_low;
    try abi.osiFromRa8Err(read_fn(pif.ctx, pin, &level));
    return if (level == abi.ra8_level_high) 1 else 0;
}

fn readGpio(gpio_port: ?*anyopaque, gpio_num: u32) i32 {
    return abi.osiValue(readGpioImpl(gpio_port, gpio_num));
}

fn writeGpioImpl(gpio_port: ?*anyopaque, gpio_num: u32, value: u32) abi.OsiError!void {
    const pin = decodePin(gpio_port, gpio_num) orelse return error.InvalidArg;
    const pif = gpioPinInterface();
    const write_fn = pif.write orelse return error.Failed;
    const level: abi.Level = if (value != 0) abi.ra8_level_high else abi.ra8_level_low;
    try abi.osiFromRa8Err(write_fn(pif.ctx, pin, level));
}

fn writeGpio(gpio_port: ?*anyopaque, gpio_num: u32, value: u32) i32 {
    return abi.osiResult(writeGpioImpl(gpio_port, gpio_num, value));
}

fn pullGpioImpl(gpio_port: ?*anyopaque, gpio_num: u32, pull_value: u32, enable: u32) abi.OsiError!void {
    const pin = decodePin(gpio_port, gpio_num) orelse return error.InvalidArg;
    if (pull_value == pull_down_sel) {
        abi.ra8_log_emit_warn(gpio_tag, "pull-down requested; RA8D2 PFS has no pull-down bit");
        return error.Failed;
    }
    if (pull_value != pull_up_sel) return error.InvalidArg;

    const pull: abi.PinPull = if (enable != 0) abi.ra8_pull_up else abi.ra8_pull_none;
    const pif = gpioPinInterface();
    if (pif.release) |rel| _ = rel(pif.ctx, pin);
    const input_init = pif.input_init orelse return error.Failed;
    try abi.osiFromRa8Err(input_init(pif.ctx, pin, pull));
}

fn pullGpio(gpio_port: ?*anyopaque, gpio_num: u32, pull_value: u32, enable: u32) i32 {
    return abi.osiResult(pullGpioImpl(gpio_port, gpio_num, pull_value, enable));
}

fn holdGpioImpl(gpio_port: ?*anyopaque, gpio_num: u32, hold_value: u32) abi.OsiError!void {
    const pin = decodePin(gpio_port, gpio_num) orelse return error.InvalidArg;
    abi.ra8_log_emit_warn(gpio_tag, "pin hold unavailable: no per-pin retention control in ra8_hal");
    abi.ra8_log_emit_info_val(gpio_tag, "hold refused for pin", pin);
    abi.ra8_log_emit_info_val(gpio_tag, "hold value requested", hold_value);
    return error.Failed;
}

fn holdGpio(gpio_port: ?*anyopaque, gpio_num: u32, hold_value: u32) i32 {
    return abi.osiResult(holdGpioImpl(gpio_port, gpio_num, hold_value));
}

fn wakeupReasonImpl() abi.WakeupReason {
    var cause: abi.ResetCause = abi.ra8_reset_cause_unknown;
    if (abi.ra8_reset_get_cause(&cause) != abi.ok) {
        return .undefined;
    }
    if (cause == abi.ra8_reset_cause_deep_sw_standby) {
        return .deep_sleep;
    }
    return .normal_reboot;
}

fn wakeupReason() i32 {
    return @backingInt(wakeupReasonImpl());
}

pub fn gpioBind(out_opt: ?*abi.HostedOsiFuncs) abi.Ra8Err {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(gpio_tag, "vtable must not be nullptr");
        return abi.null_ptr;
    };
    out._h_config_gpio = configGpio;
    out._h_config_gpio_as_interrupt = configGpioAsInterrupt;
    out._h_teardown_gpio_interrupt = teardownGpioInterrupt;
    out._h_read_gpio = readGpio;
    out._h_write_gpio = writeGpio;
    out._h_pull_gpio = pullGpio;
    out._h_hold_gpio = holdGpio;
    out._h_get_host_wakeup_or_reboot_reason = wakeupReason;
    return if (out._h_read_gpio != null) abi.ok else abi.invalid_state;
}
