//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic Zig fakes for `longstrip_abi` host tests.

const std = @import("std");
const ls_h = @import("fw_longstrip").types;

pub var stub_multi_column: c_int = 0;
pub var stub_cache_miss: c_int = 0;
pub var stub_puts: c_int = 0;

const fake_w: u32 = 200;
const fake_h: u32 = 1000;
const fake_tile_w: u16 = 200;
const fake_tile_h: u16 = 100;
const fake_bpp: u8 = 4;

var fake_cell: [fake_w * fake_tile_h * 4]u8 = undefined;

pub const Seams = struct {
    pub fn logError(tag: [*:0]const u8, message: [*:0]const u8) void {
        _ = tag;
        _ = message;
    }

    pub fn jofParse(pread: ls_h.jof_pread_fn, pread_ctx: ?*anyopaque, total_size: u64, out_info: *ls_h.jof_info_t) ls_h.ra8_err_t {
        _ = pread;
        _ = pread_ctx;
        _ = total_size;
        out_info.* = std.mem.zeroes(ls_h.jof_info_t);
        out_info.width = fake_w;
        out_info.height = fake_h;
        out_info.tile_w = if (stub_multi_column != 0) 100 else fake_tile_w;
        out_info.tile_h = fake_tile_h;
        out_info.bpp = fake_bpp;
        out_info.tile_cols = 1;
        out_info.tile_rows = 10;
        return ls_h.k_ra8_ok;
    }

    pub fn jofReadTile(
        pread: ls_h.jof_pread_fn,
        pread_ctx: ?*anyopaque,
        info: *const ls_h.jof_info_t,
        tile_x: u16,
        tile_y: u16,
        scratch: ?[*]u8,
        scratch_cap: u32,
        out_px: [*]u8,
        out_cap: u32,
        out_w: *u16,
        out_h: *u16,
    ) ls_h.ra8_err_t {
        _ = pread;
        _ = pread_ctx;
        _ = info;
        _ = tile_x;
        _ = tile_y;
        _ = scratch;
        _ = scratch_cap;
        _ = out_cap;
        out_w.* = fake_tile_w;
        out_h.* = fake_tile_h;
        for (fake_cell[0..fake_cell.len], 0..) |*b, i| {
            b.* = @truncate(i);
        }
        @memcpy(out_px[0..fake_cell.len], &fake_cell);
        return ls_h.k_ra8_ok;
    }

    pub fn tileCacheGet(tc: *ls_h.fw_tile_cache_t, key: *const ls_h.ra8_tile_key_t, out_tile: *ls_h.ra8_tile_t) ls_h.ra8_err_t {
        _ = tc;
        _ = key;
        if (stub_cache_miss != 0) return ls_h.k_ra8_err_out_of_range;
        out_tile.* = std.mem.zeroes(ls_h.ra8_tile_t);
        out_tile.pixels = &fake_cell;
        out_tile.width = fake_tile_w;
        out_tile.height = fake_tile_h;
        return ls_h.k_ra8_ok;
    }

    pub fn tileCachePut(tc: *ls_h.fw_tile_cache_t, pixels: [*]const u8) ls_h.ra8_err_t {
        _ = tc;
        _ = pixels;
        stub_puts += 1;
        return ls_h.k_ra8_ok;
    }
};
