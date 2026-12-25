//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exact RFC 6716 Section 4.1 Opus entropy range decoder (and matching encoder
//! for deterministic conformance vectors). Pure freestanding zero-heap Zig.

const std = @import("std");

const ec_sym_bits: u5 = 8;
const ec_code_bits: u6 = 32;
const ec_code_top: u32 = @as(u32, 1) << 31;
const ec_code_bot: u32 = @as(u32, 1) << 23;
const ec_sym_max: u32 = 0xFF;

/// Exact RFC 6716 Section 4.1 Range Decoder supporting both arithmetic symbols
/// (from the front of the packet) and raw bits (from the back of the packet).
pub const RangeDecoder = struct {
    buf: []const u8,
    pos: usize,
    end_pos: usize,
    rng: u32,
    val: u32,
    rem: u32,
    ext: u32,
    nbits_total: i32,
    end_window: u64,
    end_bits: u7,
    error_flag: bool,

    pub fn init(data: []const u8) RangeDecoder {
        var dec = RangeDecoder{
            .buf = data,
            .pos = 0,
            .end_pos = data.len,
            .rng = 128,
            .val = 0,
            .rem = 0,
            .ext = 0,
            .nbits_total = @as(i32, ec_code_bits) + 1 - 7,
            .end_window = 0,
            .end_bits = 0,
            .error_flag = false,
        };
        dec.rem = dec.readByte();
        dec.val = 127 - (dec.rem >> 1);
        dec.normalize();
        return dec;
    }

    fn readByte(self: *RangeDecoder) u32 {
        if (self.pos < self.buf.len) {
            const b = self.buf[self.pos];
            self.pos += 1;
            return b;
        }
        return 0;
    }

    fn readByteFromEnd(self: *RangeDecoder) u32 {
        if (self.end_pos > 0) {
            self.end_pos -= 1;
            return self.buf[self.end_pos];
        }
        return 0;
    }

    fn normalize(self: *RangeDecoder) void {
        while (self.rng <= ec_code_bot) {
            self.nbits_total += ec_sym_bits;
            self.rng <<= ec_sym_bits;
            var sym: u32 = (self.rem << 7) & ec_sym_max;
            self.rem = self.readByte();
            sym |= self.rem >> 1;
            self.val = ((self.val << ec_sym_bits) +% (ec_sym_max - sym)) & (ec_code_top - 1);
        }
    }

    /// Returns total integer bits consumed (ceil) per RFC 6716 Section 4.1.5.
    pub fn tell(self: RangeDecoder) i32 {
        const l: i32 = if (self.rng == 0) 0 else @as(i32, 32) - @as(i32, @clz(self.rng));
        return self.nbits_total - l;
    }

    /// Returns total bits consumed in 1/8-bit units (BITRES = 3) per RFC 6716.
    pub fn tellFrac(self: RangeDecoder) i32 {
        const l: i32 = if (self.rng == 0) 0 else @as(i32, 32) - @as(i32, @clz(self.rng));
        var nbits: i32 = (self.nbits_total - l) << 3;
        var r: u32 = if (l >= 16) self.rng >> @intCast(l - 16) else self.rng << @intCast(16 - l);
        var i: usize = 0;
        while (i < 3) : (i += 1) {
            r = (r * r) >> 15;
            const b: u32 = r >> 16;
            nbits = (nbits << 1) | @as(i32, @intCast(b));
            r >>= @intCast(b);
        }
        return nbits;
    }

    pub fn bitsRemaining(self: RangeDecoder) i32 {
        const total_u64 = @as(u64, self.buf.len) *| 8;
        const total: i32 = @intCast(@min(total_u64, std.math.maxInt(i32)));
        return total -| self.tell();
    }

    /// Decode a cumulative frequency value in [0, ft). Must be followed by `update`.
    pub fn decode(self: *RangeDecoder, ft: u32) u32 {
        if (ft == 0) return 0;
        self.ext = self.rng / ft;
        if (self.ext == 0) {
            self.error_flag = true;
            return 0;
        }
        const s = self.val / self.ext;
        return ft - @min(s + 1, ft);
    }

    /// Power-of-two specialization of `decode(1 << bits)`.
    pub fn decodeBin(self: *RangeDecoder, bits: u5) u32 {
        self.ext = self.rng >> bits;
        if (self.ext == 0) {
            self.error_flag = true;
            return 0;
        }
        const s = self.val / self.ext;
        const ft: u32 = @as(u32, 1) << bits;
        return ft - @min(s + 1, ft);
    }

    /// Advance decoder state after `decode` or `decodeBin` using symbol range [fl, fh) of ft.
    pub fn update(self: *RangeDecoder, fl: u32, fh: u32, ft: u32) void {
        const s = self.ext *% (ft -% fh);
        if (self.val >= s) {
            self.val -= s;
        } else {
            self.val = 0;
            self.error_flag = true;
        }
        if (fl > 0) {
            self.rng = self.ext *% (fh -% fl);
        } else {
            self.rng = if (self.rng > s) self.rng - s else 1;
        }
        if (self.rng == 0) {
            self.rng = 1;
            self.error_flag = true;
        }
        self.normalize();
    }

    /// Decode a single bit where P(1) = 2^(-logp).
    pub fn decodeBitLogp(self: *RangeDecoder, logp: u5) u1 {
        const r = self.rng;
        const d = self.val;
        const s = r >> logp;
        var ret: u1 = 0;
        if (d < s) {
            ret = 1;
            self.rng = if (s > 0) s else 1;
        } else {
            self.val = d - s;
            self.rng = if (r > s) r - s else 1;
        }
        self.normalize();
        return ret;
    }

    /// Decode a symbol from an inverse CDF table (scaled by 2^ftb, terminated by 0).
    pub fn decodeIcdf(self: *RangeDecoder, icdf: []const u8, ftb: u5) u8 {
        if (icdf.len == 0) return 0;
        var s = self.rng;
        const d = self.val;
        const r = s >> ftb;
        var ret: usize = 0;
        var t = s;
        while (ret < icdf.len) : (ret += 1) {
            t = s;
            s = r * @as(u32, icdf[ret]);
            if (d >= s or icdf[ret] == 0) break;
        }
        if (d >= s) {
            self.val = d - s;
        } else {
            self.val = 0;
            self.error_flag = true;
        }
        self.rng = if (t > s) t - s else 1;
        self.normalize();
        return @intCast(@min(ret, icdf.len - 1));
    }

    /// Decode `bits` (0..31) raw bits packed LSB-first at the end of the packet.
    pub fn decodeRawBits(self: *RangeDecoder, bits: u5) u32 {
        if (bits == 0) return 0;
        while (self.end_bits < bits) {
            const b: u64 = self.readByteFromEnd();
            self.end_window |= b << @as(u6, @intCast(self.end_bits));
            self.end_bits += 8;
        }
        const mask: u64 = (@as(u64, 1) << bits) - 1;
        const ret: u32 = @intCast(self.end_window & mask);
        self.end_window >>= bits;
        self.end_bits -= bits;
        self.nbits_total +|= bits;
        return ret;
    }

    /// Decode a uniformly distributed integer in [0, ft).
    pub fn decodeUint(self: *RangeDecoder, ft_in: u32) u32 {
        if (ft_in <= 1) return 0;
        const ft_m1 = ft_in - 1;
        const ftb: u6 = 32 - @as(u6, @clz(ft_m1));
        if (ftb > 8) {
            const raw_bits: u5 = @intCast(ftb - 8);
            const ft: u32 = (ft_m1 >> raw_bits) + 1;
            const hi = self.decode(ft);
            self.update(hi, hi + 1, ft);
            const lo = self.decodeRawBits(raw_bits);
            const t = (hi << raw_bits) | lo;
            if (t >= ft_in) {
                self.error_flag = true;
                return ft_m1;
            }
            return t;
        } else {
            const t = self.decode(ft_in);
            self.update(t, t + 1, ft_in);
            return t;
        }
    }

    /// Decode a uniform value in [0, 2^bits) using raw bits for large widths or range coder.
    pub fn decodeUniformBits(self: *RangeDecoder, bits: u5) u32 {
        if (bits == 0) return 0;
        if (bits <= 8) {
            return self.decodeUint(@as(u32, 1) << bits);
        }
        return self.decodeRawBits(bits);
    }
};

/// Exact RFC 6716 Section 4.1 Range Encoder (for self-contained tests & vectors).
pub const RangeEncoder = struct {
    buf: []u8,
    pos: usize,
    end_pos: usize,
    val: u32,
    rng: u32,
    rem: i32,
    ext: u32,
    end_window: u32,
    end_bits: u6,
    error_flag: bool,

    pub fn init(out_buf: []u8) RangeEncoder {
        return .{
            .buf = out_buf,
            .pos = 0,
            .end_pos = out_buf.len,
            .val = 0,
            .rng = ec_code_top,
            .rem = -1,
            .ext = 0,
            .end_window = 0,
            .end_bits = 0,
            .error_flag = false,
        };
    }

    fn writeByte(self: *RangeEncoder, b: u8) void {
        if (self.pos < self.end_pos) {
            self.buf[self.pos] = b;
            self.pos += 1;
        } else {
            self.error_flag = true;
        }
    }

    fn writeByteAtEnd(self: *RangeEncoder, b: u8) void {
        if (self.end_pos > self.pos) {
            self.end_pos -= 1;
            self.buf[self.end_pos] = b;
        } else {
            self.error_flag = true;
        }
    }

    fn carryOut(self: *RangeEncoder, c: i32) void {
        if (c != 0xFF) {
            const carry: i32 = c >> ec_sym_bits;
            if (self.rem >= 0) {
                self.writeByte(@truncate(@as(u32, @intCast(self.rem + carry))));
            }
            while (self.ext > 0) {
                self.writeByte(@truncate(@as(u32, @bitCast(@as(i32, 0xFF + carry)))));
                self.ext -= 1;
            }
            self.rem = c & 0xFF;
        } else {
            self.ext += 1;
        }
    }

    fn normalize(self: *RangeEncoder) void {
        while (self.rng <= ec_code_bot) {
            self.carryOut(@intCast(self.val >> 23));
            self.val = (self.val << 8) & (ec_code_top - 1);
            self.rng <<= 8;
        }
    }

    pub fn encode(self: *RangeEncoder, fl: u32, fh: u32, ft: u32) void {
        const r = self.rng / ft;
        if (fl > 0) {
            self.val +%= self.rng - r * (ft - fl);
            self.rng = r * (fh - fl);
        } else {
            self.rng -= r * (ft - fh);
        }
        self.normalize();
    }

    pub fn encodeBitLogp(self: *RangeEncoder, val_bit: u1, logp: u5) void {
        var r = self.rng;
        var l = self.val;
        const s = r >> logp;
        r -= s;
        if (val_bit != 0) {
            l +%= r;
            self.rng = s;
        } else {
            self.rng = r;
        }
        self.val = l;
        self.normalize();
    }

    pub fn encodeIcdf(self: *RangeEncoder, sym: u8, icdf: []const u8, ftb: u5) void {
        const r = self.rng >> ftb;
        const fl_inv: u32 = if (sym > 0) icdf[sym - 1] else (@as(u32, 1) << ftb);
        const fh_inv: u32 = icdf[sym];
        if (sym > 0) {
            self.val +%= self.rng - r * fl_inv;
            self.rng = r * (fl_inv - fh_inv);
        } else {
            self.rng -= r * fh_inv;
        }
        self.normalize();
    }

    pub fn encodeRawBits(self: *RangeEncoder, fl: u32, bits: u5) void {
        if (bits == 0) return;
        const mask: u32 = (@as(u32, 1) << bits) - 1;
        var window = self.end_window;
        var used = self.end_bits;
        window |= (fl & mask) << @intCast(used);
        used += bits;
        while (used >= 8) {
            self.writeByteAtEnd(@truncate(window));
            window >>= 8;
            used -= 8;
        }
        self.end_window = window;
        self.end_bits = used;
    }

    pub fn encodeUint(self: *RangeEncoder, fl: u32, ft_in: u32) void {
        if (ft_in <= 1) return;
        const ft_m1 = ft_in - 1;
        const ftb: u6 = 32 - @as(u6, @clz(ft_m1));
        if (ftb > 8) {
            const raw_bits: u5 = @intCast(ftb - 8);
            const ft: u32 = (ft_m1 >> raw_bits) + 1;
            const hi = fl >> raw_bits;
            self.encode(hi, hi + 1, ft);
            self.encodeRawBits(fl, raw_bits);
        } else {
            self.encode(fl, fl + 1, ft_in);
        }
    }

    /// Finalize the encoded range stream into `self.buf[0..self.buf.len]`
    /// (compacting any unused middle bytes if `exact_size` is false).
    pub fn done(self: *RangeEncoder) []const u8 {
        // Compute minimal end code value per RFC 6716 Section 4.1.4.
        var l: u32 = ec_code_bits - @as(u32, @clz(self.rng));
        var msk: u32 = (ec_code_top - 1) >> @intCast(l);
        var end: u32 = (self.val +% msk) & ~msk;
        if ((end | msk) >= self.val +% self.rng) {
            l += 1;
            msk >>= 1;
            end = (self.val +% msk) & ~msk;
        }
        while (l > 0) {
            self.carryOut(@intCast(end >> 23));
            end = (end << 8) & (ec_code_top - 1);
            l = if (l >= 8) l - 8 else 0;
        }
        if (self.rem >= 0 or self.ext > 0) self.carryOut(0);

        // Flush remaining end_bits into final byte at end_pos.
        if (self.end_bits > 0) {
            if (self.end_pos > self.pos) {
                self.writeByteAtEnd(@truncate(self.end_window));
            } else if (self.pos > 0) {
                self.buf[self.pos - 1] |= @truncate(self.end_window);
            }
        }
        // Zero-fill any unused gap between pos and end_pos.
        if (self.pos < self.end_pos) {
            @memset(self.buf[self.pos..self.end_pos], 0);
        }
        return self.buf;
    }
};

test "Opus RangeEncoder and RangeDecoder bit-exact symmetry" {
    var buf: [64]u8 = undefined;
    var enc = RangeEncoder.init(&buf);
    const icdf = [_]u8{ 192, 128, 64, 16, 0 };

    enc.encodeBitLogp(1, 3);
    enc.encodeBitLogp(0, 1);
    enc.encodeIcdf(2, &icdf, 8);
    enc.encodeIcdf(4, &icdf, 8);
    enc.encodeUint(17, 25);
    enc.encodeUint(1337, 4096);
    enc.encodeRawBits(0b10110, 5);
    enc.encode(3, 7, 10);
    const encoded = enc.done();
    try std.testing.expect(!enc.error_flag);

    var dec = RangeDecoder.init(encoded);
    try std.testing.expectEqual(@as(u1, 1), dec.decodeBitLogp(3));
    try std.testing.expectEqual(@as(u1, 0), dec.decodeBitLogp(1));
    try std.testing.expectEqual(@as(u8, 2), dec.decodeIcdf(&icdf, 8));
    try std.testing.expectEqual(@as(u8, 4), dec.decodeIcdf(&icdf, 8));
    try std.testing.expectEqual(@as(u32, 17), dec.decodeUint(25));
    try std.testing.expectEqual(@as(u32, 1337), dec.decodeUint(4096));
    try std.testing.expectEqual(@as(u32, 0b10110), dec.decodeRawBits(5));
    const sym = dec.decode(10);
    try std.testing.expect(sym >= 3 and sym < 7);
    dec.update(3, 7, 10);
    try std.testing.expect(!dec.error_flag);
    try std.testing.expect(dec.tell() > 0);
    try std.testing.expect(dec.tellFrac() > 0);
}

test "adversarial: RangeDecoder decodeRawBits handles full u5 widths up to 31 without shift overflow" {
    const data = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x11, 0x22 };
    var dec = RangeDecoder.init(&data);
    _ = dec.decodeRawBits(31);
    _ = dec.decodeRawBits(27);
    try std.testing.expect(dec.tell() > 0);
}
