//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! VFAT long-name layout helpers shared by the reader and the writer: the
//! 8.3 checksum that ties a chain to its short entry, laying one LFN slot
//! out, and reassembling a chain while a directory is scanned.
//!
//! Each LFN entry carries 13 UTF-16LE units at fixed offsets
//! (1/3/5/7/9, 14/16/18/20/22/24, 28/30). Reader and writer index the one
//! table below, so they cannot disagree about where a character lives.
//! The directory search that uses the reader (`dir_find_long`) is
//! still in sibling modules.
//!
//! Bounded loops: every loop runs at most 13, 11 or `lfn_write_max` times.

const std = @import("std");
const c = @import("standalone_fs_types.zig");

pub const LfnState = c.LfnState;

pub const chars_per_ent: u32 = c.lfn_chars_per_ent;
pub const write_max: u32 = c.lfn_write_max;
pub const max_entries: u32 = c.lfn_max_entries;
pub const seq_last: u8 = c.lfn_seq_last;
pub const unicode_pad: u16 = c.lfn_unicode_pad;
const seq_order_mask: u8 = c.lfn_seq_order_mask;
const off_seq: usize = c.lfn_off_seq;
const off_checksum: usize = c.lfn_off_checksum;
const off_attr: usize = c.dir_off_attr;
const name_len: usize = c.dir_name_field_len;
const dirent_len: usize = c.ra8_fs_dir_entry_bytes;
const attr_lfn: u8 = c.ra8_fs_attr_lfn;

/// Byte offset of each of the 13 UTF-16LE units inside an LFN entry.
pub const char_off = [13]u8{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

comptime {
    std.debug.assert(char_off.len == chars_per_ent);
}

pub fn sfn_checksum(name83: [*]const u8) u8 {
    var sum: u8 = 0;
    for (name83[0..name_len]) |ch| sum = ((sum & 1) << 7) +% (sum >> 1) +% ch;
    return sum;
}

/// Lay out slot `order` (1-based) of the chain for `name[0..nlen]`: the
/// name's units, one NUL right after the last one, 0xFFFF padding past it.
pub fn lfn_fill_slot(
    ent: [*]u8,
    name: [*]const u16,
    nlen: u32,
    order: u32,
    is_last: bool,
    csum: u8,
) void {
    @memset(ent[0..dirent_len], 0);
    ent[off_seq] = @truncate(order | if (is_last) @as(u32, seq_last) else 0);
    ent[off_attr] = attr_lfn;
    ent[off_checksum] = csum;
    const base = (order - 1) * chars_per_ent;
    for (char_off, 0..) |off, i| {
        const pos = base + @as(u32, @intCast(i));
        const val: u16 = if (pos < nlen) name[pos] else if (pos == nlen) 0 else unicode_pad;
        std.mem.writeInt(u16, ent[off..][0..2], val, .little);
    }
}

pub fn lfn_reset(s: *LfnState) void {
    @memset(&s.units, 0);
    s.checksum = 0;
    s.have = 0;
}

/// Fold one LFN entry into the chain. An order outside 1..lfn_max_entries
/// means a corrupt chain, so that entry is ignored.
pub fn lfn_add(s: *LfnState, ent: [*]const u8) void {
    const order: u32 = ent[off_seq] & seq_order_mask;
    if (order < 1 or order > max_entries) return;
    s.checksum = ent[off_checksum];
    s.have = 1;
    const base = (order - 1) * chars_per_ent;
    for (char_off, 0..) |off, i| {
        const pos = base + @as(u32, @intCast(i));
        const val = std.mem.readInt(u16, ent[off..][0..2], .little);
        if (val == 0 or val == unicode_pad) {
            s.units[pos] = 0; // terminator or padding ends this group
            break;
        }
        s.units[pos] = val;
    }
}

/// The reassembled name for the 8.3 entry `name83`, or null when no chain
/// was collected or its checksum does not bind it to this entry.
pub fn lfn_units_for(s: *const LfnState, name83: [*]const u8, out_units: *u32) ?[*]const u16 {
    out_units.* = 0;
    if (s.have == 0 or s.units[0] == 0) return null;
    if (s.checksum != sfn_checksum(name83)) return null;
    out_units.* = @intCast(std.mem.indexOfScalar(u16, &s.units, 0) orelse s.units.len);
    return &s.units;
}

fn unit_in_set(u: u16, set: []const u8) bool {
    for (set) |ch| {
        if (u == ch) return true;
    }
    return false;
}

/// Is `u` legal in a VFAT long name? The long name inherits the short name's
/// illegal set minus the characters VFAT deliberately allows (`+ , ; = [ ]`
/// and space); control characters and DEL are refused, and everything above
/// ASCII is allowed: the slots store UTF-16 and the reader reads them back
/// as such, so there is no code-page cut here.
pub fn unit_is_lfn_legal(u: u16) bool {
    const v: u32 = u;
    if (v < 0x20 or v == 0x7F) return false;
    return !unit_in_set(u, "\"*/:<>?\\|");
}

/// Is `u` usable verbatim inside a packed 8.3 short name? Stricter than the
/// long-name rule by the extra short-name exclusions `+ , ; = [ ]` and space,
/// by the dot -- which in an 8.3 name is a field separator rather than a
/// character -- and by the ASCII cut, which belongs here rather than there:
/// a packed 8.3 field is an OEM code page byte and this adapter only writes
/// ASCII into one.
pub fn unit_is_83_legal(u: u16) bool {
    if (u > 0x7F or u == '.') return false;
    return !unit_in_set(u, "+,;=[] ");
}

fn name_dot_index(leaf: [*]const u16, n: u32) u32 {
    var dot: u32 = n;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        if (leaf[i] == '.') dot = i;
    }
    return dot;
}

fn case_observe(leaf: [*]const u16, from: u32, to: u32, seen: *u8) void {
    var i: u32 = from;
    while (i < to) : (i += 1) {
        const ch: u32 = leaf[i];
        if (ch >= 'A' and ch <= 'Z') {
            seen.* |= 0x01; // case_seen_upper (ra8_fs_name_local_t, fat_name-local)
        } else if (ch >= 'a' and ch <= 'z') {
            seen.* |= 0x02; // case_seen_lower
        }
        // Digits and punctuation carry no case; they constrain nothing.
    }
}

/// Upper-case one ASCII character. Characters outside 'a'..'z' return
/// unchanged; the caller's cast decides how bytes above DEL got here.
pub fn to_upper(ch: u8) u8 {
    if (ch >= 'a' and ch <= 'z') {
        return ch - 'a' + 'A';
    }
    return ch;
}

/// Can `leaf` be stored as a packed 8.3 name without losing anything? Requires
/// a 1..8 character base, a 0 or 1..3 character extension, and every character
/// legal in a short name. A second dot is caught by that last rule rather than
/// by a count of its own: everything before the LAST dot is the base, so an
/// earlier one is simply a character the base may not hold. A trailing dot
/// fails the extension test and is therefore stored as a long name.
pub fn name_is_83(leaf: [*]const u16, n: u32) bool {
    const dot = name_dot_index(leaf, n);
    const base_len = dot;
    if (base_len == 0 or base_len > c.filename_base_len) return false;
    if (dot < n) {
        const ext_len = (n - dot) - 1;
        if (ext_len == 0 or ext_len > c.filename_ext_len) return false;
    }
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        if (i == dot) continue;
        if (!unit_is_83_legal(leaf[i])) return false;
    }
    return true;
}

/// Decide the case shape of an 8.3-representable leaf. A half of the name that
/// is all one case round-trips through a `DIR_NTRes` bit; a half that mixes
/// cases does not, and the whole name then needs a long-name chain. The two
/// halves are judged independently, exactly as the two flag bits are.
/// Preconditions: `leaf` packs to 8.3 (name_is_83 returned 1).
pub fn name_case_kind(leaf: [*]const u16, n: u32, out_ntres: *u8) c.FsNameKind {
    const dot = name_dot_index(leaf, n);
    var base_seen: u8 = 0;
    var ext_seen: u8 = 0;
    case_observe(leaf, 0, dot, &base_seen);
    if (dot < n) case_observe(leaf, dot + 1, n, &ext_seen);
    out_ntres.* = 0;
    if (base_seen == 0x03) return c.name_kind_long; // case_seen_mixed
    if (ext_seen == 0x03) return c.name_kind_long;
    if (base_seen == 0x02) out_ntres.* |= @as(u8, c.ntres_base_lower); // case_seen_lower
    if (ext_seen == 0x02) out_ntres.* |= @as(u8, c.ntres_ext_lower);
    return c.name_kind_short;
}

/// Pack the base portion of a path into out11[0..7]. Reads characters from the
/// cursor at `path_io` up to a `.` or NUL, upper-cases them, and writes them
/// into out11[0..7], advancing the cursor to the `.` or terminator on success.
/// Returns 0 on overflow or an empty base. The caller pre-pads out11 with
/// spaces.
pub fn pack_base(path_io: *[*:0]const u8, out11: [*]u8) u8 {
    var path = path_io.*;
    var base_len: u8 = 0;
    while (path[0] != 0 and path[0] != '.') {
        if (base_len >= c.filename_base_len) return 0;
        if (path[0] > 0x7F) return 0; // lfn_del: a packed 8.3 name here is ASCII; a UTF-8 byte is not one
        out11[base_len] = to_upper(path[0]);
        base_len += 1;
        path += 1;
    }
    if (base_len == 0) return 0;
    path_io.* = path;
    return 1;
}

/// Pack the extension portion of a path into out11[8..10]. If the cursor is
/// not at a `.`, returns success with no writes. Returns 0 on overflow or a
/// byte above the ASCII cut. The caller pre-pads out11 with spaces.
pub fn pack_ext(path: [*:0]const u8, out11: [*]u8) u8 {
    if (path[0] != '.') return 1;
    var p = path + 1;
    var ext_len: u32 = 0;
    while (p[0] != 0) {
        if (ext_len >= c.filename_ext_len) return 0;
        if (p[0] > 0x7F) return 0; // as in the base: an 8.3 field never holds a UTF-8 byte
        out11[@as(u32, c.filename_base_len) + ext_len] = to_upper(p[0]);
        ext_len += 1;
        p += 1;
    }
    return 1;
}

/// Convert "FILE.TXT" (a caller-supplied path) to the packed 11-byte 8.3
/// form, space-padded as on disk. Lower-case input is upper-cased. Returns 0
/// on a bad name (base over 8, extension over 3, missing characters), 1 on
/// success. No kanji escape on the way in: both packers refuse every byte
/// above DEL, so no input can produce a packed 0xE5 first byte. The escape
/// still matters on the way out, where sfn83_to_str restores it for a
/// volume some Shift-JIS system wrote.
pub fn path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) u8 {
    var p = path orelse return 0;
    const o11 = out11 orelse return 0;
    while (p[0] == '/') p += 1;
    var i: u32 = 0;
    while (i < c.max_8_3_name) : (i += 1) o11[i] = ' ';
    if (pack_base(&p, o11) == 0) return 0;
    if (pack_ext(p, o11) == 0) return 0;
    return 1;
}

const utf_abi = @import("ra8_fs_utf.zig");

/// Decide what a leaf name needs on disk. Decodes the UTF-8 leaf to UTF-16
/// (a malformed sequence is where the name dies), refuses an empty or
/// over-long name and one holding an LFN-illegal unit, then reports a long
/// name when the units do not pack to 8.3, and otherwise the case shape of
/// the two halves through the NTRes byte. out_nunits is the unit count every
/// on-disk structure counts in, never a byte count.
pub fn name_classify(leaf: ?[*:0]const u8, out_units: ?[*]u16, out_nunits: ?*u32, out83: ?[*]u8, out_ntres: ?*u8) c.FsNameKind {
    const l = leaf orelse return c.name_kind_invalid;
    const ou = out_units orelse return c.name_kind_invalid;
    const on = out_nunits orelse return c.name_kind_invalid;
    const o83 = out83 orelse return c.name_kind_invalid;
    const ont = out_ntres orelse return c.name_kind_invalid;
    ont.* = 0;
    var n: u32 = 0;
    if (utf_abi.utf8_to_utf16(l, ou, c.lfn_write_max, &n) != c.ra8_ok) {
        on.* = 0;
        return c.name_kind_invalid;
    }
    on.* = n;
    if (n == 0) return c.name_kind_invalid;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        if (!unit_is_lfn_legal(ou[i])) return c.name_kind_invalid;
    }
    if (!name_is_83(ou, n)) return c.name_kind_long;
    if (path_to_83(l, o83) == 0) return c.name_kind_long;
    return name_case_kind(ou, n, ont);
}

/// Map one long-name character into the short-name character set: upper-case
/// it, then substitute '_' for anything an 8.3 name cannot hold, which now
/// includes every unit above DEL, exactly as VFAT does for a character its
/// OEM code page cannot represent. The caller has already dropped spaces
/// and dots.
fn alias_map_unit(u: u16) u8 {
    if (u > 0x7F) return '_'; // above ASCII cut
    const up = to_upper(@intCast(u));
    if (!unit_is_83_legal(up)) return '_';
    return up;
}

/// Collect up to cap alias characters from [from, to). Spaces and dots are
/// dropped rather than mapped, as the FAT specification removes them before
/// translating, so "My Report.v2" contributes MYREPORT and not MY_REPORT.
fn alias_collect(leaf: [*]const u16, from: u32, to: u32, cap: u32, out: [*]u8) u32 {
    var got: u32 = 0;
    var i = from;
    while (i < to and got < cap) : (i += 1) {
        const u = leaf[i];
        if (u == ' ' or u == '.') continue;
        out[got] = alias_map_unit(u);
        got += 1;
    }
    return got;
}

/// Index of the last dot with at least one character on each side, else n:
/// a leading dot (.profile) names no extension, a trailing one (notes.)
/// supplies no characters for it.
fn alias_ext_dot(leaf: [*]const u16, n: u32) u32 {
    var dot = n;
    var i: u32 = 1;
    while (i + 1 < n) : (i += 1) {
        if (leaf[i] == '.') dot = i;
    }
    return dot;
}

/// Decimal digit count of tail, 1..6: the numeric tail and its '~' must fit
/// inside the eight-character base field, so ~1 leaves six characters and
/// ~999999 leaves one.
fn alias_digits(tail: u32) u32 {
    var digits: u32 = 1;
    var scale: u32 = 10; // alias_radix, fat_name-local, hardcoded
    while (digits < 6 and tail >= scale) : (digits += 1) { // alias_digits_max = 6
        scale *= 10;
    }
    return digits;
}

/// Derive the "LONGNA~1.TXT" basis name a long name is filed under: mapped
/// base up to the keep window, a '~', the decimal tail, and the extension
/// mapped into the 3-byte field, space-padded as on disk.
pub fn lfn_alias_basis(leaf: [*]const u16, n: u32, tail: u32, out11: [*]u8) void {
    var i: u32 = 0;
    while (i < c.max_8_3_name) : (i += 1) out11[i] = ' ';
    const dot = alias_ext_dot(leaf, n);
    var base: [c.filename_base_len]u8 = undefined;
    @memset(&base, 0);
    var base_len = alias_collect(leaf, 0, dot, c.filename_base_len, &base);
    if (base_len == 0) { // a name of nothing but dots and spaces
        base[0] = '_';
        base_len = 1;
    }
    if (dot < n) {
        _ = alias_collect(leaf, dot + 1, n, c.filename_ext_len, out11 + c.filename_base_len);
    }
    const digits = alias_digits(tail);
    var keep = c.filename_base_len - digits - 1;
    if (base_len < keep) keep = base_len;
    i = 0;
    while (i < keep) : (i += 1) out11[i] = base[i];
    out11[keep] = '~';
    var rest = tail;
    var d: u32 = 0;
    while (d < digits) : (d += 1) {
        const digit = rest % 10;
        out11[(keep + digits) - d] = '0' + @as(u8, @intCast(digit));
        rest /= 10;
    }
    // No kanji escape is needed here: every byte written above is an
    // upper-case ASCII letter, a digit, '_', '~' or a space, and none of
    // those is 0xE5.
}

/// Apply one half's NTRes case bit to a packed 8.3 byte: 'A'..'Z' lower-cases
/// when the bit is set, everything else passes through unchanged. The
/// arithmetic runs on a plain byte, exactly as the C does.
fn case_apply(ch: u8, lower: u8) u8 {
    if (lower == 0) return ch;
    if (ch >= 'A' and ch <= 'Z') return ch + ('a' - 'A');
    return ch;
}

/// Render a packed 8.3 name plus its NTRes byte into a NUL-terminated
/// string: base bytes to the first space, a kanji-escape restore on byte 0
/// (0x05 back to the raw 0xE5 a Shift-JIS system wrote), then a dot and the
/// extension bytes when any extension byte is non-space, each half
/// lower-cased by its own NTRes bit.
pub fn sfn83_to_str(in11: [*]const u8, ntres: u8, out13: [*]u8) void {
    const base_lower = ntres & c.ntres_base_lower;
    const ext_lower = ntres & c.ntres_ext_lower;
    var j: u32 = 0;
    var i: u32 = 0;
    while (i < c.filename_base_len) : (i += 1) {
        if (in11[i] == ' ') break;
        out13[j] = case_apply(in11[i], base_lower);
        j += 1;
    }
    // Restore kanji escape.
    if (in11[0] == c.dir_marker_kanji_e5) {
        out13[0] = c.dir_marker_free_used;
    }
    var has_ext = false;
    i = 0;
    while (i < c.filename_ext_len) : (i += 1) {
        if (in11[c.filename_base_len + i] != ' ') {
            has_ext = true;
            break;
        }
    }
    if (has_ext) {
        out13[j] = '.';
        j += 1;
        i = 0;
        while (i < c.filename_ext_len) : (i += 1) {
            if (in11[c.filename_base_len + i] == ' ') break;
            out13[j] = case_apply(in11[c.filename_base_len + i], ext_lower);
            j += 1;
        }
    }
    out13[j] = 0;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // VFAT long-name layout helpers (RA8FW-745).

    const fs = @import("root.zig");
    const lfn = fs.lfn;
    comptime {
        _ = @import("fs_walker_fake.zig");
    }

    /// The checksum as the MS FAT spec writes it: rotate right, then add.
    fn refChecksum(name: *const [11]u8) u8 {
        var sum: u8 = 0;
        for (name) |ch| sum = std.math.rotr(u8, sum, 1) +% ch;
        return sum;
    }

    fn unitAt(ent: []const u8, i: usize) u16 {
        return std.mem.readInt(u16, ent[lfn.char_off[i]..][0..2], .little);
    }

    test "8.3 checksum matches the spec's rotate-and-add" {
        const names = [_]*const [11]u8{ "README  TXT", "A          ", "\xE5BC     DAT", "LONGNA~1JPG" };
        for (names) |n| try std.testing.expectEqual(refChecksum(n), lfn.sfn_checksum(n));
    }

    test "fill_slot lays out the first group, NUL then 0xFFFF padding" {
        var ent: [32]u8 = @splat(0xAA);
        const name = [_]u16{ 'h', 'e', 'l', 'l', 'o', 0x00E9 };
        lfn.lfn_fill_slot(&ent, &name, name.len, 1, true, 0x5C);
        try std.testing.expectEqual(@as(u8, 0x41), ent[0]);
        try std.testing.expectEqual(@as(u8, 0x0F), ent[11]);
        try std.testing.expectEqual(@as(u8, 0), ent[12]);
        try std.testing.expectEqual(@as(u8, 0x5C), ent[13]);
        try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, ent[26..28], .little));
        for (name, 0..) |u, i| try std.testing.expectEqual(u, unitAt(&ent, i));
        try std.testing.expectEqual(@as(u16, 0), unitAt(&ent, 6));
        for (7..13) |i| try std.testing.expectEqual(lfn.unicode_pad, unitAt(&ent, i));
    }

    test "fill_slot second group of a 15-unit name, not last" {
        var ent: [32]u8 = undefined;
        var name: [15]u16 = undefined;
        for (&name, 0..) |*u, i| u.* = @intCast('a' + i);
        lfn.lfn_fill_slot(&ent, &name, name.len, 2, false, 0x11);
        try std.testing.expectEqual(@as(u8, 2), ent[0]);
        try std.testing.expectEqual(@as(u16, 'n'), unitAt(&ent, 0));
        try std.testing.expectEqual(@as(u16, 'o'), unitAt(&ent, 1));
        try std.testing.expectEqual(@as(u16, 0), unitAt(&ent, 2));
        try std.testing.expectEqual(lfn.unicode_pad, unitAt(&ent, 3));
    }

    test "fill then add round-trips a two-group name and binds by checksum" {
        const sfn = "HELLOW~1TXT";
        const csum = lfn.sfn_checksum(sfn);
        var name: [20]u16 = undefined;
        for (&name, 0..) |*u, i| u.* = @intCast(0x0400 + i); // Cyrillic, kept as stored
        var e1: [32]u8 = undefined;
        var e2: [32]u8 = undefined;
        lfn.lfn_fill_slot(&e2, &name, name.len, 2, true, csum);
        lfn.lfn_fill_slot(&e1, &name, name.len, 1, false, csum);
        var s: lfn.LfnState = undefined;
        lfn.lfn_reset(&s);
        lfn.lfn_add(&s, &e2); // physically first on disk
        lfn.lfn_add(&s, &e1);
        var n: u32 = 99;
        const units = lfn.lfn_units_for(&s, sfn, &n) orelse return error.NoName;
        try std.testing.expectEqual(@as(u32, 20), n);
        try std.testing.expectEqualSlices(u16, &name, units[0..20]);
        try std.testing.expectEqual(@as(?[*]const u16, null), lfn.lfn_units_for(&s, "OTHER   TXT", &n));
        try std.testing.expectEqual(@as(u32, 0), n);
    }

    test "add ignores out-of-range orders; units_for needs a collected chain" {
        var s: lfn.LfnState = undefined;
        lfn.lfn_reset(&s);
        var ent: [32]u8 = @splat(0);
        ent[1] = 'x';
        ent[0] = 0x40; // order 0
        lfn.lfn_add(&s, &ent);
        ent[0] = 0x40 | 20; // order 20 > 19
        lfn.lfn_add(&s, &ent);
        try std.testing.expectEqual(@as(u8, 0), s.have);
        var n: u32 = 7;
        try std.testing.expectEqual(@as(?[*]const u16, null), lfn.lfn_units_for(&s, "A          ", &n));
        try std.testing.expectEqual(@as(u32, 0), n);
    }

    test "reset clears units, checksum and have" {
        var s: lfn.LfnState = undefined;
        @memset(std.mem.asBytes(&s), 0x5A);
        lfn.lfn_reset(&s);
        try std.testing.expectEqual(@as(u8, 0), s.have);
        try std.testing.expectEqual(@as(u8, 0), s.checksum);
        for (s.units) |u| try std.testing.expectEqual(@as(u16, 0), u);
    }
};
