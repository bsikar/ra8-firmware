//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RAR 5.0 LZ decoder driver: token loop, data filters, public entry.
//! Pure-Zig implementation.

const std = @import("std");
const t = @import("comic_types");
const tables = @import("fw_rar5_tables.zig");

const s_tag_rar5: [:0]const u8 = "fw_rar5";

const k_r5_byte_bits: u32 = 8;
const k_r5_byte_mask: u32 = 0xFF;

const k_r5_sym_filter: u32 = 256;
const k_r5_sym_replast: u32 = 257;
const k_r5_sym_repdist0: u32 = 258;
const k_r5_sym_lenbase: u32 = 262;

const k_r5_dist_th1: u64 = 0x100;
const k_r5_dist_th2: u64 = 0x2000;
const k_r5_dist_th3: u64 = 0x40000;

const k_r5_ftype_bits: u32 = 3;
const k_r5_fchan_bits: u32 = 5;

const k_r5_x86_call: u8 = 0xE8;
const k_r5_x86_jmp: u8 = 0xE9;
const k_r5_x86_ilen: u32 = 5;
const k_r5_arm_bl: u8 = 0xEB;
const k_r5_arm_off_mask: u32 = 0xFFFFFF;
const k_r5_max_pad_bits: u64 = 64;

fn internalRdLe32(p: [*]const u8) u32 {
    return std.mem.readInt(u32, p[0..4], .little);
}

fn internalWrLe32(p: [*]u8, v: u32) void {
    std.mem.writeInt(u32, p[0..4], v, .little);
}

fn internalSlotToLength(st: *t.Ra8Rar5State, slot: u32) u32 {
    var length: u32 = 2;
    if (slot < 8) return length + slot;
    const lbits = (slot / 4) - 1;
    length += (4 | (slot & 3)) << @as(u5, @intCast(lbits));
    length += tables.priv_rar5_get(st, lbits);
    return length;
}

fn internalDecodeDistance(st: *t.Ra8Rar5State) u64 {
    const slot = tables.priv_rar5_decode_num(st, &st.dd);
    if (slot < 4) return @as(u64, 1) + slot;
    const dbits = (slot / 2) - 1;
    var dist: u64 = 1 + ((@as(u64, 2) | @as(u64, slot & 1)) << @as(u6, @intCast(dbits)));
    if (dbits < 4) return dist + tables.priv_rar5_get(st, dbits);
    if (dbits > 4) {
        dist += @as(u64, tables.priv_rar5_get(st, dbits - 4)) << 4;
    }
    dist += tables.priv_rar5_decode_num(st, &st.ldd);
    return dist;
}

fn internalAdjustLength(length: u32, dist: u64) u32 {
    var adjusted = length;
    if (dist > k_r5_dist_th1) {
        adjusted += 1;
        if (dist > k_r5_dist_th2) {
            adjusted += 1;
            if (dist > k_r5_dist_th3) {
                adjusted += 1;
            }
        }
    }
    return adjusted;
}

fn internalPushDist(st: *t.Ra8Rar5State, dist: u64) void {
    var i: usize = t.k_ra8_rar5_old_dist - 1;
    while (i > 0) : (i -= 1) {
        st.old_dist[i] = st.old_dist[i - 1];
    }
    st.old_dist[0] = dist;
}

pub fn priv_rar5_copy_match(
    out: ?[*]u8,
    out_pos: ?*usize,
    unp: usize,
    length: u32,
    dist: u64,
) callconv(.c) bool {
    const dst = out orelse return false;
    const pos_ptr = out_pos orelse return false;
    var pos = pos_ptr.*;
    if (dist == 0 or dist > @as(u64, pos)) return false;
    const back: usize = @intCast(dist);
    var k: u32 = 0;
    while (k < length and pos < unp) : (k += 1) {
        dst[pos] = dst[pos - back];
        pos += 1;
    }
    pos_ptr.* = pos;
    return true;
}

fn internalReadFilterData(st: *t.Ra8Rar5State) u32 {
    const bc = tables.priv_rar5_get(st, 2) + 1;
    var data: u32 = 0;
    var i: u32 = 0;
    while (i < bc) : (i += 1) {
        data |= tables.priv_rar5_get(st, k_r5_byte_bits) << @as(u5, @intCast(i * k_r5_byte_bits));
    }
    return data;
}

fn internalReadFilter(st: *t.Ra8Rar5State, out_pos: usize) t.ra8_err_t {
    if (st.filter_count >= t.k_ra8_rar5_max_filters) return t.k_ra8_err_validation_failed;
    const rel = internalReadFilterData(st);
    const len = internalReadFilterData(st);
    const ftype = tables.priv_rar5_get(st, k_r5_ftype_bits);
    if (ftype > t.k_ra8_rar5_filter_arm) return t.k_ra8_err_validation_failed;
    var channels: u32 = 1;
    if (ftype == t.k_ra8_rar5_filter_delta) {
        channels = tables.priv_rar5_get(st, k_r5_fchan_bits) + 1;
    }
    st.filters[st.filter_count] = .{
        .start = @as(u64, out_pos) +% @as(u64, rel),
        .len = len,
        .type = @intCast(ftype),
        .channels = @intCast(channels),
    };
    st.filter_count += 1;
    return t.k_ra8_ok;
}

pub fn priv_rar5_filter_delta(
    st: ?*t.Ra8Rar5State,
    d: ?[*]u8,
    len: u32,
    channels: u32,
) callconv(.c) void {
    const s = st orelse return;
    const buf = d orelse return;
    if (len > t.k_ra8_rar5_delta_scratch or channels == 0) return;
    @memcpy(s.delta[0..len], buf[0..len]);
    var dpos: u32 = 0;
    var ch: u32 = 0;
    while (ch < channels) : (ch += 1) {
        var prev: u8 = 0;
        var i = ch;
        while (i < len) : (i += channels) {
            prev -%= s.delta[dpos];
            dpos += 1;
            buf[i] = prev;
        }
    }
}

fn internalX86IsOp(op: u8, e9: bool) bool {
    if (op == k_r5_x86_call) return true;
    return e9 and (op == k_r5_x86_jmp);
}

fn internalFilterX86(d: [*]u8, len: u32, filepos: u64, e9: bool) void {
    if (len < k_r5_x86_ilen) return;
    const limit: u64 = @as(u64, len) - k_r5_x86_ilen;
    var i: u64 = 0;
    while (i <= limit) {
        const idx: usize = @intCast(i);
        if (internalX86IsOp(d[idx], e9)) {
            const off = idx + 1;
            const pos: u32 = @truncate(filepos +% (i + 1));
            internalWrLe32(d + off, internalRdLe32(d + off) -% pos);
            i += k_r5_x86_ilen;
        } else {
            i += 1;
        }
    }
}

fn internalFilterArm(d: [*]u8, len: u32, filepos: u64) void {
    if (len < 4) return;
    const limit: u64 = @as(u64, len) - 4;
    var i_u64: u64 = 0;
    while (i_u64 <= limit) : (i_u64 += 4) {
        const i: usize = @intCast(i_u64);
        if (d[i + 3] == k_r5_arm_bl) {
            var v: u32 = @as(u32, d[i]) |
                (@as(u32, d[i + 1]) << k_r5_byte_bits) |
                (@as(u32, d[i + 2]) << (k_r5_byte_bits * 2));
            const p: u32 = @truncate((filepos +% i_u64) >> 2);
            v = (v -% p) & k_r5_arm_off_mask;
            d[i] = @intCast(v & k_r5_byte_mask);
            d[i + 1] = @intCast((v >> k_r5_byte_bits) & k_r5_byte_mask);
            d[i + 2] = @intCast((v >> (k_r5_byte_bits * 2)) & k_r5_byte_mask);
        }
    }
}

fn internalApplyOneFilter(
    st: *t.Ra8Rar5State,
    out: [*]u8,
    unp: usize,
    f: *const t.Ra8Rar5Filter,
) void {
    if (f.start >= @as(u64, unp)) return;
    const avail = @as(u64, unp) - f.start;
    const len: u32 = if (@as(u64, f.len) > avail) @intCast(avail) else f.len;
    if (len == 0) return;
    const d = out + @as(usize, @intCast(f.start));
    if (f.type == t.k_ra8_rar5_filter_delta) {
        priv_rar5_filter_delta(st, d, len, f.channels);
    } else if (f.type == t.k_ra8_rar5_filter_e8) {
        internalFilterX86(d, len, f.start, false);
    } else if (f.type == t.k_ra8_rar5_filter_e8e9) {
        internalFilterX86(d, len, f.start, true);
    } else {
        internalFilterArm(d, len, f.start);
    }
}

fn internalApplyFilters(st: *t.Ra8Rar5State, out: [*]u8, unp: usize) void {
    var f: u16 = 0;
    while (f < st.filter_count) : (f += 1) {
        internalApplyOneFilter(st, out, unp, &st.filters[f]);
    }
}

fn internalDoMatch(
    st: *t.Ra8Rar5State,
    slot: u32,
    out: [*]u8,
    out_pos: *usize,
    unp: usize,
) t.ra8_err_t {
    var length = internalSlotToLength(st, slot - k_r5_sym_lenbase);
    const dist = internalDecodeDistance(st);
    length = internalAdjustLength(length, dist);
    internalPushDist(st, dist);
    st.last_length = length;
    if (!priv_rar5_copy_match(out, out_pos, unp, length, dist)) {
        return t.k_ra8_err_validation_failed;
    }
    return t.k_ra8_ok;
}

fn internalDoRepdist(
    st: *t.Ra8Rar5State,
    slot: u32,
    out: [*]u8,
    out_pos: *usize,
    unp: usize,
) t.ra8_err_t {
    const idx = slot - k_r5_sym_repdist0;
    const dist = st.old_dist[idx];
    var i: usize = idx;
    while (i > 0) : (i -= 1) {
        st.old_dist[i] = st.old_dist[i - 1];
    }
    st.old_dist[0] = dist;
    const lenslot = tables.priv_rar5_decode_num(st, &st.rd);
    const length = internalSlotToLength(st, lenslot);
    st.last_length = length;
    if (!priv_rar5_copy_match(out, out_pos, unp, length, dist)) {
        return t.k_ra8_err_validation_failed;
    }
    return t.k_ra8_ok;
}

fn internalDoReplast(
    st: *t.Ra8Rar5State,
    out: [*]u8,
    out_pos: *usize,
    unp: usize,
) t.ra8_err_t {
    if (st.last_length == 0) return t.k_ra8_ok;
    if (!priv_rar5_copy_match(out, out_pos, unp, st.last_length, st.old_dist[0])) {
        return t.k_ra8_err_validation_failed;
    }
    return t.k_ra8_ok;
}

fn internalDecodeToken(
    st: *t.Ra8Rar5State,
    out: [*]u8,
    out_pos: *usize,
    unp: usize,
) t.ra8_err_t {
    const slot = tables.priv_rar5_decode_num(st, &st.ld);
    if (slot < k_r5_sym_filter) {
        out[out_pos.*] = @intCast(slot);
        out_pos.* += 1;
        return t.k_ra8_ok;
    }
    if (slot == k_r5_sym_filter) return internalReadFilter(st, out_pos.*);
    if (slot == k_r5_sym_replast) return internalDoReplast(st, out, out_pos, unp);
    if (slot < k_r5_sym_lenbase) return internalDoRepdist(st, slot, out, out_pos, unp);
    return internalDoMatch(st, slot, out, out_pos, unp);
}

fn internalOpenBlock(st: *t.Ra8Rar5State, end_bit: *u64, last: *bool) t.ra8_err_t {
    var blk: t.R5Block = .{};
    const e = tables.priv_rar5_read_block_header(st, &blk);
    if (e != t.k_ra8_ok) return e;
    if (blk.size == 0) return t.k_ra8_err_validation_failed;
    const start = st.consumed;
    end_bit.* = start +% ((blk.size - 1) *% k_r5_byte_bits) +% @as(u64, blk.last_bits);
    last.* = blk.last;
    if (blk.tables) return tables.priv_rar5_read_tables(st);
    if (!st.tables_ready) return t.k_ra8_err_validation_failed;
    return t.k_ra8_ok;
}

fn internalDecodeStream(st: *t.Ra8Rar5State, out: [*]u8, unp: usize) t.ra8_err_t {
    var out_pos: usize = 0;
    var last = false;
    var block_end: u64 = 0;
    const cap_bits = (st.packlen *| k_r5_byte_bits) +| k_r5_max_pad_bits;
    var e = internalOpenBlock(st, &block_end, &last);
    if (e != t.k_ra8_ok) return e;
    while (out_pos < unp and st.consumed <= cap_bits) {
        if (st.consumed >= block_end) {
            if (last) break;
            e = internalOpenBlock(st, &block_end, &last);
            if (e != t.k_ra8_ok) return e;
            continue;
        }
        e = internalDecodeToken(st, out, &out_pos, unp);
        if (e != t.k_ra8_ok) return e;
    }
    if (out_pos != unp) return t.k_ra8_err_validation_failed;
    return t.k_ra8_ok;
}

pub fn fw_rar5_decompress(
    rar: ?*const t.Ra8Rar,
    data_off: u64,
    pack_size: u64,
    out: ?[*]u8,
    out_cap: usize,
    unp_size: u64,
    st: ?*t.Ra8Rar5State,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const out_got = got orelse {
        t.logError(s_tag_rar5, "decompress: null got");
        return t.k_ra8_err_null_ptr;
    };
    out_got.* = 0;
    const r = rar orelse {
        t.logError(s_tag_rar5, "decompress: null rar");
        return t.k_ra8_err_null_ptr;
    };
    const dst = out orelse {
        t.logError(s_tag_rar5, "decompress: null out");
        return t.k_ra8_err_null_ptr;
    };
    const state = st orelse {
        t.logError(s_tag_rar5, "decompress: null st");
        return t.k_ra8_err_null_ptr;
    };
    if (r.version != t.k_ra8_rar_ver_5) return t.k_ra8_err_invalid_state;
    if (unp_size > @as(u64, out_cap)) return t.k_ra8_err_no_mem;
    if (pack_size == 0) return t.k_ra8_err_validation_failed;
    if (pack_size > r.size or data_off > r.size - pack_size) return t.k_ra8_err_invalid_size;

    const raw: [*]u8 = @ptrCast(state);
    @memset(raw[0..@sizeOf(t.Ra8Rar5State)], 0);
    state.rar = r;
    state.base = data_off;
    state.packlen = pack_size;
    if (unp_size == 0) return t.k_ra8_ok;

    const unp: usize = @intCast(unp_size);
    const e = internalDecodeStream(state, dst, unp);
    if (e != t.k_ra8_ok) return e;
    internalApplyFilters(state, dst, unp);
    out_got.* = unp;
    return t.k_ra8_ok;
}
