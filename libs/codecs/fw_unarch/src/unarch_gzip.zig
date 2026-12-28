//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig RFC 1952 gzip member decoder over `unarch_io.ReadFn` and
//! `fw_deflate` (`Inflater` + `Crc32`), with per-pass decompression budget
//! enforcement via `fw_core.decomp`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_deflate = @import("fw_deflate");
const io = @import("unarch_io.zig");

const core_err = fw_core.err;
const err_checksum_mismatch: u16 = 0x502;

pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;
pub const ReadFn = io.ReadFn;

var gzip_inflater: fw_deflate.Inflater = .{};

const gz_sig_len: usize = 2;
const gz_str_max: u32 = 2048;
pub const gz_id1: u8 = 0x1F;
pub const gz_id2: u8 = 0x8B;
pub const gz_cm_deflate: u8 = 8;
pub const gz_flg_fhcrc: u8 = 0x02;
pub const gz_flg_fextra: u8 = 0x04;
pub const gz_flg_fname: u8 = 0x08;
pub const gz_flg_fcomment: u8 = 0x10;
const gz_flg_reserved: u8 = 0xE0;
pub const gz_hdr_fixed: usize = 10;
const gz_xlen_bytes: usize = 2;
const gz_fhcrc_bytes: usize = 2;
const gz_trailer_len: usize = 8;
const gz_in_chunk: usize = 512;
const gz_out_window: usize = 4096;

const GzSrc = struct {
    read: ReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pos: u64 = 0,
    crc: fw_deflate.Crc32 = .{},
    track_crc: bool = true,

    fn take(s: *GzSrc, dst: []u8) u16 {
        if (dst.len > s.size - s.pos) return core_err.validation_failed;
        const got = s.read(s.ctx, s.pos, dst.ptr, dst.len);
        if (got != dst.len) return core_err.validation_failed;
        if (s.track_crc) s.crc.update(dst);
        s.pos += dst.len;
        return core_err.ok;
    }
};

fn skipString(s: *GzSrc) u16 {
    var i: u32 = 0;
    while (i < gz_str_max) : (i += 1) {
        var b: [1]u8 = undefined;
        const terr = s.take(&b);
        if (terr != core_err.ok) return terr;
        if (b[0] == 0) return core_err.ok;
    }
    return core_err.validation_failed;
}

fn skipFextra(s: *GzSrc) u16 {
    var xl: [gz_xlen_bytes]u8 = undefined;
    const xerr = s.take(&xl);
    if (xerr != core_err.ok) return xerr;
    var xlen: u32 = @as(u32, xl[0]) | (@as(u32, xl[1]) << 8);
    var skip: [gz_in_chunk]u8 = undefined;
    while (xlen > 0) {
        const n: usize = @min(@as(usize, xlen), gz_in_chunk);
        const serr = s.take(skip[0..n]);
        if (serr != core_err.ok) return serr;
        xlen -= @intCast(n);
    }
    return core_err.ok;
}

fn parseHeader(s: *GzSrc) u16 {
    var fixed: [gz_hdr_fixed]u8 = undefined;
    const ferr = s.take(&fixed);
    if (ferr != core_err.ok) return ferr;
    if (fixed[0] != gz_id1 or fixed[1] != gz_id2 or fixed[2] != gz_cm_deflate) {
        return core_err.not_supported;
    }
    const flg = fixed[3];
    if ((flg & gz_flg_reserved) != 0) return core_err.not_supported;
    if ((flg & gz_flg_fextra) != 0) {
        const xerr = skipFextra(s);
        if (xerr != core_err.ok) return xerr;
    }
    if ((flg & gz_flg_fname) != 0) {
        const nerr = skipString(s);
        if (nerr != core_err.ok) return nerr;
    }
    if ((flg & gz_flg_fcomment) != 0) {
        const cerr = skipString(s);
        if (cerr != core_err.ok) return cerr;
    }
    if ((flg & gz_flg_fhcrc) != 0) {
        const want = s.crc.final() & 0xFFFF;
        var hc: [gz_fhcrc_bytes]u8 = undefined;
        const herr = s.take(&hc);
        if (herr != core_err.ok) return herr;
        const stored = @as(u32, hc[0]) | (@as(u32, hc[1]) << 8);
        if (stored != want) return err_checksum_mismatch;
    }
    s.track_crc = false;
    return core_err.ok;
}

const GzInflate = struct {
    src: *GzSrc,
    out: []u8,
    total: usize = 0,
    crc: fw_deflate.Crc32 = .{},
    budget: Budget = .{},
    win: [gz_in_chunk]u8 = undefined,
    win_len: usize = 0,
    win_ofs: usize = 0,
    done: bool = false,
};

fn inflatePass(st: *GzInflate) u16 {
    const ierr = fw_core.decomp.budgetChargeIter(&st.budget);
    if (ierr != 0) return @intCast(ierr);
    if (st.win_ofs == st.win_len) {
        const remain = st.src.size - st.src.pos;
        const want: usize = @intCast(@min(remain, gz_in_chunk));
        if (want == 0) return core_err.validation_failed;
        const rerr = st.src.take(st.win[0..want]);
        if (rerr != core_err.ok) return rerr;
        st.win_len = want;
        st.win_ofs = 0;
    }
    const space = st.out.len - st.total;
    const out_bytes: usize = @min(space, gz_out_window);
    const res = gzip_inflater.step(
        st.win[st.win_ofs..st.win_len],
        st.out[st.total .. st.total + out_bytes],
    ) catch return core_err.validation_failed;

    st.win_ofs += res.consumed;
    if (res.written != 0) {
        st.crc.update(st.out[st.total .. st.total + res.written]);
    }
    st.total += res.written;
    const oerr = fw_core.decomp.budgetChargeOutput(&st.budget, st.src.pos, res.written);
    if (oerr != 0) return @intCast(oerr);

    switch (res.status) {
        .done => {
            st.done = true;
            return core_err.ok;
        },
        .need_input => {
            if (st.win_ofs == st.win_len and st.src.pos == st.src.size) {
                return core_err.validation_failed;
            }
            return core_err.ok;
        },
        .need_output => {
            if (st.total == st.out.len) return core_err.no_mem;
            return core_err.ok;
        },
    }
}

fn verifyTrailer(st: *const GzInflate) u16 {
    const leftover: u64 = st.win_len - st.win_ofs;
    const trailer_pos = st.src.pos - leftover;
    const remain = st.src.size - trailer_pos;
    if (remain != gz_trailer_len) return core_err.validation_failed;
    var tr: [gz_trailer_len]u8 = undefined;
    const got = st.src.read(st.src.ctx, trailer_pos, &tr, gz_trailer_len);
    if (got != gz_trailer_len) return core_err.validation_failed;
    const crc_stored = std.mem.readInt(u32, tr[0..4], .little);
    const isize_stored = std.mem.readInt(u32, tr[4..8], .little);
    if (crc_stored != st.crc.final() or isize_stored != @as(u32, @truncate(st.total))) {
        return err_checksum_mismatch;
    }
    return core_err.ok;
}

pub fn magic(sig: ?[*]const u8, sig_len: usize) bool {
    const ptr = sig orelse return false;
    if (sig_len < gz_sig_len) return false;
    return ptr[0] == gz_id1 and ptr[1] == gz_id2;
}

pub fn unwrap(
    read: ?ReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: ?[*]u8,
    out_cap: usize,
    limits: ?*const Limits,
    out_len: ?*usize,
) u16 {
    const read_fn = read orelse return core_err.null_ptr;
    const out_ptr = out orelse return core_err.null_ptr;
    const out_len_ptr = out_len orelse return core_err.null_ptr;
    out_len_ptr.* = 0;
    if (size == 0 or out_cap == 0) return core_err.invalid_size;
    var src = GzSrc{ .read = read_fn, .ctx = ctx, .size = size };
    const herr = parseHeader(&src);
    if (herr != core_err.ok) return herr;
    var st = GzInflate{ .src = &src, .out = out_ptr[0..out_cap] };
    const berr = fw_core.decomp.budgetInit(&st.budget, limits);
    if (berr != 0) return @intCast(berr);
    gzip_inflater.initInPlace();
    while (!st.done) {
        const perr = inflatePass(&st);
        if (perr != core_err.ok) return perr;
    }
    const terr = verifyTrailer(&st);
    if (terr != core_err.ok) return terr;
    out_len_ptr.* = st.total;
    return core_err.ok;
}

const testing = std.testing;

// Package tests link pure-Zig `fw_deflate` so the inflate seam is exercised
// end to end, and the gzip teststub stands in for the fw_core budget seam,
// same idiom as tar.

fn le16(v: u16) [2]u8 {
    return .{ @truncate(v), @truncate(v >> 8) };
}

fn le32(v: u32) [4]u8 {
    return .{ @truncate(v), @truncate(v >> 8), @truncate(v >> 16), @truncate(v >> 24) };
}

const MemberOpts = struct {
    corrupt_fhcrc: bool = false,
    corrupt_trailer_crc: bool = false,
};

/// Assemble one whole gzip member: fixed header, the requested optional
/// fields, FHCRC over the header prefix, one final stored DEFLATE block,
/// then the CRC32+ISIZE trailer.
fn buildGzip(payload: []const u8, flg: u8, extra: []const u8, name: []const u8, comment: []const u8, opts: MemberOpts) MemberBuf {
    var mb: [1024]u8 = undefined;
    var n: usize = 0;
    mb[0] = gz_id1;
    mb[1] = gz_id2;
    mb[2] = gz_cm_deflate;
    mb[3] = flg;
    @memset(mb[4..10], 0);
    n = gz_hdr_fixed;
    if ((flg & gz_flg_fextra) != 0) {
        const xl = le16(@intCast(extra.len));
        @memcpy(mb[n..][0..2], &xl);
        n += 2;
        @memcpy(mb[n..][0..extra.len], extra);
        n += extra.len;
    }
    if ((flg & gz_flg_fname) != 0) {
        @memcpy(mb[n..][0..name.len], name);
        n += name.len;
        mb[n] = 0;
        n += 1;
    }
    if ((flg & gz_flg_fcomment) != 0) {
        @memcpy(mb[n..][0..comment.len], comment);
        n += comment.len;
        mb[n] = 0;
        n += 1;
    }
    if ((flg & gz_flg_fhcrc) != 0) {
        var crc: u32 = fw_deflate.crc32Checksum(mb[0..n][0..n]);
        if (opts.corrupt_fhcrc) {
            crc ^= 1;
        }
        const hc = le16(@truncate(crc));
        @memcpy(mb[n..][0..2], &hc);
        n += 2;
    }
    const dlen = le16(@intCast(payload.len));
    const dnlen = le16(@intCast(~@as(u16, @intCast(payload.len))));
    mb[n] = 0x01; // BFINAL=1, BTYPE=00 stored block
    @memcpy(mb[n + 1 ..][0..2], &dlen);
    @memcpy(mb[n + 3 ..][0..2], &dnlen);
    n += 5;
    @memcpy(mb[n..][0..payload.len], payload);
    n += payload.len;
    var tcrc: u32 = fw_deflate.crc32Checksum(payload[0..payload.len]);
    if (opts.corrupt_trailer_crc) {
        tcrc ^= 1;
    }
    @memcpy(mb[n..][0..4], &le32(tcrc));
    @memcpy(mb[n + 4 ..][0..4], &le32(@intCast(payload.len)));
    n += 8;
    return .{ .bytes = mb, .len = n };
}

const MemberBuf = struct {
    bytes: [1024]u8,
    len: usize,
};

const TestBuf = struct {
    data: []const u8,
    pos: u64 = 0,

    fn read(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) usize {
        const self: *TestBuf = @ptrCast(@alignCast(ctx.?));
        if (offset >= self.data.len) {
            return 0;
        }
        const n = @min(len, self.data.len - @as(usize, @intCast(offset)));
        const dst: [*]u8 = @ptrCast(buf.?);
        @memcpy(dst[0..n], self.data[@intCast(offset)..][0..n]);
        return n;
    }
};

test "gzip magic accepts and rejects" {
    const sig = [_]u8{ 0x1F, 0x8B };
    try testing.expect(magic(&sig, 2));
    try testing.expect(!magic(&sig, 1));
    const bad = [_]u8{ 0x1F, 0x8C };
    try testing.expect(!magic(&bad, 2));
    try testing.expect(!magic(null, 2));
}

test "unwrap round trips a fully flagged member" {
    const payload = "the quick brown fox jumps over the lazy dog";
    const mb = buildGzip(payload, gz_flg_fhcrc | gz_flg_fextra | gz_flg_fname | gz_flg_fcomment, "XA", "n.txt", "a comment", .{});
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [4096]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, &out_len);
    try testing.expectEqual(core_err.ok, err);
    try testing.expectEqual(payload.len, out_len);
    try testing.expectEqualSlices(u8, payload, out[0..out_len]);
}

test "unwrap rejects reserved flag bits" {
    const payload = "x";
    const mb = buildGzip(payload, 0x20, "", "", "", .{});
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, &out_len);
    try testing.expectEqual(core_err.not_supported, err);
}

test "unwrap rejects a non-DEFLATE method" {
    const payload = "x";
    var mb = buildGzip(payload, 0, "", "", "", .{});
    mb.bytes[2] = 9;
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, &out_len);
    try testing.expectEqual(core_err.not_supported, err);
}

test "unwrap rejects a corrupt FHCRC" {
    const payload = "the payload";
    const mb = buildGzip(payload, gz_flg_fhcrc, "", "", "", .{ .corrupt_fhcrc = true });
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, &out_len);
    try testing.expectEqual(err_checksum_mismatch, err);
}

test "unwrap rejects a bad trailer CRC" {
    const payload = "the payload";
    const mb = buildGzip(payload, 0, "", "", "", .{ .corrupt_trailer_crc = true });
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, &out_len);
    try testing.expectEqual(err_checksum_mismatch, err);
}

test "unwrap refuses trailing bytes after the member" {
    const payload = "the payload";
    var mb = buildGzip(payload, 0, "", "", "", .{});
    mb.bytes[mb.len] = 0;
    mb.len += 1;
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, &out_len);
    try testing.expectEqual(core_err.validation_failed, err);
}

test "unwrap rejects a truncated stream" {
    const payload = "the payload";
    const mb = buildGzip(payload, 0, "", "", "", .{});
    var buf = TestBuf{ .data = mb.bytes[0 .. mb.len - 4] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len - 4, &out, out.len, null, &out_len);
    try testing.expectEqual(core_err.validation_failed, err);
}

test "unwrap rejects an arena too small for the member" {
    const payload = "the payload";
    const mb = buildGzip(payload, 0, "", "", "", .{});
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [4]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, &out_len);
    try testing.expectEqual(core_err.no_mem, err);
}

test "unwrap rejects null and zero arguments" {
    const payload = "x";
    const mb = buildGzip(payload, 0, "", "", "", .{});
    var buf = TestBuf{ .data = mb.bytes[0..mb.len] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    try testing.expectEqual(core_err.null_ptr, unwrap(null, &buf, mb.len, &out, out.len, null, &out_len));
    try testing.expectEqual(core_err.null_ptr, unwrap(TestBuf.read, &buf, mb.len, null, out.len, null, &out_len));
    try testing.expectEqual(core_err.null_ptr, unwrap(TestBuf.read, &buf, mb.len, &out, out.len, null, null));
    try testing.expectEqual(core_err.invalid_size, unwrap(TestBuf.read, &buf, 0, &out, out.len, null, &out_len));
    try testing.expectEqual(core_err.invalid_size, unwrap(TestBuf.read, &buf, mb.len, &out, 0, null, &out_len));
    var zero_limits = Limits{};
    try testing.expectEqual(core_err.invalid_arg, unwrap(TestBuf.read, &buf, mb.len, &out, out.len, &zero_limits, &out_len));
}

test "unwrap rejects a truncated header" {
    const payload = "x";
    const mb = buildGzip(payload, 0, "", "", "", .{});
    var buf = TestBuf{ .data = mb.bytes[0..3] };
    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    const err = unwrap(TestBuf.read, &buf, 3, &out, out.len, null, &out_len);
    try testing.expectEqual(core_err.validation_failed, err);
}
