//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bare-metal hal.abi.ra8_eth_open() bring-up probe (EK-RA8D2).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");

const ok: u16 = 0;
const eop_uart_baud: u32 = 115_200;
const eop_channel: u8 = 1;
const eop_pad_bytes: usize = 393_168;

comptime {
    if (eop_pad_bytes % 16 != 0) @compileError("pad must be a multiple of 16");
    if (eop_pad_bytes < 16) @compileError("pad must be non-empty");
}

/// Leading `.bss` pad positioning library Ethernet statics in SRAM.
var eop_bss_pad: [eop_pad_bytes]u8 linksection(".bss") = undefined;

const msg_boot = "eth-open-probe: boot\r\n";
const msg_clock = "eth-open-probe: cpuclk0=";
const msg_pad = " bss_pad=";
const msg_padlen = " pad_bytes=";
const msg_board = "eth-open-probe: board_eth rc=";
const msg_opening = "eth-open-probe: calling hal.abi.ra8_eth_open ch=1\r\n";
const msg_open_rc = "eth-open-probe: eth_open rc=";
const msg_pass = "eth-open-probe: PASS\r\n";
const msg_fail = "eth-open-probe: FAIL\r\n";
const msg_hw_fail = "eth-open-probe: hw_init_failed\r\n";
const msg_newline = "\r\n";
const hex_digits = "0123456789ABCDEF";
const msg_hex_lead = "0x";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const EthCfg = hal.eth.Cfg;

const RmacStatus = extern struct {
    err_status: u32 = 0,
    mon_status: [3]u32 = @splat(0),
    phy_monitor: u32 = 0,
    mrmac0: u32 = 0,
    mrmac1: u32 = 0,
};

const EtherPhyLink = extern struct {
    link_up: u8 = 0,
    auto_neg_done: u8 = 0,
    speed: u8 = 0,
    bmsr: u16 = 0,
};

fn ra8_rmac_get_status(port: u8, out: ?*RmacStatus) u16 {
    return hal.abi.ra8_rmac_get_status(port, out);
}
const ra8_ether_phy_link_status_get = ext_ic.abi.ra8_ether_phy_link_status_get;
pub export var g_eop_rmac_err: u32 = 0;
pub export var g_eop_phy_up: u32 = 0;

const LogSinkFn = ?*const fn (?*anyopaque, u8) void;

fn printStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn logSink(ctx: ?*anyopaque, byte: u8) void {
    _ = ctx;
    const b = byte;
    _ = board.console.write(&.{b});
}

fn printHex(value: u32) void {
    printStr(msg_hex_lead);
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        const digit: usize = @intCast((value >> shift) & 0xF);
        printStr(hex_digits[digit .. digit + 1]);
    }
}

fn printUint(value_in: u32) void {
    var value = value_in;
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < buf.len) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        printStr(buf[n - 1 - i ..][0..1]);
    }
}

fn bssPadAnchor() u32 {
    const p: *volatile u8 = &eop_bss_pad[0];
    p.* = 0xA5;
    return @truncate(@intFromPtr(&eop_bss_pad[0]));
}

fn panicHalt() noreturn {
    printStr(msg_hw_fail);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() u32 {
    const bringup_cfg = BringupCfg{ .console_baud = eop_uart_baud };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
    return bringup_out.cpuclk0_hz;
}

fn runOnce() u16 {
    const board_rc = board.ethernet.init();
    printStr(msg_board);
    printUint(board_rc);
    printStr(msg_newline);
    if (board_rc != ok) return board_rc;

    const cfg = EthCfg{
        .mac_address = .{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 },
        .channel = eop_channel,
        .num_tx_descriptors = 0,
        .num_rx_descriptors = 0,
        .buffer_size = 0,
    };

    printStr(msg_opening);
    const open_rc = hal.abi.ra8_eth_open(&cfg);
    if (open_rc == ok) {
        var rmac_st: RmacStatus = .{};
        if (ra8_rmac_get_status(eop_channel, &rmac_st) == ok) {
            @as(*volatile u32, &g_eop_rmac_err).* = rmac_st.err_status;
        }
        var phy_link: EtherPhyLink = .{};
        if (ra8_ether_phy_link_status_get(&phy_link) == ok) {
            @as(*volatile u32, &g_eop_phy_up).* = phy_link.link_up;
        }
    }
    printStr(msg_open_rc);
    printUint(open_rc);
    printStr(msg_newline);
    return open_rc;
}

pub fn main() void {
    const cpuclk0_hz = setupOrHalt();
    hal.isr.enableGlobals();
    core.log.setByteSink(logSink, null);

    printStr(msg_boot);
    printStr(msg_clock);
    printHex(cpuclk0_hz);
    printStr(msg_pad);
    printHex(bssPadAnchor());
    printStr(msg_padlen);
    printHex(@truncate(eop_pad_bytes));
    printStr(msg_newline);

    if (runOnce() != ok) {
        printStr(msg_fail);
    } else {
        printStr(msg_pass);
    }

    while (true) asm volatile ("wfi");
}
