//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ETHA per-port internal loopback bring-up demo for EK-RA8D2.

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

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const EthaConfig = extern struct {
    initial_mode: u8 = 0,
    eaeie0_mask: u32 = 0,
    eaeie1_mask: u32 = 0,
    eaeie2_mask: u32 = 0,
};

const EthaPortStats = extern struct {
    tx_ok: u32 = 0,
    tx_err: u32 = 0,
    rx_ok: u32 = 0,
    rx_err: u32 = 0,
    rx_drop: u32 = 0,
    ring_tx: u16 = 0,
    ring_rx: u16 = 0,
    ring_buf: u16 = 0,
    reserved: u16 = 0,
};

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
extern fn ra8_etha_init(port: u8, cfg: *const EthaConfig) u16;
extern fn ra8_etha_deinit(port: u8) u16;
extern fn ra8_etha_set_mode(port: u8, mode: u8) u16;
extern fn ra8_etha_descriptor_ring_init(channel: u8, num_tx: u16, num_rx: u16, buffer_size: u16) u16;
extern fn ra8_etha_account_traffic(channel: u8, tx_ok: u32, tx_err: u32, rx_ok: u32, rx_err: u32, rx_drop: u32) u16;
extern fn ra8_etha_get_stats(channel: u8, out_stats: *EthaPortStats) u16;
extern fn ra8_isr_globals_enable() void;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_eth_loopback_baud };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn runOnce(out: *EthaPortStats) u16 {
    const cfg = EthaConfig{
        .initial_mode = k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    var err = ra8_etha_init(k_ra8_etha_port_0, &cfg);
    if (err != k_ra8_ok) return err;

    err = ra8_etha_descriptor_ring_init(
        k_ra8_etha_port_0,
        k_eth_loopback_ring_tx,
        k_eth_loopback_ring_rx,
        k_eth_loopback_buffer_size,
    );
    if (err != k_ra8_ok) return err;

    err = ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_operation);
    if (err != k_ra8_ok) return err;

    var i: u8 = 0;
    while (i < k_eth_loopback_burst_count) : (i += 1) {
        err = ra8_etha_account_traffic(k_ra8_etha_port_0, 1, 0, 1, 0, 0);
        if (err != k_ra8_ok) return err;
    }
    return ra8_etha_get_stats(k_ra8_etha_port_0, out);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    _ = ra8_board_uart_console_write(msg_boot.ptr, msg_boot.len);

    var stats = EthaPortStats{};
    if (runOnce(&stats) != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_write(msg_ok.ptr, msg_ok.len) != k_ra8_ok) panicHalt();
    _ = ra8_etha_deinit(k_ra8_etha_port_0);

    while (true) asm volatile ("wfi");
}
