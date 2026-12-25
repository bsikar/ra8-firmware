//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Clean-room RAR4/RAR5 archive walker (STORE + RAR5 decompress dispatch).
//! Pure-Zig implementation.

const std = @import("std");
const t = @import("comic_types");
const fw_rar5 = @import("fw_rar5.zig");

const s_tag_rar: [:0]const u8 = "fw_rar";

const k_rar_vint_data: u8 = 0x7F;
const k_rar_vint_cont: u8 = 0x80;
const k_rar_vint_bits: u32 = 7;

const k_rar4_off_type: usize = 2;
const k_rar4_off_flags: usize = 3;
const k_rar4_off_size: usize = 5;
const k_rar4_off_add: usize = 7;
const k_rar4_base_len: usize = 7;
const k_rar4_off_unp: usize = 11;
const k_rar4_off_method: usize = 25;
const k_rar4_off_namesz: usize = 26;
const k_rar4_off_name: usize = 32;
const k_rar4_off_name_large: usize = 40;

const k_rar4_flag_long: u16 = 0x8000;
const k_rar4_flag_large: u16 = 0x0100;
const k_rar4_flag_dirmsk: u16 = 0x00E0;
const k_rar4_type_file: u8 = 0x74;
const k_rar4_method_stor: u8 = 0x30;

const k_rar5_type_file: u64 = 2;
const k_rar5_hflag_extra: u64 = 0x01;
const k_rar5_hflag_data: u64 = 0x02;
const k_rar5_fflag_dir: u64 = 0x01;
const k_rar5_fflag_mtime: u64 = 0x02;
const k_rar5_fflag_crc: u64 = 0x04;
const k_rar5_method_shift: u6 = 7;
const k_rar5_method_mask: u64 = 0x07;
const k_rar5_fixed_field: usize = 4;

const k_rar_w32: usize = 4;
const k_rar_hi_sh: u32 = 32;

fn internalLe16(p: [*]const u8) u16 {
    return std.mem.readInt(u16, p[0..2], .little);
}

fn internalLe32(p: [*]const u8) u32 {
    return std.mem.readInt(u32, p[0..4], .little);
}

fn internalVint(buf: [*]const u8, len: usize, pos: *usize, val: *u64) bool {
    var words: [2]u32 = .{ 0, 0 };
    var shift: u32 = 0;
    const hi_bit: u32 = k_rar_hi_sh;
    const straddle: u32 = k_rar_hi_sh - k_rar_vint_bits;
    var i: u16 = 0;
    while (i < t.k_ra8_rar_vint_max) : (i += 1) {
        if (pos.* >= len) return false;
        const b = buf[pos.*];
        pos.* += 1;
        const d: u32 = @as(u32, b & k_rar_vint_data);
        if (shift < hi_bit) {
            words[0] |= d << @as(u5, @intCast(shift));
            if (shift > straddle) {
                words[1] |= d >> @as(u5, @intCast(hi_bit - shift));
            }
        } else {
            const hi_sh = shift - hi_bit;
            if (hi_sh == 31 and d > 1) return false;
            words[1] |= d << @as(u5, @intCast(hi_sh));
        }
        if ((b & k_rar_vint_cont) == 0) {
            val.* = @as(u64, words[0]) | (@as(u64, words[1]) << 32);
            return true;
        }
        shift += k_rar_vint_bits;
    }
    return false;
}

fn internalCopyName(
    rar: *const t.Ra8Rar,
    name_abs: u64,
    scratch: [*]const u8,
    n: usize,
    in_pos: usize,
    name_len: u64,
    name_buf: ?[*]u8,
    name_cap: u16,
) u16 {
    const nb = name_buf orelse return 0;
    if (name_cap == 0) return 0;
    const want: u16 = if (name_len > @as(u64, name_cap)) name_cap else @intCast(name_len);
    if ((in_pos + @as(usize, want)) <= n) {
        @memcpy(nb[0..want], scratch[in_pos..][0..want]);
        return want;
    }
    const rfn = rar.read orelse return 0;
    const got = rfn(rar.ctx, name_abs, nb, want);
    return @intCast(@min(got, want));
}

fn internalRar4File(
    rar: *const t.Ra8Rar,
    off: u64,
    scratch: [*]const u8,
    n: usize,
    flags: u16,
    hsize: u16,
    nbuf: ?[*]u8,
    ncap: u16,
    out: *t.Ra8RarEntry,
) bool {
    const large = (flags & k_rar4_flag_large) != 0;
    const needfix: usize = if (large) k_rar4_off_name_large else k_rar4_off_name;
    if (n < needfix) return false;

    var pack: u64 = internalLe32(scratch + k_rar4_off_add);
    var unp: u64 = internalLe32(scratch + k_rar4_off_unp);
    const method = scratch[k_rar4_off_method];
    const namesz = internalLe16(scratch + k_rar4_off_namesz);
    var pos: usize = k_rar4_off_name;
    if (large) {
        pack |= @as(u64, internalLe32(scratch + k_rar4_off_name)) << 32;
        unp |= @as(u64, internalLe32(scratch + k_rar4_off_name + k_rar_w32)) << 32;
        pos = k_rar4_off_name_large;
    }
    out.is_file = 1;
    out.is_dir = if ((flags & k_rar4_flag_dirmsk) == k_rar4_flag_dirmsk) 1 else 0;
    out.method = if (method == k_rar4_method_stor) t.k_ra8_rar_method_store else t.k_ra8_rar_method_compressed;
    out.pack_size = pack;
    out.unp_size = unp;
    out.data_off = std.math.add(u64, off, @as(u64, hsize)) catch return false;
    out.next_off = std.math.add(u64, out.data_off, pack) catch return false;
    const name_off = std.math.add(u64, off, @as(u64, pos)) catch return false;
    out.name_len = internalCopyName(rar, name_off, scratch, n, pos, namesz, nbuf, ncap);
    return true;
}

fn internalRar4Block(
    rar: *const t.Ra8Rar,
    off: u64,
    nbuf: ?[*]u8,
    ncap: u16,
    out: *t.Ra8RarEntry,
) t.ra8_err_t {
    var scratch: [t.k_ra8_rar_hdr_scratch]u8 = @splat(0);
    const rfn = rar.read orelse return t.k_ra8_err_invalid_state;
    const n = @min(rfn(rar.ctx, off, &scratch, scratch.len), scratch.len);
    if (n < k_rar4_base_len) return t.k_ra8_err_validation_failed;

    const btype = scratch[k_rar4_off_type];
    const flags = internalLe16(scratch[k_rar4_off_flags..].ptr);
    const hsize = internalLe16(scratch[k_rar4_off_size..].ptr);
    if (hsize < k_rar4_base_len) return t.k_ra8_err_validation_failed;

    const islong = (flags & k_rar4_flag_long) != 0;
    var add: u64 = 0;
    if (islong and n >= (k_rar4_off_add + k_rar_w32)) {
        add = internalLe32(scratch[k_rar4_off_add..].ptr);
    }
    if (btype == k_rar4_type_file) {
        if (!internalRar4File(rar, off, &scratch, n, flags, hsize, nbuf, ncap, out)) {
            return t.k_ra8_err_validation_failed;
        }
    } else {
        const step = std.math.add(u64, @as(u64, hsize), add) catch return t.k_ra8_err_validation_failed;
        out.next_off = std.math.add(u64, off, step) catch return t.k_ra8_err_validation_failed;
    }
    if (out.next_off <= off) return t.k_ra8_err_validation_failed;
    return t.k_ra8_ok;
}

fn internalRar5FileVints(
    scratch: [*]const u8,
    n: usize,
    pos: *usize,
    fflags: *u64,
    unp: *u64,
    cinfo: *u64,
    namesz: *u64,
) bool {
    var attr: u64 = 0;
    var hostos: u64 = 0;
    if (!internalVint(scratch, n, pos, fflags)) return false;
    if (!internalVint(scratch, n, pos, unp)) return false;
    if (!internalVint(scratch, n, pos, &attr)) return false;
    if ((fflags.* & k_rar5_fflag_mtime) != 0) pos.* += k_rar5_fixed_field;
    if ((fflags.* & k_rar5_fflag_crc) != 0) pos.* += k_rar5_fixed_field;
    if (!internalVint(scratch, n, pos, cinfo)) return false;
    if (!internalVint(scratch, n, pos, &hostos)) return false;
    if (!internalVint(scratch, n, pos, namesz)) return false;
    return true;
}

fn internalRar5File(
    rar: *const t.Ra8Rar,
    off: u64,
    scratch: [*]const u8,
    n: usize,
    start_pos: usize,
    data_off: u64,
    dsize: u64,
    nbuf: ?[*]u8,
    ncap: u16,
    out: *t.Ra8RarEntry,
) bool {
    var pos = start_pos;
    var fflags: u64 = 0;
    var unp: u64 = 0;
    var cinfo: u64 = 0;
    var namesz: u64 = 0;
    if (!internalRar5FileVints(scratch, n, &pos, &fflags, &unp, &cinfo, &namesz)) {
        return false;
    }
    const method: u8 = @intCast((cinfo >> k_rar5_method_shift) & k_rar5_method_mask);
    out.is_file = 1;
    out.is_dir = if ((fflags & k_rar5_fflag_dir) != 0) 1 else 0;
    out.method = if (method == 0) t.k_ra8_rar_method_store else t.k_ra8_rar_method_compressed;
    out.unp_size = unp;
    out.pack_size = dsize;
    out.data_off = data_off;
    const name_abs = std.math.add(u64, off, @as(u64, pos)) catch return false;
    out.name_len = internalCopyName(rar, name_abs, scratch, n, pos, namesz, nbuf, ncap);
    return true;
}

fn internalRar5Block(
    rar: *const t.Ra8Rar,
    off: u64,
    nbuf: ?[*]u8,
    ncap: u16,
    out: *t.Ra8RarEntry,
) t.ra8_err_t {
    var scratch: [t.k_ra8_rar_hdr_scratch]u8 = @splat(0);
    const rfn = rar.read orelse return t.k_ra8_err_invalid_state;
    const n = @min(rfn(rar.ctx, off, &scratch, scratch.len), scratch.len);
    var pos: usize = k_rar_w32;
    var hsize: u64 = 0;
    if (!internalVint(&scratch, n, &pos, &hsize)) return t.k_ra8_err_validation_failed;

    const hdr_off = std.math.add(u64, off, @as(u64, pos)) catch return t.k_ra8_err_validation_failed;
    const data_off = std.math.add(u64, hdr_off, hsize) catch return t.k_ra8_err_validation_failed;
    var htype: u64 = 0;
    var hflags: u64 = 0;
    if (!internalVint(&scratch, n, &pos, &htype)) return t.k_ra8_err_validation_failed;
    if (!internalVint(&scratch, n, &pos, &hflags)) return t.k_ra8_err_validation_failed;

    var extra: u64 = 0;
    if ((hflags & k_rar5_hflag_extra) != 0) {
        if (!internalVint(&scratch, n, &pos, &extra)) return t.k_ra8_err_validation_failed;
    }
    var dsize: u64 = 0;
    if ((hflags & k_rar5_hflag_data) != 0) {
        if (!internalVint(&scratch, n, &pos, &dsize)) return t.k_ra8_err_validation_failed;
    }
    out.next_off = std.math.add(u64, data_off, dsize) catch return t.k_ra8_err_validation_failed;
    if (htype == k_rar5_type_file) {
        if (!internalRar5File(rar, off, &scratch, n, pos, data_off, dsize, nbuf, ncap, out)) {
            return t.k_ra8_err_validation_failed;
        }
    }
    if (out.next_off <= off) return t.k_ra8_err_validation_failed;
    return t.k_ra8_ok;
}

fn internalRarMatchSignature(hdr: []const u8, got: usize, rar: *t.Ra8Rar) void {
    const k_sig5 = [_]u8{ 'R', 'a', 'r', '!', 0x1A, 0x07, 0x01, 0x00 };
    const k_sig4 = [_]u8{ 'R', 'a', 'r', '!', 0x1A, 0x07, 0x00 };
    if (got >= t.k_ra8_rar_sig5_len and std.mem.eql(u8, hdr[0..t.k_ra8_rar_sig5_len], &k_sig5)) {
        rar.version = t.k_ra8_rar_ver_5;
        rar.first_off = t.k_ra8_rar_sig5_len;
        return;
    }
    if (got >= t.k_ra8_rar_sig4_len and std.mem.eql(u8, hdr[0..t.k_ra8_rar_sig4_len], &k_sig4)) {
        rar.version = t.k_ra8_rar_ver_4;
        rar.first_off = t.k_ra8_rar_sig4_len;
    }
}

pub fn fw_rar_open(
    rar: ?*t.Ra8Rar,
    read: ?t.Ra8RarReadFn,
    ctx: ?*anyopaque,
    size: u64,
) callconv(.c) t.ra8_err_t {
    const r = rar orelse {
        t.logError(s_tag_rar, "open: null rar");
        return t.k_ra8_err_null_ptr;
    };
    const rfn = read orelse {
        t.logError(s_tag_rar, "open: null read");
        return t.k_ra8_err_null_ptr;
    };
    r.* = .{};
    if (size < t.k_ra8_rar_sig4_len) return t.k_ra8_err_invalid_size;
    var hdr: [t.k_ra8_rar_sig5_len]u8 = @splat(0);
    const got = @min(rfn(ctx, 0, &hdr, hdr.len), hdr.len);
    if (got < t.k_ra8_rar_sig4_len) return t.k_ra8_err_invalid_size;
    internalRarMatchSignature(&hdr, got, r);
    if (r.version == t.k_ra8_rar_ver_none) return t.k_ra8_err_not_supported;
    r.read = rfn;
    r.ctx = ctx;
    r.size = size;
    return t.k_ra8_ok;
}

pub fn fw_rar_next(
    rar: ?*const t.Ra8Rar,
    off: u64,
    name_buf: ?[*]u8,
    name_cap: u16,
    out: ?*t.Ra8RarEntry,
) callconv(.c) t.ra8_err_t {
    const r = rar orelse {
        t.logError(s_tag_rar, "next: null rar");
        return t.k_ra8_err_null_ptr;
    };
    const ent = out orelse {
        t.logError(s_tag_rar, "next: null out");
        return t.k_ra8_err_null_ptr;
    };
    ent.* = .{};
    if (r.version == t.k_ra8_rar_ver_none) return t.k_ra8_err_invalid_state;
    if (off >= r.size) return t.k_ra8_err_invalid_arg;
    if (r.version == t.k_ra8_rar_ver_5) {
        return internalRar5Block(r, off, name_buf, name_cap, ent);
    }
    return internalRar4Block(r, off, name_buf, name_cap, ent);
}

fn internalRarCheckStored(rar: *const t.Ra8Rar, ent: *const t.Ra8RarEntry, cap: usize) t.ra8_err_t {
    if (rar.version == t.k_ra8_rar_ver_none) return t.k_ra8_err_invalid_state;
    if (ent.is_file == 0 or ent.is_dir != 0) return t.k_ra8_err_not_supported;
    if (ent.method != t.k_ra8_rar_method_store) return t.k_ra8_err_not_supported;
    if (ent.unp_size > @as(u64, cap)) return t.k_ra8_err_no_mem;
    if (ent.unp_size > rar.size or ent.data_off > rar.size - ent.unp_size) return t.k_ra8_err_invalid_size;
    return t.k_ra8_ok;
}

fn internalRarReadExact(rar: *const t.Ra8Rar, data_off: u64, need: u64, buf: [*]u8) bool {
    const rfn = rar.read orelse return false;
    var total: usize = 0;
    while (@as(u64, total) < need) {
        const chunk: usize = @intCast(need - @as(u64, total));
        const r = rfn(rar.ctx, data_off + @as(u64, total), buf + total, chunk);
        if (r == 0 or r > chunk) break;
        total += r;
    }
    return @as(u64, total) == need;
}

pub fn fw_rar_extract_stored(
    rar: ?*const t.Ra8Rar,
    ent: ?*const t.Ra8RarEntry,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const r = rar orelse {
        t.logError(s_tag_rar, "extract: null rar");
        return t.k_ra8_err_null_ptr;
    };
    const e = ent orelse {
        t.logError(s_tag_rar, "extract: null ent");
        return t.k_ra8_err_null_ptr;
    };
    const dst = buf orelse {
        t.logError(s_tag_rar, "extract: null buf");
        return t.k_ra8_err_null_ptr;
    };
    const out_got = got orelse {
        t.logError(s_tag_rar, "extract: null got");
        return t.k_ra8_err_null_ptr;
    };
    out_got.* = 0;
    const vcheck = internalRarCheckStored(r, e, cap);
    if (vcheck != t.k_ra8_ok) return vcheck;
    if (!internalRarReadExact(r, e.data_off, e.unp_size, dst)) {
        return t.k_ra8_err_invalid_size;
    }
    out_got.* = @intCast(e.unp_size);
    return t.k_ra8_ok;
}

pub fn fw_rar_extract(
    rar: ?*const t.Ra8Rar,
    ent: ?*const t.Ra8RarEntry,
    buf: ?[*]u8,
    cap: usize,
    st: ?*t.Ra8Rar5State,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const r = rar orelse {
        t.logError(s_tag_rar, "extract: null rar");
        return t.k_ra8_err_null_ptr;
    };
    const e = ent orelse {
        t.logError(s_tag_rar, "extract: null ent");
        return t.k_ra8_err_null_ptr;
    };
    const dst = buf orelse {
        t.logError(s_tag_rar, "extract: null buf");
        return t.k_ra8_err_null_ptr;
    };
    const out_got = got orelse {
        t.logError(s_tag_rar, "extract: null got");
        return t.k_ra8_err_null_ptr;
    };
    out_got.* = 0;
    if (r.version == t.k_ra8_rar_ver_none) return t.k_ra8_err_invalid_state;
    if (e.is_file == 0 or e.is_dir != 0) return t.k_ra8_err_not_supported;
    if (e.method == t.k_ra8_rar_method_store) {
        return fw_rar_extract_stored(r, e, dst, cap, out_got);
    }
    if (r.version != t.k_ra8_rar_ver_5) return t.k_ra8_err_not_supported;
    const state = st orelse {
        t.logError(s_tag_rar, "extract: null st for compressed");
        return t.k_ra8_err_null_ptr;
    };
    return fw_rar5.fw_rar5_decompress(r, e.data_off, e.pack_size, dst, cap, e.unp_size, state, out_got);
}
