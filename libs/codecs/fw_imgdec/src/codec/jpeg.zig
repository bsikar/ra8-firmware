//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding JPEG decoder supporting Baseline DCT (`SOF0`), Extended
//! Sequential (`SOF1`), and Progressive DCT (`SOF2`) over a bounded
//! `ScratchArena`. Supports Grayscale, YCbCr, RGB, CMYK/YCCK, 1..4 H/V chroma
//! subsampling with triangle upsampling, DRI restart markers, and row streaming.

const std = @import("std");
const types = @import("types.zig");
const scratch_mod = @import("scratch.zig");
const pixel = @import("pixel.zig");
const huff = @import("jpeg_huff.zig");
const idct = @import("jpeg_idct.zig");
const scan_mod = @import("jpeg_scan.zig");

const DecodeError = types.DecodeError;
const DecodeOptions = types.DecodeOptions;
const ImageInfo = types.ImageInfo;
const PixelFormat = types.PixelFormat;
const RowSink = types.RowSink;
const ScratchArena = scratch_mod.ScratchArena;

const max_components: usize = 4;

const ColorSpace = enum(u8) {
    gray,
    ycbcr,
    rgb,
    cmyk,
    ycck,
};

const Component = struct {
    id: u8 = 0,
    h_samp: u8 = 1,
    v_samp: u8 = 1,
    qt_idx: u8 = 0,
    dc_pred: i32 = 0,
    /// Actual component sample width/height in pixels.
    comp_w: u32 = 0,
    comp_h: u32 = 0,
    /// Actual non-interleaved block grid for this component.
    blocks_x: u32 = 0,
    blocks_y: u32 = 0,
    /// Stride in blocks (padded to full MCU multiple).
    stride_x: u32 = 0,
    stride_y: u32 = 0,
    /// Progressive coefficient storage (allocated only when multi-scan / progressive).
    coeffs: [][64]i16 = &.{},
};

const ScanComp = struct {
    comp_idx: usize = 0,
    dc_tbl: u8 = 0,
    ac_tbl: u8 = 0,
};

const ScanSpec = struct {
    ns: usize = 0,
    comps: [max_components]ScanComp = @splat(.{}),
    ss: u8 = 0,
    se: u8 = 63,
    ah: u8 = 0,
    al: u8 = 0,
};

const JpegState = struct {
    width: u32 = 0,
    height: u32 = 0,
    is_progressive: bool = false,
    has_sof: bool = false,
    num_components: usize = 0,
    max_h: u8 = 1,
    max_v: u8 = 1,
    mcu_cols: u32 = 0,
    mcu_rows: u32 = 0,
    restart_interval: u16 = 0,
    has_adobe: bool = false,
    adobe_transform: u8 = 0,

    comps: [max_components]Component = @splat(.{}),
    qtables: [4][64]u16 = @splat(@splat(1)),
    qt_valid: [4]bool = @splat(false),
    dc_tables: [4]huff.HuffTable = @splat(.{}),
    ac_tables: [4]huff.HuffTable = @splat(.{}),

    fn colorSpace(self: *const JpegState) ColorSpace {
        if (self.num_components == 1) return .gray;
        if (self.num_components == 3) {
            if (self.has_adobe and self.adobe_transform == 0) return .rgb;
            if (self.comps[0].id == 'R' and self.comps[1].id == 'G' and self.comps[2].id == 'B') {
                return .rgb;
            }
            return .ycbcr;
        }
        if (self.has_adobe and self.adobe_transform == 2) return .ycck;
        return .cmyk;
    }
};

fn readU16BE(data: []const u8, off: usize) u16 {
    return (@as(u16, data[off]) << 8) | data[off + 1];
}

fn nextMarker(data: []const u8, pos: *usize) DecodeError!u8 {
    while (pos.* < data.len and data[pos.*] != 0xFF) {
        pos.* += 1;
    }
    if (pos.* >= data.len) return error.TruncatedData;
    while (pos.* < data.len and data[pos.*] == 0xFF) {
        pos.* += 1;
    }
    if (pos.* >= data.len) return error.TruncatedData;
    const m = data[pos.*];
    pos.* += 1;
    return m;
}

fn parseDqt(state: *JpegState, seg: []const u8) DecodeError!void {
    var i: usize = 0;
    while (i < seg.len) {
        const hdr = seg[i];
        i += 1;
        const pq = hdr >> 4;
        const tq = hdr & 0x0F;
        if (tq >= 4 or pq > 1) return error.CorruptData;
        const need: usize = if (pq == 0) 64 else 128;
        if (need > seg.len - i) return error.CorruptData;
        for (0..64) |k| {
            const val: u16 = if (pq == 0) seg[i + k] else readU16BE(seg, i + k * 2);
            if (val == 0) return error.CorruptData;
            state.qtables[tq][huff.zigzag[k]] = val;
        }
        state.qt_valid[tq] = true;
        i += need;
    }
}

fn parseDht(state: *JpegState, seg: []const u8) DecodeError!void {
    var i: usize = 0;
    while (i < seg.len) {
        if (i + 17 > seg.len) return error.CorruptData;
        const hdr = seg[i];
        i += 1;
        const tc = hdr >> 4;
        const th = hdr & 0x0F;
        if (tc > 1 or th >= 4) return error.CorruptData;
        const counts: *const [16]u8 = @ptrCast(seg[i .. i + 16]);
        i += 16;
        var total: usize = 0;
        for (counts) |c| total += c;
        if (total > 256 or i + total > seg.len) return error.CorruptData;
        const vals = seg[i .. i + total];
        i += total;
        if (tc == 0) {
            try state.dc_tables[th].build(counts, vals);
        } else {
            try state.ac_tables[th].build(counts, vals);
        }
    }
}

const SofComp = struct {
    id: u8 = 0,
    h_samp: u8 = 1,
    v_samp: u8 = 1,
    qt_idx: u8 = 0,
};

const SofHeader = struct {
    width: u32,
    height: u32,
    num_components: usize,
    is_progressive: bool,
    max_h: u8,
    max_v: u8,
    comps: [max_components]SofComp,
};

fn parseSofHeader(marker: u8, seg: []const u8, opts: DecodeOptions) DecodeError!SofHeader {
    if (seg.len < 6) return error.CorruptData;
    if (seg[0] != 8) return error.UnsupportedFormat;

    const height: u32 = readU16BE(seg, 1);
    const width: u32 = readU16BE(seg, 3);
    const nf: usize = seg[5];
    try types.validateDims(width, height, opts);
    if (nf != 1 and nf != 3 and nf != 4) return error.UnsupportedFormat;
    if (seg.len != 6 + nf * 3) return error.CorruptData;

    var hdr: SofHeader = .{
        .width = width,
        .height = height,
        .num_components = nf,
        .is_progressive = (marker == 0xC2),
        .max_h = 1,
        .max_v = 1,
        .comps = @splat(.{}),
    };

    var total_mcu_blocks: u32 = 0;
    for (0..nf) |c| {
        const off = 6 + c * 3;
        const id = seg[off];
        const samp = seg[off + 1];
        const qt = seg[off + 2];
        const hs = samp >> 4;
        const vs = samp & 0x0F;
        if (hs == 0 or hs > 4 or vs == 0 or vs > 4 or qt >= 4) return error.CorruptData;
        for (0..c) |prev| {
            if (hdr.comps[prev].id == id) return error.CorruptData;
        }
        hdr.comps[c] = .{ .id = id, .h_samp = hs, .v_samp = vs, .qt_idx = qt };
        if (hs > hdr.max_h) hdr.max_h = hs;
        if (vs > hdr.max_v) hdr.max_v = vs;
        total_mcu_blocks += @as(u32, hs) * @as(u32, vs);
    }
    if (total_mcu_blocks > 10) return error.CorruptData;
    return hdr;
}

fn parseSof(state: *JpegState, marker: u8, seg: []const u8, opts: DecodeOptions) DecodeError!void {
    if (state.has_sof) return error.CorruptData;
    const hdr = try parseSofHeader(marker, seg, opts);

    state.width = hdr.width;
    state.height = hdr.height;
    state.num_components = hdr.num_components;
    state.is_progressive = hdr.is_progressive;
    state.max_h = hdr.max_h;
    state.max_v = hdr.max_v;

    const mcu_w: u32 = @as(u32, state.max_h) * 8;
    const mcu_h: u32 = @as(u32, state.max_v) * 8;
    state.mcu_cols = (hdr.width + mcu_w - 1) / mcu_w;
    state.mcu_rows = (hdr.height + mcu_h - 1) / mcu_h;

    for (0..hdr.num_components) |c| {
        const sc = hdr.comps[c];
        const comp = &state.comps[c];
        comp.id = sc.id;
        comp.h_samp = sc.h_samp;
        comp.v_samp = sc.v_samp;
        comp.qt_idx = sc.qt_idx;
        const cw = (@as(u64, hdr.width) * sc.h_samp + state.max_h - 1) / state.max_h;
        const ch = (@as(u64, hdr.height) * sc.v_samp + state.max_v - 1) / state.max_v;
        comp.comp_w = @intCast(cw);
        comp.comp_h = @intCast(ch);
        comp.blocks_x = @intCast((cw + 7) / 8);
        comp.blocks_y = @intCast((ch + 7) / 8);
        comp.stride_x = state.mcu_cols * sc.h_samp;
        comp.stride_y = state.mcu_rows * sc.v_samp;
    }
    state.has_sof = true;
}

fn parseSos(state: *const JpegState, seg: []const u8) DecodeError!ScanSpec {
    if (!state.has_sof or seg.len < 4) return error.CorruptData;
    const ns: usize = seg[0];
    if (ns == 0 or ns > state.num_components or ns > max_components) return error.CorruptData;
    if (seg.len != 4 + ns * 2) return error.CorruptData;

    var spec: ScanSpec = .{ .ns = ns };
    var used_mask: u8 = 0;
    for (0..ns) |i| {
        const cs = seg[1 + i * 2];
        const tbl = seg[2 + i * 2];
        const td = tbl >> 4;
        const ta = tbl & 0x0F;
        if (td >= 4 or ta >= 4) return error.CorruptData;

        var found: ?usize = null;
        for (0..state.num_components) |c| {
            if (state.comps[c].id == cs) {
                found = c;
                break;
            }
        }
        const comp_idx = found orelse return error.CorruptData;
        const bit = @as(u8, 1) << @intCast(comp_idx);
        if ((used_mask & bit) != 0) return error.CorruptData;
        used_mask |= bit;

        spec.comps[i] = .{ .comp_idx = comp_idx, .dc_tbl = td, .ac_tbl = ta };
    }

    spec.ss = seg[1 + ns * 2];
    spec.se = seg[2 + ns * 2];
    const ahal = seg[3 + ns * 2];
    spec.ah = ahal >> 4;
    spec.al = ahal & 0x0F;

    if (spec.ss > spec.se or spec.se >= 64) return error.CorruptData;
    if (spec.ah > 13 or spec.al > 13) return error.CorruptData;

    if (state.is_progressive) {
        if (spec.ss == 0 and spec.se != 0) return error.CorruptData;
        if (spec.ss > 0 and ns != 1) return error.CorruptData;
        if (spec.ah != 0 and spec.ah != spec.al + 1) return error.CorruptData;
    } else {
        if (spec.ss != 0 or spec.se != 63 or spec.ah != 0 or spec.al != 0) {
            return error.CorruptData;
        }
    }
    return spec;
}

/// Probe JPEG geometry and progressive flag without decoding entropy data.
pub fn probe(data: []const u8) DecodeError!ImageInfo {
    if (data.len < 4 or data[0] != 0xFF or data[1] != 0xD8) {
        return error.UnsupportedFormat;
    }
    var pos: usize = 2;

    while (pos < data.len) {
        const marker = try nextMarker(data, &pos);
        if (marker == 0xD9 or marker == 0xDA) break;
        if (marker == 0x01 or (marker >= 0xD0 and marker <= 0xD8)) continue;

        if (pos + 2 > data.len) return error.TruncatedData;
        const seg_len = readU16BE(data, pos);
        if (seg_len < 2 or pos + seg_len > data.len) return error.TruncatedData;
        const seg = data[pos + 2 .. pos + seg_len];
        pos += seg_len;

        switch (marker) {
            0xC0, 0xC1, 0xC2 => {
                const hdr = try parseSofHeader(marker, seg, .{});
                return .{
                    .format = .jpeg,
                    .width = hdr.width,
                    .height = hdr.height,
                    .has_alpha = false,
                    .bit_depth = 8,
                    .components = @intCast(hdr.num_components),
                    .is_progressive_or_interlaced = hdr.is_progressive,
                };
            },
            0xC3, 0xC5...0xC7, 0xC9...0xCB, 0xCD...0xCF => return error.UnsupportedFormat,
            else => {},
        }
    }
    return error.CorruptData;
}

const RowEmitter = struct {
    planes: [max_components][]u8 = @splat(&.{}),
    strides: [max_components]usize = @splat(0),
    prev_last: [max_components][]u8 = @splat(&.{}),
    has_prev: bool = false,
    line_bufs: [max_components][]u8 = @splat(&.{}),
    row_out: []u8 = &.{},

    fn init(state: *const JpegState, scratch: *ScratchArena, fmt: PixelFormat) DecodeError!RowEmitter {
        var self: RowEmitter = .{};
        for (0..state.num_components) |c| {
            const comp = state.comps[c];
            const w: usize = @as(usize, state.mcu_cols) * @as(usize, comp.h_samp) * 8;
            const h: usize = @as(usize, comp.v_samp) * 8;
            const bytes_u64 = @as(u64, w) * @as(u64, h);
            if (bytes_u64 > std.math.maxInt(usize)) return error.OutOfScratch;
            self.planes[c] = try scratch.alloc(u8, @intCast(bytes_u64));
            self.strides[c] = w;
            self.prev_last[c] = try scratch.alloc(u8, w);
            self.line_bufs[c] = try scratch.alloc(u8, state.width);
        }
        const row_bytes = @as(usize, state.width) * fmt.bytesPerPixel();
        self.row_out = try scratch.alloc(u8, row_bytes);
        return self;
    }

    fn emitMcuRow(
        self: *RowEmitter,
        state: *const JpegState,
        mcu_y: u32,
        fmt: PixelFormat,
        sink: RowSink,
    ) DecodeError!void {
        const mcu_h: u32 = @as(u32, state.max_v) * 8;
        const base_y = mcu_y * mcu_h;
        const rows_this_mcu = @min(mcu_h, state.height - base_y);
        const cs = state.colorSpace();

        var dy: u32 = 0;
        while (dy < rows_this_mcu) : (dy += 1) {
            const y = base_y + dy;
            for (0..state.num_components) |c| {
                const comp = state.comps[c];
                const stride = self.strides[c];
                const comp_mcu_h: usize = @as(usize, comp.v_samp) * 8;
                const v2 = (comp.v_samp * 2 == state.max_v);

                if (v2) {
                    const ly: usize = dy >> 1;
                    const row_near = self.planes[c][ly * stride .. (ly + 1) * stride];
                    const row_far = if ((dy & 1) == 0)
                        (if (ly > 0)
                            self.planes[c][(ly - 1) * stride .. ly * stride]
                        else if (self.has_prev)
                            self.prev_last[c]
                        else
                            row_near)
                    else
                        (if (ly + 1 < comp_mcu_h and (mcu_y * comp_mcu_h + ly + 1) < comp.comp_h)
                            self.planes[c][(ly + 1) * stride .. (ly + 2) * stride]
                        else
                            row_near);
                    scan_mod.resampleRow(
                        row_near,
                        row_far,
                        state.width,
                        comp.comp_w,
                        comp.h_samp,
                        state.max_h,
                        true,
                        self.line_bufs[c],
                    );
                } else {
                    const sy = (dy * comp.v_samp) / state.max_v;
                    const row_near = self.planes[c][sy * stride .. (sy + 1) * stride];
                    scan_mod.resampleRow(
                        row_near,
                        row_near,
                        state.width,
                        comp.comp_w,
                        comp.h_samp,
                        state.max_h,
                        false,
                        self.line_bufs[c],
                    );
                }
            }

            switch (cs) {
                .gray => {
                    const p0 = self.line_bufs[0];
                    for (0..state.width) |x| {
                        pixel.writeGrayPixel(self.row_out, x, fmt, p0[x], 255);
                    }
                },
                .ycbcr => {
                    const p0 = self.line_bufs[0];
                    const p1 = self.line_bufs[1];
                    const p2 = self.line_bufs[2];
                    for (0..state.width) |x| {
                        const rgb = pixel.ycbcrToRgb(p0[x], p1[x], p2[x]);
                        pixel.writeRgbaPixel(self.row_out, x, fmt, rgb[0], rgb[1], rgb[2], 255);
                    }
                },
                .rgb => {
                    const p0 = self.line_bufs[0];
                    const p1 = self.line_bufs[1];
                    const p2 = self.line_bufs[2];
                    for (0..state.width) |x| {
                        pixel.writeRgbaPixel(self.row_out, x, fmt, p0[x], p1[x], p2[x], 255);
                    }
                },
                .cmyk, .ycck => {
                    const p0 = self.line_bufs[0];
                    const p1 = self.line_bufs[1];
                    const p2 = self.line_bufs[2];
                    const p3 = self.line_bufs[3];
                    for (0..state.width) |x| {
                        const cmy = if (cs == .ycck)
                            pixel.ycbcrToRgb(p0[x], p1[x], p2[x])
                        else
                            [3]u8{ p0[x], p1[x], p2[x] };
                        const k = p3[x];
                        const r: u8 = @intCast((@as(u32, cmy[0]) * k + 127) / 255);
                        const g: u8 = @intCast((@as(u32, cmy[1]) * k + 127) / 255);
                        const b: u8 = @intCast((@as(u32, cmy[2]) * k + 127) / 255);
                        pixel.writeRgbaPixel(self.row_out, x, fmt, r, g, b, 255);
                    }
                },
            }
            try sink.emit(y, self.row_out);
        }

        // Save bottom row of each component plane for next MCU row's vertical interpolation.
        for (0..state.num_components) |c| {
            const comp_mcu_h: usize = @as(usize, state.comps[c].v_samp) * 8;
            const stride = self.strides[c];
            const last_off = (comp_mcu_h - 1) * stride;
            @memcpy(self.prev_last[c], self.planes[c][last_off .. last_off + stride]);
        }
        self.has_prev = true;
    }
};

fn decodeBaselineStreaming(
    state: *JpegState,
    scan: ScanSpec,
    data: []const u8,
    entropy_start: usize,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
) DecodeError!void {
    for (0..scan.ns) |i| {
        const sc = scan.comps[i];
        const qt_idx = state.comps[sc.comp_idx].qt_idx;
        if (!state.qt_valid[qt_idx]) return error.CorruptData;
        if (!state.dc_tables[sc.dc_tbl].valid or !state.ac_tables[sc.ac_tbl].valid) {
            return error.CorruptData;
        }
    }

    var emitter = try RowEmitter.init(state, scratch, opts.pixel_format);
    var br = huff.BitReader.init(data, entropy_start);
    var mcu_todo: u32 = state.restart_interval;
    var next_rst: u3 = 0;
    var block: [64]i32 = undefined;

    for (0..state.num_components) |c| state.comps[c].dc_pred = 0;

    var mcu_y: u32 = 0;
    while (mcu_y < state.mcu_rows) : (mcu_y += 1) {
        var mcu_x: u32 = 0;
        while (mcu_x < state.mcu_cols) : (mcu_x += 1) {
            for (0..scan.ns) |si| {
                const sc = scan.comps[si];
                const comp = &state.comps[sc.comp_idx];
                const dc_tbl = &state.dc_tables[sc.dc_tbl];
                const ac_tbl = &state.ac_tables[sc.ac_tbl];
                const qt = &state.qtables[comp.qt_idx];
                const stride = emitter.strides[sc.comp_idx];

                var bv: u32 = 0;
                while (bv < comp.v_samp) : (bv += 1) {
                    var bh: u32 = 0;
                    while (bh < comp.h_samp) : (bh += 1) {
                        try scan_mod.decodeBaselineBlock(&br, dc_tbl, ac_tbl, &comp.dc_pred, qt, &block);
                        const dst_x = (@as(usize, mcu_x) * comp.h_samp + bh) * 8;
                        const dst_y = @as(usize, bv) * 8;
                        idct.idct8x8(&block, emitter.planes[sc.comp_idx], dst_y * stride + dst_x, stride);
                    }
                }
            }

            if (state.restart_interval > 0) {
                mcu_todo -= 1;
                const is_last = (mcu_y == state.mcu_rows - 1 and mcu_x == state.mcu_cols - 1);
                if (mcu_todo == 0 and !is_last) {
                    try br.consumeRestart(next_rst);
                    next_rst +%= 1;
                    mcu_todo = state.restart_interval;
                    for (0..state.num_components) |c| state.comps[c].dc_pred = 0;
                }
            }
        }
        try emitter.emitMcuRow(state, mcu_y, opts.pixel_format, sink);
    }
}

fn decodeBufferedScan(
    state: *JpegState,
    scan: ScanSpec,
    data: []const u8,
    entropy_start: usize,
) DecodeError!usize {
    var br = huff.BitReader.init(data, entropy_start);
    for (0..state.num_components) |c| state.comps[c].dc_pred = 0;
    var eobrun: u32 = 0;
    var mcu_todo: u32 = state.restart_interval;
    var next_rst: u3 = 0;

    if (scan.ns == 1) {
        const sc = scan.comps[0];
        const comp = &state.comps[sc.comp_idx];
        const dc_tbl = &state.dc_tables[sc.dc_tbl];
        const ac_tbl = &state.ac_tables[sc.ac_tbl];

        var by: u32 = 0;
        while (by < comp.blocks_y) : (by += 1) {
            var bx: u32 = 0;
            while (bx < comp.blocks_x) : (bx += 1) {
                const blk = &comp.coeffs[@as(usize, by) * comp.stride_x + bx];
                if (!state.is_progressive) {
                    try scan_mod.decodeBaselineBlockRaw(&br, dc_tbl, ac_tbl, &comp.dc_pred, blk);
                } else if (scan.ss == 0) {
                    if (scan.ah == 0) {
                        try scan_mod.decodeProgDcFirst(&br, dc_tbl, &comp.dc_pred, scan.al, blk);
                    } else {
                        try scan_mod.decodeProgDcRefine(&br, scan.al, blk);
                    }
                } else {
                    if (scan.ah == 0) {
                        try scan_mod.decodeProgAcFirst(&br, ac_tbl, scan.ss, scan.se, scan.al, &eobrun, blk);
                    } else {
                        try scan_mod.decodeProgAcRefine(&br, ac_tbl, scan.ss, scan.se, scan.al, &eobrun, blk);
                    }
                }

                if (state.restart_interval > 0) {
                    mcu_todo -= 1;
                    const is_last = (by == comp.blocks_y - 1 and bx == comp.blocks_x - 1);
                    if (mcu_todo == 0 and !is_last) {
                        try br.consumeRestart(next_rst);
                        next_rst +%= 1;
                        mcu_todo = state.restart_interval;
                        comp.dc_pred = 0;
                        eobrun = 0;
                    }
                }
            }
        }
    } else {
        var mcu_y: u32 = 0;
        while (mcu_y < state.mcu_rows) : (mcu_y += 1) {
            var mcu_x: u32 = 0;
            while (mcu_x < state.mcu_cols) : (mcu_x += 1) {
                for (0..scan.ns) |si| {
                    const sc = scan.comps[si];
                    const comp = &state.comps[sc.comp_idx];
                    const dc_tbl = &state.dc_tables[sc.dc_tbl];
                    const ac_tbl = &state.ac_tables[sc.ac_tbl];

                    var bv: u32 = 0;
                    while (bv < comp.v_samp) : (bv += 1) {
                        var bh: u32 = 0;
                        while (bh < comp.h_samp) : (bh += 1) {
                            const bx = mcu_x * comp.h_samp + bh;
                            const by = mcu_y * comp.v_samp + bv;
                            const blk = &comp.coeffs[@as(usize, by) * comp.stride_x + bx];
                            if (!state.is_progressive) {
                                try scan_mod.decodeBaselineBlockRaw(&br, dc_tbl, ac_tbl, &comp.dc_pred, blk);
                            } else if (scan.ah == 0) {
                                try scan_mod.decodeProgDcFirst(&br, dc_tbl, &comp.dc_pred, scan.al, blk);
                            } else {
                                try scan_mod.decodeProgDcRefine(&br, scan.al, blk);
                            }
                        }
                    }
                }

                if (state.restart_interval > 0) {
                    mcu_todo -= 1;
                    const is_last = (mcu_y == state.mcu_rows - 1 and mcu_x == state.mcu_cols - 1);
                    if (mcu_todo == 0 and !is_last) {
                        try br.consumeRestart(next_rst);
                        next_rst +%= 1;
                        mcu_todo = state.restart_interval;
                        for (0..state.num_components) |c| state.comps[c].dc_pred = 0;
                        eobrun = 0;
                    }
                }
            }
        }
    }

    return br.finishScan();
}

fn finishBufferedDecode(
    state: *const JpegState,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
) DecodeError!void {
    for (0..state.num_components) |c| {
        if (!state.qt_valid[state.comps[c].qt_idx]) return error.CorruptData;
    }

    var emitter = try RowEmitter.init(state, scratch, opts.pixel_format);
    var dequant: [64]i32 = undefined;
    var mcu_y: u32 = 0;
    while (mcu_y < state.mcu_rows) : (mcu_y += 1) {
        var mcu_x: u32 = 0;
        while (mcu_x < state.mcu_cols) : (mcu_x += 1) {
            for (0..state.num_components) |c| {
                const comp = &state.comps[c];
                const qt = &state.qtables[comp.qt_idx];
                const stride = emitter.strides[c];

                var bv: u32 = 0;
                while (bv < comp.v_samp) : (bv += 1) {
                    var bh: u32 = 0;
                    while (bh < comp.h_samp) : (bh += 1) {
                        const bx = mcu_x * comp.h_samp + bh;
                        const by = mcu_y * comp.v_samp + bv;
                        const src_blk = &comp.coeffs[@as(usize, by) * comp.stride_x + bx];
                        for (0..64) |k| {
                            dequant[k] = @as(i32, src_blk[k]) * @as(i32, qt[k]);
                        }
                        const dst_x = (@as(usize, mcu_x) * comp.h_samp + bh) * 8;
                        const dst_y = @as(usize, bv) * 8;
                        idct.idct8x8(&dequant, emitter.planes[c], dst_y * stride + dst_x, stride);
                    }
                }
            }
        }
        try emitter.emitMcuRow(state, mcu_y, opts.pixel_format, sink);
    }
}

/// Decode a baseline or progressive JPEG image and stream rows through `sink`.
pub fn decodeRows(
    data: []const u8,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
) DecodeError!ImageInfo {
    if (data.len < 4 or data[0] != 0xFF or data[1] != 0xD8) {
        return error.UnsupportedFormat;
    }

    const m = scratch.mark();
    defer scratch.rewind(m);

    const state = try scratch.createZeroed(JpegState);
    var pos: usize = 2;
    var coeffs_allocated = false;
    var scan_count: u32 = 0;

    while (pos < data.len) {
        const marker = nextMarker(data, &pos) catch |err| {
            if (scan_count > 0 and coeffs_allocated) break;
            return err;
        };

        if (marker == 0xD9) break;
        if (marker == 0x01 or (marker >= 0xD0 and marker <= 0xD8)) continue;

        if (pos + 2 > data.len) return error.TruncatedData;
        const seg_len = readU16BE(data, pos);
        if (seg_len < 2 or pos + seg_len > data.len) return error.TruncatedData;
        const seg = data[pos + 2 .. pos + seg_len];
        pos += seg_len;

        switch (marker) {
            0xDB => try parseDqt(state, seg),
            0xC4 => try parseDht(state, seg),
            0xDD => {
                if (seg.len != 2) return error.CorruptData;
                state.restart_interval = readU16BE(seg, 0);
            },
            0xEE => {
                if (seg.len >= 12 and std.mem.eql(u8, seg[0..5], "Adobe")) {
                    state.has_adobe = true;
                    state.adobe_transform = seg[11];
                }
            },
            0xC0, 0xC1, 0xC2 => try parseSof(state, marker, seg, opts),
            0xC3, 0xC5...0xC7, 0xC9...0xCB, 0xCD...0xCF => return error.UnsupportedFormat,
            0xDA => {
                const scan = try parseSos(state, seg);
                scan_count += 1;

                if (!state.is_progressive and scan.ns == state.num_components and !coeffs_allocated) {
                    try decodeBaselineStreaming(state, scan, data, pos, scratch, opts, sink);
                    return .{
                        .format = .jpeg,
                        .width = state.width,
                        .height = state.height,
                        .has_alpha = false,
                        .bit_depth = 8,
                        .components = @intCast(state.num_components),
                        .is_progressive_or_interlaced = false,
                    };
                }

                if (!coeffs_allocated) {
                    for (0..state.num_components) |c| {
                        const comp = &state.comps[c];
                        const count_u64 = @as(u64, comp.stride_x) * @as(u64, comp.stride_y);
                        if (count_u64 > std.math.maxInt(usize)) return error.OutOfScratch;
                        comp.coeffs = try scratch.allocZeroed([64]i16, @intCast(count_u64));
                    }
                    coeffs_allocated = true;
                }

                pos = try decodeBufferedScan(state, scan, data, pos);
            },
            else => {},
        }
    }

    if (!state.has_sof or scan_count == 0 or !coeffs_allocated) {
        return error.CorruptData;
    }

    try finishBufferedDecode(state, scratch, opts, sink);
    return .{
        .format = .jpeg,
        .width = state.width,
        .height = state.height,
        .has_alpha = false,
        .bit_depth = 8,
        .components = @intCast(state.num_components),
        .is_progressive_or_interlaced = state.is_progressive,
    };
}
