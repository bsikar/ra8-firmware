//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bare-metal ra8_eth_open() bring-up probe (EK-RA8D2).

const k_ra8_ok: u16 = 0;
const k_eop_uart_baud: u32 = 115_200;
const k_eop_channel: u8 = 1;
const k_eop_pad_bytes: usize = 393_168;

comptime {
    if (k_eop_pad_bytes % 16 != 0) @compileError("pad must be a multiple of 16");
    if (k_eop_pad_bytes < 16) @compileError("pad must be non-empty");
}

/// Leading `.bss` pad positioning library Ethernet statics in SRAM.
var s_eop_bss_pad: [k_eop_pad_bytes]u8 linksection(".bss") = undefined;

const msg_boot = "eth-open-probe: boot\r\n";
const msg_clock = "eth-open-probe: cpuclk0=";
const msg_pad = " bss_pad=";
const msg_padlen = " pad_bytes=";
const msg_board = "eth-open-probe: board_eth rc=";
const msg_opening = "eth-open-probe: calling ra8_eth_open ch=1\r\n";
const msg_open_rc = "eth-open-probe: eth_open rc=";
const msg_pass = "eth-open-probe: PASS\r\n";
const msg_fail = "eth-open-probe: FAIL\r\n";
const msg_hw_fail = "eth-open-probe: hw_init_failed\r\n";
const msg_newline = "\r\n";
const hex_digits = "0123456789ABCDEF";
const msg_hex_lead = "0x";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const EthCfg = extern struct {
    mac_address: [6]u8 = .{ 0, 0, 0, 0, 0, 0 },
    channel: u8 = 0,
    num_tx_descriptors: u16 = 0,
    num_rx_descriptors: u16 = 0,
    buffer_size: u16 = 0,
};

const LogSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_ethernet_init() u16 {
    const Abi = struct {
        extern fn ra8_board_ethernet_init() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_ethernet_init());
}
extern fn ra8_eth_open(cfg: *const EthCfg) u16;
extern fn ra8_log_set_byte_sink(sink_fn: LogSinkFn, ctx: ?*anyopaque) void;
extern fn ra8_isr_globals_enable() void;

fn printStr(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    var b = byte;
    _ = ra8_board_uart_console_write(@ptrCast(&b), 1);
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
    const p: *volatile u8 = &s_eop_bss_pad[0];
    p.* = 0xA5;
    return @truncate(@intFromPtr(&s_eop_bss_pad[0]));
}

fn panicHalt() noreturn {
    printStr(msg_hw_fail);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() u32 {
    const bringup_cfg = BringupCfg{ .console_baud = k_eop_uart_baud };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    return bringup_out.cpuclk0_hz;
}

fn runOnce() u16 {
    const board_rc = ra8_board_ethernet_init();
    printStr(msg_board);
    printUint(board_rc);
    printStr(msg_newline);
    if (board_rc != k_ra8_ok) return board_rc;

    const cfg = EthCfg{
        .mac_address = .{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 },
        .channel = k_eop_channel,
        .num_tx_descriptors = 0,
        .num_rx_descriptors = 0,
        .buffer_size = 0,
    };

    printStr(msg_opening);
    const open_rc = ra8_eth_open(&cfg);
    printStr(msg_open_rc);
    printUint(open_rc);
    printStr(msg_newline);
    return open_rc;
}

pub fn main() void {
    const cpuclk0_hz = setupOrHalt();
    ra8_isr_globals_enable();
    ra8_log_set_byte_sink(logSink, null);

    printStr(msg_boot);
    printStr(msg_clock);
    printHex(cpuclk0_hz);
    printStr(msg_pad);
    printHex(bssPadAnchor());
    printStr(msg_padlen);
    printHex(@truncate(k_eop_pad_bytes));
    printStr(msg_newline);

    if (runOnce() != k_ra8_ok) {
        printStr(msg_fail);
    } else {
        printStr(msg_pass);
    }

    while (true) asm volatile ("wfi");
}
