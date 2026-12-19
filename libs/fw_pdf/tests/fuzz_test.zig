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
