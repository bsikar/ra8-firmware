//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module entry point for `fw_jpeg`: baseline JPEG encoder,
//! whole-frame and striped decoder, and `fw_imgdec` adapter.

const std = @import("std");
const imgdec = @import("fw_imgdec");
pub const dec = @import("jpeg_decode.zig");
pub const enc = @import("jpeg_encode.zig");
pub const imgdec_adapter = @import("jpeg_imgdec.zig");

pub const Error = dec.Error;
pub const Dimensions = dec.Dimensions;
pub const BitReader = dec.BitReader;
pub const Htab = dec.Table;
pub const PullFn = dec.PullFn;
pub const GeomFn = dec.GeomFn;
pub const RowsFn = dec.RowsFn;

pub const decodeSlice = dec.decodeSlice;
pub const probeDimensions = dec.probeDimensions;
pub const decodeCode = dec.decodeCode;
pub const decodeStripesCode = dec.decodeStripesCode;
pub const getDimensionsCode = dec.getDimensionsCode;
pub const encodeCode = enc.encodeCode;
pub const bindImgdec = imgdec_adapter.bind;
pub const brGetBits = dec.brGetBits;
pub const htabBuild = dec.htabBuild;
pub const htabDecode = dec.htabDecode;

pub fn decode(jpeg: []const u8, out: []u8, out_w: *u16, out_h: *u16) u16 {
    if (jpeg.len > std.math.maxInt(u32) or out.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return dec.decodeCode(jpeg.ptr, @intCast(jpeg.len), out.ptr, @intCast(out.len), out_w, out_h);
}

pub fn decodeStripes(
    pull: PullFn,
    pull_ctx: ?*anyopaque,
    window: []u8,
    on_geom: GeomFn,
    on_rows: RowsFn,
    cb_ctx: ?*anyopaque,
) u16 {
    if (window.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return dec.decodeStripesCode(pull, pull_ctx, window.ptr, @intCast(window.len), on_geom, on_rows, cb_ctx);
}

pub fn getDimensions(jpeg: []const u8, out_w: *u16, out_h: *u16) u16 {
    if (jpeg.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return dec.getDimensionsCode(jpeg.ptr, @intCast(jpeg.len), out_w, out_h);
}

pub fn encode(rgb: []const u8, width: u16, height: u16, quality: u8, out: []u8, out_len: *u32) u16 {
    if (out.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return enc.encodeCode(rgb.ptr, width, height, quality, out.ptr, @intCast(out.len), out_len);
}

pub fn imgdecBind(out: *imgdec.Handle) u16 {
    return imgdec_adapter.bind(out);
}

pub const abi = struct {
    pub fn swEncode(rgb_buf: ?[*]const u8, width: u16, height: u16, quality: u8, out_buf: ?[*]u8, out_buf_len: u32, out_len: ?*u32) u16 {
        return enc.encodeCode(rgb_buf, width, height, quality, out_buf, out_buf_len, out_len);
    }
    pub const swDecodeStripes = dec.decodeStripesCode;
    pub const swGetDimensions = dec.getDimensionsCode;
    pub fn imgdecBind(out: anytype) u16 {
        return imgdec_adapter.bind(@ptrCast(out));
    }
};

test {
    _ = dec;
    _ = enc;
    _ = imgdec_adapter;
}

const testing = std.testing;
const spec = @import("spec");
const quant = @import("quant");
const huffman = @import("huffman");
const entropy = @import("entropy");
const sink_mod = @import("sink");
const dct = @import("dct");
const bitreader = @import("bitreader");
const dec_ctx = @import("dec_ctx");
const dims = @import("dims");
const whole = @import("whole");
const huffdec = @import("huffdec");
const idct = @import("idct");
const ycc = @import("ycc");

// ---- Inlined from tests/encode.zig ----

test "zigzag is a permutation of the 64 raster indices" {
    var seen: [spec.Block.size]bool = @splat(false);
    for (spec.zigzag) |index| {
        try testing.expect(index < spec.Block.size);
        try testing.expect(!seen[index]);
        seen[index] = true;
    }
    try testing.expectEqual(@as(u8, 0), spec.zigzag[0]);
}

test "quality curve pivots at 50 and reaches zero at 100" {
    try testing.expectEqual(@as(u16, 5000), quant.qualityScale(1));
    try testing.expectEqual(@as(u16, 200), quant.qualityScale(25));
    try testing.expectEqual(@as(u16, 100), quant.qualityScale(50));
    try testing.expectEqual(@as(u16, 50), quant.qualityScale(75));
    try testing.expectEqual(@as(u16, 20), quant.qualityScale(90));
    try testing.expectEqual(@as(u16, 0), quant.qualityScale(100));
}

test "scaled tables stay inside the legal DQT range" {
    var table: [spec.Block.size]u8 = undefined;

    quant.scaleTable(&quant.base_luma, &table, quant.qualityScale(100));
    for (table) |entry| try testing.expectEqual(@as(u8, 1), entry);

    quant.scaleTable(&quant.base_luma, &table, quant.qualityScale(1));
    for (table) |entry| try testing.expectEqual(@as(u8, 255), entry);

    quant.scaleTable(&quant.base_luma, &table, quant.qualityScale(50));
    try testing.expectEqualSlices(u8, &quant.base_luma, &table);
}

test "quantisation rounds half away from zero, symmetrically" {
    try testing.expectEqual(@as(i32, 0), quant.apply(4, 10));
    try testing.expectEqual(@as(i32, 1), quant.apply(5, 10));
    try testing.expectEqual(@as(i32, 0), quant.apply(-4, 10));
    try testing.expectEqual(@as(i32, -1), quant.apply(-5, 10));
    try testing.expectEqual(@as(i32, 3), quant.apply(25, 8));
    try testing.expectEqual(@as(i32, -3), quant.apply(-25, 8));
}

test "a zero divisor is treated as one rather than dividing by zero" {
    try testing.expectEqual(@as(i32, 77), quant.apply(77, 0));
    try testing.expectEqual(@as(i32, -77), quant.apply(-77, 0));
}

test "magnitude category is the bit length of the absolute value" {
    try testing.expectEqual(@as(u8, 0), entropy.magnitudeBits(0));
    try testing.expectEqual(@as(u8, 1), entropy.magnitudeBits(1));
    try testing.expectEqual(@as(u8, 1), entropy.magnitudeBits(-1));
    try testing.expectEqual(@as(u8, 2), entropy.magnitudeBits(2));
    try testing.expectEqual(@as(u8, 2), entropy.magnitudeBits(-3));
    try testing.expectEqual(@as(u8, 8), entropy.magnitudeBits(255));
    try testing.expectEqual(@as(u8, 11), entropy.magnitudeBits(-1024));
    try testing.expectEqual(@as(u8, 32), entropy.magnitudeBits(std.math.minInt(i32)));
}

test "every K.3.3 specification's BITS list matches its symbol count" {
    for ([_]huffman.Specification{
        huffman.dc_luma,
        huffman.ac_luma,
        huffman.dc_chroma,
        huffman.ac_chroma,
    }) |specification| {
        try testing.expectEqual(specification.values.len, specification.total());
    }
    try testing.expectEqual(@as(u16, 12), huffman.dc_luma.total());
    try testing.expectEqual(@as(u16, 162), huffman.ac_luma.total());
}

test "canonical build gives the T.81 Annex K.3.3 luma DC codes" {
    var table = huffman.Table{};
    try testing.expectEqual(@as(u16, 12), huffman.build(&table, huffman.dc_luma));

    // K.3.3 Table K.3: one 2-bit code, five 3-bit, then one per length 4..9.
    const expected = [_]struct { symbol: u8, code: u16, size: u8 }{
        .{ .symbol = 0, .code = 0x00, .size = 2 },
        .{ .symbol = 1, .code = 0x02, .size = 3 },
        .{ .symbol = 5, .code = 0x06, .size = 3 },
        .{ .symbol = 6, .code = 0x0E, .size = 4 },
        .{ .symbol = 7, .code = 0x1E, .size = 5 },
        .{ .symbol = 11, .code = 0x1FE, .size = 9 },
    };
    for (expected) |row| {
        try testing.expectEqual(row.code, table.codes[row.symbol]);
        try testing.expectEqual(row.size, table.sizes[row.symbol]);
    }
}

test "canonical build gives the T.81 Annex K.3.3 luma AC anchors" {
    var table = huffman.Table{};
    try testing.expectEqual(@as(u16, 162), huffman.build(&table, huffman.ac_luma));

    // EOB and ZRL are the two symbols the entropy coder reaches by name.
    try testing.expectEqual(@as(u16, 0x0A), table.codes[spec.Huff.eob]);
    try testing.expectEqual(@as(u8, 4), table.sizes[spec.Huff.eob]);
    try testing.expectEqual(@as(u16, 0x7F9), table.codes[spec.Huff.zrl]);
    try testing.expectEqual(@as(u8, 11), table.sizes[spec.Huff.zrl]);
}

test "a symbol absent from a specification keeps length zero" {
    var table = huffman.Table{};
    _ = huffman.build(&table, huffman.dc_luma);
    // DC tables define 0..11 only.
    try testing.expectEqual(@as(u8, 0), table.sizes[12]);
    try testing.expectEqual(@as(u8, 0), table.sizes[255]);
}

test "every table's codes are prefix-free within their lengths" {
    for ([_]huffman.Specification{
        huffman.dc_luma,
        huffman.ac_luma,
        huffman.dc_chroma,
        huffman.ac_chroma,
    }) |specification| {
        var table = huffman.Table{};
        _ = huffman.build(&table, specification);
        for (specification.values) |a| {
            for (specification.values) |b| {
                if (a == b) continue;
                const shorter = @min(table.sizes[a], table.sizes[b]);
                const shift_a: u4 = @intCast(table.sizes[a] - shorter);
                const shift_b: u4 = @intCast(table.sizes[b] - shorter);
                try testing.expect((table.codes[a] >> shift_a) != (table.codes[b] >> shift_b));
            }
        }
    }
}

test "the sink writes big-endian words and latches overflow" {
    var buffer: [3]u8 = undefined;
    var sink = sink_mod.Sink{ .dst = &buffer };

    sink.word(0xFFD8);
    try testing.expectEqualSlices(u8, &.{ 0xFF, 0xD8 }, buffer[0..2]);
    try testing.expect(!sink.overflow);

    sink.word(0xABCD);
    try testing.expect(sink.overflow);
    try testing.expectEqual(@as(usize, 3), sink.pos);
}

test "an emitted 0xFF is followed by a stuffed zero" {
    var buffer: [8]u8 = undefined;
    var sink = sink_mod.Sink{ .dst = &buffer };

    sink.bits(0xFF, 8);
    try testing.expectEqual(@as(usize, 2), sink.pos);
    try testing.expectEqualSlices(u8, &.{ 0xFF, 0x00 }, buffer[0..2]);
}

test "a partial trailing byte is one-padded on flush" {
    var buffer: [4]u8 = undefined;
    var sink = sink_mod.Sink{ .dst = &buffer };

    sink.bits(0b101, 3);
    try testing.expectEqual(@as(usize, 0), sink.pos);
    sink.flushBits();
    try testing.expectEqual(@as(usize, 1), sink.pos);
    try testing.expectEqual(@as(u8, 0b10111111), buffer[0]);
    try testing.expectEqual(@as(u8, 0), sink.bit_cnt);
}

test "flushing an already-aligned stream writes nothing" {
    var buffer: [4]u8 = undefined;
    var sink = sink_mod.Sink{ .dst = &buffer };

    sink.bits(0xA5, 8);
    try testing.expectEqual(@as(usize, 1), sink.pos);
    sink.flushBits();
    try testing.expectEqual(@as(usize, 1), sink.pos);
}

test "a push wider than the accumulator fails closed" {
    var buffer: [8]u8 = undefined;
    var sink = sink_mod.Sink{ .dst = &buffer };

    sink.bits(0, 0);
    try testing.expectEqual(@as(usize, 0), sink.pos);
    try testing.expect(!sink.overflow);

    sink.bits(0xFFFFFFFF, sink_mod.Sink.max_push_bits + 1);
    try testing.expect(sink.overflow);
    try testing.expectEqual(@as(usize, 0), sink.pos);
}

test "the forward DCT puts a flat block entirely in the DC term" {
    var block: [spec.Block.size]i32 = @splat(100);
    dct.forward(&block);

    try testing.expectEqual(@as(i32, 800), block[0]);
    for (block[1..]) |coefficient| {
        try testing.expectEqual(@as(i32, 0), coefficient);
    }
}

test "the forward DCT leaves a zero block at zero" {
    var block: [spec.Block.size]i32 = @splat(0);
    dct.forward(&block);
    for (block) |coefficient| try testing.expectEqual(@as(i32, 0), coefficient);
}

// ---- Inlined from tests/decode.zig ----

fn readerOver(bytes: []const u8) bitreader.BitReader {
    return .{ .buf = bytes.ptr, .len = @intCast(bytes.len), .pos = 0, .acc = 0, .nbits = 0, .had_eoi = 0 };
}

test "getBits takes bits most significant first" {
    const bytes = [_]u8{ 0b1011_0010, 0b0100_0001 };
    var br = readerOver(&bytes);

    try std.testing.expectEqual(@as(u32, 0b101), br.getBits(3).?);
    try std.testing.expectEqual(@as(u32, 0b10010), br.getBits(5).?);
    try std.testing.expectEqual(@as(u32, 0b0100_0001), br.getBits(8).?);
}

test "getBits of zero width consumes nothing" {
    const bytes = [_]u8{0xAB};
    var br = readerOver(&bytes);

    try std.testing.expectEqual(@as(u32, 0), br.getBits(0).?);
    try std.testing.expectEqual(@as(u8, 0), br.nbits);
    try std.testing.expectEqual(@as(u32, 0xAB), br.getBits(8).?);
}

test "an empty stream cannot supply a bit" {
    var br = readerOver(&[_]u8{});
    try std.testing.expect(br.getBits(1) == null);
    try std.testing.expectEqual(@as(u8, 1), br.had_eoi);
}

test "a stuffed FF00 yields one FF data byte" {
    const bytes = [_]u8{ 0xFF, 0x00, 0x42 };
    var br = readerOver(&bytes);

    try std.testing.expectEqual(@as(u32, 0xFF), br.getBits(8).?);
    try std.testing.expectEqual(@as(u32, 0x42), br.getBits(8).?);
}

test "a real marker ends the stream and leaves the marker unread" {
    const bytes = [_]u8{ 0x11, 0xFF, 0xD9, 0x22 };
    var br = readerOver(&bytes);

    try std.testing.expectEqual(@as(u32, 0x11), br.getBits(8).?);
    br.fill();
    try std.testing.expectEqual(@as(u8, 1), br.had_eoi);
    // The cursor is rewound onto the 0xFF so the parser can read the marker.
    try std.testing.expectEqual(@as(u32, 1), br.pos);
}

test "a trailing FF with nothing after it ends the stream" {
    const bytes = [_]u8{ 0x11, 0xFF };
    var br = readerOver(&bytes);

    try std.testing.expectEqual(@as(u32, 0x11), br.getBits(8).?);
    br.fill();
    try std.testing.expectEqual(@as(u8, 1), br.had_eoi);
}

fn tableWith(bits: [spec.Huff.lengths]u8, vals: []const u8) huffdec.Table {
    var table: huffdec.Table = .{};
    table.bits = bits;
    @memcpy(table.vals[0..vals.len], vals);
    table.build();
    return table;
}

test "build derives canonical codes for a two-length table" {
    // Two codes of length 2, one of length 3: 00, 01, 100.
    var bits: [spec.Huff.lengths]u8 = @splat(0);
    bits[1] = 2;
    bits[2] = 1;
    const table = tableWith(bits, &[_]u8{ 0xA0, 0xB0, 0xC0 });

    try std.testing.expectEqual(@as(u16, 3), table.total);
    try std.testing.expectEqual(@as(u16, 0b00), table.huffcode[0]);
    try std.testing.expectEqual(@as(u16, 0b01), table.huffcode[1]);
    try std.testing.expectEqual(@as(u16, 0b100), table.huffcode[2]);
    // Length 1 holds nothing, so its maxcode rejects every comparison.
    try std.testing.expectEqual(@as(i32, -1), table.maxcode[0]);
    try std.testing.expectEqual(@as(i32, 0b00), table.mincode[1]);
    try std.testing.expectEqual(@as(i32, 0b01), table.maxcode[1]);
}

test "decode reads the symbols back out of the table" {
    var bits: [spec.Huff.lengths]u8 = @splat(0);
    bits[1] = 2;
    bits[2] = 1;
    const table = tableWith(bits, &[_]u8{ 0xA0, 0xB0, 0xC0 });

    // 00 01 100 padded to a byte boundary: 0001_1000
    const bytes = [_]u8{0b0001_1000};
    var br = readerOver(&bytes);

    try std.testing.expectEqual(@as(u8, 0xA0), table.decode(&br).?);
    try std.testing.expectEqual(@as(u8, 0xB0), table.decode(&br).?);
    try std.testing.expectEqual(@as(u8, 0xC0), table.decode(&br).?);
}

test "decode of an empty table fails rather than reading a symbol" {
    const table = tableWith(@splat(0), &[_]u8{});
    const bytes = [_]u8{ 0xFF, 0x00, 0x00 };
    var br = readerOver(&bytes);

    try std.testing.expect(table.decode(&br) == null);
}

test "decode on an exhausted stream fails" {
    var bits: [spec.Huff.lengths]u8 = @splat(0);
    bits[1] = 2;
    const table = tableWith(bits, &[_]u8{ 0xA0, 0xB0 });

    var br = readerOver(&[_]u8{});
    try std.testing.expect(table.decode(&br) == null);
}

test "a full 256-symbol table builds without running off its arrays" {
    // The C original wrote a sentinel at huffsize[256], one past the end.
    var bits: [spec.Huff.lengths]u8 = @splat(0);
    bits[7] = 128;
    bits[8] = 128;
    var vals: [256]u8 = undefined;
    for (&vals, 0..) |*v, i| v.* = @intCast(i);

    const table = tableWith(bits, &vals);
    try std.testing.expectEqual(@as(u16, 256), table.total);
    try std.testing.expectEqual(@as(u8, 8), table.huffsize[127]);
    try std.testing.expectEqual(@as(u8, 9), table.huffsize[255]);
}

test "extend sign-extends only below the midpoint" {
    try std.testing.expectEqual(@as(i32, 0), huffdec.extend(0, 0));
    // 3 bits: 0..3 are negative, 4..7 stay positive.
    try std.testing.expectEqual(@as(i32, -7), huffdec.extend(0, 3));
    try std.testing.expectEqual(@as(i32, -4), huffdec.extend(3, 3));
    try std.testing.expectEqual(@as(i32, 4), huffdec.extend(4, 3));
    try std.testing.expectEqual(@as(i32, 7), huffdec.extend(7, 3));
    try std.testing.expectEqual(@as(i32, -32767), huffdec.extend(0, 15));
}

test "a DC-only block inverts to a flat plane" {
    var block: [spec.Block.size]i32 = @splat(0);
    block[0] = 512;
    idct.inverse(&block);

    for (block[1..]) |sample| {
        try std.testing.expectEqual(block[0], sample);
    }
}

test "an all-zero block inverts to zero" {
    var block: [spec.Block.size]i32 = @splat(0);
    idct.inverse(&block);
    for (block) |sample| try std.testing.expectEqual(@as(i32, 0), sample);
}

test "neutral chroma leaves grey untouched" {
    const grey = ycc.toRgb(130, spec.Block.level_offset, spec.Block.level_offset);
    try std.testing.expectEqual([_]u8{ 130, 130, 130 }, grey);
}

test "out-of-range sums clamp to the 8-bit range" {
    try std.testing.expectEqual(@as(u8, 0), ycc.clamp(-1));
    try std.testing.expectEqual(@as(u8, 255), ycc.clamp(256));
    try std.testing.expectEqual(@as(u8, 7), ycc.clamp(7));

    // Full red chroma on a mid luma saturates the red channel.
    const hot = ycc.toRgb(200, 0, 255);
    try std.testing.expectEqual(@as(u8, 255), hot[0]);
    try std.testing.expectEqual(@as(u8, 0), hot[2]);
}

/// A minimal SOI, APP0, SOF0 header carrying 7x5 pixels.
const header_7x5 = [_]u8{
    0xFF, 0xD8, // SOI
    0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, // APP0, length 4
    0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00,
    0x05, 0x00, 0x07, 0x01, 0x01, 0x11,
    0x00,
};

test "the probe finds the dimensions past an APP0" {
    const found = try dims.probe(&header_7x5);
    try std.testing.expectEqual(@as(u16, 7), found.width);
    try std.testing.expectEqual(@as(u16, 5), found.height);
}

test "a stream that does not start with SOI is rejected" {
    try std.testing.expectError(dims.Error.Protocol, dims.probe(&[_]u8{ 0xFF, 0xD9, 0x00, 0x00 }));
}

test "a progressive frame is unsupported rather than malformed" {
    var stream = header_7x5;
    stream[9] = 0xC2; // SOF0 becomes SOF2.
    try std.testing.expectError(dims.Error.Unsupported, dims.probe(&stream));
}

test "a zero dimension is a protocol error" {
    var stream = header_7x5;
    stream[16] = 0x00; // width low byte
    try std.testing.expectError(dims.Error.Protocol, dims.probe(&stream));
}

test "a sample precision other than 8 is unsupported" {
    var stream = header_7x5;
    stream[12] = 12;
    try std.testing.expectError(dims.Error.Unsupported, dims.probe(&stream));
}

test "a segment length that walks off the buffer is rejected" {
    var stream = header_7x5;
    stream[5] = 0xFF; // APP0 claims a 255-byte payload
    try std.testing.expectError(dims.Error.Protocol, dims.probe(&stream));
}

test "a run of FF fill bytes before a marker is skipped" {
    const stream = [_]u8{ 0xFF, 0xD8 } ++ @as([4]u8, @splat(0xFF)) ++ [_]u8{
        0xC0, 0x00, 0x0B, 0x08, 0x00, 0x05, 0x00, 0x07, 0x01, 0x01, 0x11, 0x00,
    };
    const found = try dims.probe(&stream);
    try std.testing.expectEqual(@as(u16, 7), found.width);
}

test "a stream with no SOF0 runs out and reports a protocol error" {
    const stream = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00 };
    try std.testing.expectError(dims.Error.Protocol, dims.probe(&stream));
}

test "adversarial: SOF0 out-of-range quant_id is rejected" {
    const stream = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x08, 0x00,
        0x08, 0x01,
        0x01, 0x11, 0x03, // quant_id = 3 >= Limit.quant_tables (2)
        0xFF, 0xD9,
    };
    var ctx: dec_ctx.Ctx = undefined;
    var out: [64 * 3]u8 = undefined;
    try std.testing.expectError(dec_ctx.Error.Unsupported, whole.decode(&ctx, &stream, &out));
}

test "adversarial: grayscale SOF0 sampling factor > 2x2 is rejected without stack OOB" {
    const stream = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x08, 0x00,
        0x08, 0x01,
        0x01, 0xFF, 0x00, // 15x15 grayscale sampling factor
        0xFF, 0xD9,
    };
    var ctx: dec_ctx.Ctx = undefined;
    var out: [64 * 3]u8 = undefined;
    try std.testing.expectError(dec_ctx.Error.Unsupported, whole.decode(&ctx, &stream, &out));
}

test "adversarial: SOF0 zero sampling factor and zero dimensions are rejected" {
    const zero_hv = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x08, 0x00,
        0x08, 0x01,
        0x01, 0x00, 0x00, // h=0, v=0
        0xFF, 0xD9,
    };
    var ctx: dec_ctx.Ctx = undefined;
    var out: [64 * 3]u8 = undefined;
    try std.testing.expectError(dec_ctx.Error.Protocol, whole.decode(&ctx, &zero_hv, &out));

    const zero_dim = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x00, 0x00,
        0x08, 0x01,
        0x01, 0x11,
        0x00, 0xFF,
        0xD9,
    };
    try std.testing.expectError(dec_ctx.Error.Protocol, whole.decode(&ctx, &zero_dim, &out));
}

test "adversarial: duplicate SOF0 is rejected" {
    const stream = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x08, 0x00,
        0x08, 0x01,
        0x01, 0x11,
        0x00, 0xFF,
        0xC0, 0x00,
        0x0B, 0x08,
        0x00, 0x10,
        0x00, 0x10,
        0x01, 0x01,
        0x11, 0x00,
        0xFF, 0xD9,
    };
    var ctx: dec_ctx.Ctx = undefined;
    var out: [64 * 3]u8 = undefined;
    try std.testing.expectError(dec_ctx.Error.Protocol, whole.decode(&ctx, &stream, &out));
}

test "adversarial: truncated SOS segment for 3 components is rejected" {
    const stream = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x11,
        0x08, 0x00,
        0x08, 0x00,
        0x08, 0x03,
        0x01, 0x11,
        0x00, 0x02,
        0x11, 0x00,
        0x03, 0x11,
        0x00,
        0xFF, 0xDA, 0x00, 0x06, 0x03, 0x01, 0x00, 0x00, // len=6 < 12 required for 3 comps
    };
    var ctx: dec_ctx.Ctx = undefined;
    var out: [64 * 3]u8 = undefined;
    try std.testing.expectError(dec_ctx.Error.Protocol, whole.decode(&ctx, &stream, &out));
}

test "adversarial: oversubscribed DHT table is rejected without code overflow" {
    const stream = [_]u8{
        0xFF, 0xD8,
        // DHT with 5 length-1 codes (exceeds 2^1 = 2)
        0xFF, 0xC4,
        0x00, 0x18,
        0x00, 0x05,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x00,
        0x01, 0x02,
        0x03, 0x04,
        0xFF, 0xD9,
    };
    var ctx: dec_ctx.Ctx = undefined;
    var out: [64 * 3]u8 = undefined;
    try std.testing.expectError(dec_ctx.Error.Protocol, whole.decode(&ctx, &stream, &out));
}

test "adversarial: DC magnitude > 15 in DHT is rejected cleanly" {
    const stream = [_]u8{
        0xFF, 0xD8,
        // DQT table 0 (all 1s)
        0xFF, 0xDB,
        0x00, 0x43,
        0x00,
    } ++ @as([64]u8, @splat(1)) ++ [_]u8{
        // DC DHT table 0: 1 code of length 1 -> symbol 0x1F (magnitude 31 > 15)
        0xFF, 0xC4, 0x00, 0x14, 0x00,
        0x01, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x1F,
        // AC DHT table 0: 1 code of length 1 -> symbol 0x00 (EOB)
        0xFF, 0xC4, 0x00,
        0x14, 0x10, 0x01, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
        // SOF0 8x8 grayscale
        0xFF,
        0xC0, 0x00, 0x0B, 0x08, 0x00,
        0x08, 0x00, 0x08, 0x01, 0x01,
        0x11, 0x00,
        // SOS
        0xFF, 0xDA, 0x00,
        0x08, 0x01, 0x01, 0x00, 0x00,
        0x3F, 0x00,
        // Entropy data (leading 0 bit selects DC symbol 0x1F)
        0x00, 0x00, 0x00,
        0x00, 0x00, 0xFF, 0xD9,
    };
    var ctx: dec_ctx.Ctx = undefined;
    var out: [64 * 3]u8 = undefined;
    try std.testing.expectError(dec_ctx.Error.Protocol, whole.decode(&ctx, &stream, &out));
}

test "adversarial: dims.probe handles empty and 1-byte slices" {
    try std.testing.expectError(dims.Error.Protocol, dims.probe(&.{}));
    try std.testing.expectError(dims.Error.Protocol, dims.probe(&.{0xFF}));
}

test "per-MCU streaming encode matches rowToYcc+sampling and round-trips odd dimensions" {
    const color = @import("color");
    const sampling = @import("sampling");

    const cases = [_]struct { w: u16, h: u16 }{
        .{ .w = 1, .h = 1 },
        .{ .w = 19, .h = 17 },
        .{ .w = 33, .h = 15 },
    };

    var rgb: [33 * 17 * 3]u8 = undefined;
    var jpeg_buf: [16384]u8 = undefined;
    var decoded: [33 * 17 * 3]u8 = undefined;

    for (cases) |tc| {
        const px_bytes = @as(usize, tc.w) * @as(usize, tc.h) * 3;
        for (0..tc.h) |y| {
            for (0..tc.w) |x| {
                const idx = (y * tc.w + x) * 3;
                rgb[idx] = @intCast((x * 13 + y * 7) & 0xFF);
                rgb[idx + 1] = @intCast((x * 5 + y * 19 + 40) & 0xFF);
                rgb[idx + 2] = @intCast((x * 11 + y * 3 + 120) & 0xFF);
            }
        }

        var out_len: u32 = 0;
        const enc_rc = encode(rgb[0..px_bytes], tc.w, tc.h, 85, &jpeg_buf, &out_len);
        try testing.expectEqual(@as(u16, 0), enc_rc);
        try testing.expect(out_len > 20);

        var dec_w: u16 = 0;
        var dec_h: u16 = 0;
        const dec_rc = decode(jpeg_buf[0..out_len], decoded[0..px_bytes], &dec_w, &dec_h);
        try testing.expectEqual(@as(u16, 0), dec_rc);
        try testing.expectEqual(tc.w, dec_w);
        try testing.expectEqual(tc.h, dec_h);
    }

    // Verify per-MCU pixelToYcc + 2x2 chroma sum matches rowToYcc + sampling bit-for-bit on 19x17.
    const w: usize = 19;
    const h: usize = 17;
    const pw: usize = 32;
    var row_rgb: [pw * 3]u8 = undefined;
    var ref_y: [16 * pw]i32 = undefined;
    var ref_cb: [16 * pw]i32 = undefined;
    var ref_cr: [16 * pw]i32 = undefined;
    for (0..16) |row| {
        const sy = @min(row, h - 1);
        for (0..pw) |col| {
            const sx = @min(col, w - 1);
            const src_i = (sy * w + sx) * 3;
            row_rgb[col * 3] = rgb[src_i];
            row_rgb[col * 3 + 1] = rgb[src_i + 1];
            row_rgb[col * 3 + 2] = rgb[src_i + 2];
        }
        color.rowToYcc(row_rgb[0 .. pw * 3], ref_y[row * pw ..][0..pw], ref_cb[row * pw ..][0..pw], ref_cr[row * pw ..][0..pw]);
    }

    var cb_sum: [64]u16 = @splat(0);
    var cr_sum: [64]u16 = @splat(0);
    for (0..2) |by| {
        for (0..2) |bx| {
            var got_y: [64]i32 = undefined;
            var exp_y: [64]i32 = undefined;
            sampling.luma(&ref_y, pw, 16, 16 + bx * 8, by * 8, &exp_y);
            for (0..8) |r| {
                const sy = @min(by * 8 + r, h - 1);
                for (0..8) |c| {
                    const sx = @min(16 + bx * 8 + c, w - 1);
                    const from = (sy * w + sx) * 3;
                    const px = color.pixelToYcc(rgb[from], rgb[from + 1], rgb[from + 2]);
                    got_y[r * 8 + c] = px.y - spec.Block.level_offset;
                    const ci = ((by * 4 + (r >> 1)) * 8) + (bx * 4) + (c >> 1);
                    cb_sum[ci] += @intCast(px.cb);
                    cr_sum[ci] += @intCast(px.cr);
                }
            }
            try testing.expectEqualSlices(i32, &exp_y, &got_y);
        }
    }
    var exp_cb: [64]i32 = undefined;
    var exp_cr: [64]i32 = undefined;
    sampling.chroma420(&ref_cb, pw, 16, 16, 0, &exp_cb);
    sampling.chroma420(&ref_cr, pw, 16, 16, 0, &exp_cr);
    for (0..64) |i| {
        try testing.expectEqual(exp_cb[i], @as(i32, cb_sum[i] >> 2) - spec.Block.level_offset);
        try testing.expectEqual(exp_cr[i], @as(i32, cr_sum[i] >> 2) - spec.Block.level_offset);
    }

    // Width exceeding max_width remains rejected.
    var dummy_out: [64]u8 = undefined;
    var dummy_len: u32 = 0;
    try testing.expectEqual(
        @backingInt(enc.Error.invalid_arg),
        encodeCode(&rgb, @intCast(spec.Limits.max_width + 1), 1, 80, &dummy_out, dummy_out.len, &dummy_len),
    );
}
