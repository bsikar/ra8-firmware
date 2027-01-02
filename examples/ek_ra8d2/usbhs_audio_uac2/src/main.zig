//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBHS Audio Class 2.0 (UAC2) device bring-up, descriptor & PCM framing demo
//! for EK-RA8D2.

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const uart_baud: u32 = 115_200;
const sample_rate_hz: u32 = 48_000;
const audio_channels: u8 = 2;
const bytes_per_sample: u8 = 2;
const samples_per_ms: usize = 48;
const pcm_frame_bytes: usize = samples_per_ms * audio_channels * bytes_per_sample;
const default_vol_q8_8: i16 = -1536; // -6.0 dB

const PaudFormat = extern struct {
    sample_rate_hz: u32,
    channels: u8,
    bytes_per_sample: u8,
};

const PaudSetup = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

// Binary USB Audio Class 2.0 (UAC2, bcdADC = 0x0200) configuration descriptor tree.
const uac2_config_desc = [_]u8{
    // Configuration Descriptor (9 B, wTotalLength = 123 = 0x007B)
    0x09, 0x02, 0x7B, 0x00, 0x02, 0x01, 0x00, 0xC0, 0x32,
    // Interface Association Descriptor (8 B): Audio Class 2.0 (protocol 0x20)
    0x08, 0x0B, 0x00, 0x02, 0x01, 0x00, 0x20, 0x00,
    // Standard AC Interface 0 Alt 0 (9 B)
    0x09,
    0x04, 0x00, 0x00, 0x00, 0x01, 0x01, 0x20, 0x00,
    // Class-Specific AC Interface Header Descriptor (9 B, UAC2 0x0200, wTotalLength=58)
    0x09,
    0x24, 0x01, 0x00, 0x02, 0x01, 0x3A, 0x00, 0x00,
    // Clock Source Descriptor (8 B, ID=0x10, internal programmable clock)
    0x08,
    0x24, 0x0A, 0x10, 0x03, 0x03, 0x00, 0x00,
    // Input Terminal Descriptor (17 B, ID=0x01, USB Streaming, 2ch, ClockID=0x10)
    0x11, 0x24,
    0x02, 0x01, 0x01, 0x01, 0x00, 0x10, 0x02, 0x03, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    // Feature Unit Descriptor (12 B, ID=0x02, Src=0x01, master+L/R mute+vol)
    0x0C, 0x24, 0x06,
    0x02, 0x01, 0x0F, 0x00, 0x00, 0x00, 0x0F, 0x00, 0x00,
    // Output Terminal Descriptor (12 B, ID=0x03, Speaker 0x0301, Src=0x02, ClockID=0x10)
    0x0C, 0x24, 0x03, 0x03, 0x01, 0x03, 0x00, 0x02, 0x10,
    0x00, 0x00, 0x00,
    // Standard AS Interface 1 Alt 0 (zero bandwidth, 9 B)
    0x09, 0x04, 0x01, 0x00, 0x00, 0x01,
    0x02, 0x20, 0x00,
    // Standard AS Interface 1 Alt 1 (active streaming, 9 B)
    0x09, 0x04, 0x01, 0x01, 0x01, 0x01,
    0x02, 0x20, 0x00,
    // Class-Specific AS Interface Descriptor (16 B, Terminal=0x01, Format Type I)
    0x10, 0x24, 0x01, 0x01, 0x00, 0x01,
    0x01, 0x00, 0x00, 0x00, 0x02, 0x03, 0x00, 0x00, 0x00,
    0x00,
    // Class-Specific Type I Format Descriptor (6 B, 2 bytes/slot, 16-bit)
    0x06, 0x24, 0x02, 0x01, 0x02, 0x10,
    // Standard HS Isochronous OUT Endpoint 0x02 (7 B, 192 B/ms, bInterval=4)
    0x07, 0x05,
    0x02, 0x05, 0xC0, 0x00, 0x04,
    // Class-Specific AS Isochronous Endpoint Descriptor (8 B)
    0x08, 0x25, 0x01, 0x00,
    0x00, 0x00, 0x00, 0x00,
};

const hex_digits = "0123456789ABCDEF";
var pcm_frame: [pcm_frame_bytes]u8 align(4) = @splat(0);
var setup_hits: u32 = 0;

export var g_uac2_desc_len: u32 = uac2_config_desc.len;
export var g_uac2_setup_hits: u32 = 0;
export var g_uac2_pcm_crc: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn writeStr(s: []const u8) void {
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

fn uac2SetupHandler(_: ?*anyopaque, setup: *const PaudSetup) u16 {
    if (setup.b_request == 0x01 or setup.b_request == 0x81) {
        setup_hits +%= 1;
        return ok;
    }
    return 0x107;
}

fn synthesizePcmTone() u32 {
    // 1 kHz triangle wave at 48 kHz (48 samples/period), stereo L/R quadrature.
    for (0..samples_per_ms) |i| {
        const quarter: i32 = 12;
        const pos: i32 = @intCast(i);
        const tri_l: i32 = if (pos < quarter)
            pos * 1000
        else if (pos < 3 * quarter)
            (2 * quarter - pos) * 1000
        else
            (pos - 4 * quarter) * 1000;
        const tri_r: i32 = -tri_l;
        const off = i * 4;
        std.mem.writeInt(i16, pcm_frame[off .. off + 2], @intCast(tri_l), .little);
        std.mem.writeInt(i16, pcm_frame[off + 2 .. off + 4], @intCast(tri_r), .little);
    }
    return crc32Ieee(&pcm_frame);
}

fn runUac2SelfTest(out_crc: *u32) u16 {
    // Verify configuration descriptor wTotalLength matches binary length.
    const declared_len = std.mem.readInt(u16, uac2_config_desc[2..4], .little);
    if (declared_len != uac2_config_desc.len) return 0x501;

    var rc = hal.abi.ra8_usb_paud_init(hal.usb.speed_hs);
    if (rc != ok) return rc;
    defer _ = hal.abi.ra8_usb_paud_close();

    rc = hal.abi.ra8_usb_paud_set_descriptors(&uac2_config_desc, uac2_config_desc.len);
    if (rc != ok) return rc;

    const want_fmt = PaudFormat{
        .sample_rate_hz = sample_rate_hz,
        .channels = audio_channels,
        .bytes_per_sample = bytes_per_sample,
    };
    rc = hal.abi.ra8_usb_paud_set_format(want_fmt);
    if (rc != ok) return rc;

    var got_fmt = PaudFormat{ .sample_rate_hz = 0, .channels = 0, .bytes_per_sample = 0 };
    rc = hal.abi.ra8_usb_paud_get_format(&got_fmt);
    if (rc != ok) return rc;
    if (got_fmt.sample_rate_hz != sample_rate_hz or got_fmt.channels != audio_channels or got_fmt.bytes_per_sample != bytes_per_sample) {
        return 0x501;
    }

    rc = hal.abi.ra8_usb_paud_set_volume(default_vol_q8_8);
    if (rc != ok) return rc;
    var got_vol: i16 = 0;
    rc = hal.abi.ra8_usb_paud_get_volume(&got_vol);
    if (rc != ok) return rc;
    if (got_vol != default_vol_q8_8) return 0x501;

    setup_hits = 0;
    rc = hal.abi.ra8_usb_paud_attach_setup_handler(&uac2SetupHandler, null);
    if (rc != ok) return rc;

    // UAC2 Clock Source GET CUR (0xA1, 0x01, CS_SAM_FREQ_CONTROL=0x0100, Entity=0x10)
    const get_rate = PaudSetup{
        .bm_request_type = 0xA1,
        .b_request = 0x01,
        .w_value = 0x0100,
        .w_index = 0x1000,
        .w_length = 4,
    };
    rc = hal.abi.ra8_usb_paud_handle_setup(&get_rate);
    if (rc != ok) return rc;

    // UAC2 Feature Unit SET CUR Volume (0x21, 0x01, FU_VOLUME_CONTROL=0x0200, Entity=0x02)
    const set_vol = PaudSetup{
        .bm_request_type = 0x21,
        .b_request = 0x01,
        .w_value = 0x0200,
        .w_index = 0x0200,
        .w_length = 2,
    };
    rc = hal.abi.ra8_usb_paud_handle_setup(&set_vol);
    if (rc != ok) return rc;
    if (setup_hits != 2) return 0x501;

    out_crc.* = synthesizePcmTone();
    @as(*volatile u32, &g_uac2_setup_hits).* = setup_hits;
    @as(*volatile u32, &g_uac2_pcm_crc).* = out_crc.*;
    return ok;
}

pub fn main() void {
    const bcfg = board.bringup.Cfg{
        .console_baud = uart_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bout = board.bringup.Rates{};
    if (board.bringup.run(&bcfg, &bout) != ok) panicHalt();
    hal.isr.enableGlobals();

    writeStr("usbhs_audio_uac2: boot\r\n");

    var pcm_crc: u32 = 0;
    const rc = runUac2SelfTest(&pcm_crc);
    if (rc != ok) {
        _ = board.leds.on(board.leds.led2);
        writeStr("usbhs_audio_uac2: FAIL rc=");
        writeDec(rc);
        writeStr("\r\n");
        _ = board.console.flush();
        panicHalt();
    }

    _ = board.leds.on(board.leds.led1);
    writeStr("usbhs_audio_uac2: PASS rate=48000 ch=2 desc=");
    writeDec(uac2_config_desc.len);
    writeStr(" setup=");
    writeDec(setup_hits);
    writeStr(" crc=0x");
    writeHex32(pcm_crc);
    writeStr("\r\n");
    _ = board.console.flush();
    panicHalt();
}
