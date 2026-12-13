//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RAR 5.0 entropy front-end: bit reader, canonical Huffman, block tables.
//! Ported from src/ra8_rar5_tables.c behind src/ra8_rar5_internal.h.

const std = @import("std");
const t = @import("comic_types");

const k_r5_bf_mask: u32 = 0xFFFE;
const k_r5_nibble_mask: u8 = 0x0F;
const k_r5_byte_mask: u32 = 0xFF;

const k_r5_byte_bits: u32 = 8;
const k_r5_bf_bits: u32 = 16;
const k_r5_maxbits: u32 = 15;
const k_r5_len_escape: u32 = 15;
const k_r5_low3_mask: u32 = 7;
const k_r5_acc_bits: u32 = 64;

const k_r5_bf_bitsize_mask: u32 = 0x07;
const k_r5_bf_bcount_shift: u32 = 3;
const k_r5_bf_bcount_mask: u32 = 3;
const k_r5_bf_last: u32 = 0x40;
const k_r5_bf_tables: u32 = 0x80;
const k_r5_hdr_chk_seed: u32 = 0x5A;

const k_r5_tbl_copy_long: u32 = 17;
const k_r5_tbl_zero_short: u32 = 18;
const k_r5_tbl_zero_long: u32 = 19;
const k_r5_run_long_bits: u32 = 7;
const k_r5_run_long_add: u32 = 11;
const k_r5_zeros_extra: u32 = 2;

fn internalFetchByte(st: *t.Ra8Rar5State) u8 {
    if (st.refill_pos >= st.refill_len) {
        if (st.fetched >= st.packlen) {
            st.overrun = true;
            return 0;
        }
        const rar = st.rar orelse {
            st.overrun = true;
            return 0;
        };
        const rfn = rar.read orelse {
            st.overrun = true;
            return 0;
        };
        const remain = st.packlen - st.fetched;
        const want: usize = if (remain < t.k_ra8_rar5_refill_bytes)
            @intCast(remain)
        else
            t.k_ra8_rar5_refill_bytes;
        const r = rfn(rar.ctx, st.base + st.fetched, &st.refill, want);
        if (r == 0) {
            st.overrun = true;
            return 0;
        }
        st.refill_len = @intCast(r);
        st.refill_pos = 0;
        st.fetched += r;
    }
    const b = st.refill[st.refill_pos];
    st.refill_pos += 1;
    return b;
}

fn internalEnsure(st: *t.Ra8Rar5State, n: u32) void {
    while (st.nbits < n) {
        const b = internalFetchByte(st);
        st.acc = (st.acc << k_r5_byte_bits) | @as(u64, b);
        st.nbits += k_r5_byte_bits;
    }
}

fn internalPeek(st: *t.Ra8Rar5State, n: u32) u32 {
    internalEnsure(st, n);
    const mask: u64 = if (n >= k_r5_acc_bits) ~@as(u64, 0) else (@as(u64, 1) << @as(u6, @intCast(n))) - 1;
    const sh: u6 = @intCast(st.nbits - n);
    return @intCast((st.acc >> sh) & mask);
}

fn internalDrop(st: *t.Ra8Rar5State, n: u32) void {
    st.nbits -= n;
    st.consumed += n;
    const mask: u64 = if (st.nbits >= k_r5_acc_bits)
        ~@as(u64, 0)
    else
        (@as(u64, 1) << @as(u6, @intCast(st.nbits))) - 1;
    st.acc &= mask;
}

pub export fn priv_rar5_get(st: ?*t.Ra8Rar5State, n: u32) callconv(.c) u32 {
    const s = st orelse return 0;
    const v = internalPeek(s, n);
    internalDrop(s, n);
    return v;
}

fn internalAlign(st: *t.Ra8Rar5State) void {
    internalDrop(st, st.nbits & k_r5_low3_mask);
}

fn internalTabLimits(d: *t.Ra8Rar5Dtab, count: *const [k_r5_maxbits + 1]u32) void {
    d.len[0] = 0;
    d.pos[0] = 0;
    var upper: u32 = 0;
    var i: u32 = 1;
    while (i < k_r5_maxbits + 1) : (i += 1) {
        upper +%= count[i];
        d.len[i] = upper << @as(u5, @intCast(k_r5_bf_bits - i));
        upper <<= 1;
        d.pos[i] = d.pos[i - 1] +% count[i - 1];
    }
}

fn internalMakeTables(d: *t.Ra8Rar5Dtab, lengths: [*]const u8, size: u16) void {
    var count: [k_r5_maxbits + 1]u32 = @splat(0);
    var i: u16 = 0;
    while (i < size) : (i += 1) {
        count[lengths[i] & k_r5_nibble_mask] += 1;
    }
    count[0] = 0;
    internalTabLimits(d, &count);
    @memset(d.num[0..size], 0);
    var copypos: [k_r5_maxbits + 1]u32 = d.pos;
    i = 0;
    while (i < size) : (i += 1) {
        const bl = lengths[i] & k_r5_nibble_mask;
        if (bl != 0) {
            d.num[copypos[bl]] = i;
            copypos[bl] += 1;
        }
    }
    d.max = size;
}

pub export fn priv_rar5_decode_num(
    st: ?*t.Ra8Rar5State,
    d: ?*const t.Ra8Rar5Dtab,
) callconv(.c) u32 {
    const s = st orelse return 0;
    const tab = d orelse return 0;
    const bf = internalPeek(s, k_r5_bf_bits) & k_r5_bf_mask;
    var bits: u32 = k_r5_maxbits;
    var i: u32 = 1;
    while (i < k_r5_maxbits) : (i += 1) {
        if (bf < tab.len[i]) {
            bits = i;
            break;
        }
    }
    internalDrop(s, bits);
    const dist = (bf -% tab.len[bits - 1]) >> @as(u5, @intCast(k_r5_bf_bits - bits));
    var pos = tab.pos[bits] +% dist;
    if (pos >= tab.max) {
        pos = 0;
    }
    return tab.num[pos];
}

fn internalChecksum(flags: u32, blocksize: u64) u8 {
    var x: u32 = k_r5_hdr_chk_seed ^ flags;
    x ^= @intCast(blocksize & k_r5_byte_mask);
    x ^= @intCast((blocksize >> k_r5_byte_bits) & k_r5_byte_mask);
    x ^= @intCast((blocksize >> (k_r5_byte_bits * 2)) & k_r5_byte_mask);
    return @intCast(x & k_r5_byte_mask);
}

pub export fn priv_rar5_read_block_header(
    st: ?*t.Ra8Rar5State,
    b: ?*t.R5Block,
) callconv(.c) t.ra8_err_t {
    const s = st orelse return t.k_ra8_err_null_ptr;
    const blk = b orelse return t.k_ra8_err_null_ptr;
    internalAlign(s);
    const flags = priv_rar5_get(s, k_r5_byte_bits);
    const bytecount = ((flags >> k_r5_bf_bcount_shift) & k_r5_bf_bcount_mask) + 1;
    var bsz: u64 = 0;
    var i: u32 = 0;
    while (i < bytecount) : (i += 1) {
        bsz |= @as(u64, priv_rar5_get(s, k_r5_byte_bits)) << @as(u6, @intCast(i * k_r5_byte_bits));
    }
    const saved = priv_rar5_get(s, k_r5_byte_bits);
    if (@as(u32, internalChecksum(flags, bsz)) != saved) {
        return t.k_ra8_err_validation_failed;
    }
    blk.size = bsz;
    blk.last_bits = (flags & k_r5_bf_bitsize_mask) + 1;
    blk.tables = (flags & k_r5_bf_tables) != 0;
    blk.last = (flags & k_r5_bf_last) != 0;
    return t.k_ra8_ok;
}

pub export fn priv_rar5_fill_zeros(
    out: ?[*]u8,
    start: u32,
    count: u32,
    max: u32,
) callconv(.c) u32 {
    const dst = out orelse return start;
    var i = start;
    var c: u32 = 0;
    while (c < count and i < max) : (c += 1) {
        dst[i] = 0;
        i += 1;
    }
    return i;
}

fn internalReadBdLengths(st: *t.Ra8Rar5State, out: [*]u8) t.ra8_err_t {
    var i: u32 = 0;
    while (i < t.k_ra8_rar5_bc) {
        const len = priv_rar5_get(st, 4);
        if (len != k_r5_len_escape) {
            out[i] = @intCast(len);
            i += 1;
            continue;
        }
        const zc = priv_rar5_get(st, 4);
        if (zc == 0) {
            out[i] = @intCast(k_r5_len_escape);
            i += 1;
        } else {
            i = priv_rar5_fill_zeros(out, i, zc + k_r5_zeros_extra, t.k_ra8_rar5_bc);
        }
    }
    return t.k_ra8_ok;
}

pub export fn priv_rar5_apply_run(
    st: ?*t.Ra8Rar5State,
    tbl: ?[*]u8,
    idx: ?*u32,
    num: u32,
) callconv(.c) t.ra8_err_t {
    const s = st orelse return t.k_ra8_err_null_ptr;
    const table = tbl orelse return t.k_ra8_err_null_ptr;
    const idx_ptr = idx orelse return t.k_ra8_err_null_ptr;
    const is_long = (num == k_r5_tbl_copy_long) or (num == k_r5_tbl_zero_long);
    const is_zero = (num == k_r5_tbl_zero_short) or (num == k_r5_tbl_zero_long);
    const count = if (is_long)
        priv_rar5_get(s, k_r5_run_long_bits) + k_r5_run_long_add
    else
        priv_rar5_get(s, 3) + 3;
    if (!is_zero and idx_ptr.* == 0) {
        return t.k_ra8_err_validation_failed;
    }
    const prev: u8 = if (idx_ptr.* > 0) table[idx_ptr.* - 1] else 0;
    const fill: u8 = if (is_zero) 0 else prev;
    var i = idx_ptr.*;
    var c: u32 = 0;
    while (c < count and i < t.k_ra8_rar5_huff_total) : (c += 1) {
        table[i] = fill;
        i += 1;
    }
    idx_ptr.* = i;
    return t.k_ra8_ok;
}

fn internalReadFullTable(st: *t.Ra8Rar5State, tbl: [*]u8) t.ra8_err_t {
    var i: u32 = 0;
    while (i < t.k_ra8_rar5_huff_total) {
        const num = priv_rar5_decode_num(st, &st.bd);
        if (num < 16) {
            tbl[i] = @intCast(num);
            i += 1;
            continue;
        }
        const e = priv_rar5_apply_run(st, tbl, &i, num);
        if (e != t.k_ra8_ok) return e;
    }
    return t.k_ra8_ok;
}

pub export fn priv_rar5_read_tables(st: ?*t.Ra8Rar5State) callconv(.c) t.ra8_err_t {
    const s = st orelse return t.k_ra8_err_null_ptr;
    var bdlen: [t.k_ra8_rar5_bc]u8 = @splat(0);
    var e = internalReadBdLengths(s, &bdlen);
    if (e != t.k_ra8_ok) return e;
    internalMakeTables(&s.bd, &bdlen, t.k_ra8_rar5_bc);
    var tbl: [t.k_ra8_rar5_huff_total]u8 = @splat(0);
    e = internalReadFullTable(s, &tbl);
    if (e != t.k_ra8_ok) return e;
    internalMakeTables(&s.ld, &tbl, t.k_ra8_rar5_nc);
    internalMakeTables(&s.dd, tbl[t.k_ra8_rar5_nc..].ptr, t.k_ra8_rar5_dc);
    internalMakeTables(&s.ldd, tbl[t.k_ra8_rar5_nc + t.k_ra8_rar5_dc ..].ptr, t.k_ra8_rar5_ldc);
    internalMakeTables(
        &s.rd,
        tbl[t.k_ra8_rar5_nc + t.k_ra8_rar5_dc + t.k_ra8_rar5_ldc ..].ptr,
        t.k_ra8_rar5_rc,
    );
    s.tables_ready = true;
    return t.k_ra8_ok;
}
