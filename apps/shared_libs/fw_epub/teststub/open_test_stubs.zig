//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test-only stand-ins for the epub open TU (RA8FW-1162). Referenced only by
//! `build.zig`: provides miniz reader, miniz arena, decompression preflight,
//! XML shim seams, path join, and guard exports.

const ra8_err_t = u16;

const mz_zip_archive_file_stat_prefix = extern struct {
    m_file_index: u32,
    m_central_dir_ofs: u64,
    m_version_made_by: u16,
    m_version_needed: u16,
    m_bit_flag: u16,
    m_method: u16,
    m_crc32: u32,
    m_comp_size: u64,
    m_uncomp_size: u64,
};

const epub_container_result = extern struct {
    opf_path: [192]u8,
};

const ra8_decomp_read_fn = ?*const fn (ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;

export var teststub_fail_preflight: c_int = 0;
export var teststub_fail_arena_init: c_int = 0;
export var teststub_fail_init: c_int = 0;
export var teststub_fail_extract: c_int = 0;
export var teststub_fail_guard_archive: c_int = 0;
export var teststub_locate_found: c_int = 1;
export var teststub_entry_uncomp: u64 = 32;
export var teststub_parse_called: c_int = 0;
export var teststub_arena_deinit_called: c_int = 0;
export var teststub_zip_end_called: c_int = 0;

export fn fw_zip_reader_locate_file(zip: ?*anyopaque, name: ?[*:0]const u8, comment: ?[*:0]const u8, flags: u32) callconv(.c) c_int {
    _ = zip;
    _ = name;
    _ = comment;
    _ = flags;
    return if (teststub_locate_found != 0) 0 else -1;
}

export fn fw_zip_reader_file_stat(zip: ?*anyopaque, index: u32, stat: ?*mz_zip_archive_file_stat_prefix) callconv(.c) c_int {
    _ = zip;
    _ = index;
    const s = stat.?;
    s.* = .{
        .m_file_index = 0,
        .m_central_dir_ofs = 0,
        .m_version_made_by = 0,
        .m_version_needed = 0,
        .m_bit_flag = 0,
        .m_method = 0,
        .m_crc32 = 0,
        .m_comp_size = 0,
        .m_uncomp_size = teststub_entry_uncomp,
    };
    return 1;
}

export fn fw_zip_reader_extract_to_mem(zip: ?*anyopaque, index: u32, buf: ?*anyopaque, len: usize, flags: u32) callconv(.c) c_int {
    _ = zip;
    _ = index;
    _ = buf;
    _ = len;
    _ = flags;
    return if (teststub_fail_extract != 0) 0 else 1;
}

export fn fw_zip_reader_init_mem(zip: ?*anyopaque, mem: ?*const anyopaque, size: usize, flags: u32) callconv(.c) c_int {
    _ = zip;
    _ = mem;
    _ = size;
    _ = flags;
    return if (teststub_fail_init != 0) 0 else 1;
}

export fn fw_zip_reader_init(zip: ?*anyopaque, size: u64, flags: u32) callconv(.c) c_int {
    _ = zip;
    _ = size;
    _ = flags;
    return if (teststub_fail_init != 0) 0 else 1;
}

export fn fw_zip_reader_end(zip: ?*anyopaque) callconv(.c) c_int {
    _ = zip;
    teststub_zip_end_called = 1;
    return 1;
}

export fn epub_miniz_arena_init(arena: ?*anyopaque, workspace: ?*anyopaque, workspace_bytes: usize) callconv(.c) ra8_err_t {
    _ = arena;
    _ = workspace;
    _ = workspace_bytes;
    return if (teststub_fail_arena_init != 0) 0x5FF else 0;
}

export fn epub_miniz_arena_deinit(arena: ?*anyopaque) callconv(.c) void {
    _ = arena;
    teststub_arena_deinit_called = 1;
}

export fn epub_miniz_alloc(opaque_ctx: ?*anyopaque, items: usize, size: usize) callconv(.c) ?*anyopaque {
    _ = opaque_ctx;
    _ = items;
    _ = size;
    return null;
}

export fn epub_miniz_free(opaque_ctx: ?*anyopaque, address: ?*anyopaque) callconv(.c) void {
    _ = opaque_ctx;
    _ = address;
}

export fn epub_miniz_realloc(opaque_ctx: ?*anyopaque, address: ?*anyopaque, items: usize, size: usize) callconv(.c) ?*anyopaque {
    _ = opaque_ctx;
    _ = address;
    _ = items;
    _ = size;
    return null;
}

export fn ra8_decomp_zip_entry_preflight(read_fn: ra8_decomp_read_fn, ctx: ?*anyopaque, archive_size: u64) callconv(.c) ra8_err_t {
    _ = read_fn;
    _ = ctx;
    _ = archive_size;
    return if (teststub_fail_preflight != 0) 0x5FE else 0;
}

export fn priv_epub_zip_guard_archive(zip: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = zip;
    return if (teststub_fail_guard_archive != 0) 0x507 else 0;
}

export fn priv_epub_zip_guard_entry(stat: ?*const mz_zip_archive_file_stat_prefix) callconv(.c) ra8_err_t {
    _ = stat;
    return 0;
}

export fn priv_epub_xml_parse_container(xml: ?[*]const u8, len: usize, out: ?*epub_container_result, ws: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = xml;
    _ = len;
    _ = ws;
    const opf = "sub/book.opf";
    const o = out.?;
    @memcpy(o.opf_path[0..opf.len], opf);
    o.opf_path[opf.len] = 0;
    teststub_parse_called = 1;
    return 0;
}

export fn priv_epub_xml_parse_opf(xml: ?[*]const u8, len: usize, book: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = xml;
    _ = len;
    _ = book;
    teststub_parse_called = 2;
    return 0;
}

export fn priv_epub_xml_parse_ncx(xml: ?[*]const u8, len: usize, book: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = xml;
    _ = len;
    _ = book;
    teststub_parse_called = 3;
    return 0;
}

export fn priv_epub_xml_parse_nav(xml: ?[*]const u8, len: usize, book: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = xml;
    _ = len;
    _ = book;
    teststub_parse_called = 4;
    return 0;
}

export fn priv_epub_join_path(dir: ?[*:0]const u8, name: ?[*:0]const u8, dst: ?[*]u8, cap: usize) callconv(.c) void {
    const out = dst orelse return;
    if (cap == 0) return;
    var n: usize = 0;
    if (dir) |d| {
        var i: usize = 0;
        while (d[i] != 0 and n + 1 < cap) : (i += 1) {
            out[n] = d[i];
            n += 1;
        }
    }
    if (name) |nm| {
        var i: usize = 0;
        while (nm[i] != 0 and n + 1 < cap) : (i += 1) {
            out[n] = nm[i];
            n += 1;
        }
    }
    out[n] = 0;
}
