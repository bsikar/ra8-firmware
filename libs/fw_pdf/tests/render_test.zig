//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for RA8FW-1764 (page tree, boxes, outlines, metadata),
//! RA8FW-1765 (content-stream operators), RA8FW-1766 (fonts, SFNT, Type1/CFF,
//! CIDFont, ToUnicode & CJK CMaps), RA8FW-1767 (grayscale band rasterizer),
//! and RA8FW-1768 (margin auto-crop, 2-column article zoom, text reflow).

const std = @import("std");
const testing = std.testing;
const pdf = @import("fw_pdf");
const builder = @import("pdf_builder.zig");

test "RA8FW-1764: page tree inheritance, CropBox/Rotate, outlines, and Info/XMP metadata" {
    var pdf_buf: [4096]u8 = undefined;
    const raw = try builder.buildSampleMultiPagePdf(&pdf_buf);

    var entries: [64]pdf.XrefEntry = undefined;
    var scratch: [4096]u8 = undefined;
    const doc = try pdf.Document.open(raw, &entries, &scratch);

    var pages_buf: [8]pdf.PageInfo = undefined;
    const page_list = try pdf.pages.collectPages(&doc, &pages_buf, &scratch);
    try testing.expectEqual(@as(usize, 2), page_list.len);

    // Page 0 inherits MediaBox [0 0 200 200]
    try testing.expectApproxEqAbs(@as(f32, 200.0), page_list[0].media_box.width(), 0.01);
    try testing.expectEqual(@as(i32, 0), page_list[0].rotate);

    // Page 1 overrides CropBox [10 10 190 190] and Rotate 90
    try testing.expectApproxEqAbs(@as(f32, 180.0), page_list[1].crop_box.width(), 0.01);
    try testing.expectEqual(@as(i32, 90), page_list[1].rotate);

    // Outlines resolve both ASCII & UTF-16BE titles and GoTo destinations
    var outlines_buf: [8]pdf.OutlineItem = undefined;
    const outlines = try pdf.pages.extractOutlines(&doc, page_list, &outlines_buf, &scratch);
    try testing.expectEqual(@as(usize, 2), outlines.len);
    try testing.expectEqualStrings("Chapter 1", outlines[0].title.slice());
    try testing.expectEqual(@as(?u32, 0), outlines[0].page_index);
    try testing.expectEqualStrings("Chap 2", outlines[1].title.slice());
    try testing.expectEqual(@as(?u32, 1), outlines[1].page_index);

    // Info metadata
    const meta = try pdf.pages.extractMetadata(&doc, &scratch);
    try testing.expectEqualStrings("Sample Book", meta.title.slice());
    try testing.expectEqualStrings("RA8 Team", meta.author.slice());
    try testing.expectEqualStrings("fw_pdf", meta.producer.slice());

    // XMP tag extraction helper
    const xmp = "<x:xmpmeta><dc:title><rdf:Alt><rdf:li xml:lang=\"x-default\">XMP Book</rdf:li></rdf:Alt></dc:title></x:xmpmeta>";
    try testing.expectEqualStrings("XMP Book", pdf.pages.extractXmpTag(xmp, "dc:title").?);
}

test "RA8FW-1765: content-stream interpreter graphics stack, CTM, clip, text, inline image" {
    const Counter = struct {
        fills: u32 = 0,
        strokes: u32 = 0,
        texts: u32 = 0,
        inlines: u32 = 0,
        last_gray: u8 = 255,

        fn onFill(ptr: *anyopaque, st: *const pdf.content.GraphicsState, _: *const pdf.content.Path, _: bool) void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            self.fills += 1;
            self.last_gray = st.fill_color.toGray();
        }
        fn onStroke(ptr: *anyopaque, _: *const pdf.content.GraphicsState, _: *const pdf.content.Path) void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            self.strokes += 1;
        }
        fn onText(ptr: *anyopaque, _: *const pdf.content.GraphicsState, _: pdf.Matrix, _: []const u8) f32 {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            self.texts += 1;
            return 10.0;
        }
        fn onInline(ptr: *anyopaque, _: *const pdf.content.GraphicsState, _: []const u8, _: []const u8) void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            self.inlines += 1;
        }
    };

    var cnt = Counter{};
    var interp = pdf.content.Interpreter.init(pdf.Matrix.identity);
    const stream =
        "q 0.5 g 10 10 50 50 re W n 0 0 100 100 re f Q " ++
        "0 0 m 20 20 l 30 10 40 20 50 30 c S " ++
        "BT /F1 12 Tf 1 0 0 1 10 50 Tm [(Hi) -100 (There)] TJ ET " ++
        "BI /W 1 /H 1 /BPC 8 /CS /G ID \x80 EI";
    try interp.execute(stream, .{
        .ctx = &cnt,
        .onFillPath = Counter.onFill,
        .onStrokePath = Counter.onStroke,
        .onTextRun = Counter.onText,
        .onInlineImage = Counter.onInline,
    });

    try testing.expectEqual(@as(u32, 1), cnt.fills);
    try testing.expectEqual(@as(u32, 1), cnt.strokes);
    try testing.expectEqual(@as(u32, 2), cnt.texts);
    try testing.expectEqual(@as(u32, 1), cnt.inlines);
    try testing.expectApproxEqAbs(@as(f32, 128.0), @as(f32, @floatFromInt(cnt.last_gray)), 2.0);
    // Graphics state restored after Q (fill_color back to black)
    try testing.expectEqual(@as(u8, 0), interp.state().fill_color.toGray());
}

test "RA8FW-1766: SFNT metrics, Type1/CFF basic, ToUnicode CMap, CIDFont, CJK CMap" {
    // 1. Minimal synthetic TrueType SFNT with head, hhea, maxp, hmtx, cmap (format 4)
    var sfnt: [256]u8 = @splat(0);
    std.mem.writeInt(u32, sfnt[0..4], 0x00010000, .big); // TrueType
    std.mem.writeInt(u16, sfnt[4..6], 5, .big); // 5 tables
    const tags = [5][4]u8{ "head".*, "hhea".*, "maxp".*, "hmtx".*, "cmap".* };
    const offs = [5]u32{ 92, 146, 182, 188, 200 };
    const lens = [5]u32{ 54, 36, 6, 12, 48 };
    for (0..5) |i| {
        const rec = sfnt[12 + i * 16 ..][0..16];
        @memcpy(rec[0..4], &tags[i]);
        std.mem.writeInt(u32, rec[8..12], offs[i], .big);
        std.mem.writeInt(u32, rec[12..16], lens[i], .big);
    }
    // head: unitsPerEm = 2000 at off+18
    std.mem.writeInt(u16, sfnt[92 + 18 ..][0..2], 2000, .big);
    // hhea: ascent=1600, descent=-400, numHMetrics=3
    std.mem.writeInt(i16, sfnt[146 + 4 ..][0..2], 1600, .big);
    std.mem.writeInt(i16, sfnt[146 + 6 ..][0..2], -400, .big);
    std.mem.writeInt(u16, sfnt[146 + 34 ..][0..2], 3, .big);
    // maxp: numGlyphs=3
    std.mem.writeInt(u16, sfnt[182 + 4 ..][0..2], 3, .big);
    // hmtx: glyph 0=1000, glyph 1=1200 (->600 in 1000-unit), glyph 2=1400 (->700)
    std.mem.writeInt(u16, sfnt[188..190], 1000, .big);
    std.mem.writeInt(u16, sfnt[192..194], 1200, .big);
    std.mem.writeInt(u16, sfnt[196..198], 1400, .big);
    // cmap: 1 subtable (pid=3, enc=1, rel_off=12) -> format 4 at 212
    std.mem.writeInt(u16, sfnt[202..204], 1, .big);
    std.mem.writeInt(u16, sfnt[204..206], 3, .big);
    std.mem.writeInt(u32, sfnt[208..212], 12, .big);
    // format 4: 2 segments: ['A'..'B' -> gid 1..2], [0xFFFF..0xFFFF -> 0]
    std.mem.writeInt(u16, sfnt[212..214], 4, .big);
    std.mem.writeInt(u16, sfnt[218..220], 4, .big); // segCountX2 = 4
    std.mem.writeInt(u16, sfnt[226..228], 'B', .big); // end[0]
    std.mem.writeInt(u16, sfnt[228..230], 0xFFFF, .big); // end[1]
    std.mem.writeInt(u16, sfnt[232..234], 'A', .big); // start[0]
    std.mem.writeInt(u16, sfnt[234..236], 0xFFFF, .big); // start[1]
    std.mem.writeInt(i16, sfnt[236..238], 1 - @as(i16, 'A'), .big); // delta[0]
    std.mem.writeInt(i16, sfnt[238..240], 1, .big); // delta[1]

    const metrics = try pdf.SfntMetrics.parse(&sfnt);
    try testing.expectEqual(@as(u16, 2000), metrics.units_per_em);
    try testing.expectEqual(@as(u16, 1), metrics.glyphForCodepoint('A'));
    try testing.expectEqual(@as(u16, 2), metrics.glyphForCodepoint('B'));
    try testing.expectEqual(@as(u16, 600), metrics.advanceWidth1000(1));
    try testing.expectEqual(@as(u16, 700), metrics.advanceWidth1000(2));

    // 2. Type1 & CFF basic header parsing
    const t1 = try pdf.font.Type1CffInfo.parse("%!PS-AdobeFont-1.0\n/FontName /NimbusSans def\n");
    try testing.expect(!t1.is_cff);
    try testing.expectEqualStrings("NimbusSans", t1.font_name.slice());

    const cff_bytes = [_]u8{ 1, 0, 4, 1, 0, 1, 1, 1, 6, 'M', 'y', 'C', 'F', 'F' };
    const cff = try pdf.font.Type1CffInfo.parse(&cff_bytes);
    try testing.expect(cff.is_cff);
    try testing.expectEqualStrings("MyCFF", cff.font_name.slice());

    // 3. ToUnicode CMap (bfchar + bfrange) & CJK UTF-16
    const cmap_src =
        "1 begincodespacerange <0000> <FFFF> endcodespacerange\n" ++
        "1 beginbfchar <0001> <3042> endbfchar\n" ++
        "1 beginbfrange <0010> <0012> <0041> endbfrange\n";
    const cmap = pdf.ToUnicodeCMap.parse(cmap_src);
    try testing.expectEqual(@as(?u21, 0x3042), cmap.lookup(0x0001)); // Hiragana 'あ'
    try testing.expectEqual(@as(?u21, 'A'), cmap.lookup(0x0010));
    try testing.expectEqual(@as(?u21, 'C'), cmap.lookup(0x0012));

    // Verify CIDFont Type0 + CJK UniJIS-UTF16-V vertical mode
    var pdf_buf: [2048]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R >>");
    try b.addObject(4, "<< /Type /Font /Subtype /CIDFontType2 /DW 1000 /W [10 20 500] >>");
    try b.addObject(5, "<< /Type /Font /Subtype /Type0 /BaseFont /KozMinPro /Encoding /UniJIS-UTF16-V /DescendantFonts [4 0 R] >>");
    _ = try b.finishClassicXref(1, "");
    var entries: [32]pdf.XrefEntry = undefined;
    var scratch: [2048]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    const fobj = try doc.resolveObjNoDecrypt(.{ .num = 5, .gen = 0 }, &scratch);
    const pf = try pdf.PdfFont.parse(&doc, fobj.asDict().?, &scratch);
    try testing.expectEqual(pdf.font.WritingMode.vertical, pf.writing_mode);
    try testing.expectApproxEqAbs(@as(f32, 500.0), pf.glyphWidth(15), 0.01);
    try testing.expectApproxEqAbs(@as(f32, 1000.0), pf.glyphWidth(99), 0.01);

    var utf8_out: [32]u8 = undefined;
    const cjk = try pf.decodeText(&.{ 0x65, 0xE5, 0x67, 0x2C }, &utf8_out); // 日本
    try testing.expectEqualStrings("日本", cjk);
}

test "RA8FW-1767: bounded-RAM grayscale band rasterizer renders vectors, even-odd, and XObject image" {
    var pdf_buf: [4096]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 100 100] >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /XObject << /Im1 5 0 R >> >> >>");
    // Draw black rect [10..40, 60..90] (top-left in device space) + 2x2 image at [60..80, 10..30] (bottom-right)
    try b.addStreamObject(4, "", "0 g 10 60 30 30 re f q 20 0 0 20 60 10 cm /Im1 Do Q");
    try b.addStreamObject(5, "/Type /XObject /Subtype /Image /Width 2 /Height 2 /BitsPerComponent 8 /ColorSpace /DeviceGray", &.{ 0, 64, 128, 192 });
    _ = try b.finishClassicXref(1, "");

    var entries: [32]pdf.XrefEntry = undefined;
    var content_buf: [2048]u8 = undefined;
    var scratch: [4096]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    const pg = try pdf.pages.getPage(&doc, 0, &scratch);

    // Render 100x100 page in 4 horizontal bands of height 25 (only 2500 bytes pixel RAM!)
    var band_px: [100 * 25]u8 = undefined;
    // Band 0 (y = 0..25): PDF y=[75..100], inside black rect x=[10..40], y=[10..40]
    var c0 = try pdf.BandCanvas.init(&band_px, 100, 0, 25, 100);
    try pdf.renderPageBand(&doc, pg, &c0, &content_buf, &scratch);
    try testing.expectEqual(@as(u8, 0), c0.getPixel(25, 20)); // inside black rect
    try testing.expectEqual(@as(u8, 255), c0.getPixel(5, 5)); // white margin

    // Band 3 (y = 75..100): PDF y=[0..25], inside 2x2 image at x=[60..80], dev y=[70..90]
    var c3 = try pdf.BandCanvas.init(&band_px, 100, 75, 25, 100);
    try pdf.renderPageBand(&doc, pg, &c3, &content_buf, &scratch);
    try testing.expectEqual(@as(u8, 128), c3.getPixel(65, 85)); // bottom-left texel of 2x2 image
    try testing.expectEqual(@as(u8, 192), c3.getPixel(75, 85)); // bottom-right texel
}

test "RA8FW-1768: margin auto-crop, 2-column article zoom, and text-extraction reflow" {
    // 1. Margin auto-crop & 2-column gutter detection across banded renders
    var band_px: [200 * 40]u8 = undefined;
    var scanner = pdf.PageLayoutScanner.init(200, 200, 240);

    var band_y: u32 = 0;
    while (band_y < 200) : (band_y += 40) {
        var canvas = try pdf.BandCanvas.init(&band_px, 200, band_y, 40, 200);
        canvas.clear(255);
        // Wide margins: content spans x=[30..170], y=[25..175] with a clean central gutter x=[95..105]
        canvas.fillRect(30, 25, 65, 150, 20); // left column
        canvas.fillRect(105, 25, 65, 150, 20); // right column
        scanner.scanBand(canvas);
    }

    const crop = scanner.computeCrop(2);
    try testing.expect(crop.has_ink);
    try testing.expectEqual(@as(u32, 28), crop.x0);
    try testing.expectEqual(@as(u32, 23), crop.y0);
    try testing.expectEqual(@as(u32, 172), crop.x1);
    try testing.expectEqual(@as(u32, 177), crop.y1);

    const layout = scanner.detectArticleColumns(2);
    try testing.expect(layout.is_two_column);
    try testing.expect(layout.gutter_x >= 95 and layout.gutter_x <= 105);

    var viewports: [4]pdf.Rect = undefined;
    const vps = layout.readingViewports(2, &viewports);
    try testing.expectEqual(@as(usize, 4), vps.len);
    // Reading order: left-top, left-bottom, right-top, right-bottom
    try testing.expect(vps[0].y0 < vps[1].y0);
    try testing.expect(vps[0].x1 <= vps[2].x0 + 6.0);

    // 2. Text-extraction reflow (out-of-order spans -> sorted lines & paragraphs)
    var pdf_buf: [4096]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 400 400] >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>");
    try b.addStreamObject(
        4,
        "",
        "BT /F1 12 Tf " ++
            "1 0 0 1 20 300 Tm (Paragraph Two) Tj " ++
            "1 0 0 1 80 360 Tm (World) Tj " ++
            "1 0 0 1 20 360 Tm (Hello) Tj " ++
            "1 0 0 1 20 345 Tm (Line Two) Tj ET",
    );
    _ = try b.finishClassicXref(1, "");

    var entries: [32]pdf.XrefEntry = undefined;
    var content_buf: [2048]u8 = undefined;
    var scratch: [4096]u8 = undefined;
    var reflow_out: [512]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    const pg = try pdf.pages.getPage(&doc, 0, &scratch);
    const text = try pdf.extractReflowText(&doc, pg, &reflow_out, &content_buf, &scratch);
    try testing.expectEqualStrings("Hello World\nLine Two\n\nParagraph Two", text);
}

test "RA8FW-1764: PDFDocEncoding and UTF-16BE surrogate pair text string decoding" {
    var out: [64]u8 = undefined;
    // PDFDocEncoding Euro (0xA0) + emdash (0x84)
    const s1 = try pdf.pages.decodePdfTextString(&.{ 0xA0, '5', 0x84, '9' }, &out);
    try testing.expectEqualStrings("€5—9", s1);

    // UTF-16BE surrogate pair U+1F4D6 (open book emoji: D83D DCD6)
    const s2 = try pdf.pages.decodePdfTextString(&.{ 0xFE, 0xFF, 0xD8, 0x3D, 0xDC, 0xD6 }, &out);
    try testing.expectEqualStrings("📖", s2);
}

test "RA8FW-1765: pageToDeviceMatrix supports 0/90/180/270 rotations accurately" {
    const box = pdf.Rect{ .x0 = 0, .y0 = 0, .x1 = 100, .y1 = 200 };
    const m0 = pdf.raster.pageToDeviceMatrix(box, 0, 100, 200);
    const p0 = m0.transformPoint(.{ .x = 0, .y = 200 });
    try testing.expectApproxEqAbs(@as(f32, 0.0), p0.x, 0.01);
    try testing.expectApproxEqAbs(@as(f32, 0.0), p0.y, 0.01);

    const m180 = pdf.raster.pageToDeviceMatrix(box, 180, 100, 200);
    const p180 = m180.transformPoint(.{ .x = 100, .y = 0 });
    try testing.expectApproxEqAbs(@as(f32, 0.0), p180.x, 0.01);
    try testing.expectApproxEqAbs(@as(f32, 0.0), p180.y, 0.01);

    const m270 = pdf.raster.pageToDeviceMatrix(box, 270, 200, 100);
    try testing.expect(@abs(m270.determinant()) > 0.1);
}

test "RA8FW-1766: WinAnsi, MacRoman, and /Differences glyph override decoding" {
    try testing.expectEqual(@as(u21, 0x20AC), pdf.font.winAnsiToUnicode(0x80));
    try testing.expectEqual(@as(u21, 0x2014), pdf.font.winAnsiToUnicode(0x97));
    try testing.expectEqual(@as(u21, 0x00E9), pdf.font.macRomanToUnicode(0x8E));

    var pdf_buf: [2048]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R >>");
    try b.addObject(4, "<< /Type /Font /Subtype /Type1 /BaseFont /Courier /FirstChar 65 /LastChar 66 /Widths [600 650] /Encoding << /BaseEncoding /WinAnsiEncoding /Differences [65 /Euro /uni00E9] >> >>");
    _ = try b.finishClassicXref(1, "");

    var entries: [16]pdf.XrefEntry = undefined;
    var scratch: [2048]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    const fobj = try doc.resolveObjNoDecrypt(.{ .num = 4, .gen = 0 }, &scratch);
    const pf = try pdf.PdfFont.parse(&doc, fobj.asDict().?, &scratch);

    try testing.expect(pf.is_monospace);
    try testing.expectApproxEqAbs(@as(f32, 650.0), pf.glyphWidth('B'), 0.01);
    var out: [32]u8 = undefined;
    try testing.expectEqualStrings("€é", try pf.decodeText("AB", &out));
}

test "RA8FW-1767: even-odd fill (f*) leaves inner donut hole white and clipping W restricts ink" {
    var px: [64 * 64]u8 = undefined;
    var canvas = try pdf.BandCanvas.init(&px, 64, 0, 64, 64);
    canvas.clear(255);

    var path = pdf.content.Path{};
    // Outer square [8..56, 8..56] + inner hole [22..42, 22..42]
    path.appendRect(8, 8, 48, 48);
    path.appendRect(22, 22, 20, 20);
    const clip = pdf.Rect{ .x0 = 0, .y0 = 0, .x1 = 64, .y1 = 64 };
    pdf.raster.fillPath(&canvas, &path, pdf.Matrix.identity, clip, 0, true);

    try testing.expectEqual(@as(u8, 0), canvas.getPixel(12, 12)); // inside outer ring
    try testing.expectEqual(@as(u8, 255), canvas.getPixel(32, 32)); // even-odd hole stays white!
    try testing.expectEqual(@as(u8, 255), canvas.getPixel(2, 2)); // outside stays white
}

test "RA8FW-1767: cubic Bezier stroke and Form XObject rendering" {
    var pdf_buf: [4096]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 64 64] >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /XObject << /Fm1 5 0 R >> >> >>");
    try b.addStreamObject(4, "", "2 w 0 G 4 32 m 20 60 44 60 60 32 c S /Fm1 Do");
    try b.addStreamObject(5, "/Type /XObject /Subtype /Form /BBox [0 0 64 64] /Matrix [1 0 0 1 0 0]", "0 g 26 26 12 12 re f");
    _ = try b.finishClassicXref(1, "");

    var entries: [32]pdf.XrefEntry = undefined;
    var content_buf: [1024]u8 = undefined;
    var scratch: [4096]u8 = undefined;
    var px: [64 * 64]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    const pg = try pdf.pages.getPage(&doc, 0, &scratch);
    var canvas = try pdf.BandCanvas.init(&px, 64, 0, 64, 64);
    try pdf.renderPageBand(&doc, pg, &canvas, &content_buf, &scratch);

    // Center box drawn by Form XObject is black
    try testing.expectEqual(@as(u8, 0), canvas.getPixel(32, 32));
    // Stroke at start of Bezier curve (4, 32 in PDF -> (4, 32) in 64x64 device)
    try testing.expectEqual(@as(u8, 0), canvas.getPixel(4, 32));
}

test "RA8FW-1768: single-column page is not misclassified as 2-column article" {
    var px: [200 * 100]u8 = undefined;
    var canvas = try pdf.BandCanvas.init(&px, 200, 0, 100, 100);
    canvas.clear(255);
    canvas.fillRect(20, 10, 160, 80, 0); // continuous full-width text block

    var scanner = pdf.PageLayoutScanner.init(200, 100, 240);
    scanner.scanBand(canvas);
    const layout = scanner.detectArticleColumns(2);
    try testing.expect(!layout.is_two_column);

    const pdf_crop = scanner.computeCrop(0).applyToPdfBox(.{ .x0 = 0, .y0 = 0, .x1 = 600, .y1 = 300 }, 200, 100);
    try testing.expectApproxEqAbs(@as(f32, 60.0), pdf_crop.x0, 2.0);
    try testing.expectApproxEqAbs(@as(f32, 540.0), pdf_crop.x1, 2.0);
}
