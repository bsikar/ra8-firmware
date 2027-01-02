//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ethernet GWCA + MFWD + RMAC internal loopback frame forwarding demo
//! for EK-RA8D2.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const err_no_data: u16 = 0x10A;
const err_hw_timeout: u16 = 0x203;
const err_invalid_size: u16 = 0x105;
const err_crc_mismatch: u16 = 0x405;

const l3_baud: u32 = 115_200;
const l3_period_ms: u32 = 1000;
const mstp_eswm: u16 = (2 << 8) | 30;
const l3_src_port: u8 = 0;
const l3_rx_queue: u8 = 0;
const l3_fwd_mask_all: u8 = 0x7F;
const rmac_iface_gmii: u8 = 2;
const rmac_speed_1000m: u8 = 2;
const rmac_duplex_full: u8 = 1;
const rmac_filter_promisc: u32 = 0xFFFF_FFFF;

const eth_hdr_len: usize = 14;
const ipv4_hdr_len: usize = 20;
const payload_len: usize = 40;
const fcs_len: usize = 4;
const frame_bytes: usize = eth_hdr_len + ipv4_hdr_len + payload_len + fcs_len;
const crc_offset: usize = frame_bytes - fcs_len;
const rx_poll_budget: u32 = 50_000;

const local_mac = [6]u8{ 0x02, 0xA8, 0xD2, 0x00, 0x01, 0x01 };
const hex_digits = "0123456789ABCDEF";

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn writeStr(s: []const u8) void {
    if (s.len == 0) return;
    _ = board.console.write(s);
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

fn writeHex32(val: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        buf[i] = hex_digits[@intCast((val >> shift) & 0xF)];
    }
    writeStr(&buf);
}

fn ipv4Checksum(hdr: []const u8) u16 {
    var sum: u32 = 0;
    var i: usize = 0;
    while (i + 1 < hdr.len) : (i += 2) {
        sum += (@as(u32, hdr[i]) << 8) | @as(u32, hdr[i + 1]);
    }
    while ((sum >> 16) != 0) {
        sum = (sum & 0xFFFF) + (sum >> 16);
    }
    return @truncate(~sum);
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

fn buildIpv4Frame(buf: *[frame_bytes]u8, seq: u32) u32 {
    @memset(buf, 0);
    @memcpy(buf[0..6], &local_mac);
    @memcpy(buf[6..12], &local_mac);
    buf[12] = 0x08;
    buf[13] = 0x00;

    var ip = buf[eth_hdr_len .. eth_hdr_len + ipv4_hdr_len];
    ip[0] = 0x45;
    ip[1] = 0x00;
    std.mem.writeInt(u16, ip[2..4], @intCast(ipv4_hdr_len + payload_len), .big);
    std.mem.writeInt(u16, ip[4..6], @truncate(seq), .big);
    ip[6] = 0x40;
    ip[7] = 0x00;
    ip[8] = 64;
    ip[9] = 0xFD;
    ip[10] = 0;
    ip[11] = 0;
    ip[12] = 192;
    ip[13] = 168;
    ip[14] = 1;
    ip[15] = 10;
    ip[16] = 192;
    ip[17] = 168;
    ip[18] = 1;
    ip[19] = 20;
    const hdr_csum = ipv4Checksum(ip);
    std.mem.writeInt(u16, ip[10..12], hdr_csum, .big);

    const pay_start = eth_hdr_len + ipv4_hdr_len;
    std.mem.writeInt(u32, buf[pay_start .. pay_start + 4], seq, .little);
    for (4..payload_len) |i| {
        buf[pay_start + i] = @truncate((seq *% 17 +% @as(u32, @intCast(i)) * 29) ^ 0x5C);
    }

    const crc = crc32Ieee(buf[0..crc_offset]);
    std.mem.writeInt(u32, buf[crc_offset..frame_bytes], crc, .little);
    return crc;
}

fn setupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{
        .console_baud = l3_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
}

fn initForwardingPath() u16 {
    var err = hal.abi.ra8_cgc_eswclk_init();
    if (err != ok) return err;
    err = hal.abi.ra8_mstp_enable(mstp_eswm);
    if (err != ok) return err;
    err = hal.abi.ra8_eth_coma_bringup();
    if (err != ok) return err;
    err = hal.eth.mfwd.ra8_eth_mfwd_init();
    if (err != ok) return err;

    const eth_cfg = hal.eth.Cfg{
        .mac_address = local_mac,
        .channel = l3_src_port,
        .num_tx_descriptors = 8,
        .num_rx_descriptors = 8,
        .buffer_size = 1536,
    };
    err = hal.abi.ra8_eth_open(&eth_cfg);
    if (err != ok) return err;

    const masks = [3]u8{ l3_fwd_mask_all, l3_fwd_mask_all, l3_fwd_mask_all };
    err = hal.eth.mfwd.ra8_eth_mfwd_set_forwarding_masks(&masks);
    if (err != ok) return err;
    err = hal.eth.mfwd.ra8_eth_mfwd_route_queue(l3_src_port, l3_rx_queue);
    if (err != ok) return err;

    err = hal.abi.ra8_rmac_set_link(l3_src_port, rmac_iface_gmii, rmac_speed_1000m, rmac_duplex_full);
    if (err != ok) return err;
    err = hal.abi.ra8_rmac_set_rx_filter(l3_src_port, rmac_filter_promisc);
    if (err != ok) return err;
    return hal.abi.ra8_rmac_set_loopback(l3_src_port, true);
}

fn forwardAndVerifyFrame(seq: u32, out_crc: *u32, out_mfwd_sts: *u32) u16 {
    var tx_frame: [frame_bytes]u8 = undefined;
    var rx_frame: [frame_bytes + 64]u8 = @splat(0);
    const expected_crc = buildIpv4Frame(&tx_frame, seq);

    var err = hal.abi.ra8_eth_write(&tx_frame, frame_bytes);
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
    if (ipv4Checksum(rx_frame[eth_hdr_len .. eth_hdr_len + ipv4_hdr_len]) != 0) return err_crc_mismatch;

    const rx_crc = crc32Ieee(rx_frame[0..crc_offset]);
    const wire_crc = std.mem.readInt(u32, rx_frame[crc_offset..frame_bytes], .little);
    if (rx_crc != expected_crc or wire_crc != expected_crc) return err_crc_mismatch;

    err = hal.eth.mfwd.ra8_eth_mfwd_get_status(out_mfwd_sts);
    if (err != ok) return err;
    out_crc.* = rx_crc;
    return ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const init_rc = initForwardingPath();
    if (init_rc != ok) {
        _ = board.leds.on(board.leds.led2);
        writeStr("l3sw: forward FAIL init rc=");
        writeDec(init_rc);
        writeStr("\r\n");
        panicHalt();
    }

    var seq: u32 = 1;
    while (true) : (seq +%= 1) {
        var crc: u32 = 0;
        var mfwd_sts: u32 = 0;
        const rc = forwardAndVerifyFrame(seq, &crc, &mfwd_sts);
        if (rc == ok) {
            writeStr("l3sw: forward PASS seq=");
            writeDec(seq);
            writeStr(" len=");
            writeDec(frame_bytes);
            writeStr(" crc=0x");
            writeHex32(crc);
            writeStr(" mfwd=0x");
            writeHex32(mfwd_sts);
            writeStr("\r\n");
            _ = board.leds.toggle(board.leds.led1);
        } else {
            writeStr("l3sw: forward FAIL rc=");
            writeDec(rc);
            writeStr("\r\n");
            _ = board.leds.on(board.leds.led2);
        }
        core.time.delayMs(l3_period_ms);
    }
}
