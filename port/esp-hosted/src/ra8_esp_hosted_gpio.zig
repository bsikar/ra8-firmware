//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Side-band GPIO, ICU interrupt, pull control, and wakeup-reason vtable slots.

const std = @import("std");
const c = @import("c");

const gpio_tag: [*:0]const u8 = "eh_gpio";
const unwired_pin: u32 = 0xFFFFFFFF;
const mode_input: u32 = 0;
const mode_output: u32 = 1;
const pull_up_sel: u32 = 0;
const pull_down_sel: u32 = 1;
const row_max: usize = c.k_ra8_esp_hosted_gpio_row_max;

comptime {
    std.debug.assert(mode_input == @as(u32, c.H_GPIO_MODE_DEF_INPUT));
    std.debug.assert(mode_output == @as(u32, c.H_GPIO_MODE_DEF_OUTPUT));
    std.debug.assert(pull_up_sel == @as(u32, c.H_GPIO_PULL_UP));
    std.debug.assert(pull_down_sel == @as(u32, c.H_GPIO_PULL_DOWN));
    std.debug.assert(@as(u8, c.H_HS_INTR_EDGE) <= @as(u8, c.k_ra8_icu_irqmd_low));
    std.debug.assert(@as(u8, c.H_DR_INTR_EDGE) <= @as(u8, c.k_ra8_icu_irqmd_low));
}

const IrqRow = struct {
    handler: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    pin: c.ra8_port_pin_t = 0,
    irq_num: u8 = 0,
    used: bool = false,
};

extern const g_ra8_gpio_pin_interface: c.ra8_pin_interface_t;

var irq_rows: [row_max]IrqRow = @splat(.{});
var pin_if_override: ?*const c.ra8_pin_interface_t = null;

pub export fn priv_ra8_esp_hosted_gpio_decode_pin(
    gpio_port: ?*const anyopaque,
    gpio_num: u32,
    out_pin_opt: ?*c.ra8_port_pin_t,
) callconv(.c) bool {
    const out_pin = out_pin_opt orelse return false;
    const port_idx: usize = @intFromPtr(gpio_port);
    if (gpio_num == unwired_pin or
        port_idx > @as(usize, c.k_ra8_port_max) or
        gpio_num > @as(u32, c.k_ra8_pin_max))
    {
        return false;
    }
    const port_u16: u16 = @intCast(port_idx);
    const pin_u16: u16 = @intCast(gpio_num);
    out_pin.* = (port_u16 << 8) | pin_u16;
    return true;
}

pub export fn priv_ra8_esp_hosted_gpio_set_pin_interface(iface: ?*const c.ra8_pin_interface_t) callconv(.c) void {
    pin_if_override = iface;
}

pub export fn priv_ra8_esp_hosted_gpio_pin_interface() callconv(.c) *const c.ra8_pin_interface_t {
    return pin_if_override orelse &g_ra8_gpio_pin_interface;
}

fn findIrqRow(pin: c.ra8_port_pin_t) usize {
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
    const row: *const IrqRow = @ptrCast(@alignCast(ctx_opt orelse return));
    if (row.handler) |cb| cb(row.arg);
}

fn attachHardware(
    pin: c.ra8_port_pin_t,
    irq_num: u8,
    sense: u8,
    handler: *const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) c.ra8_err_t {
    const slot = allocIrqRow();
    if (slot >= row_max) return c.k_ra8_err_no_mem;
    irq_rows[slot] = .{
        .pin = pin,
        .handler = handler,
        .arg = arg,
        .irq_num = irq_num,
        .used = true,
    };

    const cfg: c.ra8_gpio_irq_cfg_t = .{
        .pull = c.k_ra8_pull_none,
        .sense = @intCast(sense),
        .filter_div = c.k_ra8_icu_fclksel_pclkb,
        .filter_en = false,
        .priority = @intCast(c.k_ra8_esp_hosted_gpio_irq_priority),
    };
    const err = c.ra8_gpio_attach_irq(pin, irq_num, &cfg, isrTrampoline, &irq_rows[slot]);
    if (err != c.k_ra8_ok) {
        irq_rows[slot] = .{};
        c.ra8_log_emit_error_val(gpio_tag, "attach_irq failed", err);
    }
    return err;
}

fn configGpio(gpio_port: ?*anyopaque, gpio_num: u32, mode: u32) callconv(.c) c_int {
    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return @intCast(c.RET_INVALID);
    }
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    const err: c.ra8_err_t = if (mode == mode_output) blk: {
        const init_fn = pif.output_init orelse return @intCast(c.RET_FAIL);
        break :blk init_fn(pif.ctx, pin, @intCast(c.H_RESET_VAL_INACTIVE));
    } else if (mode == mode_input) blk: {
        const init_fn = pif.input_init orelse return @intCast(c.RET_FAIL);
        break :blk init_fn(pif.ctx, pin, c.k_ra8_pull_none);
    } else return @intCast(c.RET_INVALID);

    return if (err == c.k_ra8_ok) @intCast(c.RET_OK) else @intCast(c.RET_FAIL);
}

fn configGpioAsInterrupt(
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    intr_type: u32,
    isr_opt: ?*const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) callconv(.c) c_int {
    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return @intCast(c.RET_INVALID);
    }
    const handler = isr_opt orelse return @intCast(c.RET_INVALID);
    if (intr_type > @as(u32, @intCast(c.k_ra8_icu_irqmd_low))) return @intCast(c.RET_INVALID);
    if (findIrqRow(pin) < row_max) return @intCast(c.RET_FAIL);

    const irq_num = c.ra8_esp_hosted_pin_irq_num(pin);
    const sense: u8 = @intCast(intr_type);
    const err = if (irq_num == @as(u8, @intCast(c.k_ra8_esp_hosted_irq_none)))
        c.priv_ra8_esp_hosted_gpio_edge_register(pin, sense, handler, arg)
    else
        attachHardware(pin, irq_num, sense, handler, arg);

    return if (err == c.k_ra8_ok) @intCast(c.RET_OK) else @intCast(c.RET_FAIL);
}

fn teardownGpioInterrupt(gpio_port: ?*anyopaque, gpio_num: u32) callconv(.c) c_int {
    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return @intCast(c.RET_INVALID);
    }
    const slot = findIrqRow(pin);
    if (slot >= row_max) {
        return if (c.priv_ra8_esp_hosted_gpio_edge_unregister(pin) == c.k_ra8_ok)
            @intCast(c.RET_OK)
        else
            @intCast(c.RET_FAIL);
    }
    const err = c.ra8_gpio_detach_irq(pin, irq_rows[slot].irq_num);
    irq_rows[slot] = .{};
    return if (err == c.k_ra8_ok) @intCast(c.RET_OK) else @intCast(c.RET_FAIL);
}

fn readGpio(gpio_port: ?*anyopaque, gpio_num: u32) callconv(.c) c_int {
    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return @intCast(c.RET_INVALID);
    }
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    const read_fn = pif.read orelse return @intCast(c.RET_FAIL);
    var level: c.ra8_level_t = c.k_ra8_level_low;
    if (read_fn(pif.ctx, pin, &level) != c.k_ra8_ok) return @intCast(c.RET_FAIL);
    return if (level == c.k_ra8_level_high) 1 else 0;
}

fn writeGpio(gpio_port: ?*anyopaque, gpio_num: u32, value: u32) callconv(.c) c_int {
    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return @intCast(c.RET_INVALID);
    }
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    const write_fn = pif.write orelse return @intCast(c.RET_FAIL);
    const level: c.ra8_level_t = if (value != 0) c.k_ra8_level_high else c.k_ra8_level_low;
    return if (write_fn(pif.ctx, pin, level) == c.k_ra8_ok) @intCast(c.RET_OK) else @intCast(c.RET_FAIL);
}

fn pullGpio(gpio_port: ?*anyopaque, gpio_num: u32, pull_value: u32, enable: u32) callconv(.c) c_int {
    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return @intCast(c.RET_INVALID);
    }
    if (pull_value == pull_down_sel) {
        c.ra8_log_emit_warn(gpio_tag, "pull-down requested; RA8D2 PFS has no pull-down bit");
        return @intCast(c.RET_FAIL);
    }
    if (pull_value != pull_up_sel) return @intCast(c.RET_INVALID);

    const pull: c.ra8_pin_pull_t = if (enable != 0) c.k_ra8_pull_up else c.k_ra8_pull_none;
    const pif = priv_ra8_esp_hosted_gpio_pin_interface();
    if (pif.release) |rel| _ = rel(pif.ctx, pin);
    const input_init = pif.input_init orelse return @intCast(c.RET_FAIL);
    return if (input_init(pif.ctx, pin, pull) == c.k_ra8_ok) @intCast(c.RET_OK) else @intCast(c.RET_FAIL);
}

fn holdGpio(gpio_port: ?*anyopaque, gpio_num: u32, hold_value: u32) callconv(.c) c_int {
    var pin: c.ra8_port_pin_t = @intCast(c.k_ra8_pin_none);
    if (!priv_ra8_esp_hosted_gpio_decode_pin(gpio_port, gpio_num, &pin)) {
        return @intCast(c.RET_INVALID);
    }
    c.ra8_log_emit_warn(gpio_tag, "pin hold unavailable: no per-pin retention control in ra8_hal");
    c.ra8_log_emit_info_val(gpio_tag, "hold refused for pin", pin);
    c.ra8_log_emit_info_val(gpio_tag, "hold value requested", hold_value);
    return @intCast(c.RET_FAIL);
}

fn wakeupReason() callconv(.c) c_int {
    var cause: c.ra8_reset_cause_t = c.k_ra8_reset_cause_unknown;
    if (c.ra8_reset_get_cause(&cause) != c.k_ra8_ok) {
        return @intCast(c.HOSTED_WAKEUP_UNDEFINED);
    }
    if (cause == c.k_ra8_reset_cause_deep_sw_standby) {
        return @intCast(c.HOSTED_WAKEUP_DEEP_SLEEP);
    }
    return @intCast(c.HOSTED_WAKEUP_NORMAL_REBOOT);
}

pub export fn priv_ra8_esp_hosted_gpio_bind(out_opt: ?*c.hosted_osi_funcs_t) callconv(.c) c.ra8_err_t {
    const out = out_opt orelse {
        c.ra8_log_emit_error(gpio_tag, "vtable must not be nullptr");
        return c.k_ra8_err_null_ptr;
    };
    out._h_config_gpio = configGpio;
    out._h_config_gpio_as_interrupt = configGpioAsInterrupt;
    out._h_teardown_gpio_interrupt = teardownGpioInterrupt;
    out._h_read_gpio = readGpio;
    out._h_write_gpio = writeGpio;
    out._h_pull_gpio = pullGpio;
    out._h_hold_gpio = holdGpio;
    out._h_get_host_wakeup_or_reboot_reason = wakeupReason;
    return if (out._h_read_gpio != null) c.k_ra8_ok else c.k_ra8_err_invalid_state;
}
