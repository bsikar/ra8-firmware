//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native 4-bit SDHI1 + FAT32 (`fw_fs`) end-to-end demo for EK-RA8D2.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const fs = @import("fw_fs");

const ok: u16 = 0;
const err_exists: u16 = 268;
const err_invalid_size: u16 = 261;
const err_checksum_mismatch: u16 = 1282;

const uart_baud: u32 = 115_200;
const sdhi_instance: u8 = 1;
const sdhi_bus_width_4bit: u8 = 4;
const sector_bytes: u32 = 512;
const payload_bytes: usize = 1536;
const crc_offset: usize = payload_bytes - 4;

const SdcardCfg = extern struct {
    instance: u8 = 0,
    bus_width: u8 = 0,
};

const hex_digits = "0123456789ABCDEF";

var tx_payload: [payload_bytes]u8 = @splat(0);
var rx_payload: [payload_bytes]u8 = @splat(0);

export var g_sdhi_fat32_sectors: u32 = 0;
export var g_sdhi_fat32_crc: u32 = 0;
export var g_sdhi_fat32_status: u32 = 0;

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

fn sdhiReadBlocks(_: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
    if (lba > std.math.maxInt(u32)) return 520;
    return ext_ic.abi.ra8_sdcard_read_blocks(@intCast(lba), buf, count);
}

fn sdhiWriteBlocks(_: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
    if (lba > std.math.maxInt(u32)) return 520;
    return ext_ic.abi.ra8_sdcard_write_blocks(@intCast(lba), buf, count);
}

fn sdhiGetCapacity(_: ?*anyopaque, out_count: *u64, out_size: *u32) u16 {
    var blocks: u32 = 0;
    const rc = ext_ic.abi.ra8_sdcard_get_capacity(&blocks);
    if (rc != ok) return rc;
    out_count.* = blocks;
    out_size.* = sector_bytes;
    return ok;
}

fn fillPayload() u32 {
    var state: u32 = 0xFA73_2D01;
    for (0..crc_offset) |i| {
        state = state *% 1664525 +% 1013904223;
        tx_payload[i] = @truncate(state >> 16);
    }
    const crc = crc32Ieee(tx_payload[0..crc_offset]);
    std.mem.writeInt(u32, tx_payload[crc_offset..payload_bytes], crc, .little);
    return crc;
}

fn runFat32RoundTrip(expected_crc: u32) u16 {
    const backend = fs.Backend{
        .read_block = sdhiReadBlocks,
        .write_block = sdhiWriteBlocks,
        .get_capacity = sdhiGetCapacity,
        .erase_blocks = null,
        .ctx = null,
    };

    var probed: fs.FsType = .unknown;
    const probe_rc = fs.abi.ra8_fs_probe(&backend, &probed);
    if (probe_rc != ok or probed != .fat32) {
        const fmt = fs.FormatOpts{
            .type = @backingInt(fs.FsType.fat32),
            .label = "RA8D2SD",
            .sectors_per_cluster = 0,
        };
        const fmt_rc = fs.abi.ra8_fs_format(&backend, &fmt);
        if (fmt_rc != ok) return fmt_rc;
    }

    var vol: ?*fs.Mount = null;
    var rc = fs.abi.ra8_fs_mount(&backend, &vol);
    if (rc != ok) return rc;
    const v = vol orelse return 1284;
    defer _ = fs.abi.ra8_fs_unmount(v);

    if (v.fs_type != @backingInt(fs.FsType.fat32)) return 1281;

    const mk_rc = fs.abi.ra8_fs_mkdir(v, "DATA");
    if (mk_rc != ok and mk_rc != err_exists) return mk_rc;

    rc = fs.abi.ra8_fs_write_file(v, "DATA/SDHI32.BIN", &tx_payload, payload_bytes);
    if (rc != ok) return rc;

    var st: fs.Stat = .{};
    rc = fs.abi.ra8_fs_stat(v, "DATA/SDHI32.BIN", &st);
    if (rc != ok) return rc;
    if (st.size_bytes != payload_bytes) return err_invalid_size;

    var fh: ?*fs.File = null;
    rc = fs.abi.ra8_fs_open(v, "DATA/SDHI32.BIN", fs.mode_read, &fh);
    if (rc != ok) return rc;
    @memset(&rx_payload, 0);
    var got: u32 = 0;
    const r_rc = fs.abi.ra8_fs_read(fh, &rx_payload, payload_bytes, &got);
    const c_rc = fs.abi.ra8_fs_close(fh);
    if (r_rc != ok) return r_rc;
    if (c_rc != ok) return c_rc;
    if (got != payload_bytes) return err_invalid_size;
    if (!std.mem.eql(u8, &tx_payload, &rx_payload)) return err_checksum_mismatch;

    const rx_crc = crc32Ieee(rx_payload[0..crc_offset]);
    if (rx_crc != expected_crc) return err_checksum_mismatch;

    return fs.abi.ra8_fs_unlink(v, "DATA/SDHI32.BIN");
}

pub fn main() void {
    const bcfg = board.bringup.Cfg{
        .console_baud = uart_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bout = board.bringup.Rates{};
    if (board.bringup.run(&bcfg, &bout) != ok) panicHalt();
    if (board.pins.sdhiInit() != ok) panicHalt();

    hal.isr.enableGlobals();
    core.log.init();
    writeStr("sdhi_fat32_demo: boot\r\n");

    const sd_cfg = SdcardCfg{
        .instance = sdhi_instance,
        .bus_width = sdhi_bus_width_4bit,
    };
    const init_rc = ext_ic.abi.ra8_sdcard_init(&sd_cfg);
    if (init_rc != ok) {
        _ = board.leds.on(board.leds.led2);
        writeStr("sdhi_fat32_demo: FAIL sdcard_init rc=");
        writeDec(init_rc);
        writeStr("\r\n");
        panicHalt();
    }

    var sectors: u32 = 0;
    _ = ext_ic.abi.ra8_sdcard_get_capacity(&sectors);
    @as(*volatile u32, &g_sdhi_fat32_sectors).* = sectors;

    var sdhi_sts: u32 = 0;
    if (hal.sdhi.getStatus(sdhi_instance, &sdhi_sts) == ok) {
        @as(*volatile u32, &g_sdhi_fat32_status).* = sdhi_sts;
    }

    const expected_crc = fillPayload();
    const rc = runFat32RoundTrip(expected_crc);
    if (rc != ok) {
        _ = board.leds.on(board.leds.led2);
        writeStr("sdhi_fat32_demo: FAIL fat32 rc=");
        writeDec(rc);
        writeStr("\r\n");
        panicHalt();
    }

    @as(*volatile u32, &g_sdhi_fat32_crc).* = expected_crc;
    _ = board.leds.on(board.leds.led1);
    writeStr("sdhi_fat32_demo: PASS sectors=");
    writeDec(sectors);
    writeStr(" bytes=");
    writeDec(payload_bytes);
    writeStr(" crc=0x");
    writeHex32(expected_crc);
    writeStr("\r\n");
    _ = board.console.flush();
    panicHalt();
}
