//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The card half of mod_sd_hello_m85 (RA8FW-829): bring up the micro-SD card
//! on SDHI1, mount its FAT volume through fw_fs over a Zig block backend,
//! and read a signed `.fwapp` (`mod_hello_m33.fwapp`, then
//! `mod_fault_m33.fwapp`, RA8FW-837) into RAM with its header checked.

const std = @import("std");

/// The files the build installs under arm/ (RA8FW-479, RA8FW-837).
pub const hello_name = "mod_hello_m33.fwapp";
pub const fault_name = "mod_fault_m33.fwapp";
/// Largest image read into RAM.
pub const file_max = 64 * 1024;
/// sizeof(appimg.Header): format v1 is 160 bytes, format v2 is 168 bytes
/// (libs/os/fw_app/src/internal/appimg.zig).
pub const header_bytes = 168;

/// Dynamic header size based on format version: 160 for v1, 168 for v2.
pub fn headerBytes(bytes: []const u8) usize {
    if (bytes.len >= 8) {
        const version = std.mem.readInt(u32, bytes[4..8], .little);
        if (version == 1) return 160;
        if (version == 2) return 168;
    }
    return header_bytes;
}
/// appimg.Header.magic, "FWAP" (0x4657_4150).
pub const appimg_magic: u32 = 0x4657_4150;
const code_size_offset = 12;
const data_size_offset = 16;

const sdhi_instance: u8 = 1;
const bus_width_4bit: u8 = 4;
const block_bytes: u32 = 512;
const mode_read: c_uint = 0;
const ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;
const err_out_of_range: u16 = 0x208;

/// `ra8_fs_backend_t` (libs/core/fw_fs/inc/ra8_fs_types.h), field order exact.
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

extern fn ra8_board_sdhi_pins_init() u16;
extern fn ra8_sdcard_init(cfg: *const SdCfg) u16;
extern fn ra8_sdcard_read_blocks(lba: u32, buf: ?[*]u8, count: u32) u16;
extern fn ra8_sdcard_write_blocks(lba: u32, buf: ?[*]const u8, count: u32) u16;
extern fn ra8_sdcard_get_capacity(out_blocks: *u32) u16;
extern fn ra8_fs_mount(backend: *const FsBackend, out_handle: *?*anyopaque) u16;
extern fn ra8_fs_open(handle: ?*anyopaque, path: [*:0]const u8, mode: c_uint, out_file: *?*anyopaque) u16;
extern fn ra8_fs_size(file: ?*anyopaque, out_bytes: *u64) u16;
extern fn ra8_fs_read(file: ?*anyopaque, buf: [*]u8, max_len: u32, got_len: *u32) u16;
extern fn ra8_fs_close(file: ?*anyopaque) u16;

fn readBlocks(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    _ = ctx;
    const first = std.math.cast(u32, lba) orelse return err_out_of_range;
    return ra8_sdcard_read_blocks(first, buf, count);
}

fn writeBlocks(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    _ = ctx;
    const first = std.math.cast(u32, lba) orelse return err_out_of_range;
    return ra8_sdcard_write_blocks(first, buf, count);
}

fn capacity(ctx: ?*anyopaque, out_blocks: ?*u64, out_size: ?*u32) callconv(.c) u16 {
    _ = ctx;
    const blocks_out = out_blocks orelse return err_invalid_arg;
    const size_out = out_size orelse return err_invalid_arg;
    var blocks: u32 = 0;
    const err = ra8_sdcard_get_capacity(&blocks);
    if (err != ok) return err;
    blocks_out.* = blocks;
    size_out.* = block_bytes;
    return ok;
}

const backend = FsBackend{ .read_block = &readBlocks, .write_block = &writeBlocks, .get_capacity = &capacity };

/// True when `bytes` opens with an .fwapp header whose declared code and
/// data sizes account for exactly the rest of the file.
pub fn headerOk(bytes: []const u8) bool {
    if (bytes.len < 8) return false;
    if (std.mem.readInt(u32, bytes[0..4], .little) != appimg_magic) return false;
    const version = std.mem.readInt(u32, bytes[4..8], .little);
    const hdr_len: u64 = if (version == 1) 160 else if (version == 2) 168 else return false;
    if (bytes.len < hdr_len) return false;
    const code = std.mem.readInt(u32, bytes[code_size_offset..][0..4], .little);
    const data = std.mem.readInt(u32, bytes[data_size_offset..][0..4], .little);
    if (version == 1) {
        return hdr_len + code + data == bytes.len;
    }
    const icon_offset = std.mem.readInt(u32, bytes[96..100], .little);
    const icon_length = std.mem.readInt(u32, bytes[100..104], .little);
    const payload = if (icon_length > 0)
        @max(@as(u64, code) + data, @as(u64, icon_offset) + icon_length)
    else
        @as(u64, code) + data;
    return hdr_len + payload == bytes.len;
}

var mounted: ?*anyopaque = null;

fn openCard() Fail!?*anyopaque {
    if (mounted) |mount| return mount;
    if (ra8_board_sdhi_pins_init() != ok) return error.pins;
    const cfg = SdCfg{ .instance = sdhi_instance, .bus_width = bus_width_4bit };
    if (ra8_sdcard_init(&cfg) != ok) return error.card;
    var mount: ?*anyopaque = null;
    if (ra8_fs_mount(&backend, &mount) != ok) return error.mount;
    mounted = mount;
    return mount;
}

/// Fallback images carried in MRAM (.txm_module, linker_append.ld).
extern const g_ra8_ls_txm_module_start: u8;
extern const g_ra8_ls_txm_module_end: u8;

fn embeddedAppLen(slice: []const u8) ?usize {
    if (slice.len < 8) return null;
    const version = std.mem.readInt(u32, slice[4..8], .little);
    const hdr_len: u64 = if (version == 1) 160 else if (version == 2) 168 else return null;
    if (slice.len < hdr_len) return null;
    const code: u64 = std.mem.readInt(u32, slice[code_size_offset..][0..4], .little);
    const data: u64 = std.mem.readInt(u32, slice[data_size_offset..][0..4], .little);
    const code_data = code + data;
    const payload: u64 = if (version == 2) blk: {
        const icon_off: u64 = std.mem.readInt(u32, slice[96..100], .little);
        const icon_len: u64 = std.mem.readInt(u32, slice[100..104], .little);
        break :blk if (icon_len > 0) @max(code_data, icon_off + icon_len) else code_data;
    } else code_data;
    return std.math.cast(usize, hdr_len + payload);
}

fn readEmbeddedApp(name: [*:0]const u8, buf: []u8) Fail!usize {
    const start_ptr = @intFromPtr(&g_ra8_ls_txm_module_start);
    const end_ptr = @intFromPtr(&g_ra8_ls_txm_module_end);
    if (end_ptr <= start_ptr) return error.open;
    const total = end_ptr - start_ptr;
    const bytes: [*]const u8 = @ptrCast(&g_ra8_ls_txm_module_start);

    const is_hello = std.mem.orderZ(u8, name, hello_name) == .eq;
    const is_fault = std.mem.orderZ(u8, name, fault_name) == .eq;
    if (!is_hello and !is_fault) return error.open;

    const len0 = embeddedAppLen(bytes[0..total]) orelse return error.header;
    if (len0 > total or !headerOk(bytes[0..len0])) return error.header;

    if (is_hello) {
        if (len0 > buf.len) return error.size;
        @memcpy(buf[0..len0], bytes[0..len0]);
        return len0;
    }

    var offset = len0;
    while (offset + 8 <= total) : (offset += 1) {
        if (std.mem.readInt(u32, bytes[offset..][0..4], .little) == appimg_magic) break;
    }
    if (offset + 8 > total) return error.open;
    const len1 = embeddedAppLen(bytes[offset..total]) orelse return error.header;
    if (len1 > total - offset or !headerOk(bytes[offset..][0..len1])) return error.header;
    if (len1 > buf.len) return error.size;
    @memcpy(buf[0..len1], bytes[offset..][0..len1]);
    return len1;
}

/// Reads `name` off the card into `buf` and checks its header; returns the
/// file length. The card is brought up and mounted on the first call only.
/// If card mount or file open fails, falls back to embedded images in MRAM.
pub fn readApp(name: [*:0]const u8, buf: []u8) Fail!usize {
    if (openCard()) |mount| {
        var file: ?*anyopaque = null;
        if (ra8_fs_open(mount, name, mode_read, &file) == ok) {
            defer _ = ra8_fs_close(file);
            var size: u64 = 0;
            if (ra8_fs_size(file, &size) == ok and size <= buf.len) {
                if (std.math.cast(u32, size)) |read_len| {
                    var got: u32 = 0;
                    if (ra8_fs_read(file, buf.ptr, read_len, &got) == ok and got == read_len) {
                        if (headerOk(buf[0..got])) return got;
                    }
                }
            }
        }
    } else |_| {}
    return readEmbeddedApp(name, buf);
}
