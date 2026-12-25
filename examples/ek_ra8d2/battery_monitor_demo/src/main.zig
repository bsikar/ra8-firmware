//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Battery state-of-charge monitor over a MAX17048-class fuel gauge.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_hw_init_failed: u16 = 0x201;
const k_ra8_psel_iic: u8 = 0x07;
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_ra8_fuelgauge_default_addr_7b: u8 = 0x36;

const k_ra8_batt_nag_none: u8 = 0;
const k_ra8_batt_nag_low: u8 = 1;
const k_ra8_batt_nag_critical: u8 = 2;

const k_uart_baud: u32 = 115_200;
const k_bus_hz: u32 = 100_000;
const k_iic_chan: u8 = 0;
const k_period_ms: u32 = 1000;
const k_soc_max: u8 = 100;
const k_dec_ten: u32 = 10;
const k_dec_digits: usize = 3;

const k_pin_scl: u16 = (5 << 8) | 12;
const k_pin_sda: u16 = (5 << 8) | 11;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const I3cCfg = extern struct {
    mode: u8,
    bus_hz: u32,
    pclka_hz: u32,
};

const I2cBus = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const I2cBusOps = extern struct {
    write: ?*const anyopaque = null,
    read: ?*const anyopaque = null,
    transfer: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const FuelgaugeCfg = extern struct {
    bus: I2cBusOps,
    target_7b: u8,
};

const FuelgaugeState = extern struct {
    vcell_mv: u16 = 0,
    crate_raw: i16 = 0,
    soc_pct: u8 = 0,
    charging: bool = false,
};

const Fuelgauge = extern struct {
    bus: I2cBusOps = .{},
    target_7b: u8 = 0,
    opened: bool = false,
};

const BattMonitor = extern struct {
    low_raised: bool = false,
    critical_raised: bool = false,
};

extern fn ra8_fuelgauge_open(fg: *Fuelgauge, cfg: *const FuelgaugeCfg) u16;
extern fn ra8_fuelgauge_read(fg: *Fuelgauge, out: *FuelgaugeState) u16;
extern fn fw_batt_monitor_init(mon: *BattMonitor) u16;
extern fn fw_batt_update(mon: *BattMonitor, soc_pct: u8, charging: bool, out_nag: *u8) u16;

var s_bus: I2cBus = .{};
var s_fg: Fuelgauge = .{};

pub export var g_bat_soc: u32 = 0;
pub export var g_bat_chg: u32 = 0;
pub export var g_bat_nag: u32 = 0;
pub export var g_bat_heartbeat: u32 = 0;
pub export var g_bat_cpu_hz: u32 = 0;
pub export var g_bat_vreg_mode: u32 = 0;

const VregStatus = extern struct {
    dcdcctl: u8 = 0,
    vccsel: u8 = 0,
    lvocr: u8 = 0,
    mode: u8 = 0,
    vccsel_dec: u8 = 0,
    lv_profile: u8 = 0,
    ocp: u8 = 0,
    dcdc_ready: bool = false,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    io_buf_on: bool = false,
};

extern fn ra8_pwr_get_clock_hz(id: u8, out_hz: ?*u32) callconv(.c) u16;
extern fn ra8_vreg_get_status(out: ?*VregStatus) callconv(.c) u16;

fn printSlice(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn panicHalt(msg: []const u8) noreturn {
    printSlice(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn printUint(value_in: u32) void {
    var buf: [k_dec_digits]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_dec_digits) {
        buf[n] = @as(u8, '0') + @as(u8, @intCast(value % k_dec_ten));
        n += 1;
        value /= k_dec_ten;
    }
    for (0..n) |i| {
        const ch = buf[n - 1 - i .. n - i];
        printSlice(ch);
    }
}

fn printNag(nag: u8, soc: u8) void {
    if (nag == k_ra8_batt_nag_low) {
        printSlice("battery: NAG LOW soc=");
    } else if (nag == k_ra8_batt_nag_critical) {
        printSlice("battery: NAG CRITICAL soc=");
    } else {
        return;
    }
    printUint(soc);
    printSlice("%\r\n");
}

fn pinsInit() u16 {
    if (hal.abi.ra8_pfs_route_peripheral(k_pin_scl, k_ra8_psel_iic, "battery.scl1") != k_ra8_ok) {
        return k_ra8_err_hw_init_failed;
    }
    return hal.abi.ra8_pfs_route_peripheral(k_pin_sda, k_ra8_psel_iic, "battery.sda1");
}

fn setupOrHalt() u32 {
    const cfg = BringupCfg{ .console_baud = k_uart_baud };
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
        panicHalt("battery-monitor: FAIL init\r\n");
    }
    if (pinsInit() != k_ra8_ok) {
        panicHalt("battery-monitor: FAIL init\r\n");
    }
    return out.pclka_hz;
}

fn readOrHalt(out_soc: *u8, out_chg: *u8) void {
    var st = FuelgaugeState{};
    if (ra8_fuelgauge_read(&s_fg, &st) != k_ra8_ok) {
        panicHalt("battery: NAK (no fuel gauge)\r\n");
    }
    out_soc.* = if (st.soc_pct > k_soc_max) k_soc_max else st.soc_pct;
    out_chg.* = if (st.charging) 1 else 0;
}

pub fn main() void {
    const pclka_hz = setupOrHalt();
    hal.isr.enableGlobals();
    var cpu_hz: u32 = 0;
    if (ra8_pwr_get_clock_hz(0, &cpu_hz) == k_ra8_ok) {
        @as(*volatile u32, &g_bat_cpu_hz).* = cpu_hz;
    }
    var vreg_st: VregStatus = .{};
    if (ra8_vreg_get_status(&vreg_st) == k_ra8_ok) {
        @as(*volatile u32, &g_bat_vreg_mode).* = vreg_st.mode;
    }
    printSlice("battery-monitor: boot\r\n");

    const iic_cfg = I3cCfg{
        .mode = k_ra8_i3c_mode_i2c,
        .bus_hz = k_bus_hz,
        .pclka_hz = pclka_hz,
    };
    var bus_ops = I2cBusOps{};
    if (hal.abi.ra8_i3c_init(k_iic_chan, &iic_cfg) != k_ra8_ok) {
        panicHalt("battery: FAIL open\r\n");
    }
    if (io.abi.ra8_io_i2c_bus_bind_i3c(&s_bus, k_iic_chan) != k_ra8_ok) {
        panicHalt("battery: FAIL open\r\n");
    }
    if (io.abi.ra8_io_i2c_bus_as_ops(&s_bus, &bus_ops) != k_ra8_ok) {
        panicHalt("battery: FAIL open\r\n");
    }

    const fg_cfg = FuelgaugeCfg{
        .bus = bus_ops,
        .target_7b = k_ra8_fuelgauge_default_addr_7b,
    };
    if (ra8_fuelgauge_open(&s_fg, &fg_cfg) != k_ra8_ok) {
        panicHalt("battery: NAK (no fuel gauge)\r\n");
    }

    var nag_mon = BattMonitor{};
    if (fw_batt_monitor_init(&nag_mon) != k_ra8_ok) {
        panicHalt("battery-monitor: FAIL init\r\n");
    }

    while (true) {
        var soc: u8 = 0;
        var chg: u8 = 0;
        readOrHalt(&soc, &chg);
        @as(*volatile u32, &g_bat_soc).* = soc;
        @as(*volatile u32, &g_bat_chg).* = chg;

        printSlice("battery: soc=");
        printUint(soc);
        printSlice("% chg=");
        printSlice(if (chg != 0) "Y" else "N");
        printSlice(" PASS\r\n");

        var nag: u8 = k_ra8_batt_nag_none;
        if (fw_batt_update(&nag_mon, soc, chg != 0, &nag) == k_ra8_ok) {
            @as(*volatile u32, &g_bat_nag).* = nag;
            printNag(nag, soc);
        }

        const hb = @as(*volatile u32, &g_bat_heartbeat);
        hb.* = hb.* + 1;
        core.time.delayMs(k_period_ms);
    }
}
