//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ETHA per-port internal loopback bring-up demo for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_etha_port_0: u8 = 0;
const k_ra8_etha_opc_config: u8 = 2;
const k_ra8_etha_opc_operation: u8 = 3;

const k_eth_loopback_baud: u32 = 115_200;
const k_eth_loopback_burst_count: u8 = 4;
const k_eth_loopback_ring_tx: u16 = 4;
const k_eth_loopback_ring_rx: u16 = 4;
const k_eth_loopback_buffer_size: u16 = 1536;

const msg_ok = "etha: loopback ok\r\n";
const msg_boot = "etha: boot\r\n";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const EthaConfig = hal.etha.Config;

const EthaPortStats = hal.etha.PortStats;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_eth_loopback_baud };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn runOnce(out: *EthaPortStats) u16 {
    const cfg = EthaConfig{
        .initial_mode = k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    var err = hal.etha.ra8_etha_init(k_ra8_etha_port_0, &cfg);
    if (err != k_ra8_ok) return err;

    err = hal.etha.ra8_etha_descriptor_ring_init(
        k_ra8_etha_port_0,
        k_eth_loopback_ring_tx,
        k_eth_loopback_ring_rx,
        k_eth_loopback_buffer_size,
    );
    if (err != k_ra8_ok) return err;

    err = hal.etha.ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_operation);
    if (err != k_ra8_ok) return err;

    var i: u8 = 0;
    while (i < k_eth_loopback_burst_count) : (i += 1) {
        err = hal.etha.ra8_etha_account_traffic(k_ra8_etha_port_0, 1, 0, 1, 0, 0);
        if (err != k_ra8_ok) return err;
    }
    return hal.etha.ra8_etha_get_stats(k_ra8_etha_port_0, out);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    _ = board.console.write(msg_boot);

    var stats = EthaPortStats{};
    if (runOnce(&stats) != k_ra8_ok) panicHalt();
    if (board.console.write(msg_ok) != k_ra8_ok) panicHalt();
    _ = hal.etha.ra8_etha_deinit(k_ra8_etha_port_0);

    while (true) asm volatile ("wfi");
}
