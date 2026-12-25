//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core unit & conformance tests for RA8FW-1761 (lexer, xref, ObjStm,
//! incremental updates), RA8FW-1762 (all stream filters & predictors),
//! and RA8FW-1763 (RC4/AES-128/AES-256 Standard Security Handler).

const std = @import("std");
const testing = std.testing;
const pdf = @import("fw_pdf");
const builder = @import("pdf_builder.zig");

test "RA8FW-1761: lexer handles literal strings, hex strings, escaped names, dicts, refs" {
    var lex = pdf.lexer.Lexer.init("<< /Key#20Name (Hello (World)\\n\\101) /Hex <48 69 4> /Ref 12 0 R /Arr [1 -2.5 true null] >>");
    const val = try lex.parseValue(0);
    const dict = val.asDict().?;

    const s1 = (try pdf.lexer.dictLookup(dict, "Key Name")).?.asString().?;
    var out: [64]u8 = undefined;
    try testing.expectEqualStrings("Hello (World)\nA", try s1.decode(&out));

    const s2 = (try pdf.lexer.dictLookup(dict, "Hex")).?.asString().?;
    try testing.expectEqualSlices(u8, &.{ 0x48, 0x69, 0x40 }, try s2.decode(&out));

    const r = (try pdf.lexer.dictLookup(dict, "Ref")).?.asRef().?;
    try testing.expectEqual(@as(u32, 12), r.num);
    try testing.expectEqual(@as(u16, 0), r.gen);

    const arr = (try pdf.lexer.dictLookup(dict, "Arr")).?.asArray().?;
    var it = pdf.lexer.ArrayIter.init(arr);
    try testing.expectEqual(@as(i64, 1), (try it.next()).?.asInt().?);
    try testing.expectApproxEqAbs(@as(f64, -2.5), (try it.next()).?.asFloat().?, 1e-6);
    try testing.expectEqual(true, (try it.next()).?.asBool().?);
    try testing.expect((try it.next()).? == .null_val);
}

test "RA8FW-1761: incremental update overrides object via /Prev chain" {
    var pdf_buf: [4096]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>");
    try b.addObject(4, "<< /Title (Old Title) >>");
    const prev_xref = try b.finishClassicXref(1, "/Info 4 0 R");

    // Incremental update: override object 4 with new title and link via /Prev
    const new_obj4_off = b.pos;
    try b.write("4 0 obj\n<< /Title (Updated Title) >>\nendobj\n");
    const new_xref = b.pos;
    try b.writeFmt("xref\n4 1\n{d:0>10} 00000 n \ntrailer\n<< /Size 5 /Root 1 0 R /Info 4 0 R /Prev {d} >>\nstartxref\n{d}\n%%EOF\n", .{
        new_obj4_off, prev_xref, new_xref,
    });

    var xref_entries: [64]pdf.XrefEntry = undefined;
    var scratch: [4096]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &xref_entries, &scratch);
    try testing.expectEqual(@as(u8, 2), doc.update_count);

    const meta = try pdf.pages.extractMetadata(&doc, &scratch);
    try testing.expectEqualStrings("Updated Title", meta.title.slice());
}

test "RA8FW-1761: PDF 1.5 XRef stream with PNG Up predictor and ObjStm compressed objects" {
    var pdf_buf: [8192]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "2.0");

    // Object 1: ObjStm holding obj 2 (Catalog) and obj 3 (Pages)
    const obj2_str = "<< /Type /Catalog /Pages 3 0 R >>";
    const obj3_str = "<< /Type /Pages /Kids [4 0 R] /Count 1 /MediaBox [0 0 150 200] >>";
    var objstm_plain: [256]u8 = undefined;
    const hdr = try std.fmt.bufPrint(&objstm_plain, "2 0 3 {d} ", .{obj2_str.len + 1});
    const first_off = hdr.len;
    @memcpy(objstm_plain[first_off .. first_off + obj2_str.len], obj2_str);
    objstm_plain[first_off + obj2_str.len] = '\n';
    const obj3_pos = first_off + obj2_str.len + 1;
    @memcpy(objstm_plain[obj3_pos .. obj3_pos + obj3_str.len], obj3_str);
    const objstm_raw = objstm_plain[0 .. obj3_pos + obj3_str.len];

    var objstm_zlib: [512]u8 = undefined;
    const objstm_comp = try pdf.flate.zlibCompressStored(objstm_raw, &objstm_zlib);
    var extra_dict: [128]u8 = undefined;
    const dstr = try std.fmt.bufPrint(&extra_dict, "/Type /ObjStm /N 2 /First {d} /Filter /FlateDecode", .{first_off});
    try b.addStreamObject(1, dstr, objstm_comp);

    // Object 4: Regular Page object
    try b.addObject(4, "<< /Type /Page /Parent 3 0 R >>");

    // Object 5: XRef stream covering objects 0..5, W=[1 2 1], PNG Up predictor (12)
    const xref_off = b.pos;
    const rows: [6][4]u8 = .{
        .{ 0, 0, 0, 255 }, // obj 0 free
        .{ 1, @truncate(b.offsets[1] >> 8), @truncate(b.offsets[1]), 0 }, // obj 1 ObjStm
        .{ 2, 0, 1, 0 }, // obj 2 compressed in ObjStm 1 idx 0
        .{ 2, 0, 1, 1 }, // obj 3 compressed in ObjStm 1 idx 1
        .{ 1, @truncate(b.offsets[4] >> 8), @truncate(b.offsets[4]), 0 }, // obj 4 Page
        .{ 1, @truncate(xref_off >> 8), @truncate(xref_off), 0 }, // obj 5 XRef
    };
    // Apply PNG Up filter (type 2) per 4-byte row
    var png_rows: [6 * 5]u8 = undefined;
    for (0..6) |r| {
        png_rows[r * 5] = 2;
        for (0..4) |c| {
            const up: u8 = if (r > 0) rows[r - 1][c] else 0;
            png_rows[r * 5 + 1 + c] = rows[r][c] -% up;
        }
    }
    var xref_zlib: [256]u8 = undefined;
    const xref_comp = try pdf.flate.zlibCompressStored(&png_rows, &xref_zlib);
    try b.addStreamObject(
        5,
        "/Type /XRef /Size 6 /Root 2 0 R /W [1 2 1] /Filter /FlateDecode /DecodeParms << /Predictor 12 /Columns 4 >>",
        xref_comp,
    );
    try b.writeFmt("startxref\n{d}\n%%EOF\n", .{xref_off});

    var entries: [32]pdf.XrefEntry = undefined;
    var scratch: [8192]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    try testing.expectEqual(@as(u8, 2), doc.version.major);
    try testing.expectEqual(@as(u8, 0), doc.version.minor);

    const n_pages = try pdf.pages.countPages(&doc, &scratch);
    try testing.expectEqual(@as(u32, 1), n_pages);
    const pg = try pdf.pages.getPage(&doc, 0, &scratch);
    try testing.expectApproxEqAbs(@as(f32, 150.0), pg.media_box.width(), 0.01);
}

test "RA8FW-1762: ASCIIHex, ASCII85, RunLength, Flate+Predictors, LZW, DCT, CCITT" {
    var out: [1024]u8 = undefined;
    var scratch: [1024]u8 = undefined;

    // ASCIIHex
    const ah = try pdf.filters.decodeAsciiHex("48 65 6C 6C 6F>", &out);
    try testing.expectEqualStrings("Hello", ah);

    // ASCII85 (standard "Man " -> "9jqo^" and "z" -> 4 NULs)
    const a85 = try pdf.filters.decodeAscii85("9jqo^ z~>", &out);
    try testing.expectEqualSlices(u8, "Man \x00\x00\x00\x00", a85);

    // RunLengthDecode: 2 literal bytes "AB", 4x 'X' (257-4=253), EOD 128
    const rle = try pdf.filters.decodeRunLength(&.{ 1, 'A', 'B', 253, 'X', 128 }, &out);
    try testing.expectEqualStrings("ABXXXX", rle);

    // FlateDecode (fixed Huffman RFC 1951 "Hello World" zlib stream)
    const zlib_hello = [_]u8{ 0x78, 0x9C, 0xF3, 0x48, 0xCD, 0xC9, 0xC9, 0x57, 0x08, 0xCF, 0x2F, 0xCA, 0x49, 0x01, 0x00, 0x18, 0x0B, 0x04, 0x1D };
    const fl = try pdf.flate.inflateZlib(&zlib_hello, &out);
    try testing.expectEqualStrings("Hello World", fl);

    // PNG Sub + Paeth predictors
    const png_pred = [_]u8{
        1, 10, 5, 5, // row 0 Sub -> [10, 15, 20]
        4, 2, 1, 1, // row 1 Paeth -> [12, 16, 21]
    };
    const unpred = try pdf.filters.applyPredictor(&png_pred, .{ .predictor = 15, .columns = 3 }, &out);
    try testing.expectEqualSlices(u8, &.{ 10, 15, 20, 12, 16, 21 }, unpred);

    // TIFF Predictor 2
    const tiff_pred = [_]u8{ 10, 5, 2, 100, 10, 5 };
    const untiff = try pdf.filters.applyPredictor(&tiff_pred, .{ .predictor = 2, .columns = 3 }, &out);
    try testing.expectEqualSlices(u8, &.{ 10, 15, 17, 100, 110, 115 }, untiff);

    // LZWDecode (9-bit MSB: Clear=256, 'A'=65, 'B'=66, 258="AB", EOD=257)
    // Bits: 100000000 001000001 001000010 100000010 100000001 (45 bits -> 6 bytes)
    const lzw_in = [_]u8{ 0x80, 0x10, 0x48, 0x50, 0x28, 0x08 };
    const lzw_out = try pdf.filters.decodeLzw(&lzw_in, 1, &out);
    try testing.expectEqualStrings("ABAB", lzw_out);

    // DCTDecode baseline 8x8 grayscale JPEG
    var jpg_buf: [512]u8 = undefined;
    const jpg = try builder.buildMinimalGrayJpeg(&jpg_buf);
    const dct_res = try pdf.dct.decodeBaseline(jpg, &out);
    try testing.expectEqual(@as(u16, 8), dct_res.info.width);
    try testing.expectEqual(@as(u16, 8), dct_res.info.height);
    try testing.expectEqual(@as(usize, 64), dct_res.bytes.len);
    try testing.expectEqual(@as(u8, 128), dct_res.bytes[0]);

    // CCITTFaxDecode Group 3 1D: 8 columns, 2 white (0111) + 4 black (011) + 2 white (0111)
    // Bits: 0111_011_0 111_00000 -> 0x76, 0xE0
    const g3_in = [_]u8{ 0x76, 0xE0 };
    const g3_out = try pdf.ccitt.decode(&g3_in, .{ .k = 0, .columns = 8, .rows = 1, .black_is_1 = true }, &out);
    try testing.expectEqualSlices(u8, &.{0b00111100}, g3_out);

    // CCITTFaxDecode Group 4 (K=-1): 2 rows of 8 cols:
    // Row 0: H-mode (001) + 2 white (0111) + 4 black (011) + V0 (1) to end -> 001_0111_0 11_1_...
    // Row 1: V0 (1), V0 (1), V0 (1) copies row 0 identically!
    // Bits: 00101110 11111100 -> 0x2E, 0xFC
    const g4_in = [_]u8{ 0x2E, 0xFC };
    const g4_out = try pdf.ccitt.decode(&g4_in, .{ .k = -1, .columns = 8, .rows = 2, .black_is_1 = true }, &out);
    try testing.expectEqualSlices(u8, &.{ 0b00111100, 0b00111100 }, g4_out);

    // Multi-filter chain: ASCIIHex -> FlateDecode
    var hex_zlib: [128]u8 = undefined;
    const hz = try builder.hexEncode(&zlib_hello, &hex_zlib);
    const chained = try pdf.filters.decodeStreamChain(hz, "/Filter [/ASCIIHexDecode /FlateDecode]", &out, &scratch);
    try testing.expectEqualStrings("Hello World", chained);
}

test "RA8FW-1763: Standard Security Handler RC4-128, AES-128, and AES-256 (R5 & R6)" {
    const file_id = "0123456789ABCDEF";
    const o_val: [32]u8 = @splat(0xAA);
    const p_val: i32 = -4;

    // 1. V=4 / R=4 AES-128 with user password "secret"
    var key16: [16]u8 = undefined;
    pdf.security.deriveFileKeyR2to4("secret", &o_val, p_val, file_id, 4, 16, true, &key16);
    var md5 = std.crypto.hash.Md5.init(.{});
    md5.update(&pdf.security.pdf_padding);
    md5.update(file_id);
    var u_val: [32]u8 = @splat(0);
    md5.final(u_val[0..16]);
    for (0..20) |round| {
        var rk: [16]u8 = undefined;
        for (0..16) |i| rk[i] = key16[i] ^ @as(u8, @intCast(round));
        var next: [16]u8 = undefined;
        pdf.security.rc4Apply(&rk, u_val[0..16], &next);
        @memcpy(u_val[0..16], &next);
    }

    var o_hex: [64]u8 = undefined;
    var u_hex: [64]u8 = undefined;
    var dict_buf: [512]u8 = undefined;
    const dict_r4 = try std.fmt.bufPrint(
        &dict_buf,
        "/Filter /Standard /V 4 /R 4 /Length 128 /P -4 /O <{s}> /U <{s}> /CF << /StdCF << /CFM /AESV2 >> >> /StmF /StdCF /StrF /StdCF",
        .{ try builder.hexEncode(&o_val, &o_hex), try builder.hexEncode(&u_val, &u_hex) },
    );

    var sec4 = try pdf.security.SecurityHandler.parseEncryptDict(dict_r4, file_id);
    try testing.expectError(pdf.PdfError.InvalidPassword, sec4.authenticateUser("wrong"));
    try sec4.authenticateUser("secret");

    // Encrypt and decrypt an object payload with AES-128-CBC
    var obj_key: [16]u8 = undefined;
    _ = pdf.security.deriveObjectKey(&key16, 7, 0, true, &obj_key);
    const iv: [16]u8 = @splat(1);
    var ct_buf: [128]u8 = undefined;
    var pt_buf: [128]u8 = undefined;
    const ct = try pdf.security.aes128CbcEncryptPkcs7(obj_key, iv, "Confidential PDF Text", &ct_buf);
    const pt = try sec4.decryptStream(7, 0, ct, &pt_buf);
    try testing.expectEqualStrings("Confidential PDF Text", pt);

    // 2. V=5 / R=6 AES-256 (PDF 2.0 Algorithm 2.B) with empty password
    const file_key32: [32]u8 = @splat(0x5A);
    const val_salt = [8]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const key_salt = [8]u8{ 9, 10, 11, 12, 13, 14, 15, 16 };
    const u_hash = pdf.security.hashR6("", &val_salt, &.{});
    const k_hash = pdf.security.hashR6("", &key_salt, &.{});
    var u_buf48: [48]u8 = undefined;
    @memcpy(u_buf48[0..32], &u_hash);
    @memcpy(u_buf48[32..40], &val_salt);
    @memcpy(u_buf48[40..48], &key_salt);
    var ue32: [32]u8 = undefined;
    _ = try pdf.security.aes256CbcEncryptRaw(k_hash, @splat(0), &file_key32, &ue32);

    var u48_hex: [96]u8 = undefined;
    var ue_hex: [64]u8 = undefined;
    const dict_r6 = try std.fmt.bufPrint(
        &dict_buf,
        "/Filter /Standard /V 5 /R 6 /Length 256 /P -4 /O <{s}> /U <{s}> /UE <{s}> /CF << /StdCF << /CFM /AESV3 >> >> /StmF /StdCF /StrF /StdCF",
        .{
            try builder.hexEncode(&o_val, &o_hex),
            try builder.hexEncode(&u_buf48, &u48_hex),
            try builder.hexEncode(&ue32, &ue_hex),
        },
    );

    var sec6 = try pdf.security.SecurityHandler.parseEncryptDict(dict_r6, file_id);
    try testing.expectError(pdf.PdfError.InvalidPassword, sec6.authenticateUser("not-empty"));
    try sec6.authenticateUser("");

    const ct256 = try pdf.security.aes256CbcEncryptPkcs7(file_key32, iv, "PDF 2.0 AES-256 Stream!", &ct_buf);
    const pt256 = try sec6.decryptStream(3, 0, ct256, &pt_buf);
    try testing.expectEqualStrings("PDF 2.0 AES-256 Stream!", pt256);
}

test "RA8FW-1761: PDF header version validation and startxref scan" {
    const v17 = try pdf.xref.parseHeader("%PDF-1.7\n");
    try testing.expectEqual(@as(u8, 1), v17.major);
    try testing.expectEqual(@as(u8, 7), v17.minor);

    const v20 = try pdf.xref.parseHeader("junk prefix%PDF-2.0\n");
    try testing.expectEqual(@as(u8, 2), v20.major);
    try testing.expectEqual(@as(u8, 0), v20.minor);

    try testing.expectError(pdf.PdfError.UnsupportedVersion, pdf.xref.parseHeader("%PDF-2.1\n"));
    try testing.expectError(pdf.PdfError.InvalidHeader, pdf.xref.parseHeader("%PDF-9.9\n"));
}

test "RA8FW-1761: lexer handles comments, octal escapes, and line continuations" {
    var lex = pdf.lexer.Lexer.init("% header comment\n(Line\\\nCont\\041\\r\\n\\t\\\\\\(\\)) % trailing\n");
    const val = try lex.parseValue(0);
    var out: [64]u8 = undefined;
    try testing.expectEqualStrings("LineCont!\r\n\t\\()", try val.asString().?.decode(&out));
}

test "RA8FW-1762: FlateDecode dynamic Huffman with LZ77 overlapping run-length match" {
    const rle_zlib = [_]u8{ 0x78, 0x9C, 0x73, 0x74, 0xC4, 0x0D, 0x00, 0x67, 0x32, 0x07, 0x1D };
    var out: [512]u8 = undefined;
    const dec1 = try pdf.flate.inflateZlib(&rle_zlib, &out);
    try testing.expectEqual(@as(usize, 28), dec1.len);
    for (dec1) |b| try testing.expectEqual(@as(u8, 'A'), b);

    const dyn_zlib = [_]u8{ 0x78, 0xDA, 0xB5, 0xCE, 0xFB, 0x52, 0x82, 0x40, 0x18, 0x87, 0xE1, 0x5B, 0xF9, 0x35, 0x9D, 0x0F, 0x58, 0x5A, 0x2A, 0xD9, 0xD1, 0x24, 0xB2, 0x83, 0x65, 0x66, 0x59, 0x36, 0xD5, 0x2C, 0xF0, 0x01, 0x2B, 0xB0, 0x8B, 0x0B, 0x08, 0x58, 0xDD, 0x7B, 0xDE, 0x44, 0x7F, 0xBF, 0x33, 0xCF, 0xBC, 0x83, 0xB6, 0x6E, 0x8E, 0xB4, 0x6A, 0xB3, 0x51, 0x43, 0x9C, 0x29, 0xD2, 0xC6, 0xDC, 0xC3, 0x9C, 0x94, 0xD4, 0x7C, 0x62, 0x31, 0xCC, 0x90, 0xA5, 0x64, 0x90, 0x2D, 0x1D, 0x82, 0x53, 0x0A, 0x16, 0x71, 0x1B, 0xDD, 0xCC, 0x75, 0x23, 0x26, 0x30, 0x23, 0xC5, 0x5D, 0x6E, 0xB3, 0x94, 0x4B, 0xD1, 0xC2, 0x5E, 0xB5, 0xB6, 0x7F, 0x50, 0x6F, 0x34, 0xF5, 0x43, 0xB4, 0x2F, 0x3A, 0xC6, 0xA5, 0x79, 0xD5, 0xBD, 0xBE, 0xB9, 0xBD, 0xEB, 0xDD, 0x3F, 0xF4, 0x1F, 0x07, 0x4F, 0xC3, 0xE7, 0x97, 0xD1, 0xEB, 0xDB, 0x18, 0xCC, 0xB2, 0x1D, 0x72, 0x3D, 0x9F, 0x4F, 0x82, 0x30, 0x12, 0x32, 0x9E, 0xAA, 0x24, 0xCD, 0x66, 0x79, 0x51, 0xCE, 0xB1, 0x74, 0xBE, 0xBC, 0xB2, 0xFA, 0xB9, 0xB6, 0xB5, 0xB1, 0xA9, 0x7D, 0x9D, 0x6C, 0xBF, 0x7F, 0x7C, 0xFF, 0xFE, 0x1C, 0xB5, 0xD6, 0x77, 0x2A, 0xC7, 0xA7, 0x67, 0xBB, 0x18, 0xFA, 0x84, 0x69, 0xC6, 0xED, 0x00, 0x96, 0x92, 0xB9, 0x80, 0x2B, 0x0B, 0x4C, 0xB2, 0x28, 0x4E, 0x20, 0x17, 0x1B, 0x48, 0x17, 0x39, 0x64, 0xF3, 0x12, 0x8E, 0xF4, 0x90, 0xFB, 0x3C, 0x24, 0x74, 0xA4, 0x4A, 0xA9, 0xD0, 0x7A, 0x7A, 0x1D, 0x8A, 0x84, 0x43, 0x2A, 0x01, 0x69, 0x5C, 0x04, 0xE8, 0x1B, 0x26, 0x2C, 0x26, 0x9C, 0x04, 0x49, 0x24, 0x65, 0xEA, 0x87, 0x65, 0xE5, 0x9F, 0xF9, 0x3F, 0x2E, 0xB5, 0x78, 0x78 };
    const dec2 = try pdf.flate.inflateZlib(&dyn_zlib, &out);
    try testing.expectEqualStrings("RA8FW-1762 pure-Zig zero-heap FlateDecode dynamic Huffman verification: 0123456789 ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz !@#$%^&*()-_=+[]{}|;:',.<>?/ The quick brown fox jumps over the lazy dog while Cortex-M85 renders e-ink PDF bands smoothly. The quick brown fox jumps over the lazy dog while Cortex-M85 renders e-ink PDF bands smoothly.", dec2);
}

test "RA8FW-1762: LZWDecode EarlyChange=0 mode" {
    // Clear(256), 'X'(88), 'Y'(89), 258("XY"), EOD(257)
    // 256=100000000, 88=001011000, 89=001011001, 258=100000010, 257=100000001
    // Bytes: 10000000 00010110 00001011 00110000 00101000 00001000
    const lzw_in = [_]u8{ 0x80, 0x16, 0x0B, 0x30, 0x28, 0x08 };
    var out: [32]u8 = undefined;
    const dec = try pdf.filters.decodeLzw(&lzw_in, 0, &out);
    try testing.expectEqualStrings("XYXY", dec);
}

test "RA8FW-1762: PNG Average and Up predictors round-trip" {
    const raw = [_]u8{
        0, 10, 20, 30, // None -> [10, 20, 30]
        2, 5, 5, 5, // Up -> [15, 25, 35]
        3, 1, 2, 3, // Avg: [1+(0+15)/2=8, 2+(8+25)/2=18, 3+(18+35)/2=29]
    };
    var out: [32]u8 = undefined;
    const dec = try pdf.filters.applyPredictor(&raw, .{ .predictor = 15, .columns = 3 }, &out);
    try testing.expectEqualSlices(u8, &.{ 10, 20, 30, 15, 25, 35, 8, 18, 29 }, dec);
}

test "RA8FW-1762: CCITT Group 3 2D (K>0) mixed 1D and 2D scanlines" {
    // Row 0: EOL(000000000001) + tag=1 (1D) + 2W(0111) + 4B(011) + 2W(0111)
    // Row 1: EOL(000000000001) + tag=0 (2D) + V0(1) + V0(1) + V0(1)
    // Bits: 00000000 0001_1_011 1_011_0111 00000000 0001_0_111 -> 0x00, 0x1B, 0xB7, 0x00, 0x17
    const g3_2d = [_]u8{ 0x00, 0x1B, 0xB7, 0x00, 0x17 };
    var out: [16]u8 = undefined;
    const dec = try pdf.ccitt.decode(&g3_2d, .{ .k = 2, .columns = 8, .rows = 2, .black_is_1 = true }, &out);
    try testing.expectEqualSlices(u8, &.{ 0b00111100, 0b00111100 }, dec);
}

test "RA8FW-1763: end-to-end RC4-40 R=2 encrypted PDF document decryption" {
    const file_id = "ID1234567890ABCD";
    const o_val: [32]u8 = @splat(0x42);
    const p_val: i32 = -4;
    var key5: [5]u8 = undefined;
    pdf.security.deriveFileKeyR2to4("", &o_val, p_val, file_id, 2, 5, true, &key5);
    var u32_val: [32]u8 = undefined;
    pdf.security.rc4Apply(&key5, &pdf.security.pdf_padding, &u32_val);

    // Encrypt content stream for obj 4 gen 0
    const plain_stream = "BT /F1 12 Tf 10 50 Td (Decrypted) Tj ET";
    var obj_key: [16]u8 = undefined;
    const ok_len = pdf.security.deriveObjectKey(&key5, 4, 0, false, &obj_key);
    var enc_stream: [64]u8 = undefined;
    pdf.security.rc4Apply(obj_key[0..ok_len], plain_stream, enc_stream[0..plain_stream.len]);

    var o_hex: [64]u8 = undefined;
    var u_hex: [64]u8 = undefined;
    var id_hex: [32]u8 = undefined;
    var pdf_buf: [4096]u8 = undefined;
    var b = try builder.Builder.init(&pdf_buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 200 200] >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>");
    try b.addStreamObject(4, "", enc_stream[0..plain_stream.len]);
    var enc_dict: [512]u8 = undefined;
    const ed = try std.fmt.bufPrint(
        &enc_dict,
        "<< /Filter /Standard /V 1 /R 2 /Length 40 /P -4 /O <{s}> /U <{s}> >>",
        .{ try builder.hexEncode(&o_val, &o_hex), try builder.hexEncode(&u32_val, &u_hex) },
    );
    try b.addObject(5, ed);
    var tr_extra: [128]u8 = undefined;
    const te = try std.fmt.bufPrint(
        &tr_extra,
        "/Encrypt 5 0 R /ID [<{s}> <{s}>]",
        .{ try builder.hexEncode(file_id, &id_hex), try builder.hexEncode(file_id, &id_hex) },
    );
    _ = try b.finishClassicXref(1, te);

    var entries: [32]pdf.XrefEntry = undefined;
    var scratch: [4096]u8 = undefined;
    var content_buf: [1024]u8 = undefined;
    var text_out: [128]u8 = undefined;
    const doc = try pdf.Document.open(b.bytes(), &entries, &scratch);
    try testing.expect(doc.isEncrypted());
    try testing.expect(doc.isAuthenticated()); // auto-authenticated empty user password

    const pg = try pdf.pages.getPage(&doc, 0, &scratch);
    const extracted = try pdf.extractReflowText(&doc, pg, &text_out, &content_buf, &scratch);
    try testing.expectEqualStrings("Decrypted", extracted);
}

test "RA8FW-1763: AES-256 R=5 PDF 1.7 Extension 3 authentication and decryption" {
    const file_key32: [32]u8 = @splat(0x3C);
    const val_salt = [8]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    const key_salt = [8]u8{ 0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11 };

    var u_hash: [32]u8 = undefined;
    var h1 = std.crypto.hash.sha2.Sha256.init(.{});
    h1.update("userpw");
    h1.update(&val_salt);
    h1.final(&u_hash);

    var k_hash: [32]u8 = undefined;
    var h2 = std.crypto.hash.sha2.Sha256.init(.{});
    h2.update("userpw");
    h2.update(&key_salt);
    h2.final(&k_hash);

    var u_buf: [48]u8 = undefined;
    @memcpy(u_buf[0..32], &u_hash);
    @memcpy(u_buf[32..40], &val_salt);
    @memcpy(u_buf[40..48], &key_salt);
    var ue: [32]u8 = undefined;
    _ = try pdf.security.aes256CbcEncryptRaw(k_hash, @splat(0), &file_key32, &ue);

    const o_val: [48]u8 = @splat(0x99);
    var o_hex: [96]u8 = undefined;
    var u_hex: [96]u8 = undefined;
    var ue_hex: [64]u8 = undefined;
    var dict_buf: [512]u8 = undefined;
    const dict_r5 = try std.fmt.bufPrint(
        &dict_buf,
        "/Filter /Standard /V 5 /R 5 /Length 256 /P -4 /O <{s}> /U <{s}> /UE <{s}> /CF << /StdCF << /CFM /AESV3 >> >> /StmF /StdCF /StrF /StdCF",
        .{
            try builder.hexEncode(&o_val, &o_hex),
            try builder.hexEncode(&u_buf, &u_hex),
            try builder.hexEncode(&ue, &ue_hex),
        },
    );

    var sec5 = try pdf.security.SecurityHandler.parseEncryptDict(dict_r5, "");
    try testing.expectError(pdf.PdfError.InvalidPassword, sec5.authenticateUser("bad"));
    try sec5.authenticateUser("userpw");

    var ct_buf: [128]u8 = undefined;
    var pt_buf: [128]u8 = undefined;
    const ct = try pdf.security.aes256CbcEncryptPkcs7(file_key32, @splat(7), "AES-256 R=5 OK", &ct_buf);
    const pt = try sec5.decryptString(1, 0, ct, &pt_buf);
    try testing.expectEqualStrings("AES-256 R=5 OK", pt);
}

test "hashR6 clamps passwords over 127 bytes without overflowing k1_buf" {
    const long_pw: [200]u8 = @splat('A');
    const salt = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const ukey: [64]u8 = @splat(0x42);
    const h_long = pdf.security.hashR6(&long_pw, &salt, &ukey);
    const h_clamped = pdf.security.hashR6(long_pw[0..127], &salt, ukey[0..48]);
    try testing.expectEqualSlices(u8, &h_clamped, &h_long);
}
