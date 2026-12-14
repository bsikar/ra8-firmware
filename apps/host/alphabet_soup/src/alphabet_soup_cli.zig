//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded POSIX file ingestion helpers for the Alphabet Soup CLI in pure Zig.

const std = @import("std");
const c = @import("c");
const soup = @import("alphabet_soup.zig");

const file_work_cap: usize = 64;
const read_chunk_bytes: u32 = 1024;
const path_buf_cap: usize = 512;

pub export fn priv_alphabet_soup_split_path(
    filepath_opt: ?[*:0]const u8,
    out_root_opt: ?[*]u8,
    root_cap: usize,
    out_leaf_opt: ?[*]u8,
    leaf_cap: usize,
) callconv(.c) c.ra8_err_t {
    const filepath_z = filepath_opt orelse return c.k_ra8_err_null_ptr;
    const out_root = out_root_opt orelse return c.k_ra8_err_null_ptr;
    const out_leaf = out_leaf_opt orelse return c.k_ra8_err_null_ptr;
    const filepath = std.mem.span(filepath_z);
    if (filepath.len == 0 or filepath.len >= root_cap or (filepath.len + 1) >= leaf_cap) {
        return c.k_ra8_err_invalid_size;
    }

    if (std.mem.lastIndexOfScalar(u8, filepath, '/')) |slash_idx| {
        if (slash_idx == 0) {
            out_root[0] = '/';
            out_root[1] = 0;
            @memcpy(out_leaf[0..filepath.len], filepath);
            out_leaf[filepath.len] = 0;
        } else {
            if (slash_idx >= root_cap) return c.k_ra8_err_invalid_size;
            @memcpy(out_root[0..slash_idx], filepath[0..slash_idx]);
            out_root[slash_idx] = 0;
            const leaf = filepath[slash_idx..];
            @memcpy(out_leaf[0..leaf.len], leaf);
            out_leaf[leaf.len] = 0;
        }
    } else {
        out_root[0] = '.';
        out_root[1] = 0;
        out_leaf[0] = '/';
        @memcpy(out_leaf[1 .. 1 + filepath.len], filepath);
        out_leaf[1 + filepath.len] = 0;
    }
    return c.k_ra8_ok;
}

pub export fn priv_alphabet_soup_read_all(
    file_opt: ?*c.fw_fs_file_t,
    buf_opt: ?[*]u8,
    capacity: u32,
    out_size_opt: ?*u32,
) callconv(.c) c.ra8_err_t {
    const file = file_opt orelse return c.k_ra8_err_null_ptr;
    const buf = buf_opt orelse return c.k_ra8_err_null_ptr;
    const out_size = out_size_opt orelse return c.k_ra8_err_null_ptr;

    var total: u32 = 0;
    const max_steps: u32 = (soup.k_soup_max_file_capacity / read_chunk_bytes) + 2;
    var step: u32 = 0;
    while (step < max_steps) : (step += 1) {
        const remaining = capacity - total;
        if (remaining == 0) return c.k_ra8_err_invalid_size;
        const limit = @min(remaining, read_chunk_bytes);
        var chunk_bytes: u32 = 0;
        const err = c.fw_fs_read(file, buf + total, limit, &chunk_bytes);
        if (err != c.k_ra8_ok) return err;
        if (chunk_bytes == 0) break;
        total += chunk_bytes;
    }
    out_size.* = total;
    return c.k_ra8_ok;
}

pub export fn priv_alphabet_soup_load_file_contents(
    filepath_opt: ?[*:0]const u8,
    out_buf: ?[*]u8,
    buf_cap: u32,
    out_len: ?*u32,
) callconv(.c) c.ra8_err_t {
    var root_dir: [path_buf_cap]u8 = @splat(0);
    var portable_path: [path_buf_cap]u8 = @splat(0);
    if (priv_alphabet_soup_split_path(filepath_opt, &root_dir, root_dir.len, &portable_path, portable_path.len) != c.k_ra8_ok) {
        return c.k_ra8_err_invalid_arg;
    }

    var host: c.ra8_host_t = std.mem.zeroes(c.ra8_host_t);
    var host_cfg: c.ra8_host_cfg_t = std.mem.zeroes(c.ra8_host_cfg_t);
    host_cfg.root_path = @ptrCast(&root_dir);
    host_cfg.bind_filesystem = true;
    if (c.ra8_host_open(&host, &host_cfg) != c.k_ra8_ok) return c.k_ra8_fail;

    var file_work: [file_work_cap]u8 align(16) = @splat(0);
    var file: c.fw_fs_file_t = std.mem.zeroes(c.fw_fs_file_t);
    if (c.fw_fs_open(&host.fs.*.streams, @ptrCast(&portable_path), c.k_fw_fs_open_read, &file, &file_work, file_work.len) != c.k_ra8_ok) {
        _ = c.ra8_host_close(&host);
        return c.k_ra8_err_not_found;
    }
    const err = priv_alphabet_soup_read_all(&file, out_buf, buf_cap, out_len);
    _ = c.fw_fs_close(&file);
    _ = c.ra8_host_close(&host);
    return err;
}
