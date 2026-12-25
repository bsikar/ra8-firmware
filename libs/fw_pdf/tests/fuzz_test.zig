//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Conformance, adversarial hardening, and native Zig 0.17 `std.testing.fuzz`
//! suite for `fw_pdf` (RA8FW-1769). Covers malformed xrefs, cyclic page/outline
//! trees, nesting bombs, filter bombs, encrypted inputs, and DjVu fuzzing.

const std = @import("std");
const testing = std.testing;
const pdf = @import("fw_pdf");
const builder = @import("pdf_builder.zig");

test "RA8FW-1769: cyclic page tree is rejected with CycleDetected" {
    var pdf_buf: [2048]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    try b.addObject(3, "<< /Type /Pages /Kids [2 0 R] /Count 1 >>"); // cycle 2 -> 3 -> 2
    _ = try b.finishClassicXref(1, "");

    var entries: [32]pdf.XrefEntry = undefined;
    var scratch: [2048]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    try testing.expectError(pdf.PdfError.CycleDetected, pdf.pages.countPages(&doc, &scratch));
}

test "RA8FW-1769: cyclic outline tree is rejected with CycleDetected" {
    var pdf_buf: [2048]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R /Outlines 4 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R >>");
    try b.addObject(4, "<< /Type /Outlines /First 5 0 R >>");
    try b.addObject(5, "<< /Title (Loop) /Next 5 0 R >>"); // self-loop
    _ = try b.finishClassicXref(1, "");

    var entries: [32]pdf.XrefEntry = undefined;
    var scratch: [2048]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    var pgs: [4]pdf.PageInfo = undefined;
    const pl = try pdf.pages.collectPages(&doc, &pgs, &scratch);
    var items: [8]pdf.OutlineItem = undefined;
    try testing.expectError(pdf.PdfError.CycleDetected, pdf.pages.extractOutlines(&doc, pl, &items, &scratch));
}

test "RA8FW-1769: cyclic /Prev xref chain and malformed xrefs fail cleanly" {
    var pdf_buf: [2048]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [] /Count 0 >>");
    const xref_pos = b.pos;
    try b.writeFmt("xref\n0 3\n0000000000 65535 f \n{d:0>10} 00000 n \n{d:0>10} 00000 n \n", .{
        b.offsets[1], b.offsets[2],
    });
    // /Prev points directly back to xref_pos -> self cycle
    try b.writeFmt("trailer\n<< /Size 3 /Root 1 0 R /Prev {d} >>\nstartxref\n{d}\n%%EOF\n", .{
        xref_pos, xref_pos,
    });

    var entries: [32]pdf.XrefEntry = undefined;
    var scratch: [2048]u8 = undefined;
    try testing.expectError(pdf.PdfError.CycleDetected, pdf.Document.open(b.bytes(), &entries, &scratch));

    // Malformed / truncated inputs
    try testing.expectError(pdf.PdfError.InvalidHeader, pdf.Document.open("not a pdf", &entries, &scratch));
    try testing.expectError(pdf.PdfError.InvalidXref, pdf.Document.open("%PDF-1.7\nstartxref\n99999\n%%EOF", &entries, &scratch));
}

test "RA8FW-1769: deeply nested containers and stream bombs stay strictly bounded" {
    // 80 nested arrays exceeds max_nesting_depth (48)
    var deep: [160]u8 = undefined;
    @memset(deep[0..80], '[');
    @memset(deep[80..160], ']');
    var lex = pdf.lexer.Lexer.init(&deep);
    try testing.expectError(pdf.PdfError.DepthExceeded, lex.parseValue(0));

    // Tiny output buffer rejects RunLength expansion bomb cleanly
    var tiny: [8]u8 = undefined;
    const rle_bomb = [_]u8{ 129, 'A', 128 }; // 128 repeats into 8-byte buffer
    try testing.expectError(pdf.PdfError.BufferTooSmall, pdf.filters.decodeRunLength(&rle_bomb, &tiny));

    // Invalid ASCII85 overflow > 0xFFFFFFFF
    try testing.expectError(pdf.PdfError.CorruptStream, pdf.filters.decodeAscii85("uuuuu~>", &tiny));
    // Invalid ASCII85 'z' mid-group
    try testing.expectError(pdf.PdfError.CorruptStream, pdf.filters.decodeAscii85("abz~>", &tiny));

    // Corrupt DjVu inputs
    try testing.expectError(pdf.PdfError.InvalidDjVu, pdf.DjVuDocument.open("AT&TFORM\x00\x00\x00\x02DJVU"));
    try testing.expectError(pdf.PdfError.InvalidDjVu, pdf.djvu.parseIw44Header(&.{ 0, 1, 0 }));
}

fn fuzzExerciseAll(input: []const u8) void {
    var entries: [64]pdf.XrefEntry = undefined;
    var scratch: [4096]u8 = undefined;
    var content_buf: [2048]u8 = undefined;
    var out_buf: [512]u8 = undefined;

    // 1. Exercise full PDF document open -> pages -> outlines -> metadata -> render -> reflow
    if (pdf.Document.open(input, &entries, &scratch)) |doc| {
        var pgs: [8]pdf.PageInfo = undefined;
        if (pdf.pages.collectPages(&doc, &pgs, &scratch)) |plist| {
            var outlines: [8]pdf.OutlineItem = undefined;
            _ = pdf.pages.extractOutlines(&doc, plist, &outlines, &scratch) catch {};
            _ = pdf.pages.extractMetadata(&doc, &scratch) catch {};
            if (plist.len > 0) {
                var px: [32 * 16]u8 = undefined;
                if (pdf.BandCanvas.init(&px, 32, 0, 16, 32)) |*c| {
                    var canvas = c.*;
                    pdf.renderPageBand(&doc, plist[0], &canvas, &content_buf, &scratch) catch {};
                } else |_| {}
                _ = pdf.extractReflowText(&doc, plist[0], &out_buf, &content_buf, &scratch) catch {};
            }
        } else |_| {}
    } else |_| {}

    // 2. Exercise standalone filters, content stream, SFNT, ToUnicode, and DjVu
    _ = pdf.flate.inflateZlib(input, &out_buf) catch {};
    _ = pdf.filters.decodeLzw(input, 1, &out_buf) catch {};
    _ = pdf.filters.decodeAscii85(input, &out_buf) catch {};
    _ = pdf.filters.decodeAsciiHex(input, &out_buf) catch {};
    _ = pdf.filters.decodeRunLength(input, &out_buf) catch {};
    _ = pdf.dct.decodeBaseline(input, &out_buf) catch {};
    _ = pdf.ccitt.decode(input, .{ .k = -1, .columns = 32, .rows = 8 }, &out_buf) catch {};
    _ = pdf.SfntMetrics.parse(input) catch {};
    _ = pdf.font.Type1CffInfo.parse(input) catch {};
    _ = pdf.ToUnicodeCMap.parse(input);

    var interp = pdf.content.Interpreter.init(pdf.Matrix.identity);
    var dummy: u8 = 0;
    interp.execute(input, .{ .ctx = &dummy }) catch {};

    if (pdf.DjVuDocument.open(input)) |dj| {
        var px: [16 * 16]u8 = undefined;
        if (pdf.BandCanvas.init(&px, 16, 0, 16, 16)) |c| {
            var canvas = c;
            dj.renderPageBand(0, &canvas, &scratch) catch {};
        } else |_| {}
    } else |_| {}
}

test "RA8FW-1769: deterministic seeded mutation fuzzing across PDF, filters, and DjVu" {
    var seed_pdf_buf: [4096]u8 = undefined;
    const valid_pdf = try builder.buildSampleMultiPagePdf(&seed_pdf_buf);

    var prng = std.Random.DefaultPrng.init(0x5241_3846_5731_3769);
    const rng = prng.random();
    var mut: [4096]u8 = undefined;

    // 1. Mutated valid multi-page PDF rounds
    for (0..300) |_| {
        const len = @min(valid_pdf.len, mut.len);
        @memcpy(mut[0..len], valid_pdf[0..len]);
        const flips = rng.intRangeAtMost(usize, 1, 8);
        for (0..flips) |_| {
            const idx = rng.uintLessThan(usize, len);
            mut[idx] ^= rng.int(u8);
        }
        const trunc = rng.intRangeAtMost(usize, 1, len);
        fuzzExerciseAll(mut[0..trunc]);
    }

    // 2. Pure random byte streams
    for (0..300) |_| {
        const len = rng.uintAtMost(usize, 256);
        rng.bytes(mut[0..len]);
        fuzzExerciseAll(mut[0..len]);
    }
}

fn framedSeed(comptime bytes: []const u8) [4 + bytes.len]u8 {
    var out: [4 + bytes.len]u8 = undefined;
    std.mem.writeInt(u32, out[0..4], bytes.len, .little);
    @memcpy(out[4..], bytes);
    return out;
}

const seed_min_pdf = framedSeed("%PDF-1.7\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Kids [] /Count 0 >> endobj\nxref\n0 3\n0000000000 65535 f \n0000000009 00000 n \n0000000058 00000 n \ntrailer << /Size 3 /Root 1 0 R >>\nstartxref\n109\n%%EOF\n");
const seed_content = framedSeed("q 0.5 g 10 10 20 20 re f BT /F1 12 Tf (Hi) Tj ET Q");
const seed_djvu = framedSeed("AT&TFORM\x00\x00\x00\x16DJVUINFO\x00\x00\x00\x0A\x00\x10\x00\x10\x18\x00\x2C\x01\x16\x01");
const seed_cmap = framedSeed("1 beginbfchar <01> <0041> endbfchar");

test "RA8FW-1769: std.testing.fuzz native Zig fuzz target" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [2048]u8 = undefined;
            const input = buf[0..smith.slice(&buf)];
            fuzzExerciseAll(input);
        }
    }.one;
    const corpus = [_][]const u8{
        &seed_min_pdf,
        &seed_content,
        &seed_djvu,
        &seed_cmap,
    };
    try testing.fuzz({}, one, .{ .corpus = &corpus });
}

test "BandCanvas fillRect handles extreme i32 coordinates without overflow or DoS" {
    var pixels: [64 * 16]u8 = @splat(255);
    var canvas = try pdf.BandCanvas.init(&pixels, 64, 0, 16, 64);

    // Extreme positive/negative spans must clamp to band in O(band_height) without i32 overflow.
    canvas.fillRect(std.math.maxInt(i32) - 5, std.math.maxInt(i32) - 5, 100, 100, 0);
    canvas.fillRect(-100_000_000, -100_000_000, 200_000_000, 200_000_000, 42);
    try std.testing.expectEqual(@as(u8, 42), canvas.getPixel(0, 0));
    try std.testing.expectEqual(@as(u8, 42), canvas.getPixel(63, 15));

    // Saturating band_y + band_height does not overflow u32.
    var high_canvas = try pdf.BandCanvas.init(&pixels, 64, std.math.maxInt(u32) - 4, 16, std.math.maxInt(u32));
    try std.testing.expect(!high_canvas.inBand(0, std.math.maxInt(i32)));
    try std.testing.expect(!high_canvas.inBand(0, 0));
    high_canvas.fillRect(0, std.math.maxInt(i32), 64, 16, 12);
}

test "strokePath and fillPath survive NaN transforms and huge line widths" {
    var pixels: [32 * 32]u8 = @splat(255);
    var canvas = try pdf.BandCanvas.init(&pixels, 32, 0, 32, 32);
    var path = pdf.content.Path{};
    path.moveTo(0, 0);
    path.lineTo(10, 10);
    path.curveTo(1, 2, 3, 4, 5, 6);
    path.closePath();

    const clip = pdf.Rect{ .x0 = 0, .y0 = 0, .x1 = 32, .y1 = 32 };
    // Huge stroke width previously overflowed rad * 2 + 1 in i32.
    pdf.raster.strokePath(&canvas, &path, pdf.Matrix.identity, clip, 0, 1.0e12);
    try std.testing.expectEqual(@as(u8, 0), canvas.getPixel(5, 5));

    // Non-finite CTM must not panic or recurse into NaN edges.
    const nan_ctm = pdf.Matrix{ .a = std.math.nan(f32), .d = std.math.inf(f32) };
    pdf.raster.fillPath(&canvas, &path, nan_ctm, clip, 0, false);
    pdf.raster.strokePath(&canvas, &path, nan_ctm, clip, 0, 2.0);
}

test "DCT decoder rejects oversubscribed Huffman table without negative intCast panic" {
    // SOI + DQT (1 table) + SOF0 (8x8 gray) + DHT with oversubscribed counts[1]=10 + SOS + entropy bytes.
    const q_bytes: [64]u8 = @splat(16);
    const jpg = [_]u8{
        0xFF, 0xD8, // SOI
        0xFF, 0xDB, 0x00, 0x43, 0x00, // DQT len=67, id=0
    } ++ q_bytes ++ [_]u8{
        0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x08, 0x00, 0x08, 0x01, 0x01, 0x11, 0x00, // SOF0 8x8 1 comp
        0xFF, 0xC4, 0x00, 0x1D, 0x00, // DHT len=29 (2+1+16+10), DC table 0
        10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, // counts[1]=10 > 2^1 -> oversubscribed!
        0,  1, 2, 3, 4, 5, 6, 7, 8, 9,
        0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, // SOS
        0x00, 0x00, 0xFF, 0xD9,
    };
    var out: [128]u8 = undefined;
    try std.testing.expectError(pdf.PdfError.CorruptStream, pdf.dct.decodeBaseline(&jpg, &out));
}

test "security.hashR6 safely clamps >127B password and >48B user_key" {
    const long_pw: [200]u8 = @splat('A');
    const long_uk: [64]u8 = @splat('B');
    const salt = [8]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const h_clamped = pdf.security.hashR6(&long_pw, &salt, &long_uk);
    const h_exact = pdf.security.hashR6(long_pw[0..127], &salt, long_uk[0..48]);
    try std.testing.expectEqualSlices(u8, &h_exact, &h_clamped);
}
