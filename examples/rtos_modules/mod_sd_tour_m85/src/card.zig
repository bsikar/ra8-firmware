//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The card half of mod_sd_tour_m85 (RA8FW-1023): bring up the micro-SD card
//! on SDHI1, mount its FAT volume through fw_fs over a Zig block backend,
//! and read the signed `.fwapp` (`mod_tour_m33.fwapp`) into RAM with its
//! header checked. The same volume backs the module's own file calls
//! (backend.zig), which reuses the mount here.

const std = @import("std");
const fs = @import("fw_fs");
const board = @import("ra8_board");
const ext_ic = @import("ra8_ext_ic");

/// The file the build installs under arm/.
pub const tour_name = "mod_tour_m33.fwapp";
/// Largest image read into RAM.
pub const file_max = 64 * 1024;
/// sizeof(appimg.Header): canonical format v3 is 224 bytes
/// (libs/os/fw_app/src/internal/appimg.zig).
pub const header_bytes = 224;

/// Canonical format v3 header size (224 bytes).
pub fn headerBytes(_: []const u8) usize {
    return header_bytes;
}
/// appimg.Header.magic, ASCII "FWAP" (`0x46 0x57 0x41 0x50` on disk).
pub const appimg_magic: [4]u8 = .{ 'F', 'W', 'A', 'P' };
const format_version_v3: u32 = 3;
const code_size_offset = 24;
const data_size_offset = 28;
const icon_offset_pos = 120;
const icon_length_pos = 124;

const sdhi_instance: u8 = 1;
const bus_width_4bit: u8 = 4;
const block_bytes: u32 = 512;
const mode_read: u32 = 0;
const ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;
const err_out_of_range: u16 = 0x208;

/// `fw_fs` backend vtable layout (`libs/core/fw_fs`), field order exact.
const FsBackend = extern struct {
    read_block: *const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) u16,
    write_block: *const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) u16,
    get_capacity: *const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) u16,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

/// `ra8_sdcard_cfg_t`.
const SdCfg = extern struct { instance: u8, bus_width: u8 };

pub const Fail = error{ pins, card, mount, open, size, read, header };

fn readBlocks(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    _ = ctx;
    const first = std.math.cast(u32, lba) orelse return err_out_of_range;
    return ext_ic.abi.ra8_sdcard_read_blocks(first, buf, count);
}

fn writeBlocks(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    _ = ctx;
    const first = std.math.cast(u32, lba) orelse return err_out_of_range;
    return ext_ic.abi.ra8_sdcard_write_blocks(first, buf, count);
}

fn capacity(ctx: ?*anyopaque, out_blocks: ?*u64, out_size: ?*u32) callconv(.c) u16 {
    _ = ctx;
    const blocks_out = out_blocks orelse return err_invalid_arg;
    const size_out = out_size orelse return err_invalid_arg;
    var blocks: u32 = 0;
    const err = ext_ic.abi.ra8_sdcard_get_capacity(&blocks);
    if (err != ok) return err;
    blocks_out.* = blocks;
    size_out.* = block_bytes;
    return ok;
}

const backend = FsBackend{ .read_block = &readBlocks, .write_block = &writeBlocks, .get_capacity = &capacity };

/// True when `bytes` opens with an .fwapp header whose declared code and
/// data sizes account for exactly the rest of the file.
pub fn headerOk(bytes: []const u8) bool {
    if (bytes.len < header_bytes) return false;
    if (!std.mem.eql(u8, bytes[0..4], &appimg_magic)) return false;
    if (std.mem.readInt(u32, bytes[4..8], .little) != format_version_v3) return false;
    const code = std.mem.readInt(u32, bytes[code_size_offset..][0..4], .little);
    const data = std.mem.readInt(u32, bytes[data_size_offset..][0..4], .little);
    const icon_offset = std.mem.readInt(u32, bytes[icon_offset_pos..][0..4], .little);
    const icon_length = std.mem.readInt(u32, bytes[icon_length_pos..][0..4], .little);
    const payload = if (icon_length > 0)
        @max(@as(u64, code) + data, @as(u64, icon_offset) + icon_length)
    else
        @as(u64, code) + data;
    return @as(u64, header_bytes) + payload == bytes.len;
}

var mounted: ?*anyopaque = null;

fn openCard() Fail!?*anyopaque {
    if (mounted) |mount| return mount;
    if (board.pins.sdhiInit() != ok) return error.pins;
    const cfg = SdCfg{ .instance = sdhi_instance, .bus_width = bus_width_4bit };
    if (ext_ic.abi.ra8_sdcard_init(&cfg) != ok) return error.card;
    var mount: ?*anyopaque = null;
    if (fs.abi.ra8_fs_mount(@ptrCast(&backend), @ptrCast(&mount)) != ok) return error.mount;
    mounted = mount;
    return mount;
}

/// The mounted FAT volume, for the module's own file calls (backend.zig).
pub fn volume() Fail!?*anyopaque {
    return openCard();
}

/// Reads `name` off the card into `buf` and checks its header; returns the
/// file length. The card is brought up and mounted on the first call only.
pub fn readApp(name: [*:0]const u8, buf: []u8) Fail!usize {
    const mount = try openCard();
    var file: ?*anyopaque = null;
    if (fs.abi.ra8_fs_open(mount, name, @intCast(mode_read), @ptrCast(&file)) != ok) return error.open;
    defer _ = fs.abi.ra8_fs_close(@ptrCast(file));
    var size: u64 = 0;
    if (fs.abi.ra8_fs_size(@ptrCast(file), &size) != ok or size > buf.len) return error.size;
    const read_len = std.math.cast(u32, size) orelse return error.size;
    var got: u32 = 0;
    if (fs.abi.ra8_fs_read(@ptrCast(file), buf.ptr, read_len, &got) != ok or got != read_len) return error.read;
    if (!headerOk(buf[0..got])) return error.header;
    return got;
}
