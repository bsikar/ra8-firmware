// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared test fixture: a spec-conformant RAR5 "method 50" writer.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_rar5_enc_fill_poison: u8 = 0xAA;

        pub const k_rar5_enc_fixture_bw_put_12: u8 = 12;
        pub const k_rar5_enc_fixture_bw_put_15: u8 = 15;
        pub const k_rar5_enc_fixture_bw_put_5: u8 = 5;
        pub const k_rar5_enc_fixture_bw_put_9: u8 = 9;
        pub const k_rar5_enc_fixture_bw_put_ff: u8 = 0xFF;
        pub const k_rar5_enc_fixture_exp_copy_33: u8 = 33;
        pub const k_rar5_enc_fixture_exp_copy_65: u8 = 65;
        pub const k_rar5_enc_fixture_i_10: u8 = 10;
        pub const k_rar5_enc_fixture_i_20: u8 = 20;
        pub const k_rar5_enc_fixture_i_34: u8 = 34;
        pub const k_rar5_enc_fixture_i_44: u8 = 44;
        pub const k_rar5_enc_fixture_i_64: u8 = 64;
        pub const k_rar5_enc_fixture_sentinel_5a: u8 = 0x5A;
        pub const k_rar5_enc_fixture_msb_bit: u8 = 7;

        pub const k_rar5_enc_fixture_bw_put_256: u16 = 256;
        pub const k_rar5_enc_fixture_bw_put_258: u16 = 258;
        pub const k_rar5_enc_fixture_bw_put_262: u16 = 262;
        pub const k_rar5_enc_fixture_bw_put_270: u16 = 270;
        pub const k_rar5_enc_fixture_exp_copy_257: u16 = 257;
        pub const k_rar5_enc_fixture_i_272: u16 = 272;

        pub const k_pk_cap: usize = 8192;
        pub const k_out_cap: usize = 8192;
        pub const k_arc_cap: usize = 65536;

        pub var s_state: C.ra8_rar5_state_t = .{};

        pub const buf_src_t = extern struct {
            data: [*c]const u8 = null,
            len: usize = 0,
        };

        pub fn buf_read(ctx: ?*anyopaque, off: u64, dst: ?*anyopaque, len: usize) callconv(.c) usize {
            const s: *const buf_src_t = @ptrCast(@alignCast(ctx orelse return 0));
            if (off >= @as(u64, s.len)) return 0;
            const avail: u64 = @as(u64, s.len) - off;
            const n: usize = if (len > @as(usize, @intCast(avail))) @intCast(avail) else len;
            const base: [*]const u8 = @ptrCast(s.data orelse return 0);
            const src_ptr = base + @as(usize, @intCast(off));
            const dst_ptr: [*]u8 = @ptrCast(dst orelse return 0);
            @memcpy(dst_ptr[0..n], src_ptr[0..n]);
            return n;
        }

        pub const bitw_t = extern struct {
            buf: [*c]u8 = null,
            cap: usize = 0,
            byte: usize = 0,
            bitpos: u32 = 0,
        };

        pub fn bw_put(w: *bitw_t, v: u32, n: u32) void {
            if (w.buf == null) return;
            const dst = w.buf;
            var i: u32 = n;
            while (i > 0) : (i -= 1) {
                const bit: u32 = (v >> @intCast(i - 1)) & 1;
                if (w.byte < w.cap and bit != 0) {
                    dst[w.byte] |= @as(u8, 1) << @intCast(k_rar5_enc_fixture_msb_bit - w.bitpos);
                }
                w.bitpos += 1;
                if (w.bitpos == 8) {
                    w.bitpos = 0;
                    w.byte += 1;
                }
            }
        }

        pub fn bw_bytes(w: *const bitw_t) usize {
            return if (w.bitpos == 0) w.byte else w.byte + 1;
        }

        pub fn bw_lastbits(w: *const bitw_t) u32 {
            return if (w.bitpos == 0) 8 else w.bitpos;
        }

        pub fn enc_table_body(w: *bitw_t) void {
            var i: u32 = 0;
            while (i < k_rar5_enc_fixture_i_272) : (i += 1) {
                bw_put(w, k_rar5_enc_fixture_bw_put_9, k_rar5_enc_fixture_bw_put_5);
            }
            i = 0;
            while (i < k_rar5_enc_fixture_i_34) : (i += 1) {
                bw_put(w, 0, k_rar5_enc_fixture_bw_put_5);
            }
            i = 0;
            while (i < k_rar5_enc_fixture_i_64) : (i += 1) {
                bw_put(w, 6, k_rar5_enc_fixture_bw_put_5);
            }
            i = 0;
            while (i < 16) : (i += 1) {
                bw_put(w, 4, k_rar5_enc_fixture_bw_put_5);
            }
            i = 0;
            while (i < k_rar5_enc_fixture_i_44) : (i += 1) {
                bw_put(w, 6, k_rar5_enc_fixture_bw_put_5);
            }
        }

        pub fn enc_tables(w: *bitw_t) void {
            var i: u32 = 0;
            while (i < k_rar5_enc_fixture_i_20) : (i += 1) {
                bw_put(w, k_rar5_enc_fixture_bw_put_5, 4);
            }
            enc_table_body(w);
        }

        pub fn enc_tables_bdzero(w: *bitw_t) void {
            var i: u32 = 0;
            while (i < k_rar5_enc_fixture_i_10) : (i += 1) {
                bw_put(w, k_rar5_enc_fixture_bw_put_5, 4);
            }
            bw_put(w, k_rar5_enc_fixture_bw_put_15, 4);
            bw_put(w, 3, 4);
            i = 0;
            while (i < k_rar5_enc_fixture_bw_put_5) : (i += 1) {
                bw_put(w, k_rar5_enc_fixture_bw_put_5, 4);
            }
            enc_table_body(w);
        }

        pub fn enc_lit(w: *bitw_t, exp: [*c]u8, elen: *usize, b: u8) void {
            bw_put(w, b, k_rar5_enc_fixture_bw_put_9);
            exp[elen.*] = b;
            elen.* += 1;
        }

        pub fn exp_copy(exp: [*c]u8, elen: *usize, len: u32, dist: u32) void {
            var k: u32 = 0;
            while (k < len) : (k += 1) {
                exp[elen.*] = exp[elen.* - dist];
                elen.* += 1;
            }
        }

        pub fn enc_match(w: *bitw_t, exp: [*c]u8, elen: *usize, lenslot: u32, distslot: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_262 + lenslot, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, distslot, 6);
            exp_copy(exp, elen, 2 + lenslot, 1 + distslot);
        }

        pub fn enc_match_lenx(w: *bitw_t, exp: [*c]u8, elen: *usize, len_extra: u32, distslot: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_270, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, len_extra, 1);
            bw_put(w, distslot, 6);
            exp_copy(exp, elen, k_rar5_enc_fixture_i_10 + len_extra, 1 + distslot);
        }

        pub fn enc_match_distx(w: *bitw_t, exp: [*c]u8, elen: *usize, lenslot: u32, dist_extra: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_262 + lenslot, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, 4, 6);
            bw_put(w, dist_extra, 1);
            exp_copy(exp, elen, 2 + lenslot, k_rar5_enc_fixture_bw_put_5 + dist_extra);
        }

        pub fn enc_match_lowdist(w: *bitw_t, exp: [*c]u8, elen: *usize, lenslot: u32, lowdist: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_262 + lenslot, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, k_rar5_enc_fixture_i_10, 6);
            bw_put(w, lowdist, 4);
            exp_copy(exp, elen, 2 + lenslot, k_rar5_enc_fixture_exp_copy_33 + lowdist);
        }

        pub fn enc_match_hilow(w: *bitw_t, exp: [*c]u8, elen: *usize, lenslot: u32, hi: u32, lowdist: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_262 + lenslot, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, k_rar5_enc_fixture_bw_put_12, 6);
            bw_put(w, hi, 1);
            bw_put(w, lowdist, 4);
            exp_copy(exp, elen, 2 + lenslot, k_rar5_enc_fixture_exp_copy_65 + (hi << 4) + lowdist);
        }

        pub fn enc_match_big(w: *bitw_t, exp: [*c]u8, elen: *usize, lenslot: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_262 + lenslot, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, 16, 6);
            bw_put(w, 0, 3);
            bw_put(w, 0, 4);
            exp_copy(exp, elen, 2 + lenslot + 1, k_rar5_enc_fixture_exp_copy_257);
        }

        pub fn enc_repdist(w: *bitw_t, exp: [*c]u8, elen: *usize, rd_lenslot: u32, dist: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_258, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, rd_lenslot, 6);
            exp_copy(exp, elen, 2 + rd_lenslot, dist);
        }

        pub fn enc_replast(w: *bitw_t, exp: [*c]u8, elen: *usize, len: u32, dist: u32) void {
            bw_put(w, k_rar5_enc_fixture_exp_copy_257, k_rar5_enc_fixture_bw_put_9);
            exp_copy(exp, elen, len, dist);
        }

        pub fn enc_filter(w: *bitw_t, ftype: u32, rel: u32, len: u32, chan: u32) void {
            bw_put(w, k_rar5_enc_fixture_bw_put_256, k_rar5_enc_fixture_bw_put_9);
            bw_put(w, 0, 2);
            bw_put(w, rel & k_rar5_enc_fixture_bw_put_ff, 8);
            bw_put(w, 0, 2);
            bw_put(w, len & k_rar5_enc_fixture_bw_put_ff, 8);
            bw_put(w, ftype, 3);
            if (ftype == 0) {
                bw_put(w, chan - 1, k_rar5_enc_fixture_bw_put_5);
            }
        }

        pub fn enc_finish(body: *const bitw_t, pk: [*c]u8) usize {
            const bsz: usize = bw_bytes(body);
            const bits: u32 = bw_lastbits(body);
            const bcnt: u32 = if (bsz < 256) 1 else 2;
            const flags: u8 = @intCast(0xC0 | ((bcnt - 1) << 3) | (bits - 1));
            var p: usize = 0;
            pk[p] = flags;
            p += 1;
            pk[p] = @intCast(bsz & k_rar5_enc_fixture_bw_put_ff);
            p += 1;
            if (bcnt == 2) {
                pk[p] = @intCast((bsz >> 8) & k_rar5_enc_fixture_bw_put_ff);
                p += 1;
            }
            var chk: u8 = k_rar5_enc_fixture_sentinel_5a ^ flags ^ @as(u8, @intCast(bsz & k_rar5_enc_fixture_bw_put_ff));
            if (bcnt == 2) {
                chk ^= @as(u8, @intCast((bsz >> 8) & k_rar5_enc_fixture_bw_put_ff));
            }
            pk[p] = chk;
            p += 1;
            @memcpy(pk[p..][0..bsz], body.buf[0..bsz]);
            return p + bsz;
        }

        var s_bodybuf: [k_pk_cap]u8 = @splat(0);
        var s_out: [k_out_cap]u8 = @splat(0);

        pub fn enc_all_literal(src: [*c]const u8, srclen: usize, pk: [*c]u8, pkcap: usize) usize {
            _ = pkcap;
            @memset(&s_bodybuf, 0);
            var body: bitw_t = .{ .buf = &s_bodybuf[0], .cap = s_bodybuf.len };
            enc_tables(&body);
            var i: usize = 0;
            while (i < srclen) : (i += 1) {
                bw_put(&body, src[i], k_rar5_enc_fixture_bw_put_9);
            }
            return enc_finish(&body, pk);
        }

        pub fn decode_and_check(pk: [*c]const u8, pklen: usize, exp: [*c]const u8, explen: usize) !void {
            var src: buf_src_t = .{ .data = pk, .len = pklen };
            var rar: C.ra8_rar_t = .{
                .read = buf_read,
                .ctx = &src,
                .size = @intCast(pklen),
                .first_off = 0,
                .version = C.k_ra8_rar_ver_5,
            };
            @memset(&s_out, k_rar5_enc_fill_poison);
            var got: usize = 0;
            const e = C.ra8_rar5_decompress(&rar, 0, @intCast(pklen), &s_out[0], s_out.len, @intCast(explen), &s_state, &got);
            try std.testing.expectEqual(C.k_ra8_ok, e);
            try std.testing.expectEqual(explen, got);
            try std.testing.expectEqualSlices(u8, exp[0..explen], s_out[0..explen]);
        }

        pub fn decode_status(pk: [*c]const u8, pklen: usize, unp: u64) C.ra8_err_t {
            var src: buf_src_t = .{ .data = pk, .len = pklen };
            var rar: C.ra8_rar_t = .{
                .read = buf_read,
                .ctx = &src,
                .size = @intCast(pklen),
                .first_off = 0,
                .version = C.k_ra8_rar_ver_5,
            };
            var got: usize = 0;
            return C.ra8_rar5_decompress(&rar, 0, @intCast(pklen), &s_out[0], s_out.len, unp, &s_state, &got);
        }
    };
}
