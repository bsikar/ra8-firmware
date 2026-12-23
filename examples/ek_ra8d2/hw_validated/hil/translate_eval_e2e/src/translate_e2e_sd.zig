// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native SDHI block backend + `fw_fs` loader for `/TPAK.BIN` on EK-RA8D2.

const std = @import("std");
const t = @import("translate_e2e_types.zig");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const fs = @import("fw_fs");

const k_sd_instance: u8 = 1;
const k_sd_sector_size: u32 = 512;
const k_sd_read_chunk: u32 = 4096;
const k_ra8_sdhi_bus_width_4bit: u8 = 4;
const k_ra8_fs_mode_read: u8 = 0;

const ra8_sdcard_cfg_t = extern struct {
    instance: u8 = 0,
    bus_width: u8 = 0,
};

const ra8_fs_backend_t = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) t.ra8_err_t = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) t.ra8_err_t = null,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) t.ra8_err_t = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) t.ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

const ra8_board_sdhi_pins_init = board.pins.sdhiInit;
const ra8_sdcard_init = hal.abi.ra8_sdcard_init;
const ra8_sdcard_read_blocks = hal.abi.ra8_sdcard_read_blocks;
const ra8_sdcard_write_blocks = hal.abi.ra8_sdcard_write_blocks;
const ra8_sdcard_get_capacity = hal.abi.ra8_sdcard_get_capacity;
extern fn ra8_sdcard_deinit() callconv(.c) t.ra8_err_t;
inline fn ra8_fs_mount(backend: *const ra8_fs_backend_t, out_handle: *?*anyopaque) t.ra8_err_t {
    return fs.abi.ra8_fs_mount(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(out_handle)));
}
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
inline fn ra8_fs_open(handle: ?*anyopaque, path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) t.ra8_err_t {
    return fs.abi.ra8_fs_open(handle, path, mode, @ptrCast(@alignCast(out_file)));
}
inline fn ra8_fs_close(file: ?*anyopaque) t.ra8_err_t {
    return fs.abi.ra8_fs_close(if (file) |p| @ptrCast(@alignCast(p)) else null);
}
inline fn ra8_fs_size(file: ?*anyopaque, out_bytes: *u64) t.ra8_err_t {
    return fs.abi.ra8_fs_size(if (file) |p| @ptrCast(@alignCast(p)) else null, out_bytes);
}
inline fn ra8_fs_read(file: ?*anyopaque, buf: [*]u8, max_len: u32, got_len: *u32) t.ra8_err_t {
    return fs.abi.ra8_fs_read(if (file) |p| @ptrCast(@alignCast(p)) else null, buf, max_len, got_len);
}

fn sdBlkRead(_: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) t.ra8_err_t {
    if (lba > std.math.maxInt(u32)) return t.k_ra8_err_out_of_range;
    return ra8_sdcard_read_blocks(@intCast(lba), buf, count);
}

fn sdBlkWrite(_: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) t.ra8_err_t {
    if (lba > std.math.maxInt(u32)) return t.k_ra8_err_out_of_range;
    return ra8_sdcard_write_blocks(@intCast(lba), buf, count);
}

fn sdBlkCapacity(_: ?*anyopaque, block_count_opt: ?*u64, block_size_opt: ?*u32) callconv(.c) t.ra8_err_t {
    const block_count = block_count_opt orelse return t.k_ra8_err_null_ptr;
    const block_size = block_size_opt orelse return t.k_ra8_err_null_ptr;
    var blocks: u32 = 0;
    const err = ra8_sdcard_get_capacity(&blocks);
    if (err != t.k_ra8_ok) return err;
    block_count.* = blocks;
    block_size.* = k_sd_sector_size;
    return t.k_ra8_ok;
}

fn sdReadFileAll(file: ?*anyopaque, out_buf: [*]u8, out_cap: usize, out_len: *usize) t.ra8_err_t {
    var file_size: u64 = 0;
    var err = ra8_fs_size(file, &file_size);
    if (err != t.k_ra8_ok) return err;
    if (file_size == 0 or file_size > out_cap) return t.k_ra8_err_invalid_size;

    var total: usize = 0;
    const target: usize = @intCast(file_size);
    while (total < target) {
        const rem = target - total;
        const chunk: u32 = if (rem > k_sd_read_chunk) k_sd_read_chunk else @intCast(rem);
        var got: u32 = 0;
        err = ra8_fs_read(file, out_buf + total, chunk, &got);
        if (err != t.k_ra8_ok) return err;
        if (got == 0) return t.k_ra8_err_validation_failed;
        total += got;
    }
    out_len.* = total;
    return t.k_ra8_ok;
}

pub export fn translate_e2e_sd_load_tpak(out_opt: ?[*]u8, out_cap: usize, out_len_opt: ?*usize) callconv(.c) t.ra8_err_t {
    const out_buf = out_opt orelse return t.k_ra8_err_null_ptr;
    const out_len = out_len_opt orelse return t.k_ra8_err_null_ptr;
    out_len.* = 0;

    if (ra8_board_sdhi_pins_init() != t.k_ra8_ok) return t.k_ra8_err_not_found;
    const instances = [2]u8{ k_sd_instance, 0 };
    var card_ready = false;
    for (instances) |inst| {
        const card_cfg = ra8_sdcard_cfg_t{ .instance = inst, .bus_width = k_ra8_sdhi_bus_width_4bit };
        if (ra8_sdcard_init(&card_cfg) == t.k_ra8_ok) {
            card_ready = true;
            break;
        }
        _ = ra8_sdcard_deinit();
    }
    if (!card_ready) return t.k_ra8_err_not_found;

    const backend = ra8_fs_backend_t{
        .read_block = sdBlkRead,
        .write_block = sdBlkWrite,
        .get_capacity = sdBlkCapacity,
    };
    var mnt: ?*anyopaque = null;
    var err = ra8_fs_mount(&backend, &mnt);
    if (err != t.k_ra8_ok) {
        _ = ra8_sdcard_deinit();
        return t.k_ra8_err_not_found;
    }
    var file: ?*anyopaque = null;
    err = ra8_fs_open(mnt, "TPAK.BIN", k_ra8_fs_mode_read, &file);
    if (err == t.k_ra8_ok) {
        err = sdReadFileAll(file, out_buf, out_cap, out_len);
        _ = ra8_fs_close(file);
    }
    _ = ra8_fs_unmount(mnt);
    _ = ra8_sdcard_deinit();
    return err;
}
