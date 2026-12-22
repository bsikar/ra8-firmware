//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL-based ESWM/COMA Ethernet media bring-up demo on EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_mstp_eswm: u16 = 542;
const k_ra8_eth_mii_port_1: u8 = 1;
const k_ehb_baud: u32 = 115_200;

const msg_boot = "eth-hal: boot\r\n";
const msg_eswclk = "eth-hal: eswclk_init rc=";
const msg_mstp = "eth-hal: mstp_eswm rc=";
const msg_coma = "eth-hal: coma_bringup rc=";
const msg_rgmii = "eth-hal: rgmii_select rc=";
const msg_pass = "eth-hal: bringup PASS\r\n";
const msg_fail = "eth-hal: bringup FAIL\r\n";
const msg_hw_fail = "eth-hal: hw_init_failed\r\n";
const msg_crlf = "\r\n";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

fn writeStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn writeU32Line(val_in: u32) void {
    var val = val_in;
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    if (val == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (val > 0 and n < buf.len) {
        buf[n] = @intCast('0' + (val % 10));
        n += 1;
        val /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        writeStr(buf[n - 1 - i ..][0..1]);
    }
    writeStr(msg_crlf);
}

fn panicHalt() noreturn {
    writeStr(msg_hw_fail);
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_ehb_baud };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn runOnce() u16 {
    var rc = hal.abi.ra8_cgc_eswclk_init();
    writeStr(msg_eswclk);
    writeU32Line(rc);
    if (rc != k_ra8_ok) return rc;

    rc = hal.abi.ra8_mstp_enable(k_ra8_mstp_eswm);
    writeStr(msg_mstp);
    writeU32Line(rc);
    if (rc != k_ra8_ok) return rc;

    rc = hal.abi.ra8_eth_coma_bringup();
    writeStr(msg_coma);
    writeU32Line(rc);
    if (rc != k_ra8_ok) return rc;

    rc = hal.abi.ra8_eth_rgmii_select(k_ra8_eth_mii_port_1);
    writeStr(msg_rgmii);
    writeU32Line(rc);
    return rc;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    writeStr(msg_boot);

    if (runOnce() != k_ra8_ok) {
        writeStr(msg_fail);
    } else {
        writeStr(msg_pass);
    }

    while (true) asm volatile ("wfi");
}
