//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test-only stand-ins for the RA8FW-1165 entry TU's externs: miniz
//! reader/iterator trio, zip guard, and sibling-archive `priv_*` helpers.

const std = @import("std");

const ra8_err_t = u16;
const mz_zip_reader_extract_iter_state = extern struct {
    storage: [64]u8,
};

export var teststub_locate_idx: c_int = -1;
export var teststub_miss_prefixed: c_int = 0;
export var teststub_locate_calls: c_int = 0;
export var teststub_fail_stat: c_int = 0;
export var teststub_stat_method: u16 = 0;
export var teststub_stat_uncomp: u64 = 0;
export var teststub_stat_comp: u64 = 0;
export var teststub_stat_lho: u64 = 0;
export var teststub_guard_result: c_int = 0;
export var teststub_not_ready: c_int = 0;
export var teststub_fail_iter: c_int = 0;
export var teststub_iter_remaining: usize = 0;
export var teststub_iter_fill: u8 = 0xA5;
export var teststub_iter_free_result: c_int = 1;

export var mz_zip_reader_locate_file_zip_dummy: ?*anyopaque = null;

var iter_storage: mz_zip_reader_extract_iter_state = std.mem.zeroes(mz_zip_reader_extract_iter_state);

export fn fw_zip_reader_locate_file(zip: ?*anyopaque, name: ?[*:0]const u8, comment: ?[*:0]const u8, flags: c_uint) callconv(.c) c_int {
    _ = zip;
    _ = name;
    _ = comment;
    _ = flags;
    teststub_locate_calls += 1;
    if (teststub_miss_prefixed != 0 and teststub_locate_calls == 1) return -1;
    return teststub_locate_idx;
}

export fn fw_zip_reader_file_stat(zip: ?*anyopaque, index: c_uint, pStat: ?*anyopaque) callconv(.c) c_int {
    _ = zip;
    _ = index;
    if (teststub_fail_stat != 0) return 0;
    // Write through the mirrored field offsets (64-bit layout, RA8FW-1165 probe):
    // method @22, comp @32, uncomp @40, local_header_ofs @56.
    const s: [*]u8 = @ptrCast(pStat.?);
    @memcpy(s[22..24], std.mem.asBytes(&teststub_stat_method));
    @memcpy(s[32..40], std.mem.asBytes(&teststub_stat_comp));
    @memcpy(s[40..48], std.mem.asBytes(&teststub_stat_uncomp));
    @memcpy(s[56..64], std.mem.asBytes(&teststub_stat_lho));
    return 1;
}

export fn priv_epub_zip_guard_entry(pStat: ?*const anyopaque) callconv(.c) ra8_err_t {
    _ = pStat;
    return @intCast(teststub_guard_result);
}

export fn priv_epub_book_not_ready(in_use: u8, zip_archive_active: u8) callconv(.c) c_int {
    _ = in_use;
    _ = zip_archive_active;
    return teststub_not_ready;
}

export fn priv_epub_join_path(dir: ?[*:0]const u8, name: ?[*:0]const u8, dst: ?[*]u8, cap: usize) callconv(.c) void {
    const out = dst orelse return;
    if (cap == 0) return;
    var used: usize = 0;
    if (dir) |d| {
        var i: usize = 0;
        while (d[i] != 0 and used + 1 < cap) : (i += 1) {
            out[used] = d[i];
            used += 1;
        }
    }
    if (name) |nm| {
        var i: usize = 0;
        while (nm[i] != 0 and used + 1 < cap) : (i += 1) {
            out[used] = nm[i];
            used += 1;
        }
    }
    out[used] = 0;
}

export fn fw_zip_reader_extract_iter_new(zip: ?*anyopaque, index: c_uint, flags: c_uint) callconv(.c) ?*mz_zip_reader_extract_iter_state {
    _ = zip;
    _ = index;
    _ = flags;
    if (teststub_fail_iter != 0) return null;
    return &iter_storage;
}

export fn fw_zip_reader_extract_iter_read(st: ?*mz_zip_reader_extract_iter_state, buf: ?[*]u8, cap: usize) callconv(.c) usize {
    _ = st;
    const n = @min(cap, teststub_iter_remaining);
    if (n > 0) {
        @memset(buf.?[0..n], teststub_iter_fill);
    }
    teststub_iter_remaining -= n;
    return n;
}

export fn fw_zip_reader_extract_iter_free(st: ?*mz_zip_reader_extract_iter_state) callconv(.c) c_int {
    _ = st;
    return teststub_iter_free_result;
}
