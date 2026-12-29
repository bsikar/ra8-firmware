//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The EK-RA8D2's Ethernet bring-up: everything on the chip side of the RGMII
//! link, in the order the hardware demands it. Pin routing, the ESWM clock and
//! power domain, the ETHA1 mode walk, and RMAC1. The off-board PHY's own
//! sequence lives in `eth_phy.zig`.

const busy_wait = @import("busy_wait.zig");
const eth_phy = @import("eth_phy.zig");
const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const pins = @import("eth_pins.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
const Eth = vocab.Eth;

/// ~50 us settle between ETHA mode writes, in nop iterations.
pub const etha_step_iters: u32 = 200_000;

/// Route every Ethernet pin except RSTN to RGMII, then raise drive strength on
/// the six transmit pins.
fn routeAltPins() u16 {
    for (pins.routes) |route| {
        if (route.pin == pins.rstn) continue;
        const err = hal.ra8_pfs_route_peripheral(route.pin, vocab.Psel.ether_rgmii, route.owner);
        if (err != Err.ok) return err;
    }
    for (pins.tx_pins) |pin| {
        // Off target this cannot fail: the table holds only mapped RA8D2 pins.
        const err = hal.ra8_pfs_set_drive_strength(pin, vocab.Dscr.middle);
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

/// Bring up ESWCLK and ESWPHYCLK, release the ESWM module stop, and run the
/// chip-generic COMA sequence. Reports the resulting ESWCLK rate, which the
/// RMAC needs to divide down for MDC.
pub fn eswmBringUp(out_eswclk_hz: *u32) u16 {
    const clk_err = hal.ra8_cgc_eswclk_init();
    if (clk_err != Err.ok) return clk_err;

    // Only fails on a null pointer, which this never is.
    const rate_err = hal.ra8_cgc_eswclk_hz(out_eswclk_hz);
    if (rate_err != Err.ok) return rate_err;

    const mstp_err = hal.ra8_mstp_enable(vocab.Mstp.eswm);
    if (mstp_err != Err.ok) return mstp_err;

    return hal.ra8_eth_coma_bringup();
}

/// Walk ETHA1 from RESET through DISABLE to CONFIG, which is the only mode in
/// which RMAC.MPIC is writable.
pub fn ethaToConfig() u16 {
    // If ETHA was left in OPERATION from a previous run across warm reset,
    // transition to DISABLE first to cleanly drain pending bus cycles.
    // HUM Ch 32.3.1.1 "EAMC : Ethernet Agent Mode Control Register" p 1630.
    _ = hal.ra8_etha_set_mode(Eth.etha_port, Eth.opc_disable);
    busy_wait.spin(etha_step_iters);

    const cfg = hal.EthaConfig{
        .initial_mode = Eth.opc_reset,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    const init_err = hal.ra8_etha_init(Eth.etha_port, &cfg);
    if (init_err != Err.ok) return init_err;

    const chain = [_]u8{ Eth.opc_disable, Eth.opc_config };
    for (chain) |mode| {
        const err = setMode(mode);
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

/// One ETHA mode write plus its settle dwell.
fn setMode(mode: u8) u16 {
    const err = hal.ra8_etha_set_mode(Eth.etha_port, mode);
    if (err != Err.ok) return err;
    busy_wait.spin(etha_step_iters);
    return Err.ok;
}

/// Program RMAC1: accept unicast matches and broadcast, no interrupts, and the
/// internal MII interface an external RGMII link presents to the MAC at
/// 100 Mbit full duplex (HUM Table 29.11).
fn rmacProgram(eswclk_hz: u32) u16 {
    const cfg = hal.RmacConfig{
        .rx_filter = Eth.mrafc_unicast_match | Eth.mrafc_broadcast | Eth.mrafc_bc_accept,
        .err_irq_enable = 0,
        .mon0_irq_enable = 0,
        .mon1_irq_enable = 0,
        .mon2_irq_enable = 0,
        .phy_interface = Eth.pis_mii,
        .link_speed = Eth.lsc_100mbit,
        .duplex = Eth.duplex_full,
        .eswclk_hz = eswclk_hz,
        .mdc_hz = Eth.mdc_default_hz,
    };
    return hal.ra8_rmac_init(Eth.rmac_port, &cfg);
}

/// The whole bring-up, in the one order that works.
///
/// The PHY is reset first so it never sees RGMII traffic while held down; the
/// pins are routed before the clock so nothing toggles into a dead mux; ETHA
/// reaches CONFIG before the RMAC is programmed because MPIC is read-only
/// otherwise; and ETHA only reaches OPERATION after that, because MDIO cannot
/// drive MDC until it does.
pub fn init() u16 {
    const reset_err = eth_phy.hardwareReset();
    if (reset_err != Err.ok) return reset_err;

    const route_err = routeAltPins();
    if (route_err != Err.ok) return route_err;

    var eswclk_hz: u32 = 0;
    const eswm_err = eswmBringUp(&eswclk_hz);
    if (eswm_err != Err.ok) return eswm_err;

    const config_err = ethaToConfig();
    if (config_err != Err.ok) return config_err;

    // Only fails on an out-of-range port, and the board's is fixed at 1.
    const select_err = hal.ra8_eth_rgmii_select(Eth.rmac_port);
    if (select_err != Err.ok) return select_err;

    const rmac_err = rmacProgram(eswclk_hz);
    if (rmac_err != Err.ok) return rmac_err;

    const operation_err = setMode(Eth.opc_operation);
    if (operation_err != Err.ok) return operation_err;

    return eth_phy.chipInit();
}

test "the full bring-up succeeds and reaches the PHY last" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(usize, 0), firstIndexOf(step_gpio).?);
    try std.testing.expect(firstIndexOf(step_route).? < firstIndexOf(step_eswm).?);
    try std.testing.expect(firstIndexOf(step_eswm).? < firstIndexOf(step_etha_init).?);
    try std.testing.expect(firstIndexOf(step_etha_init).? < firstIndexOf(step_rgmii).?);
    try std.testing.expect(firstIndexOf(step_rgmii).? < firstIndexOf(step_rmac).?);
    try std.testing.expect(firstIndexOf(step_rmac).? < firstIndexOf(step_mdio).?);
}

const std = @import("std");
const ethernet = @This();

const Routed = struct { pin: u16, psel: u32 };

var routed: [24]Routed = undefined;
var routed_len: usize = 0;
var drive: [8]u16 = undefined;
var drive_len: usize = 0;
var modes: [8]u8 = undefined;
var modes_len: usize = 0;
var trace: [64]u8 = undefined;
var trace_len: usize = 0;

var test_route_err: u16 = 0;
var drive_err: u16 = 0;
var gpio_init_err: u16 = 0;
var eswclk_init_err: u16 = 0;
var eswclk_hz_err: u16 = 0;
var test_mstp_err: u16 = 0;
var coma_err: u16 = 0;
var etha_init_err: u16 = 0;
var etha_mode_err: u16 = 0;
var rgmii_select_err: u16 = 0;
var test_rmac_err: u16 = 0;
var mdio_err: u16 = 0;

var test_eswclk_hz: u32 = 125_000_000;
var mstp_id: u16 = 0;
var rgmii_port: u8 = 0xFF;
var etha_port: u8 = 0xFF;
var rmac_port: u8 = 0xFF;
var etha_cfg_mode: u8 = 0xFF;
var rmac_cfg: ?Rmac = null;

const Rmac = struct {
    rx_filter: u32,
    phy_interface: u8,
    link_speed: u8,
    duplex: u8,
    eswclk_hz: u32,
    mdc_hz: u32,
    irqs_off: bool,
};

// Step tags, so a test can assert what ran before what.
const step_gpio: u8 = 1;
const step_route: u8 = 2;
const step_eswm: u8 = 3;
const step_etha_init: u8 = 4;
const step_rgmii: u8 = 5;
const step_rmac: u8 = 6;
const step_mdio: u8 = 7;

fn note(tag: u8) void {
    trace[trace_len] = tag;
    trace_len += 1;
}

fn reset() void {
    ethernet.setHooks(.{
        .gpio_output_init = &mockGpioOutputInit,
        .gpio_write = &mockGpioWrite,
        .pfs_route_peripheral = &mockPfsRoute,
        .pfs_set_drive_strength = &mockPfsDrive,
        .cgc_eswclk_init = &mockEswclkInit,
        .cgc_eswclk_hz = &mockEswclkHz,
        .mstp_enable = &mockMstpEnable,
        .eth_coma_bringup = &mockComaBringup,
        .etha_init = &mockEthaInit,
        .etha_set_mode = &mockEthaSetMode,
        .eth_rgmii_select = &mockRgmiiSelect,
        .rmac_init = &mockRmacInit,
        .rmac_mdio_c22_write = &mockMdioWrite,
        .rmac_mdio_c22_read = &mockMdioRead,
    });
    routed_len = 0;
    drive_len = 0;
    modes_len = 0;
    trace_len = 0;
    test_route_err = 0;
    drive_err = 0;
    gpio_init_err = 0;
    eswclk_init_err = 0;
    eswclk_hz_err = 0;
    test_mstp_err = 0;
    coma_err = 0;
    etha_init_err = 0;
    etha_mode_err = 0;
    rgmii_select_err = 0;
    test_rmac_err = 0;
    mdio_err = 0;
    test_eswclk_hz = 125_000_000;
    mstp_id = 0;
    rgmii_port = 0xFF;
    etha_port = 0xFF;
    rmac_port = 0xFF;
    etha_cfg_mode = 0xFF;
    rmac_cfg = null;
}

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    _ = pin;
    _ = init_level;
    note(step_gpio);
    return gpio_init_err;
}

fn mockGpioWrite(pin: u16, level: u8) u16 {
    _ = pin;
    _ = level;
    return 0;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    _ = owner;
    note(step_route);
    if (test_route_err != 0) return test_route_err;
    routed[routed_len] = .{ .pin = pin, .psel = psel };
    routed_len += 1;
    return 0;
}

fn mockPfsDrive(pin: u16, dscr: u8) u16 {
    if (drive_err != 0) return drive_err;
    try_record: {
        if (dscr != 1) break :try_record;
        drive[drive_len] = pin;
        drive_len += 1;
    }
    return 0;
}

fn mockEswclkInit() u16 {
    note(step_eswm);
    return eswclk_init_err;
}

fn mockEswclkHz(out_hz: *u32) u16 {
    if (eswclk_hz_err != 0) return eswclk_hz_err;
    out_hz.* = test_eswclk_hz;
    return 0;
}

fn mockMstpEnable(id: u16) u16 {
    mstp_id = id;
    return test_mstp_err;
}

fn mockComaBringup() u16 {
    return coma_err;
}

fn mockEthaInit(port: u8, cfg: *const ethernet.hooks.EthaConfig) u16 {
    note(step_etha_init);
    etha_port = port;
    etha_cfg_mode = cfg.initial_mode;
    return etha_init_err;
}

const EthaCfg = extern struct {
    initial_mode: u8,
    eaeie0_mask: u32,
    eaeie1_mask: u32,
    eaeie2_mask: u32,
};

const RmacCfg = extern struct {
    rx_filter: u32,
    err_irq_enable: u32,
    mon0_irq_enable: u32,
    mon1_irq_enable: u32,
    mon2_irq_enable: u32,
    phy_interface: u8,
    link_speed: u8,
    duplex: u8,
    eswclk_hz: u32,
    mdc_hz: u32,
};

fn mockEthaSetMode(port: u8, mode: u8) u16 {
    etha_port = port;
    if (etha_mode_err != 0) return etha_mode_err;
    modes[modes_len] = mode;
    modes_len += 1;
    return 0;
}

fn mockRgmiiSelect(port: u8) u16 {
    note(step_rgmii);
    rgmii_port = port;
    return rgmii_select_err;
}

fn mockRmacInit(port: u8, cfg: *const ethernet.hooks.RmacConfig) u16 {
    note(step_rmac);
    rmac_port = port;
    rmac_cfg = .{
        .rx_filter = cfg.rx_filter,
        .phy_interface = cfg.phy_interface,
        .link_speed = cfg.link_speed,
        .duplex = cfg.duplex,
        .eswclk_hz = cfg.eswclk_hz,
        .mdc_hz = cfg.mdc_hz,
        .irqs_off = cfg.err_irq_enable == 0 and cfg.mon0_irq_enable == 0 and
            cfg.mon1_irq_enable == 0 and cfg.mon2_irq_enable == 0,
    };
    return test_rmac_err;
}

fn mockMdioWrite(port: u8, phy_addr: u8, reg_addr: u8, value: u16) u16 {
    _ = port;
    _ = phy_addr;
    _ = reg_addr;
    _ = value;
    note(step_mdio);
    return mdio_err;
}

fn mockMdioRead(port: u8, phy_addr: u8, reg_addr: u8, out_value: *u16) u16 {
    _ = port;
    _ = phy_addr;
    _ = reg_addr;
    out_value.* = 0;
    return mdio_err;
}

fn firstIndexOf(tag: u8) ?usize {
    for (trace[0..trace_len], 0..) |t, i| {
        if (t == tag) return i;
    }
    return null;
}

test "fifteen pins are routed to RGMII and the reset line is not one of them" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(usize, 15), routed_len);
    for (routed[0..routed_len]) |r| {
        try std.testing.expectEqual(@as(u32, 0x18), r.psel);
        try std.testing.expect(r.pin != 0x0708);
    }
}

test "only the six transmit pins get middle drive strength" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(usize, 6), drive_len);
    for (drive[0..drive_len]) |pin| {
        try std.testing.expectEqual(@as(u16, 0x03), pin >> 8);
    }
}

test "ETHA walks reset, disable, config, operation in that order" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(u8, 0), etha_cfg_mode);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 1, 1, 2, 3 }, modes[0..modes_len]);
}

test "operation is only entered after the RMAC is programmed" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(usize, 3), modes_len - 1);
    try std.testing.expect(firstIndexOf(step_rmac).? < firstIndexOf(step_mdio).?);
}

test "the RMAC is told the real ESWCLK rate it has to divide for MDC" {
    reset();
    test_eswclk_hz = 96_000_000;
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(u32, 96_000_000), rmac_cfg.?.eswclk_hz);
    try std.testing.expectEqual(@as(u32, 1_000_000), rmac_cfg.?.mdc_hz);
}

test "the RMAC is programmed for 100 Mbit full duplex over the internal MII" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(u8, 0), rmac_cfg.?.phy_interface);
    try std.testing.expectEqual(@as(u8, 1), rmac_cfg.?.link_speed);
    try std.testing.expectEqual(@as(u8, 1), rmac_cfg.?.duplex);
    try std.testing.expect(rmac_cfg.?.irqs_off);
}

test "the receive filter accepts unicast matches and broadcast" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(u32, 0x0001 | 0x0001_0000 | 0x0004 | 0x0004_0000 | 0x0040), rmac_cfg.?.rx_filter);
}

test "ETHA1 and RMAC1 are the instances touched" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.init());
    try std.testing.expectEqual(@as(u8, 1), etha_port);
    try std.testing.expectEqual(@as(u8, 1), rmac_port);
    try std.testing.expectEqual(@as(u8, 1), rgmii_port);
    try std.testing.expectEqual(@as(u16, (2 << 8) | 30), mstp_id);
}

test "a pin claimed by another board function stops the bring-up" {
    reset();
    test_route_err = ethernet.Err.not_supported;
    try std.testing.expectEqual(ethernet.Err.not_supported, ethernet.init());
    try std.testing.expectEqual(@as(usize, 0), modes_len);
}

test "a refused drive-strength write is forwarded" {
    reset();
    drive_err = ethernet.Err.invalid_arg;
    try std.testing.expectEqual(ethernet.Err.invalid_arg, ethernet.init());
}

test "each ESWM step failure is reported and stops the sequence" {
    reset();
    eswclk_init_err = ethernet.Err.not_supported;
    try std.testing.expectEqual(ethernet.Err.not_supported, ethernet.init());

    reset();
    eswclk_hz_err = ethernet.Err.null_ptr;
    try std.testing.expectEqual(ethernet.Err.null_ptr, ethernet.init());

    reset();
    test_mstp_err = ethernet.Err.invalid_arg;
    try std.testing.expectEqual(ethernet.Err.invalid_arg, ethernet.init());

    reset();
    coma_err = ethernet.Err.hw_timeout;
    try std.testing.expectEqual(ethernet.Err.hw_timeout, ethernet.init());
}

test "an ETHA failure stops before the RMAC is touched" {
    reset();
    etha_init_err = ethernet.Err.invalid_arg;
    try std.testing.expectEqual(ethernet.Err.invalid_arg, ethernet.init());
    try std.testing.expectEqual(@as(?Rmac, null), rmac_cfg);

    reset();
    etha_mode_err = ethernet.Err.not_initialized;
    try std.testing.expectEqual(ethernet.Err.not_initialized, ethernet.init());
    try std.testing.expectEqual(@as(?Rmac, null), rmac_cfg);
}

test "an RMAC failure stops before any MDIO access" {
    reset();
    test_rmac_err = ethernet.Err.invalid_arg;
    try std.testing.expectEqual(ethernet.Err.invalid_arg, ethernet.init());
    try std.testing.expectEqual(@as(?usize, null), firstIndexOf(step_mdio));
}

test "a refused RGMII mux selection is forwarded" {
    reset();
    rgmii_select_err = ethernet.Err.invalid_arg;
    try std.testing.expectEqual(ethernet.Err.invalid_arg, ethernet.init());
}

test "eswmBringUp reports the rate on its own" {
    reset();
    var hz: u32 = 0;
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.eswmBringUp(&hz));
    try std.testing.expectEqual(@as(u32, 125_000_000), hz);
}

test "ethaToConfig stops at CONFIG, never reaching OPERATION" {
    reset();
    try std.testing.expectEqual(ethernet.Err.ok, ethernet.ethaToConfig());
    try std.testing.expectEqualSlices(u8, &[_]u8{ 1, 1, 2 }, modes[0..modes_len]);
}
