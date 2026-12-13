//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI contract tests exercising `src/ra8_fmt_abi.zig` directly through the
//! six exported `ra8_fmt_*` symbols.

const std = @import("std");
const c_abi = @import("c_abi");
const abi = @import("ra8_fmt_abi");

export fn jof_work_bytes(max_w: u16, max_h: u16, tile_w: u16, tile_h: u16) u32 {
    _ = tile_w;
    if (max_w == 0 or max_h == 0) return 0;
    return @as(u32, max_w) * @as(u32, max_h) + @as(u32, tile_h);
}

export fn jof_webp_work_bytes(max_w: u16, max_h: u16, src_len: u32) u32 {
    return @as(u32, max_w) * @as(u32, max_h) * 4 + src_len;
}

export fn jof_produce(cfg: *const c_abi.JofProduceCfg, info: *c_abi.JofInfo) c_abi.Ra8Err {
    const hdr = [_]u8{ @intCast(cfg.max_width & 0xFF), @intCast(cfg.max_height & 0xFF), @intCast(cfg.tile_h & 0xFF), 3 };
    const rc = cfg.sink.?(cfg.sink_ctx, &hdr, hdr.len);
    if (rc != c_abi.k_ra8_ok) return rc;
    const rows = (@as(u16, cfg.max_height) + cfg.tile_h - 1) / cfg.tile_h;
    info.* = .{
        .width = cfg.max_width,
        .height = cfg.max_height,
        .tile_w = cfg.tile_w,
        .tile_h = cfg.tile_h,
        .tile_cols = 1,
        .tile_rows = rows,
        .bpp = 3,
        .codec = cfg.codec,
        .tile_count = rows,
        .index_off = 32,
        .total_size = 4,
    };
    return c_abi.k_ra8_ok;
}

export fn jof_stored_bound(raw: u32) u32 {
    return raw + raw / 8 + 256;
}

export fn jof_parse(pread: ?c_abi.PreadFn, ctx: ?*anyopaque, sz: u64, info: *c_abi.JofInfo) c_abi.Ra8Err {
    _ = sz;
    var header: [4]u8 = undefined;
    var got: usize = 0;
    const rc = pread.?(ctx, 0, &header, 4, &got);
    if (rc != c_abi.k_ra8_ok) return rc;
    info.tile_h = header[2];
    const rows = (@as(u16, info.height) + info.tile_h - 1) / info.tile_h;
    info.tile_rows = rows;
    info.tile_count = rows;
    return c_abi.k_ra8_ok;
}

export fn jof_read_tile(
    pread: ?c_abi.PreadFn,
    ctx: ?*anyopaque,
    info: *const c_abi.JofInfo,
    tx: u16,
    ty: u16,
    scratch: ?[*]u8,
    sc: u32,
    px: ?[*]u8,
    oc: u32,
    ow: *u16,
    oh: *u16,
) c_abi.Ra8Err {
    _ = pread;
    _ = ctx;
    _ = tx;
    _ = scratch;
    _ = sc;
    _ = oc;
    const th: u16 = @intCast(@min(@as(u32, info.tile_h), info.height - @as(u32, ty) * info.tile_h));
    const row_bytes = @as(usize, info.width) * info.bpp;
    for (0..th) |r| {
        const val: u8 = @intCast((@as(usize, ty) * info.tile_h + r + 11) & 0xFF);
        @memset(px.?[r * row_bytes ..][0..row_bytes], val);
    }
    ow.* = info.width;
    oh.* = th;
    return c_abi.k_ra8_ok;
}

export fn jof_audit(
    pread: ?c_abi.PreadFn,
    ctx: ?*anyopaque,
    sz: u64,
    ws: *c_abi.JofAuditWorkspace,
    out: *c_abi.JofAuditResult,
) c_abi.Ra8Err {
    _ = pread;
    _ = ctx;
    _ = sz;
    out.* = std.mem.zeroes(c_abi.JofAuditResult);
    out.info = .{
        .width = 4,
        .height = 2,
        .tile_w = 4,
        .tile_h = 1,
        .tile_cols = 1,
        .tile_rows = 2,
        .bpp = 1,
        .codec = 0,
        .tile_count = 2,
        .index_off = 36,
        .total_size = 68,
    };
    if (ws.records != null and ws.record_cap >= 2) {
        ws.records.?[0] = .{ .offset = 32, .length = 2, .payload = 2, .content_hash = 1, .width = 4, .height = 1, .uniform = false };
        ws.records.?[1] = .{ .offset = 34, .length = 2, .payload = 2, .content_hash = 2, .width = 4, .height = 1, .uniform = false };
    }
    return c_abi.k_ra8_ok;
}

export fn book_chunked_open(
    rd: *c_abi.BookChunked,
    fr: ?c_abi.VsourceReadFn,
    fc: ?*anyopaque,
    fl: u64,
    inf: ?c_abi.BookInflateFn,
    tbl: ?[*]u64,
    tc: u32,
    st: ?[*]u8,
    sc: u32,
) c_abi.Ra8Err {
    _ = fl;
    if (tc < 2) return c_abi.k_ra8_err_invalid_size;
    tbl.?[0] = 0;
    tbl.?[1] = 16;
    rd.* = .{
        .file_read = fr,
        .file_ctx = fc,
        .inflate_cb = inf,
        .table = tbl,
        .table_cap_entries = tc,
        .staging = st,
        .staging_cap = sc,
        .payload_off = 32,
        .inflated_total = 128,
        .chunk_bytes = 128,
        .chunk_count = 1,
    };
    return c_abi.k_ra8_ok;
}

export fn book_chunked_validate_strict(
    rd: *c_abi.BookChunked,
    c: ?[*]u8,
    cc: u32,
    s: ?[*]u8,
    sc: u32,
    hdr: *c_abi.BookHeader,
) c_abi.Ra8Err {
    _ = rd;
    _ = c;
    _ = cc;
    _ = s;
    _ = sc;
    hdr.* = std.mem.zeroes(c_abi.BookHeader);
    return c_abi.k_ra8_ok;
}

export fn ra8_imgdec_sniff(bytes: [*]const u8, count: u32, out: *u32) c_abi.Ra8Err {
    if (count >= 8 and std.mem.eql(u8, bytes[0..8], "\x89PNG\r\n\x1a\n")) {
        out.* = c_abi.k_imgdec_format_png;
        return c_abi.k_ra8_ok;
    }
    out.* = c_abi.k_imgdec_format_none;
    return c_abi.k_ra8_err_not_supported;
}

export fn ra8_webp_get_info(data: [*]const u8, size: usize, ow: *u32, oh: *u32) c_abi.Ra8Err {
    _ = data;
    _ = size;
    ow.* = 0;
    oh.* = 0;
    return c_abi.k_ra8_err_not_supported;
}

export fn tinfl_decompress_mem_to_mem(
    out_buf: ?*anyopaque,
    out_len: usize,
    src: ?*const anyopaque,
    src_len: usize,
    flags: c_int,
) usize {
    _ = out_buf;
    _ = out_len;
    _ = src;
    _ = src_len;
    _ = flags;
    return 0;
}

const png_fixture = [_]u8{
    0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A,
    0,    0,   0,   13,  'I',  'H',  'D',  'R',
    0,    0,   0,   12,  0,    0,    0,    6,
    8,    2,   0,   0,   0,    0,    0,    0,
};

fn readFixture(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) c_abi.Ra8Err {
    _ = ctx;
    if (offset >= png_fixture.len) {
        got.?.* = 0;
        return c_abi.k_ra8_ok;
    }
    const take = @min(len, png_fixture.len - @as(usize, @intCast(offset)));
    if (take > 0) @memcpy(buf.?[0..take], png_fixture[@intCast(offset)..][0..take]);
    got.?.* = take;
    return c_abi.k_ra8_ok;
}

test "C ABI exports reject null inputs across all six entry points" {
    try std.testing.expectEqual(c_abi.k_ra8_err_null_ptr, abi.ra8_fmt_jof_inspect_stream(null, false, null, null));
    try std.testing.expectEqual(c_abi.k_ra8_err_null_ptr, abi.ra8_fmt_rabook_inspect_stream(null, false, null, null));
    try std.testing.expectEqual(c_abi.k_ra8_err_null_ptr, abi.ra8_fmt_jof_convert_requirements(null, null));
    try std.testing.expectEqual(c_abi.k_ra8_err_null_ptr, abi.ra8_fmt_jof_convert_stream(null, null, null, null, null, null));
    try std.testing.expectEqual(c_abi.k_ra8_err_null_ptr, abi.ra8_fmt_jof_verify_requirements(null, null));
    try std.testing.expectEqual(c_abi.k_ra8_err_null_ptr, abi.ra8_fmt_jof_verify_stream(null, null, null, null, null, null, null, null, null));
}

test "C ABI convert and verify planners succeed end to end for PNG input" {
    const src = c_abi.Source{
        .read_at = readFixture,
        .validate = null,
        .ctx = null,
        .size = png_fixture.len,
    };
    var creq: c_abi.JofConvertRequirements = undefined;
    try std.testing.expectEqual(c_abi.k_ra8_ok, abi.ra8_fmt_jof_convert_requirements(&src, &creq));
    try std.testing.expectEqual(@as(u16, 12), creq.width);
    try std.testing.expectEqual(@as(u16, 6), creq.height);

    var vreq: c_abi.JofVerifyRequirements = undefined;
    try std.testing.expectEqual(c_abi.k_ra8_ok, abi.ra8_fmt_jof_verify_requirements(&src, &vreq));
    try std.testing.expectEqual(@as(u8, 3), vreq.bpp);
    try std.testing.expectEqual(@as(u32, 36), vreq.row_bytes);
}

comptime {
    std.debug.assert(@sizeOf(c_abi.JofConvertRequirements) == 16);
    std.debug.assert(@offsetOf(c_abi.JofVerifyRequirements, "band_height") == 6);
    std.debug.assert(@sizeOf(c_abi.JofVerifyRequirements) == 32);
    std.debug.assert(@sizeOf(c_abi.Sink) == @sizeOf(?*anyopaque) * 2);
    std.debug.assert(@sizeOf(c_abi.Transaction) == @sizeOf(?*anyopaque) * 2);
}

const MemBuf = struct {
    data: []const u8,

    fn readAt(ctx: ?*anyopaque, off: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) c_abi.Ra8Err {
        const self: *const MemBuf = @ptrCast(@alignCast(ctx.?));
        const g = got orelse return c_abi.k_ra8_err_null_ptr;
        if (off >= self.data.len) {
            g.* = 0;
            return c_abi.k_ra8_ok;
        }
        const take = @min(len, self.data.len - @as(usize, @intCast(off)));
        if (take > 0) @memcpy(buf.?[0..take], self.data[@intCast(off)..][0..take]);
        g.* = take;
        return c_abi.k_ra8_ok;
    }
};

const MemSink = struct {
    buf: [1024]u8 = @splat(0),
    len: usize = 0,

    fn write(ctx: ?*anyopaque, bytes: ?[*]const u8, len: usize) callconv(.c) c_abi.Ra8Err {
        const self: *MemSink = @ptrCast(@alignCast(ctx.?));
        if (self.len + len > self.buf.len) return c_abi.k_ra8_err_no_mem;
        if (len > 0) {
            @memcpy(self.buf[self.len..][0..len], bytes.?[0..len]);
            self.len += len;
        }
        return c_abi.k_ra8_ok;
    }
};

const MemTx = struct {
    stage: [1024]u8 = @splat(0),
    stage_len: usize = 0,
    committed_buf: [1024]u8 = @splat(0),
    committed_len: usize = 0,
    committed: bool = false,
    aborted: bool = false,

    fn append(ctx: ?*anyopaque, bytes: ?[*]const u8, len: usize) callconv(.c) c_abi.Ra8Err {
        const self: *MemTx = @ptrCast(@alignCast(ctx.?));
        if (self.stage_len + len > self.stage.len) return c_abi.k_ra8_err_no_mem;
        if (len > 0) {
            @memcpy(self.stage[self.stage_len..][0..len], bytes.?[0..len]);
            self.stage_len += len;
        }
        return c_abi.k_ra8_ok;
    }

    fn commit(ctx: ?*anyopaque) callconv(.c) c_abi.Ra8Err {
        const self: *MemTx = @ptrCast(@alignCast(ctx.?));
        @memcpy(self.committed_buf[0..self.stage_len], self.stage[0..self.stage_len]);
        self.committed_len = self.stage_len;
        self.committed = true;
        return c_abi.k_ra8_ok;
    }

    fn abort(ctx: ?*anyopaque) callconv(.c) void {
        const self: *MemTx = @ptrCast(@alignCast(ctx.?));
        self.stage_len = 0;
        self.aborted = true;
    }

    const ops: c_abi.TransactionOps = .{
        .append = append,
        .commit = commit,
        .abort = abort,
    };
};

const MemSpool = struct {
    buf: [1024]u8 = @splat(0),
    len: usize = 0,
    sealed: bool = false,

    fn readAt(ctx: ?*anyopaque, off: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) c_abi.Ra8Err {
        const self: *const MemSpool = @ptrCast(@alignCast(ctx.?));
        const g = got orelse return c_abi.k_ra8_err_null_ptr;
        if (off >= self.len) {
            g.* = 0;
            return c_abi.k_ra8_ok;
        }
        const take = @min(len, self.len - @as(usize, @intCast(off)));
        if (take > 0) @memcpy(buf.?[0..take], self.buf[@intCast(off)..][0..take]);
        g.* = take;
        return c_abi.k_ra8_ok;
    }

    fn append(ctx: ?*anyopaque, bytes: ?[*]const u8, len: usize) callconv(.c) c_abi.Ra8Err {
        const self: *MemSpool = @ptrCast(@alignCast(ctx.?));
        if (self.len + len > self.buf.len) return c_abi.k_ra8_err_no_mem;
        if (len > 0) {
            @memcpy(self.buf[self.len..][0..len], bytes.?[0..len]);
            self.len += len;
        }
        return c_abi.k_ra8_ok;
    }

    fn seal(ctx: ?*anyopaque, expected_size: u64) callconv(.c) c_abi.Ra8Err {
        const self: *MemSpool = @ptrCast(@alignCast(ctx.?));
        if (expected_size != self.len) return c_abi.k_ra8_err_invalid_size;
        self.sealed = true;
        return c_abi.k_ra8_ok;
    }
};

test "C ABI inspect_stream and rabook_inspect_stream report valid verdicts" {
    var atlas: [68]u8 = @splat(0);
    var src_ctx: MemBuf = .{ .data = &atlas };
    const src: c_abi.Source = .{ .read_at = MemBuf.readAt, .validate = null, .ctx = &src_ctx, .size = atlas.len };
    var records: [2]c_abi.JofAuditRecord = @splat(std.mem.zeroes(c_abi.JofAuditRecord));
    var tile: [16]u8 = @splat(0);
    var scratch: [16]u8 = @splat(0);
    var jws: c_abi.JofInspectWorkspace = .{
        .records = &records,
        .record_cap = records.len,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = &scratch,
        .scratch_cap = scratch.len,
    };
    var sink_ctx: MemSink = .{};
    const sink: c_abi.Sink = .{ .write = MemSink.write, .ctx = &sink_ctx };

    try std.testing.expectEqual(c_abi.k_ra8_ok, abi.ra8_fmt_jof_inspect_stream(&src, true, &jws, &sink));
    try std.testing.expect(std.mem.indexOf(u8, sink_ctx.buf[0..sink_ctx.len], "verdict: VALID") != null);

    var rbkc: [80]u8 = @splat(0);
    @memcpy(rbkc[0..4], "RBKC");
    var rsrc_ctx: MemBuf = .{ .data = &rbkc };
    const rsrc: c_abi.Source = .{ .read_at = MemBuf.readAt, .validate = null, .ctx = &rsrc_ctx, .size = rbkc.len };
    var table: [4]u64 = @splat(0);
    var comp: [32]u8 = @splat(0);
    var chunk: [32]u8 = @splat(0);
    var rscr: [32]u8 = @splat(0);
    var rws: c_abi.RabookInspectWorkspace = .{
        .table = &table,
        .table_cap = table.len,
        .compressed = &comp,
        .compressed_cap = comp.len,
        .chunk = &chunk,
        .chunk_cap = chunk.len,
        .scratch = &rscr,
        .scratch_cap = rscr.len,
    };
    sink_ctx = .{};
    try std.testing.expectEqual(c_abi.k_ra8_ok, abi.ra8_fmt_rabook_inspect_stream(&rsrc, true, &rws, &sink));
    try std.testing.expect(std.mem.indexOf(u8, sink_ctx.buf[0..sink_ctx.len], "verdict: VALID") != null);
}

test "C ABI convert_stream and verify_stream commit and report round-trip exact" {
    var creq: c_abi.JofConvertRequirements = undefined;
    const png_src: c_abi.Source = .{ .read_at = readFixture, .validate = null, .ctx = null, .size = png_fixture.len };
    try std.testing.expectEqual(c_abi.k_ra8_ok, abi.ra8_fmt_jof_convert_requirements(&png_src, &creq));

    var work: [1024]u8 = @splat(0);
    var webp_work: [1024]u8 = @splat(0);
    var cws: c_abi.JofConvertWorkspace = .{
        .work = &work,
        .work_cap = work.len,
        .webp_work = &webp_work,
        .webp_work_cap = webp_work.len,
    };
    var tx_ctx: MemTx = .{};
    var tx: c_abi.Transaction = .{ .ops = &MemTx.ops, .ctx = &tx_ctx };
    var sink_ctx: MemSink = .{};
    const sink: c_abi.Sink = .{ .write = MemSink.write, .ctx = &sink_ctx };

    try std.testing.expectEqual(c_abi.k_ra8_ok, abi.ra8_fmt_jof_convert_stream(&png_src, &creq, &cws, &tx, &sink, "out.jof"));
    try std.testing.expect(tx_ctx.committed);
    try std.testing.expect(!tx_ctx.aborted);

    var ref_ctx: MemBuf = .{ .data = &png_fixture };
    var got_ctx: MemBuf = .{ .data = &png_fixture };
    const ref_src: c_abi.Source = .{ .read_at = MemBuf.readAt, .validate = null, .ctx = &ref_ctx, .size = png_fixture.len };
    const got_src: c_abi.Source = .{ .read_at = MemBuf.readAt, .validate = null, .ctx = &got_ctx, .size = png_fixture.len };
    var vreq: c_abi.JofVerifyRequirements = undefined;
    try std.testing.expectEqual(c_abi.k_ra8_ok, abi.ra8_fmt_jof_verify_requirements(&ref_src, &vreq));

    var v_work: [1024]u8 = @splat(0);
    var v_webp: [1024]u8 = @splat(0);
    var v_tile: [1024]u8 = @splat(0);
    var v_scr: [1024]u8 = @splat(0);
    var v_row: [256]u8 = @splat(0);
    var vws: c_abi.JofVerifyWorkspace = .{
        .work = &v_work,
        .work_cap = v_work.len,
        .webp_work = &v_webp,
        .webp_work_cap = v_webp.len,
        .band_tile = &v_tile,
        .band_tile_cap = v_tile.len,
        .scratch = &v_scr,
        .scratch_cap = v_scr.len,
        .row = &v_row,
        .row_cap = v_row.len,
    };
    var sp1_ctx: MemSpool = .{};
    var sp2_ctx: MemSpool = .{};
    var sp1: c_abi.Spool = .{ .read_at = MemSpool.readAt, .append = MemSpool.append, .seal = MemSpool.seal, .ctx = &sp1_ctx };
    var sp2: c_abi.Spool = .{ .read_at = MemSpool.readAt, .append = MemSpool.append, .seal = MemSpool.seal, .ctx = &sp2_ctx };
    var dump_ctx: MemTx = .{};
    var dump: c_abi.Transaction = .{ .ops = &MemTx.ops, .ctx = &dump_ctx };
    sink_ctx = .{};

    try std.testing.expectEqual(
        c_abi.k_ra8_ok,
        abi.ra8_fmt_jof_verify_stream(&ref_src, &got_src, &vreq, &vws, &sp1, &sp2, &dump, "out.ppm", &sink),
    );
    try std.testing.expect(dump_ctx.committed);
    try std.testing.expect(std.mem.indexOf(u8, sink_ctx.buf[0..sink_ctx.len], "ROUND-TRIP EXACT") != null);
}
