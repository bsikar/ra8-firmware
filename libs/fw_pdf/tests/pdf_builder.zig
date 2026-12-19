//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap synthetic valid PDF 1.7 / 2.0 builder for unit, conformance,
//! and fuzz seed generation (RA8FW-1769).

const std = @import("std");
const pdf = @import("fw_pdf");

pub const Builder = struct {
    buf: []u8,
    pos: usize = 0,
    offsets: [64]usize = @splat(0),
    max_obj: u32 = 0,

    pub fn init(buf: []u8, version: []const u8) !Builder {
        var b = Builder{ .buf = buf };
        try b.write("%PDF-");
        try b.write(version);
        try b.write("\n%\xE2\xE3\xCF\xD3\n");
        return b;
    }

    pub fn write(self: *Builder, s: []const u8) !void {
        if (self.pos + s.len > self.buf.len) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + s.len], s);
        self.pos += s.len;
    }

    pub fn writeFmt(self: *Builder, comptime fmt: []const u8, args: anytype) !void {
        const res = try std.fmt.bufPrint(self.buf[self.pos..], fmt, args);
        self.pos += res.len;
    }

    pub fn addObject(self: *Builder, num: u32, body: []const u8) !void {
        if (num >= self.offsets.len) return error.LimitExceeded;
        self.offsets[num] = self.pos;
        if (num > self.max_obj) self.max_obj = num;
        try self.writeFmt("{d} 0 obj\n", .{num});
        try self.write(body);
        try self.write("\nendobj\n");
    }

    pub fn addStreamObject(self: *Builder, num: u32, extra_dict: []const u8, data: []const u8) !void {
        if (num >= self.offsets.len) return error.LimitExceeded;
        self.offsets[num] = self.pos;
        if (num > self.max_obj) self.max_obj = num;
        try self.writeFmt("{d} 0 obj\n<< /Length {d}", .{ num, data.len });
        if (extra_dict.len > 0) {
            try self.write(" ");
            try self.write(extra_dict);
        }
        try self.write(" >>\nstream\n");
        try self.write(data);
        try self.write("\nendstream\nendobj\n");
    }

    pub fn finishClassicXref(self: *Builder, root_num: u32, extra_trailer: []const u8) !usize {
        const xref_pos = self.pos;
        const size = self.max_obj + 1;
        try self.writeFmt("xref\n0 {d}\n", .{size});
        try self.write("0000000000 65535 f \n");
        var i: u32 = 1;
        while (i < size) : (i += 1) {
            if (self.offsets[i] != 0) {
                try self.writeFmt("{d:0>10} 00000 n \n", .{self.offsets[i]});
            } else {
                try self.write("0000000000 65535 f \n");
            }
        }
        try self.writeFmt("trailer\n<< /Size {d} /Root {d} 0 R", .{ size, root_num });
        if (extra_trailer.len > 0) {
            try self.write(" ");
            try self.write(extra_trailer);
        }
        try self.writeFmt(" >>\nstartxref\n{d}\n%%EOF\n", .{xref_pos});
        return xref_pos;
    }

    pub fn bytes(self: *const Builder) []const u8 {
        return self.buf[0..self.pos];
    }
};

/// Builds a valid 2-page PDF 1.7 with metadata, nested outlines, vector path,
/// and text content streams.
pub fn buildSampleMultiPagePdf(buf: []u8) ![]const u8 {
    var b = try Builder.init(buf, "1.7");
    try b.addObject(1, "<< /Type /Catalog /Pages 2 0 R /Outlines 8 0 R >>");
    try b.addObject(2, "<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 /MediaBox [0 0 200 200] >>");
    try b.addObject(3, "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /Font << /F1 7 0 R >> >> >>");
    try b.addStreamObject(4, "", "0 0 0 rg 20 20 60 60 re f BT /F1 12 Tf 20 150 Td (Hello Page One) Tj ET");
    try b.addObject(5, "<< /Type /Page /Parent 2 0 R /CropBox [10 10 190 190] /Rotate 90 /Contents 6 0 R /Resources << /Font << /F1 7 0 R >> >> >>");
    try b.addStreamObject(6, "", "BT /F1 12 Tf 20 120 Td (Second Page) Tj ET");
    try b.addObject(7, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>");
    try b.addObject(8, "<< /Type /Outlines /First 9 0 R /Last 10 0 R /Count 2 >>");
    try b.addObject(9, "<< /Title (Chapter 1) /Parent 8 0 R /Next 10 0 R /Dest [3 0 R /Fit] >>");
    try b.addObject(10, "<< /Title <FEFF004300680061007000200032> /Parent 8 0 R /Prev 9 0 R /A << /S /GoTo /D [5 0 R /Fit] >> >>");
    try b.addObject(11, "<< /Title (Sample Book) /Author (RA8 Team) /Producer (fw_pdf) >>");
    _ = try b.finishClassicXref(1, "/Info 11 0 R");
    return b.bytes();
}

/// Builds a tiny valid baseline 8x8 grayscale JPEG (all mid-gray DC=0 -> pixel 128).
pub fn buildMinimalGrayJpeg(buf: []u8) ![]const u8 {
    // SOI, DQT (id=0, all 16), SOF0 (8x8, 1 comp), DHT (DC0: 1-bit '0'->cat 0; AC0: 1-bit '0'->EOB 0x00), SOS, scan byte 0x00, EOI
    var pos: usize = 0;
    const emit = struct {
        fn w(dst: []u8, p: *usize, src: []const u8) !void {
            if (p.* + src.len > dst.len) return error.BufferTooSmall;
            @memcpy(dst[p.* .. p.* + src.len], src);
            p.* += src.len;
        }
    }.w;

    try emit(buf, &pos, &.{ 0xFF, 0xD8 }); // SOI
    // DQT: length=67 (0x0043), pq_tq=0x00, 64 bytes of 16
    try emit(buf, &pos, &.{ 0xFF, 0xDB, 0x00, 0x43, 0x00 });
    const q: [64]u8 = @splat(16);
    try emit(buf, &pos, &q);
    // SOF0: length=11, prec=8, h=8, w=8, comps=1, id=1, samp=0x11, qt=0
    try emit(buf, &pos, &.{ 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x08, 0x00, 0x08, 0x01, 0x01, 0x11, 0x00 });
    // DHT DC0: 1 code of len 1 -> value 0x00, 1 code of len 2 -> value 0x02 (for nonzero DC)
    try emit(buf, &pos, &.{ 0xFF, 0xC4, 0x00, 0x15, 0x00 });
    try emit(buf, &pos, &.{ 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
    try emit(buf, &pos, &.{ 0x00, 0x02 });
    // DHT AC0: 1 code of len 1 -> value 0x00 (EOB)
    try emit(buf, &pos, &.{ 0xFF, 0xC4, 0x00, 0x14, 0x10 });
    try emit(buf, &pos, &.{ 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
    try emit(buf, &pos, &.{0x00});
    // SOS: length=8, ns=1, cid=1, td_ta=0x00, ss=0, se=63, ah_al=0
    try emit(buf, &pos, &.{ 0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00 });
    // Scan: DC cat=0 ('0'), AC EOB ('0') -> 0b00_000000 = 0x00
    try emit(buf, &pos, &.{ 0x00, 0xFF, 0xD9 });
    return buf[0..pos];
}

pub fn hexEncode(src: []const u8, out: []u8) ![]u8 {
    if (out.len < src.len * 2) return error.BufferTooSmall;
    const digits = "0123456789ABCDEF";
    for (src, 0..) |b, i| {
        out[i * 2] = digits[b >> 4];
        out[i * 2 + 1] = digits[b & 0x0F];
    }
    return out[0 .. src.len * 2];
}
