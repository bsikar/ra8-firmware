//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Side-band GPIO, ICU interrupt, pull control, and wakeup-reason vtable slots.

const std = @import("std");
const abi = @import("esp_hosted_types");

const gpio_tag: [*:0]const u8 = "eh_gpio";
const unwired_pin: u32 = 0xFFFFFFFF;
const mode_input: u32 = 0;
const mode_output: u32 = 1;
const pull_up_sel: u32 = 0;
const pull_down_sel: u32 = 1;
const row_max: usize = abi.k_ra8_esp_hosted_gpio_row_max;

comptime {
    std.debug.assert(mode_input == abi.H_GPIO_MODE_DEF_INPUT);
    std.debug.assert(mode_output == abi.H_GPIO_MODE_DEF_OUTPUT);
    std.debug.assert(pull_up_sel == abi.H_GPIO_PULL_UP);
    std.debug.assert(pull_down_sel == abi.H_GPIO_PULL_DOWN);
    std.debug.assert(abi.H_HS_INTR_EDGE <= abi.k_ra8_icu_irqmd_low);
    std.debug.assert(abi.H_DR_INTR_EDGE <= abi.k_ra8_icu_irqmd_low);
}

const IrqRow = struct {
    handler: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    pin: abi.ra8_port_pin_t = 0,
    irq_num: u8 = 0,
    used: bool = false,
};

var irq_rows: [row_max]IrqRow = @splat(.{});
var pin_if_override: ?*const abi.Ra8PinInterface = null;

pub export fn priv_ra8_esp_hosted_gpio_decode_pin(
    gpio_port: ?*const anyopaque,
    gpio_num: u32,
    out_pin_opt: ?*abi.ra8_port_pin_t,
) callconv(.c) bool {
    const out_pin = out_pin_opt orelse return false;
    const port_idx: usize = @intFromPtr(gpio_port);
    if (gpio_num == unwired_pin or
        port_idx > abi.k_ra8_port_max or
        gpio_num > abi.k_ra8_pin_max)
    {
        out_pin.* = abi.k_ra8_pin_none;
        return false;
    }
    const port_u16: u16 = @intCast(port_idx);
    const pin_u16: u16 = @intCast(gpio_num);
    out_pin.* = (port_u16 << 8) | pin_u16;
    return true;
}

pub export fn priv_ra8_esp_hosted_gpio_set_pin_interface(iface: ?*const abi.Ra8PinInterface) callconv(.c) void {
    pin_if_override = iface;
}

pub export fn priv_ra8_esp_hosted_gpio_pin_interface() callconv(.c) *const abi.Ra8PinInterface {
    return pin_if_override orelse &abi.g_ra8_gpio_pin_interface;
}

fn findIrqRow(pin: abi.ra8_port_pin_t) usize {
    for (irq_rows, 0..) |row, i| {
        if (row.used and row.pin == pin) return i;
    }
    return row_max;
}

fn allocIrqRow() usize {
    for (irq_rows, 0..) |row, i| {
        if (!row.used) return i;
    }
    return row_max;
}

fn isrTrampoline(ctx_opt: ?*anyopaque) callconv(.c) void {
    const raw = ctx_opt orelse return;
    if (!std.mem.isAligned(@intFromPtr(raw), @alignOf(IrqRow))) return;
    const row: *const IrqRow = @ptrCast(@alignCast(raw));
    if (!row.used) return;
    if (row.handler) |cb| cb(row.arg);
}

fn attachHardware(
    pin: abi.ra8_port_pin_t,
    irq_num: u8,
    sense: u8,
    handler: *const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) abi.ra8_err_t {
    const slot = allocIrqRow();
    if (slot >= row_max) return abi.k_ra8_err_no_mem;
    irq_rows[slot] = .{
        .pin = pin,
        .handler = handler,
        .arg = arg,
        .irq_num = irq_num,
        .used = true,
    };

    const cfg: abi.Ra8GpioIrqCfg = .{
        .pull = abi.k_ra8_pull_none,
        .sense = sense,
        .filter_div = abi.k_ra8_icu_fclksel_pclkb,
        .filter_en = false,
        .priority = abi.k_ra8_esp_hosted_gpio_irq_priority,
    };
    const err = abi.ra8_gpio_attach_irq(pin, irq_num, &cfg, isrTrampoline, &irq_rows[slot]);
    if (err != abi.k_ra8_ok) {
        irq_rows[slot] = .{};
        abi.ra8_log_emit_error_val(gpio_tag, "attach_irq failed", err);
    }
    return err;
}

fn configGpio(gpio_port: ?*anyopaque, gpio_num: u32, mode: u32) callconv(.c) i32 {
    var pin: abi.ra8_port_pin_t = abi.k_ra8_pin_none;
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return abi.RET_INVALID;
    }
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    const err: abi.ra8_err_t = if (mode == mode_output) blk: {
        const init_fn = pif.output_init orelse return abi.RET_FAIL;
        break :blk init_fn(pif.ctx, pin, abi.H_RESET_VAL_INACTIVE);
    } else if (mode == mode_input) blk: {
        const init_fn = pif.input_init orelse return abi.RET_FAIL;
        break :blk init_fn(pif.ctx, pin, abi.k_ra8_pull_none);
    } else return abi.RET_INVALID;

    return if (err == abi.k_ra8_ok) abi.RET_OK else abi.RET_FAIL;
}

fn configGpioAsInterrupt(
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    intr_type: u32,
    isr_opt: ?*const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) callconv(.c) i32 {
    var pin: abi.ra8_port_pin_t = abi.k_ra8_pin_none;
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return abi.RET_INVALID;
    }
    const handler = isr_opt orelse return abi.RET_INVALID;
    if (intr_type > abi.k_ra8_icu_irqmd_low) return abi.RET_INVALID;
    if (findIrqRow(pin) < row_max) return abi.RET_FAIL;

    const irq_num = abi.ra8_esp_hosted_pin_irq_num(pin);
    const sense: u8 = @intCast(intr_type);
    const err = if (irq_num == abi.k_ra8_esp_hosted_irq_none)
        abi.priv_ra8_esp_hosted_gpio_edge_register(pin, sense, handler, arg)
    else
        attachHardware(pin, irq_num, sense, handler, arg);

    return if (err == abi.k_ra8_ok) abi.RET_OK else abi.RET_FAIL;
}

fn teardownGpioInterrupt(gpio_port: ?*anyopaque, gpio_num: u32) callconv(.c) i32 {
    var pin: abi.ra8_port_pin_t = abi.k_ra8_pin_none;
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return abi.RET_INVALID;
    }
    const slot = findIrqRow(pin);
    if (slot >= row_max) {
        return if (abi.priv_ra8_esp_hosted_gpio_edge_unregister(pin) == abi.k_ra8_ok)
            abi.RET_OK
        else
            abi.RET_FAIL;
    }
    const err = abi.ra8_gpio_detach_irq(pin, irq_rows[slot].irq_num);
    irq_rows[slot] = .{};
    return if (err == abi.k_ra8_ok) abi.RET_OK else abi.RET_FAIL;
}

fn readGpio(gpio_port: ?*anyopaque, gpio_num: u32) callconv(.c) i32 {
    var pin: abi.ra8_port_pin_t = abi.k_ra8_pin_none;
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return abi.RET_INVALID;
    }
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    const read_fn = pif.read orelse return abi.RET_FAIL;
    var level: abi.ra8_level_t = abi.k_ra8_level_low;
    if (read_fn(pif.ctx, pin, &level) != abi.k_ra8_ok) return abi.RET_FAIL;
    return if (level == abi.k_ra8_level_high) 1 else 0;
}

fn writeGpio(gpio_port: ?*anyopaque, gpio_num: u32, value: u32) callconv(.c) i32 {
    var pin: abi.ra8_port_pin_t = abi.k_ra8_pin_none;
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return abi.RET_INVALID;
    }
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    const write_fn = pif.write orelse return abi.RET_FAIL;
    const level: abi.ra8_level_t = if (value != 0) abi.k_ra8_level_high else abi.k_ra8_level_low;
    return if (write_fn(pif.ctx, pin, level) == abi.k_ra8_ok) abi.RET_OK else abi.RET_FAIL;
}

fn pullGpio(gpio_port: ?*anyopaque, gpio_num: u32, pull_value: u32, enable: u32) callconv(.c) i32 {
    var pin: abi.ra8_port_pin_t = abi.k_ra8_pin_none;
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return abi.RET_INVALID;
    }
    if (pull_value == pull_down_sel) {
        abi.ra8_log_emit_warn(gpio_tag, "pull-down requested; RA8D2 PFS has no pull-down bit");
        return abi.RET_FAIL;
    }
    if (pull_value != pull_up_sel) return abi.RET_INVALID;

    const pull: abi.ra8_pin_pull_t = if (enable != 0) abi.k_ra8_pull_up else abi.k_ra8_pull_none;
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    if (pif.release) |rel| _ = rel(pif.ctx, pin);
    const input_init = pif.input_init orelse return abi.RET_FAIL;
    return if (input_init(pif.ctx, pin, pull) == abi.k_ra8_ok) abi.RET_OK else abi.RET_FAIL;
}

fn holdGpio(gpio_port: ?*anyopaque, gpio_num: u32, hold_value: u32) callconv(.c) i32 {
    var pin: abi.ra8_port_pin_t = abi.k_ra8_pin_none;
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return abi.RET_INVALID;
    }
    abi.ra8_log_emit_warn(gpio_tag, "pin hold unavailable: no per-pin retention control in ra8_hal");
    abi.ra8_log_emit_info_val(gpio_tag, "hold refused for pin", pin);
    abi.ra8_log_emit_info_val(gpio_tag, "hold value requested", hold_value);
    return abi.RET_FAIL;
}

fn wakeupReason() callconv(.c) i32 {
    var cause: abi.ra8_reset_cause_t = abi.k_ra8_reset_cause_unknown;
    if (abi.ra8_reset_get_cause(&cause) != abi.k_ra8_ok) {
        return abi.HOSTED_WAKEUP_UNDEFINED;
    }
    if (cause == abi.k_ra8_reset_cause_deep_sw_standby) {
        return abi.HOSTED_WAKEUP_DEEP_SLEEP;
    }
    return abi.HOSTED_WAKEUP_NORMAL_REBOOT;
}

pub export fn priv_ra8_esp_hosted_gpio_bind(out_opt: ?*abi.HostedOsiFuncs) callconv(.c) abi.ra8_err_t {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(gpio_tag, "vtable must not be nullptr");
        return abi.k_ra8_err_null_ptr;
    };
    out._h_config_gpio = configGpio;
    out._h_config_gpio_as_interrupt = configGpioAsInterrupt;
    out._h_teardown_gpio_interrupt = teardownGpioInterrupt;
    out._h_read_gpio = readGpio;
    out._h_write_gpio = writeGpio;
    out._h_pull_gpio = pullGpio;
    out._h_hold_gpio = holdGpio;
    out._h_get_host_wakeup_or_reboot_reason = wakeupReason;
    return if (out._h_read_gpio != null) abi.k_ra8_ok else abi.k_ra8_err_invalid_state;
}
