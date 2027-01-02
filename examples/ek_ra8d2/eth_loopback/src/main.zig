//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ethernet GWCA + RMAC internal MAC loopback DMA frame verification demo
//! for EK-RA8D2.

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const err_no_data: u16 = 0x10A;
const err_crc_mismatch: u16 = 0x405;
const err_hw_timeout: u16 = 0x203;
const err_invalid_size: u16 = 0x105;

const mstp_eswm: u16 = (2 << 8) | 30;
const eth_port: u8 = 0;
const rmac_iface_gmii: u8 = 2;
const rmac_speed_1000m: u8 = 2;
const rmac_duplex_full: u8 = 1;
const rmac_filter_promisc: u32 = 0xFFFF_FFFF;

const console_baud: u32 = 115_200;
const burst_count: u8 = 4;
const frame_bytes: usize = 64;
const payload_end: usize = frame_bytes - 4;
const rx_poll_budget: u32 = 50_000;
const num_desc: u16 = 8;
const buf_size: u16 = 1536;

const local_mac = [6]u8{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 };
const hex_digits = "0123456789ABCDEF";

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn writeStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn writeHex32(val: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        buf[i] = hex_digits[@intCast((val >> shift) & 0xF)];
    }
    writeStr(&buf);
}

fn writeDec(val_in: u32) void {
    var val = val_in;
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    if (val == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (val > 0 and n < buf.len) : (n += 1) {
        buf[n] = @intCast('0' + (val % 10));
        val /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        writeStr(buf[n - 1 - i ..][0..1]);
    }
}

fn crc32Ieee(data: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (data) |b| {
        crc ^= @as(u32, b);
        for (0..8) |_| {
            const mask = @as(u32, 0) -% (crc & 1);
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    return ~crc;
}

fn buildFrame(buf: *[frame_bytes]u8, seq: u8) u32 {
    @memcpy(buf[0..6], &local_mac);
    @memcpy(buf[6..12], &local_mac);
    buf[12] = 0x88;
    buf[13] = 0xB5;
    buf[14] = seq;
    buf[15] = @truncate(payload_end);
    for (16..payload_end) |i| {
        buf[i] = @truncate((@as(u32, seq) * 37 +% @as(u32, @intCast(i)) * 13) ^ 0xA5);
    }
    const crc = crc32Ieee(buf[0..payload_end]);
    std.mem.writeInt(u32, buf[payload_end..frame_bytes], crc, .little);
    return crc;
}

fn setupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
}

fn runLoopbackBurst(out_last_crc: *u32, out_stats: *hal.eth.Stats) u16 {
    var err = hal.abi.ra8_cgc_eswclk_init();
    if (err != ok) return err;
    err = hal.abi.ra8_mstp_enable(mstp_eswm);
    if (err != ok) return err;
    err = hal.abi.ra8_eth_coma_bringup();
    if (err != ok) return err;

    const eth_cfg = hal.eth.Cfg{
        .mac_address = local_mac,
        .channel = eth_port,
        .num_tx_descriptors = num_desc,
        .num_rx_descriptors = num_desc,
        .buffer_size = buf_size,
    };
    err = hal.abi.ra8_eth_open(&eth_cfg);
    if (err != ok) return err;
    defer _ = hal.abi.ra8_eth_close();

    err = hal.abi.ra8_rmac_set_link(eth_port, rmac_iface_gmii, rmac_speed_1000m, rmac_duplex_full);
    if (err != ok) return err;
    err = hal.abi.ra8_rmac_set_rx_filter(eth_port, rmac_filter_promisc);
    if (err != ok) return err;
    err = hal.abi.ra8_rmac_set_loopback(eth_port, true);
    if (err != ok) return err;
    defer _ = hal.abi.ra8_rmac_set_loopback(eth_port, false);

    var tx_frame: [frame_bytes]u8 = @splat(0);
    var rx_frame: [frame_bytes + 64]u8 = @splat(0);

    var seq: u8 = 0;
    while (seq < burst_count) : (seq += 1) {
        const expected_crc = buildFrame(&tx_frame, seq);
        err = hal.abi.ra8_eth_write(&tx_frame, frame_bytes);
        if (err != ok) return err;

        var got_len: u32 = 0;
        var poll: u32 = 0;
        var rx_err: u16 = err_no_data;
        while (poll < rx_poll_budget) : (poll += 1) {
            rx_err = hal.abi.ra8_eth_read(&rx_frame, rx_frame.len, &got_len);
            if (rx_err != err_no_data) break;
        }
        if (rx_err != ok) return if (rx_err == err_no_data) err_hw_timeout else rx_err;
        if (got_len < frame_bytes) return err_invalid_size;
        if (!std.mem.eql(u8, &tx_frame, rx_frame[0..frame_bytes])) return err_crc_mismatch;
        const rx_crc = crc32Ieee(rx_frame[0..payload_end]);
        const wire_crc = std.mem.readInt(u32, rx_frame[payload_end..frame_bytes], .little);
        if (rx_crc != expected_crc or wire_crc != expected_crc) return err_crc_mismatch;
        out_last_crc.* = rx_crc;
    }

    err = hal.abi.ra8_eth_get_stats(out_stats);
    if (err != ok) return err;
    if (out_stats.tx_ok < burst_count or out_stats.rx_ok < burst_count) return err_invalid_size;
    return ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    writeStr("etha: boot\r\n");

    var last_crc: u32 = 0;
    var stats = hal.eth.Stats{};
    const rc = runLoopbackBurst(&last_crc, &stats);
    if (rc != ok) {
        _ = board.leds.on(board.leds.led2);
        writeStr("etha: loopback failed rc=");
        writeDec(rc);
        writeStr("\r\n");
        panicHalt();
    }

    _ = board.leds.on(board.leds.led1);
    writeStr("etha: loopback ok frames=");
    writeDec(stats.rx_ok);
    writeStr(" crc=0x");
    writeHex32(last_crc);
    writeStr("\r\n");
    _ = board.console.flush();

    while (true) asm volatile ("wfi");
}
