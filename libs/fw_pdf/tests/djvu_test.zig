//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and round-trip decoder tests for pure-Zig DjVu (`AT&TFORM`/`DJVU`/
//! `DJVM`), ZP-coder, BZZ (MTF+BWT), JB2 bi-level, and IW44 wavelet decoders
//! (RA8FW-1770).

const std = @import("std");
const testing = std.testing;
const pdf = @import("fw_pdf");

fn appendChunk(buf: []u8, pos: *usize, id: *const [4]u8, payload: []const u8) !void {
    if (pos.* + 8 + payload.len + 1 > buf.len) return error.BufferTooSmall;
    @memcpy(buf[pos.* .. pos.* + 4], id);
    std.mem.writeInt(u32, buf[pos.* + 4 ..][0..4], @intCast(payload.len), .big);
    @memcpy(buf[pos.* + 8 .. pos.* + 8 + payload.len], payload);
    pos.* += 8 + payload.len;
    if ((payload.len & 1) != 0) {
        buf[pos.*] = 0;
        pos.* += 1;
    }
}

fn encodeUint(enc: *pdf.djvu.ZpEncoder, val: u32, bits: u5) !void {
    var i: u5 = bits;
    while (i > 0) {
        i -= 1;
        try enc.encodeBypass(@intCast((val >> i) & 1));
    }
}

test "RA8FW-1770: ZP adaptive coder, BZZ inverse BWT+MTF, and IW44 lifting round-trip" {
    // 1. ZP-coder round-trip
    var zp_buf: [256]u8 = undefined;
    var enc = pdf.djvu.ZpEncoder.init(&zp_buf);
    var ectx = pdf.djvu.ZpCtx{};
    const pattern = [_]u1{ 1, 1, 1, 0, 1, 0, 0, 1, 1, 1, 1, 1, 0, 1, 0, 0 };
    for (pattern) |b| try enc.encodeBit(b, &ectx);
    const coded = try enc.finish();

    var dec = pdf.djvu.ZpDecoder.init(coded);
    var dctx = pdf.djvu.ZpCtx{};
    for (pattern) |expected| {
        try testing.expectEqual(expected, dec.decodeBit(&dctx));
    }

    // 2. BZZ inverse MTF + inverse BWT for "BANANA"
    // Rotations of "BANANA" sorted:
    // 0: ABANAN (last=N)
    // 1: ANABAN (last=N)
    // 2: ANANAB (last=B)
    // 3: BANANA (last=A) <- primary_idx = 3
    // 4: NABANA (last=A)
    // 5: NANABA (last=A)
    // Last col = "NNBAAA" -> MTF indices over 0..255:
    // 'N'=78 -> mtf[0]='N'; 'N'=0; 'B'=67 (shifted by N>B? N=78>B=66, so B is still at 67!)
    // Actually compute MTF directly to verify inverse!
    const last_col = "NNBAAA";
    var mtf_tbl: [256]u8 = undefined;
    for (0..256) |i| mtf_tbl[i] = @intCast(i);
    var mtf_in: [last_col.len]u8 = undefined;
    for (last_col, 0..) |ch, i| {
        var idx: u8 = 0;
        while (mtf_tbl[idx] != ch) : (idx += 1) {}
        mtf_in[i] = idx;
        var k: usize = idx;
        while (k > 0) : (k -= 1) mtf_tbl[k] = mtf_tbl[k - 1];
        mtf_tbl[0] = ch;
    }
    var bzz_out: [32]u8 = undefined;
    const restored = try pdf.djvu.bzzDecodeBlock(&mtf_in, 3, &bzz_out);
    try testing.expectEqualStrings("BANANA", restored);

    // 3. IW44 Deslauriers-Dubuc (4,2) 1D lifting lossless round-trip
    var line = [_]i32{ 10, 25, 40, 80, 120, 95, 50, 15, -10, -30, -5, 18, 44, 77, 100, 110 };
    const orig = line;
    pdf.djvu.iw44ForwardLift1D(&line, 1);
    pdf.djvu.iw44InverseLift1D(&line, 1);
    try testing.expectEqualSlices(i32, &orig, &line);
}

test "RA8FW-1770: DJVM multi-page container, IW44 grayscale background, and JB2 bi-level blit" {
    // Build JB2Z payload: 16x16 page, 1 NewMark (4x4 solid black square at (2,2)) + 1 Blit at (10,10)
    var jb2_buf: [512]u8 = undefined;
    @memcpy(jb2_buf[0..4], "JB2Z");
    var zenc = pdf.djvu.ZpEncoder.init(jb2_buf[4..]);
    var pctx = pdf.djvu.ZpCtx{};
    try encodeUint(&zenc, 0, 4); // StartOfImage
    try encodeUint(&zenc, 16, 16);
    try encodeUint(&zenc, 16, 16);
    try encodeUint(&zenc, 1, 4); // NewMark
    try encodeUint(&zenc, 4, 12); // w
    try encodeUint(&zenc, 4, 12); // h
    try encodeUint(&zenc, 2, 16); // x
    try encodeUint(&zenc, 2, 16); // y
    for (0..16) |_| try zenc.encodeBit(1, &pctx);
    try encodeUint(&zenc, 9, 4); // Blit sym 0 at (10, 10)
    try encodeUint(&zenc, 0, 12);
    try encodeUint(&zenc, 10, 16);
    try encodeUint(&zenc, 10, 16);
    try encodeUint(&zenc, 11, 4); // EndOfData
    const jb2_coded = try zenc.finish();
    const jb2_chunk = jb2_buf[0 .. 4 + jb2_coded.len];

    // Build BG44 IW44 payload (8x8 uniform gray 200 -> coeff = 200 - 128 = 72)
    var bg_buf: [512]u8 = @splat(0);
    bg_buf[0] = 0; // serial 0
    bg_buf[1] = 1; // slices
    bg_buf[2] = 0x81; // grayscale major=1
    bg_buf[3] = 2; // minor=2
    std.mem.writeInt(u16, bg_buf[4..6], 8, .big);
    std.mem.writeInt(u16, bg_buf[6..8], 8, .big);
    bg_buf[8] = 0;
    @memcpy(bg_buf[9..13], "IW4Z");
    var grid: [64]i32 = @splat(72); // 72 + 128 = 200
    // Forward lift 3 levels (1 -> 2 -> 4) so decoder inverse lifts (4 -> 2 -> 1) back to 200!
    var col: [8]i32 = undefined;
    var sc: usize = 1;
    while (sc <= 4) : (sc <<= 1) {
        for (0..8) |x| {
            for (0..8) |y| col[y] = grid[y * 8 + x];
            pdf.djvu.iw44ForwardLift1D(&col, sc);
            for (0..8) |y| grid[y * 8 + x] = col[y];
        }
        var y: usize = 0;
        while (y < 8) : (y += sc) {
            pdf.djvu.iw44ForwardLift1D(grid[y * 8 .. y * 8 + 8], sc);
        }
    }
    for (0..64) |k| {
        std.mem.writeInt(i16, bg_buf[13 + k * 2 ..][0..2], @intCast(grid[k]), .big);
    }
    const bg_chunk = bg_buf[0 .. 13 + 128];

    // Build Page 1 FORM:DJVU
    var p1_buf: [1024]u8 = undefined;
    var p1_pos: usize = 4;
    @memcpy(p1_buf[0..4], "DJVU");
    const info1 = [_]u8{ 0, 16, 0, 16, 24, 0, 0x2C, 0x01, 22, 1 }; // 16x16, 300dpi
    try appendChunk(&p1_buf, &p1_pos, "INFO", &info1);
    try appendChunk(&p1_buf, &p1_pos, "BG44", bg_chunk);
    try appendChunk(&p1_buf, &p1_pos, "Sjbz", jb2_chunk);
    try appendChunk(&p1_buf, &p1_pos, "TXTa", "Page One Text");

    // Build Page 2 FORM:DJVU
    var p2_buf: [256]u8 = undefined;
    var p2_pos: usize = 4;
    @memcpy(p2_buf[0..4], "DJVU");
    const info2 = [_]u8{ 0, 32, 0, 24, 24, 0, 0x2C, 0x01, 22, 6 }; // 32x24, rot=90
    try appendChunk(&p2_buf, &p2_pos, "INFO", &info2);

    // Wrap both inside AT&TFORM...DJVM with DIRM
    var djvm: [2048]u8 = undefined;
    @memcpy(djvm[0..8], "AT&TFORM");
    @memcpy(djvm[12..16], "DJVM");
    var pos: usize = 16;
    const dirm = [_]u8{ 0x81, 0x00, 0x02 }; // bundled, 2 pages
    try appendChunk(&djvm, &pos, "DIRM", &dirm);
    try appendChunk(&djvm, &pos, "FORM", p1_buf[0..p1_pos]);
    try appendChunk(&djvm, &pos, "FORM", p2_buf[0..p2_pos]);
    std.mem.writeInt(u32, djvm[8..12], @intCast(pos - 12), .big);

    const doc = try pdf.DjVuDocument.open(djvm[0..pos]);
    try testing.expectEqual(pdf.djvu.FormKind.djvm, doc.kind);
    try testing.expect(doc.dirm_bundled);
    try testing.expectEqual(@as(usize, 2), doc.page_count);

    const pg0 = try doc.getPage(0);
    try testing.expectEqual(@as(u16, 16), pg0.width);
    try testing.expectEqualStrings("Page One Text", pg0.txta.?);
    const pg1 = try doc.getPage(1);
    try testing.expectEqual(@as(u16, 90), pg1.rotation);

    // Render Page 0 onto 16x16 BandCanvas: IW44 background=200 + JB2 black squares at (2..5,2..5) & (10..13,10..13)
    var px: [16 * 16]u8 = undefined;
    var scratch: [512]u8 = undefined;
    var canvas = try pdf.BandCanvas.init(&px, 16, 0, 16, 16);
    try doc.renderPageBand(0, &canvas, &scratch);

    try testing.expectEqual(@as(u8, 200), canvas.getPixel(0, 0)); // IW44 background
    try testing.expectEqual(@as(u8, 0), canvas.getPixel(3, 3)); // JB2 NewMark ink
    try testing.expectEqual(@as(u8, 0), canvas.getPixel(11, 11)); // JB2 Blit ink
    try testing.expectEqual(@as(u8, 200), canvas.getPixel(8, 8)); // background between marks
}

test "RA8FW-1770: single-page AT&TFORM DJVU container and rotation metadata" {
    var buf: [128]u8 = undefined;
    @memcpy(buf[0..8], "AT&TFORM");
    @memcpy(buf[12..16], "DJVU");
    var pos: usize = 16;
    const info = [_]u8{ 0x01, 0x00, 0x02, 0x00, 24, 0, 0x90, 0x01, 22, 5 }; // 256x512, 400dpi, rot=270
    try appendChunk(&buf, &pos, "INFO", &info);
    std.mem.writeInt(u32, buf[8..12], @intCast(pos - 12), .big);

    const doc = try pdf.DjVuDocument.open(buf[0..pos]);
    try testing.expectEqual(pdf.djvu.FormKind.djvu, doc.kind);
    try testing.expectEqual(@as(usize, 1), doc.page_count);
    const pg = try doc.getPage(0);
    try testing.expectEqual(@as(u16, 256), pg.width);
    try testing.expectEqual(@as(u16, 512), pg.height);
    try testing.expectEqual(@as(u16, 400), pg.dpi);
    try testing.expectEqual(@as(u16, 270), pg.rotation);
    try testing.expectError(pdf.PdfError.PageOutOfRange, doc.getPage(1));
}

test "RA8FW-1770: DjVu rejects malformed magic, truncated chunks, and invalid BZZ indices" {
    try testing.expectError(pdf.PdfError.InvalidDjVu, pdf.DjVuDocument.open("NOTDJVU!"));
    try testing.expectError(pdf.PdfError.InvalidDjVu, pdf.DjVuDocument.open("AT&TFORM\x00\x00\x00\xFFDJVU"));
    var out: [16]u8 = undefined;
    try testing.expectError(pdf.PdfError.InvalidDjVu, pdf.djvu.bzzDecodeBlock("abc", 99, &out));
}
