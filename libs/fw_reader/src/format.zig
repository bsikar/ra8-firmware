//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Document format taxonomy, magic/extension sniffer, pixel formats, and
//! deterministic IEEE 802.3 CRC-32 utilities for `libs/fw_reader`.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");

/// Supported reader document formats dispatched by `libs/fw_reader`.
pub const DocumentFormat = enum(u8) {
    unknown = 0,
    epub = 1,
    pdf = 2,
    djvu = 3,
    cbz = 4,
    cb7 = 5,
    rabook = 6,

    /// Canonical short name for telemetry and diagnostics.
    pub fn name(self: DocumentFormat) []const u8 {
        return switch (self) {
            .unknown => "unknown",
            .epub => "epub",
            .pdf => "pdf",
            .djvu => "djvu",
            .cbz => "cbz",
            .cb7 => "cb7",
            .rabook => "rabook",
        };
    }

    /// Canonical MIME type string.
    pub fn mimeType(self: DocumentFormat) []const u8 {
        return switch (self) {
            .unknown => "application/octet-stream",
            .epub => "application/epub+zip",
            .pdf => "application/pdf",
            .djvu => "image/vnd.djvu",
            .cbz => "application/vnd.comicbook+zip",
            .cb7 => "application/x-cb7",
            .rabook => "application/x-ra8-rabook",
        };
    }

    /// Default capabilities for each format family.
    pub fn defaultCapabilities(self: DocumentFormat) FormatCapabilities {
        return switch (self) {
            .epub => .{
                .reflowable = true,
                .has_toc = true,
                .has_text_layer = true,
                .supports_vertical_cjk = true,
                .supports_annotations = true,
            },
            .pdf => .{
                .fixed_layout = true,
                .has_toc = true,
                .has_text_layer = true,
                .supports_margin_crop = true,
                .tile_native = true,
                .supports_annotations = true,
            },
            .djvu => .{
                .fixed_layout = true,
                .has_toc = true,
                .has_text_layer = true,
                .supports_margin_crop = true,
                .tile_native = true,
            },
            .cbz, .cb7 => .{
                .fixed_layout = true,
                .supports_margin_crop = true,
                .tile_native = true,
            },
            .rabook => .{
                .reflowable = true,
                .has_toc = true,
                .has_text_layer = true,
                .supports_vertical_cjk = true,
                .tile_native = true,
                .supports_annotations = true,
            },
            .unknown => .{},
        };
    }
};

/// Capability bitfield advertised by a document provider.
pub const FormatCapabilities = packed struct(u16) {
    reflowable: bool = false,
    fixed_layout: bool = false,
    has_toc: bool = false,
    has_text_layer: bool = false,
    supports_margin_crop: bool = false,
    supports_vertical_cjk: bool = false,
    tile_native: bool = false,
    supports_annotations: bool = false,
    _reserved: u8 = 0,
};

/// Page-progression / writing direction for navigation and prefetch planning.
pub const ReadingDirection = enum(u8) {
    ltr = 0,
    rtl = 1,
    vertical_rl = 2,
};

/// Grayscale tile pixel packing supported by EPD/GLCDC display pipelines.
pub const PixelFormat = enum(u8) {
    gray8 = 0,
    gray4 = 1,
    mono1 = 2,

    /// Compute the exact byte buffer size required for a `width x height` tile.
    pub fn byteSize(self: PixelFormat, width: u16, height: u16) usize {
        const w: usize = width;
        const h: usize = height;
        return switch (self) {
            .gray8 => w * h,
            .gray4 => ((w + 1) / 2) * h,
            .mono1 => ((w + 7) / 8) * h,
        };
    }
};

/// Magic byte signatures used for zero-copy format detection.
pub const Magic = struct {
    pub const pdf: []const u8 = "%PDF-";
    pub const djvu_prefix: []const u8 = "AT&TFORM";
    pub const rabook: []const u8 = "RBKC";
    pub const seven_z: [6]u8 = .{ 0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C };
    pub const zip_local: [4]u8 = .{ 0x50, 0x4B, 0x03, 0x04 };
    pub const epub_mime: []const u8 = "application/epub+zip";
};

/// Detect format from leading container bytes and an optional filename/path hint.
pub fn detectFormat(header: []const u8, filename_hint: []const u8) DocumentFormat {
    if (header.len >= Magic.pdf.len and std.mem.eql(u8, header[0..Magic.pdf.len], Magic.pdf)) {
        return .pdf;
    }
    if (isDjvuHeader(header)) {
        return .djvu;
    }
    if (header.len >= Magic.rabook.len and std.mem.eql(u8, header[0..Magic.rabook.len], Magic.rabook)) {
        return .rabook;
    }
    if (header.len >= Magic.seven_z.len and std.mem.eql(u8, header[0..Magic.seven_z.len], &Magic.seven_z)) {
        return .cb7;
    }
    if (header.len >= Magic.zip_local.len and std.mem.eql(u8, header[0..Magic.zip_local.len], &Magic.zip_local)) {
        return classifyZipContainer(header, filename_hint);
    }
    return detectFromExtension(filename_hint);
}

fn isDjvuHeader(header: []const u8) bool {
    if (header.len < Magic.djvu_prefix.len) return false;
    if (!std.mem.eql(u8, header[0..Magic.djvu_prefix.len], Magic.djvu_prefix)) return false;
    if (header.len < 16) return true;
    const form_id = header[12..16];
    return std.mem.eql(u8, form_id, "DJVU") or
        std.mem.eql(u8, form_id, "DJVM") or
        std.mem.eql(u8, form_id, "PM44") or
        std.mem.eql(u8, form_id, "BM44") or
        std.mem.eql(u8, form_id, "DJVI");
}

fn classifyZipContainer(header: []const u8, filename_hint: []const u8) DocumentFormat {
    const scan_len = @min(header.len, 128);
    if (std.mem.indexOf(u8, header[0..scan_len], Magic.epub_mime) != null) {
        return .epub;
    }
    const ext_fmt = detectFromExtension(filename_hint);
    if (ext_fmt == .epub or ext_fmt == .cbz) return ext_fmt;
    return .cbz;
}

/// Fallback format detection from ASCII case-insensitive filename extension.
pub fn detectFromExtension(filename: []const u8) DocumentFormat {
    const dot = std.mem.lastIndexOfScalar(u8, filename, '.') orelse return .unknown;
    const ext = filename[dot + 1 ..];
    if (asciiEqlIgnoreCase(ext, "epub")) return .epub;
    if (asciiEqlIgnoreCase(ext, "pdf")) return .pdf;
    if (asciiEqlIgnoreCase(ext, "djvu") or asciiEqlIgnoreCase(ext, "djv")) return .djvu;
    if (asciiEqlIgnoreCase(ext, "cbz")) return .cbz;
    if (asciiEqlIgnoreCase(ext, "cb7") or asciiEqlIgnoreCase(ext, "7z")) return .cb7;
    if (asciiEqlIgnoreCase(ext, "rabook") or asciiEqlIgnoreCase(ext, "rbkc")) return .rabook;
    return .unknown;
}

/// ASCII case-insensitive slice comparison without allocation.
pub fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (asciiLower(ca) != asciiLower(cb)) return false;
    }
    return true;
}

/// Lowercase a single ASCII byte.
pub fn asciiLower(ch: u8) u8 {
    return if (ch >= 'A' and ch <= 'Z') ch + ('a' - 'A') else ch;
}

/// Pure freestanding IEEE 802.3 CRC-32 (polynomial `0xEDB88320`).
pub fn crc32Update(seed: u32, data: []const u8) u32 {
    var crc: u32 = ~seed;
    for (data) |byte| {
        crc ^= byte;
        inline for (0..8) |_| {
            const mask = @as(u32, 0) -% (crc & 1);
            crc = (crc >> 1) ^ (0xEDB88320 & mask);
        }
    }
    return ~crc;
}

/// Convenience one-shot CRC-32.
pub fn crc32(data: []const u8) u32 {
    return crc32Update(0, data);
}

test "detectFormat identifies all five format families by magic and hint" {
    try std.testing.expectEqual(DocumentFormat.pdf, detectFormat("%PDF-1.7\n", ""));
    try std.testing.expectEqual(DocumentFormat.djvu, detectFormat("AT&TFORM\x00\x00\x01\x00DJVM", ""));
    try std.testing.expectEqual(DocumentFormat.rabook, detectFormat("RBKC\x01\x00\x00\x00", ""));
    try std.testing.expectEqual(DocumentFormat.cb7, detectFormat(&Magic.seven_z, "manga.cb7"));

    const epub_hdr = "PK\x03\x04\x14\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x08\x00\x00\x00mimetypeapplication/epub+zip";
    try std.testing.expectEqual(DocumentFormat.epub, detectFormat(epub_hdr, "book.zip"));
    try std.testing.expectEqual(DocumentFormat.cbz, detectFormat("PK\x03\x04\x14\x00\x00\x00page001.jpg", "vol1.CBZ"));
    try std.testing.expectEqual(DocumentFormat.epub, detectFormat("", "novel.EPUB"));
    try std.testing.expectEqual(DocumentFormat.unknown, detectFormat("JUNK", "notes.txt"));
}

test "PixelFormat.byteSize handles gray8, gray4, and mono1 packing" {
    try std.testing.expectEqual(@as(usize, 256 * 256), PixelFormat.gray8.byteSize(256, 256));
    try std.testing.expectEqual(@as(usize, 128 * 256), PixelFormat.gray4.byteSize(256, 256));
    try std.testing.expectEqual(@as(usize, 2 * 3), PixelFormat.gray4.byteSize(3, 3));
    try std.testing.expectEqual(@as(usize, 32 * 256), PixelFormat.mono1.byteSize(256, 256));
    try std.testing.expectEqual(@as(usize, 2 * 4), PixelFormat.mono1.byteSize(9, 4));
}

test "crc32 matches standard IEEE 802.3 check vector" {
    try std.testing.expectEqual(@as(u32, 0xCBF43926), crc32("123456789"));
    const split = crc32Update(crc32("1234"), "56789");
    try std.testing.expectEqual(@as(u32, 0xCBF43926), split);
}

test "inline format isDjvuHeader and classifyZipContainer edge cases" {
    try std.testing.expect(!isDjvuHeader("AT&T"));
    try std.testing.expect(isDjvuHeader("AT&TFORM1234DJVU"));
    try std.testing.expect(isDjvuHeader("AT&TFORM1234PM44"));
    try std.testing.expect(!isDjvuHeader("AT&TFORM1234XXXX"));

    try std.testing.expectEqual(DocumentFormat.epub, classifyZipContainer("PK\x03\x04mimetypeapplication/epub+zip", "a.bin"));
    try std.testing.expectEqual(DocumentFormat.epub, classifyZipContainer("PK\x03\x04header", "novel.EPUB"));
    try std.testing.expectEqual(DocumentFormat.cbz, classifyZipContainer("PK\x03\x04header", "unknown.dat"));
}
