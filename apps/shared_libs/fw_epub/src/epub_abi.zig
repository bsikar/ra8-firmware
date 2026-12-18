//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EPUB decompression guard (`fw_epub`). The
//! two guards bind every miniz ZIP consumer (EPUB open, chapter / cover /
//! resource extraction, the iterative entry reader, and the comic CBZ
//! backend through epub_miniz_alloc's shared pool) to the unified
//! decompression-limits policy: the central-directory entry cap at open, and
//! the declared-sizes check before each entry inflates. The miniz and policy
//! symbols stay extern -- miniz is SOUP and stays C, and the policy is
//! fw_core's Zig module reached through its own C ABI -- so this TU adds no
//! policy of its own. The epub core (epub_open_abi.zig, epub_chapter_abi.zig
//! and epub_entry_abi.zig) is Zig and reaches these exports through the
//! archive link, so the C callers and the C++ tests stay untouched.

const std = @import("std");
const fw_core = @import("fw_core");

// ---- ra8_err_t (libs/fw_core/inc/ra8_err.h, enum : uint16_t) --------------
pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;
pub const k_ra8_err_decomp_entries: ra8_err_t = 0x507;

// ---- miniz (SOUP, apps/shared_libs/third_party/miniz/miniz.h) --------------
// The guard only passes the two handles through and reads the declared
// sizes, so miniz stays an opaque handle plus the stat prefix the checks
// read. The layout mirrors miniz.h's mz_zip_archive_file_stat through
// m_uncomp_size.
pub const mz_zip_archive = opaque {};
pub const mz_zip_archive_file_stat = extern struct {
    m_file_index: c_uint,
    m_central_dir_ofs: u64,
    m_version_made_by: c_ushort,
    m_version_needed: c_ushort,
    m_bit_flag: c_ushort,
    m_method: c_ushort,
    m_crc32: c_uint,
    m_comp_size: u64,
    m_uncomp_size: u64,
};

extern fn mz_zip_reader_get_num_files(pZip: ?*mz_zip_archive) c_uint;

// ---- ra8_decomp_limits.h (libs/fw_core/inc) -------------------------------
const ra8_decomp_limits_t = fw_core.decomp.Limits;

const ra8_decomp_limits_default = fw_core.decomp.abi.ra8_decomp_limits_default;
const ra8_decomp_check_declared = fw_core.decomp.abi.ra8_decomp_check_declared;
const ra8_log_emit_error = fw_core.log.emitError;

// Test-only knob, defined by teststub/zip_guard_test_stubs.c.

const s_tag_zip_guard: [:0]const u8 = "epub_zip";

pub export fn priv_epub_zip_guard_archive(zip: ?*mz_zip_archive) callconv(.c) ra8_err_t {
    if (zip == null) {
        ra8_log_emit_error(s_tag_zip_guard, "guard archive: null zip");
        return k_ra8_err_null_ptr;
    }
    const limits = ra8_decomp_limits_default();
    const num: u64 = @intCast(mz_zip_reader_get_num_files(zip));
    if (num > @as(u64, limits.max_entries)) {
        return k_ra8_err_decomp_entries;
    }
    return k_ra8_ok;
}

pub export fn priv_epub_zip_guard_entry(st: ?*const mz_zip_archive_file_stat) callconv(.c) ra8_err_t {
    if (st == null) {
        ra8_log_emit_error(s_tag_zip_guard, "guard entry: null stat");
        return k_ra8_err_null_ptr;
    }
    const limits = ra8_decomp_limits_default();
    return ra8_decomp_check_declared(&limits, st.?.m_comp_size, st.?.m_uncomp_size);
}

// --- tests ---

const testing = std.testing;

extern var teststub_num_files: c_uint;

test "archive guard rejects a null zip" {
    try std.testing.expectEqual(k_ra8_err_null_ptr, priv_epub_zip_guard_archive(null));
}

test "entry guard rejects a null stat" {
    try std.testing.expectEqual(k_ra8_err_null_ptr, priv_epub_zip_guard_entry(null));
}

test "archive guard rejects the many-tiny-entries bomb and passes a small archive" {
    var archive_probe: u8 = 0;
    const archive: *mz_zip_archive = @ptrCast(&archive_probe);

    teststub_num_files = 5; // stub policy caps at 4
    try std.testing.expectEqual(k_ra8_err_decomp_entries, priv_epub_zip_guard_archive(archive));

    teststub_num_files = 3;
    try std.testing.expectEqual(k_ra8_ok, priv_epub_zip_guard_archive(archive));
}

test "entry guard forwards the declared sizes to the policy" {
    var stat = mz_zip_archive_file_stat{
        .m_file_index = 0,
        .m_central_dir_ofs = 0,
        .m_version_made_by = 0,
        .m_version_needed = 0,
        .m_bit_flag = 0,
        .m_method = 0,
        .m_crc32 = 0,
        .m_comp_size = 0,
        .m_uncomp_size = 0,
    };
    try std.testing.expectEqual(k_ra8_ok, priv_epub_zip_guard_entry(&stat));

    stat.m_uncomp_size = 1; // stub policy flags any nonzero declared output
    try std.testing.expectEqual(@as(ra8_err_t, 0x505), priv_epub_zip_guard_entry(&stat));
}
