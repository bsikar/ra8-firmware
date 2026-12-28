//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Timer-polled edge detector for side-band pins lacking an ICU channel (DATA_READY).

const abi = @import("esp_hosted_types.zig");
const tx = @import("esp_hosted_tx.zig");

const edge_tag: [:0]const u8 = "eh_edge";
const row_max: usize = abi.k_ra8_esp_hosted_gpio_row_max;
const edge_low: u8 = 0;
const edge_high: u8 = 1;

const EdgeRow = struct {
    handler: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    pin: abi.PortPin = 0,
    sense: u8 = 0,
    last_level: u8 = edge_low,
    used: bool = false,
};

var rows: [row_max]EdgeRow = @splat(.{});
var timer: tx.TxTimer = .{};
var timer_live: bool = false;
var poll_ms: u16 = abi.k_ra8_esp_hosted_gpio_poll_ms_default;
var tx_name_eh_edge: [7:0]tx.CHAR = "eh_edge".*;

pub fn gpioEdgeSeen(prev_level: u8, now_level: u8, sense: u8) callconv(.c) bool {
    if (sense > abi.k_ra8_icu_irqmd_low) return false;
    if (sense == abi.k_ra8_icu_irqmd_low) return now_level == edge_low;
    if (prev_level == now_level) return false;
    if (sense == abi.k_ra8_icu_irqmd_both) return true;
    if (sense == abi.k_ra8_icu_irqmd_rising) return now_level == edge_high;
    return now_level == edge_low;
}

fn findRow(pin: abi.PortPin) usize {
    for (rows, 0..) |row, i| {
        if (row.used and row.pin == pin) return i;
    }
    return row_max;
}

fn samplePin(pin: abi.PortPin, out_level: *u8) bool {
    const pif = abi.gpioPinInterface();
    const read_fn = pif.read orelse return false;
    var level: abi.Level = abi.k_ra8_level_low;
    if (read_fn(pif.ctx, pin, &level) != abi.k_ra8_ok) return false;
    out_level.* = if (level == abi.k_ra8_level_high) edge_high else edge_low;
    return true;
}

fn timerExpiry(arg: tx.ULONG) callconv(.c) void {
    _ = arg;
    gpioEdgePollOnce();
}

fn armTimer() abi.Ra8Err {
    if (timer_live) return abi.k_ra8_ok;
    const ticks: tx.ULONG = poll_ms;
    const st = tx.timerCreate(
        &timer,
        &tx_name_eh_edge,
        timerExpiry,
        0,
        ticks,
        ticks,
        tx.TX_AUTO_ACTIVATE,
    );
    if (st != tx.TX_SUCCESS) {
        abi.ra8_log_emit_error_val(edge_tag, "edge timer create failed", st);
        return abi.k_ra8_err_rtos_error;
    }
    timer_live = true;
    return abi.k_ra8_ok;
}

fn disarmTimer() abi.Ra8Err {
    if (!timer_live) return abi.k_ra8_ok;
    const st = tx.timerDelete(&timer);
    if (st != tx.TX_SUCCESS) {
        abi.ra8_log_emit_error_val(edge_tag, "edge timer delete failed", st);
        return abi.k_ra8_err_rtos_error;
    }
    timer_live = false;
    return abi.k_ra8_ok;
}

pub fn gpioEdgeCount() callconv(.c) u8 {
    var count: u8 = 0;
    for (rows) |row| {
        if (row.used) count += 1;
    }
    return count;
}

pub fn gpioSetEdgePollMs(period_ms: u16) callconv(.c) abi.Ra8Err {
    if (period_ms == 0) return abi.k_ra8_err_invalid_arg;
    poll_ms = period_ms;
    if (!timer_live) return abi.k_ra8_ok;
    const err = disarmTimer();
    return if (err == abi.k_ra8_ok) armTimer() else err;
}

pub fn gpioEdgeRegister(
    pin: abi.PortPin,
    sense: u8,
    handler_opt: ?*const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) callconv(.c) abi.Ra8Err {
    const handler = handler_opt orelse return abi.k_ra8_err_null_ptr;
    if (sense > abi.k_ra8_icu_irqmd_low) return abi.k_ra8_err_invalid_arg;
    if (findRow(pin) < row_max) return abi.k_ra8_err_exists;

    var slot: usize = row_max;
    for (rows, 0..) |row, i| {
        if (!row.used) {
            slot = i;
            break;
        }
    }
    if (slot >= row_max) return abi.k_ra8_err_no_mem;

    const pif = abi.gpioPinInterface();
    const input_init = pif.input_init orelse return abi.k_ra8_err_invalid_state;
    const err = input_init(pif.ctx, pin, abi.k_ra8_pull_none);
    if (err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(edge_tag, "polled pin input init failed", err);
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
    if (timer_err != abi.k_ra8_ok) {
        rows[slot] = .{};
        if (pif.release) |rel| _ = rel(pif.ctx, pin);
    }
    return timer_err;
}

pub fn gpioEdgeUnregister(pin: abi.PortPin) callconv(.c) abi.Ra8Err {
    const slot = findRow(pin);
    if (slot >= row_max) return abi.k_ra8_err_not_found;
    rows[slot] = .{};
    const pif = abi.gpioPinInterface();
    if (pif.release) |rel| _ = rel(pif.ctx, pin);
    if (gpioEdgeCount() != 0) return abi.k_ra8_ok;
    return disarmTimer();
}

pub fn gpioEdgePollOnce() callconv(.c) void {
    for (&rows) |*row| {
        var now: u8 = edge_low;
        if (row.used and samplePin(row.pin, &now)) {
            const prev = row.last_level;
            row.last_level = now;
            if (gpioEdgeSeen(prev, now, row.sense)) {
                if (row.handler) |cb| cb(row.arg);
            }
        }
    }
}

// Compatibility aliases for untouched `tests/support/zig/misc_esp_api.zig`:
pub const priv_ra8_esp_hosted_gpio_edge_count = gpioEdgeCount;
pub const priv_ra8_esp_hosted_gpio_edge_poll_once = gpioEdgePollOnce;
pub const priv_ra8_esp_hosted_gpio_edge_register = gpioEdgeRegister;
pub const priv_ra8_esp_hosted_gpio_edge_seen = gpioEdgeSeen;
pub const priv_ra8_esp_hosted_gpio_edge_unregister = gpioEdgeUnregister;
pub const priv_ra8_esp_hosted_gpio_set_edge_poll_ms = gpioSetEdgePollMs;
