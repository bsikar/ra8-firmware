//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Software ThreadX-timer edge detector for esp-hosted side-band GPIO pins without ICU IRQs.

const std = @import("std");
const c = @import("c");

const edge_tag: [*:0]const u8 = "eh_edge";
const row_max: usize = c.k_ra8_esp_hosted_gpio_row_max;
const edge_low: u8 = 0;
const edge_high: u8 = 1;

const EdgeRow = struct {
    pin: c.ra8_port_pin_t = 0,
    handler: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    sense: u8 = 0,
    last_level: u8 = 0,
    used: bool = false,
};

var rows: [row_max]EdgeRow = @splat(.{});
var timer: c.TX_TIMER = std.mem.zeroes(c.TX_TIMER);
var timer_live: bool = false;
var poll_ms: u16 = @intCast(c.k_ra8_esp_hosted_gpio_poll_ms_default);
var tx_name_eh_edge = [_]c.CHAR{ 'e', 'h', '_', 'e', 'd', 'g', 'e', 0 };

pub export fn priv_ra8_esp_hosted_gpio_edge_seen(prev_level: u8, now_level: u8, sense: u8) callconv(.c) bool {
    if (sense > @as(u8, @intCast(c.k_ra8_icu_irqmd_low))) return false;
    if (sense == @as(u8, @intCast(c.k_ra8_icu_irqmd_low))) return now_level == edge_low;
    if (prev_level == now_level) return false;
    if (sense == @as(u8, @intCast(c.k_ra8_icu_irqmd_both))) return true;
    if (sense == @as(u8, @intCast(c.k_ra8_icu_irqmd_rising))) return now_level == edge_high;
    return now_level == edge_low;
}

fn findRow(pin: c.ra8_port_pin_t) usize {
    for (rows, 0..) |row, i| {
        if (row.used and row.pin == pin) return i;
    }
    return row_max;
}

fn samplePin(pin: c.ra8_port_pin_t, out_level: *u8) bool {
    const pif = c.priv_ra8_esp_hosted_gpio_pin_interface();
    const read_fn = pif.*.read orelse return false;
    var level: c.ra8_level_t = c.k_ra8_level_low;
    if (read_fn(pif.*.ctx, pin, &level) != c.k_ra8_ok) return false;
    out_level.* = if (level == c.k_ra8_level_high) edge_high else edge_low;
    return true;
}

fn timerExpiry(arg: c.ULONG) callconv(.c) void {
    _ = arg;
    priv_ra8_esp_hosted_gpio_edge_poll_once();
}

fn armTimer() c.ra8_err_t {
    if (timer_live) return c.k_ra8_ok;
    const ticks: c.ULONG = poll_ms;
    const st: c.UINT = c.tx_timer_create(
        &timer,
        @as([*]c.CHAR, &tx_name_eh_edge),
        timerExpiry,
        @as(c.ULONG, 0),
        ticks,
        ticks,
        @as(c.UINT, c.TX_AUTO_ACTIVATE),
    );
    if (st != c.TX_SUCCESS) {
        c.ra8_log_emit_error_val(edge_tag, "edge timer create failed", st);
        return c.k_ra8_err_rtos_error;
    }
    timer_live = true;
    return c.k_ra8_ok;
}

fn disarmTimer() c.ra8_err_t {
    if (!timer_live) return c.k_ra8_ok;
    const st: c.UINT = c.tx_timer_delete(&timer);
    if (st != c.TX_SUCCESS) {
        c.ra8_log_emit_error_val(edge_tag, "edge timer delete failed", st);
        return c.k_ra8_err_rtos_error;
    }
    timer_live = false;
    return c.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_gpio_edge_count() callconv(.c) u8 {
    var count: u8 = 0;
    for (rows) |row| {
        if (row.used) count += 1;
    }
    return count;
}

pub export fn priv_ra8_esp_hosted_gpio_set_edge_poll_ms(period_ms: u16) callconv(.c) c.ra8_err_t {
    if (period_ms == 0) return c.k_ra8_err_invalid_arg;
    poll_ms = period_ms;
    if (!timer_live) return c.k_ra8_ok;
    const err = disarmTimer();
    return if (err == c.k_ra8_ok) armTimer() else err;
}

pub export fn priv_ra8_esp_hosted_gpio_edge_register(
    pin: c.ra8_port_pin_t,
    sense: u8,
    handler_opt: ?*const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) callconv(.c) c.ra8_err_t {
    const handler = handler_opt orelse return c.k_ra8_err_null_ptr;
    if (sense > @as(u8, @intCast(c.k_ra8_icu_irqmd_low))) return c.k_ra8_err_invalid_arg;
    if (findRow(pin) < row_max) return c.k_ra8_err_exists;

    var slot: usize = row_max;
    for (rows, 0..) |row, i| {
        if (!row.used) {
            slot = i;
            break;
        }
    }
    if (slot >= row_max) return c.k_ra8_err_no_mem;

    const pif = c.priv_ra8_esp_hosted_gpio_pin_interface();
    const input_init = pif.*.input_init orelse return c.k_ra8_err_invalid_state;
    const err = input_init(pif.*.ctx, pin, c.k_ra8_pull_none);
    if (err != c.k_ra8_ok) {
        c.ra8_log_emit_error_val(edge_tag, "polled pin input init failed", err);
        return err;
    }
    var level: u8 = edge_low;
    _ = samplePin(pin, &level);

    rows[slot] = .{
        .pin = pin,
        .handler = handler,
        .arg = arg,
        .sense = sense,
        .last_level = level,
        .used = true,
    };

    const timer_err = armTimer();
    if (timer_err != c.k_ra8_ok) {
        rows[slot] = .{};
        if (pif.*.release) |rel| _ = rel(pif.*.ctx, pin);
    }
    return timer_err;
}

pub export fn priv_ra8_esp_hosted_gpio_edge_unregister(pin: c.ra8_port_pin_t) callconv(.c) c.ra8_err_t {
    const slot = findRow(pin);
    if (slot >= row_max) return c.k_ra8_err_not_found;
    rows[slot] = .{};
    const pif = c.priv_ra8_esp_hosted_gpio_pin_interface();
    if (pif.*.release) |rel| _ = rel(pif.*.ctx, pin);
    if (priv_ra8_esp_hosted_gpio_edge_count() != 0) return c.k_ra8_ok;
    return disarmTimer();
}

pub export fn priv_ra8_esp_hosted_gpio_edge_poll_once() callconv(.c) void {
    for (&rows) |*row| {
        var now: u8 = edge_low;
        if (row.used and samplePin(row.pin, &now)) {
            const prev = row.last_level;
            row.last_level = now;
            if (priv_ra8_esp_hosted_gpio_edge_seen(prev, now, row.sense)) {
                if (row.handler) |cb| cb(row.arg);
            }
        }
    }
}
