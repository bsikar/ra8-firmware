//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Untrusted-byte parsers for the tar walker: numerics, checksum, pax.
//! Pure-Zig implementation. (RA8FW-1197) behind the unchanged
//! declarations in unarch_tar_fields -- the internal tar-field parser API
//! tests drive stays exactly as declared. Grammar sources: the POSIX.1-2017
//! pax interchange format and the documented GNU tar base-256 numeric
//! extension. Clean-room: no code from GNU tar / libarchive / busybox.

const std = @import("std");
const core_err = @import("fw_core").err;

/// tar_field_const_t: grammar constants for the numeric and pax parsers.
const tar_octal_base: u64 = 8;
const tar_decimal_base: u64 = 10;
const tar_b256_flag: u8 = 0x80;
const tar_b256_negative: u8 = 0x40;
const tar_b256_payload: u8 = 0x7F;
const tar_b256_fit: usize = 8;
const tar_pax_len_max: usize = 7;
const tar_chksum_space: u8 = ' ';

/// ra8_tar_layout_t: ustar header layout (POSIX ustar header layout).
pub const tar_off_name: usize = 0;
pub const tar_len_name: usize = 100;
pub const tar_off_size: usize = 124;
pub const tar_len_size: usize = 12;
pub const tar_off_chksum: usize = 148;
pub const tar_len_chksum: usize = 8;
pub const tar_off_type: usize = 156;
pub const tar_off_magic: usize = 257;
pub const tar_len_magic: usize = 5;
pub const tar_off_magic_term: usize = 262;
pub const tar_off_prefix: usize = 345;
pub const tar_len_prefix: usize = 155;

/// ra8_tar_type_t: classified member kinds.
pub const tar_type_file: u8 = 0;
pub const tar_type_dir: u8 = 1;
pub const tar_type_pax: u8 = 2;
pub const tar_type_meta: u8 = 3;
pub const tar_type_longname: u8 = 4;
pub const tar_type_other: u8 = 5;

/// Decode an octal ASCII field (leading spaces, NUL/space terminated).
/// Rejects an empty digit run, a non-octal byte before the terminator, and
/// 64-bit overflow. On error `out` is untouched (the caller zeroed it).
fn parseOctal(field: []const u8, out: *u64) u16 {
    var i: usize = 0;
    while (i < field.len and field[i] == ' ') : (i += 1) {}
    var v: u64 = 0;
    var digits: usize = 0;
    while (i < field.len and field[i] != 0 and field[i] != ' ') : (i += 1) {
        const c = field[i];
        if (c < '0' or c > '7') {
            return core_err.validation_failed;
        }
        const d: u64 = c - '0';
        if (v > (std.math.maxInt(u64) - d) / tar_octal_base) {
            return core_err.validation_failed; // would overflow uint64
        }
        v = v * tar_octal_base + d;
        digits += 1;
    }
    if (digits == 0) {
        return core_err.validation_failed; // empty field
    }
    out.* = v;
    return core_err.ok;
}

/// Decode a GNU base-256 (big-endian binary) numeric field: byte 0 carries
/// the 0x80 marker. Negative values and values that cannot fit a u64 are
/// rejected fail-closed.
fn parseBase256(field: []const u8, out: *u64) u16 {
    if (field.len == 0) {
        return core_err.validation_failed;
    }
    if ((field[0] & tar_b256_negative) != 0) {
        return core_err.validation_failed; // negative size: hostile
    }
    if ((field[0] & tar_b256_payload) != 0) {
        return core_err.validation_failed; // > 2^(8*(len-1)): way over uint64
    }
    var v: u64 = 0;
    var i: usize = 1;
    while (i < field.len) : (i += 1) {
        const remaining = field.len - i;
        if (remaining > tar_b256_fit) {
            if (field[i] != 0) {
                return core_err.validation_failed; // over 64 bits
            }
            continue;
        }
        v = (v << 8) | field[i];
    }
    out.* = v;
    return core_err.ok;
}

/// parseNum: octal, or GNU base-256 when the marker bit is set.
pub fn parseNum(field: ?[*]const u8, len: usize, out: ?*u64) u16 {
    const f = field orelse return core_err.null_ptr;
    const o = out orelse return core_err.null_ptr;
    o.* = 0;
    if (len == 0) {
        return core_err.validation_failed;
    }
    if ((f[0] & tar_b256_flag) != 0) {
        return parseBase256(f[0..len], o);
    }
    return parseOctal(f[0..len], o);
}

/// isBlockZero: whether a whole 512-byte block is zero.
pub fn isBlockZero(block: ?[*]const u8) bool {
    const blk = block orelse return false;
    for (0..512) |i| {
        if (blk[i] != 0) {
            return false;
        }
    }
    return true;
}

/// isChecksumOk: signed-byte sum with the chksum field read
/// as spaces, against the stored octal value.
pub fn isChecksumOk(block: ?[*]const u8) bool {
    const blk = block orelse return false;
    var sum: u32 = 0;
    for (0..512) |i| {
        const in_chksum = i >= tar_off_chksum and i < tar_off_chksum + tar_len_chksum;
        sum += if (in_chksum) @as(u32, tar_chksum_space) else @as(u32, blk[i]);
    }
    var stored: u64 = 0;
    if (parseOctal(blk[tar_off_chksum..][0..tar_len_chksum], &stored) != core_err.ok) {
        return false;
    }
    return stored == @as(u64, sum);
}

/// isMagicOk: "ustar" at 257, then NUL or ' ' at 262.
pub fn isMagicOk(block: ?[*]const u8) bool {
    const blk = block orelse return false;
    const magic = "ustar";
    for (magic, 0..) |m, i| {
        if (blk[tar_off_magic + i] != m) {
            return false;
        }
    }
    const term = blk[tar_off_magic_term];
    return term == 0 or term == ' ';
}

/// classifyType: map a raw typeflag byte onto the walker's kinds.
pub fn classifyType(typeflag: u8) u8 {
    return switch (typeflag) {
        '0' => tar_type_file,
        0 => tar_type_file, // pre-POSIX regular-file flag
        '5' => tar_type_dir,
        'x' => tar_type_pax,
        'g' => tar_type_meta,
        'K' => tar_type_meta,
        'L' => tar_type_longname,
        else => tar_type_other,
    };
}

/// Decode one pax record's decimal length prefix: digits up to
/// tar_pax_len_max, terminated by one space; the length must cover at
/// least the prefix itself. Caller still range-checks reclen against len.
fn paxRecordLen(data: []const u8, reclen: *usize, body: *usize) u16 {
    var v: u64 = 0;
    var digits: usize = 0;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        const c = data[i];
        if (c == ' ') {
            break;
        }
        if (c < '0' or c > '9') {
            return core_err.validation_failed;
        }
        if (digits >= tar_pax_len_max) {
            return core_err.validation_failed; // absurd length prefix
        }
        v = v * tar_decimal_base + (c - '0');
        digits += 1;
    }
    if (digits == 0) {
        return core_err.validation_failed; // no digits before the space
    }
    if (i >= data.len) {
        return core_err.validation_failed; // ran out before the space
    }
    if (v > std.math.maxInt(usize)) {
        return core_err.validation_failed;
    }
    reclen.* = @intCast(v);
    body.* = i + 1;
    return core_err.ok;
}

/// Decimal-decode a pax `size` record value: plain non-negative decimal
/// digits only; empty, non-digit or overflowing rejects fail-closed.
fn paxSizeValue(val: []const u8, out: *u64) u16 {
    if (val.len == 0) {
        return core_err.validation_failed;
    }
    var v: u64 = 0;
    for (val) |c| {
        if (c < '0' or c > '9') {
            return core_err.validation_failed;
        }
        const d: u64 = c - '0';
        if (v > (std.math.maxInt(u64) - d) / tar_decimal_base) {
            return core_err.validation_failed; // would overflow uint64
        }
        v = v * tar_decimal_base + d;
    }
    out.* = v;
    return core_err.ok;
}

/// Apply one parsed pax record: `path` copies into the caller name buffer
/// (clamped), `size` decimal-decodes, every other key is ignored.
fn paxApply(
    key: []const u8,
    val: []const u8,
    name_buf: []u8,
    name_len: *u16,
    have_path: *bool,
    size_ovr: *u64,
    have_size: *bool,
) u16 {
    if (std.mem.eql(u8, key, "path")) {
        const want = @min(val.len, name_buf.len);
        if (want > 0) {
            @memcpy(name_buf[0..want], val[0..want]);
        }
        name_len.* = @intCast(want);
        have_path.* = true;
        return core_err.ok;
    }
    if (std.mem.eql(u8, key, "size")) {
        const verr = paxSizeValue(val, size_ovr);
        if (verr != core_err.ok) {
            return verr;
        }
        have_size.* = true;
    }
    return core_err.ok;
}

/// parsePax: walk length-prefixed `%d key=value\n` records
/// with a fail-closed guard at every step. Outputs are caller-initialised
/// (nothing is zeroed here).
pub fn parsePax(
    data: ?[*]const u8,
    len: usize,
    name_buf: ?[*]u8,
    name_cap: u16,
    name_len: ?*u16,
    have_path: ?*bool,
    size_ovr: ?*u64,
    have_size: ?*bool,
) u16 {
    const bytes = data orelse return core_err.null_ptr;
    const out_name_len = name_len orelse return core_err.null_ptr;
    const out_have_path = have_path orelse return core_err.null_ptr;
    const out_size_ovr = size_ovr orelse return core_err.null_ptr;
    const out_have_size = have_size orelse return core_err.null_ptr;
    if (name_cap > 0 and name_buf == null) {
        return core_err.null_ptr;
    }
    var off: usize = 0;
    while (off < len) {
        var reclen: usize = 0;
        var body: usize = 0;
        const lerr = paxRecordLen(bytes[off..len], &reclen, &body);
        if (lerr != core_err.ok) {
            return lerr;
        }
        if (reclen <= body) {
            return core_err.validation_failed; // length cannot cover its prefix
        }
        if (reclen > len - off) {
            return core_err.validation_failed; // record overruns the data
        }
        if (bytes[off + reclen - 1] != '\n') {
            return core_err.validation_failed; // record must end in newline
        }
        const kv = bytes[off + body ..][0 .. reclen - body - 1]; // strip the newline
        var key_len: usize = 0;
        while (key_len < kv.len and kv[key_len] != '=') : (key_len += 1) {}
        if (key_len == kv.len) {
            return core_err.validation_failed; // no key/value delimiter
        }
        const dst_slice: []u8 = if (name_cap == 0) &.{} else name_buf.?[0..name_cap];
        const aerr = paxApply(
            kv[0..key_len],
            kv[key_len + 1 ..],
            dst_slice,
            out_name_len,
            out_have_path,
            out_size_ovr,
            out_have_size,
        );
        if (aerr != core_err.ok) {
            return aerr;
        }
        off += reclen;
    }
    return core_err.ok;
}

test "unarch_tar_fields rejects null pointers and zero-cap path without crashing" {
    const testing = std.testing;
    var val: u64 = 99;
    try testing.expectEqual(core_err.null_ptr, parseNum(null, 4, &val));
    try testing.expectEqual(core_err.null_ptr, parseNum("000", 3, null));
    try testing.expect(!isBlockZero(null));
    try testing.expect(!isChecksumOk(null));
    try testing.expect(!isMagicOk(null));

    const rec = "10 path=a\n";
    var nlen: u16 = 7;
    var hpath = false;
    var sz: u64 = 0;
    var hsize = false;
    try testing.expectEqual(core_err.null_ptr, parsePax(rec.ptr, rec.len, null, 4, &nlen, &hpath, &sz, &hsize));
    try testing.expectEqual(core_err.ok, parsePax(rec.ptr, rec.len, null, 0, &nlen, &hpath, &sz, &hsize));
    try testing.expectEqual(@as(u16, 0), nlen);
    try testing.expect(hpath);
}
