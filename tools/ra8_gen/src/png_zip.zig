//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig deflate/gzip/zlib, grayscale/RGB PNG, and deterministic ZIP helpers.

const std = @import("std");
const flate = std.compress.flate;

pub fn compressFlate(alloc: std.mem.Allocator, data: []const u8, container: flate.Container) ![]u8 {
    var aw = try std.Io.Writer.Allocating.initCapacity(alloc, 4096);
    errdefer aw.deinit();
    const wbuf = try alloc.alloc(u8, flate.max_window_len * 2);
    defer alloc.free(wbuf);
    var comp = try flate.Compress.init(&aw.writer, wbuf, container, .best);
    try comp.writer.writeAll(data);
    try comp.finish();
    return aw.toOwnedSlice();
}

pub fn decompressFlate(alloc: std.mem.Allocator, data: []const u8, container: flate.Container) ![]u8 {
    var in_r = std.Io.Reader.fixed(data);
    const wbuf = try alloc.alloc(u8, flate.max_window_len);
    defer alloc.free(wbuf);
    var dec = flate.Decompress.init(&in_r, container, wbuf);
    var out_w: std.Io.Writer.Allocating = .init(alloc);
    errdefer out_w.deinit();
    _ = try dec.reader.streamRemaining(&out_w.writer);
    return out_w.toOwnedSlice();
}

pub fn crc32(data: []const u8) u32 {
    return std.hash.Crc32.hash(data);
}

fn appendPngChunk(buf: *std.ArrayList(u8), alloc: std.mem.Allocator, tag: *const [4]u8, data: []const u8) !void {
    var len_be: [4]u8 = undefined;
    std.mem.writeInt(u32, &len_be, @intCast(data.len), .big);
    try buf.appendSlice(alloc, &len_be);
    try buf.appendSlice(alloc, tag);
    try buf.appendSlice(alloc, data);
    var h = std.hash.Crc32.init();
    h.update(tag);
    h.update(data);
    var crc_be: [4]u8 = undefined;
    std.mem.writeInt(u32, &crc_be, h.final(), .big);
    try buf.appendSlice(alloc, &crc_be);
}

pub fn encodeGrayPng(alloc: std.mem.Allocator, width: u32, height: u32, pixels: []const u8) ![]u8 {
    return encodePngCommon(alloc, width, height, 0, 1, pixels);
}

pub fn encodeRgbPng(alloc: std.mem.Allocator, width: u32, height: u32, rgb: []const u8) ![]u8 {
    return encodePngCommon(alloc, width, height, 2, 3, rgb);
}

fn encodePngCommon(alloc: std.mem.Allocator, width: u32, height: u32, color_type: u8, bpp: usize, pixels: []const u8) ![]u8 {
    const stride = width * bpp;
    const raw = try alloc.alloc(u8, height * (1 + stride));
    defer alloc.free(raw);
    for (0..height) |y| {
        const dst_off = y * (1 + stride);
        raw[dst_off] = 0; // filter None
        @memcpy(raw[dst_off + 1 .. dst_off + 1 + stride], pixels[y * stride .. (y + 1) * stride]);
    }
    const idat = try compressFlate(alloc, raw, .zlib);
    defer alloc.free(idat);

    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], width, .big);
    std.mem.writeInt(u32, ihdr[4..8], height, .big);
    ihdr[8] = 8; // bit depth
    ihdr[9] = color_type;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, "\x89PNG\r\n\x1a\n");
    try appendPngChunk(&out, alloc, "IHDR", &ihdr);
    try appendPngChunk(&out, alloc, "IDAT", idat);
    try appendPngChunk(&out, alloc, "IEND", "");
    return out.toOwnedSlice(alloc);
}

pub const ZipMember = struct {
    name: []const u8,
    data: []const u8,
};

pub fn buildZip(alloc: std.mem.Allocator, members: []const ZipMember, use_deflate: bool, dos_time: u16, dos_date: u16) ![]u8 {
    var local: std.ArrayList(u8) = .empty;
    errdefer local.deinit(alloc);
    var central: std.ArrayList(u8) = .empty;
    errdefer central.deinit(alloc);

    const method: u16 = if (use_deflate) 8 else 0;
    for (members) |m| {
        const offset: u32 = @intCast(local.items.len);
        const body = if (use_deflate) try compressFlate(alloc, m.data, .raw) else m.data;
        defer if (use_deflate) alloc.free(body);
        const crc = crc32(m.data);

        var lh: [30]u8 = undefined;
        std.mem.writeInt(u32, lh[0..4], 0x04034B50, .little);
        std.mem.writeInt(u16, lh[4..6], 20, .little);
        std.mem.writeInt(u16, lh[6..8], 0, .little);
        std.mem.writeInt(u16, lh[8..10], method, .little);
        std.mem.writeInt(u16, lh[10..12], dos_time, .little);
        std.mem.writeInt(u16, lh[12..14], dos_date, .little);
        std.mem.writeInt(u32, lh[14..18], crc, .little);
        std.mem.writeInt(u32, lh[18..22], @intCast(body.len), .little);
        std.mem.writeInt(u32, lh[22..26], @intCast(m.data.len), .little);
        std.mem.writeInt(u16, lh[26..28], @intCast(m.name.len), .little);
        std.mem.writeInt(u16, lh[28..30], 0, .little);
        try local.appendSlice(alloc, &lh);
        try local.appendSlice(alloc, m.name);
        try local.appendSlice(alloc, body);

        var ch: [46]u8 = undefined;
        std.mem.writeInt(u32, ch[0..4], 0x02014B50, .little);
        std.mem.writeInt(u16, ch[4..6], if (use_deflate) 20 else (0x0314), .little);
        std.mem.writeInt(u16, ch[6..8], 20, .little);
        std.mem.writeInt(u16, ch[8..10], 0, .little);
        std.mem.writeInt(u16, ch[10..12], method, .little);
        std.mem.writeInt(u16, ch[12..14], dos_time, .little);
        std.mem.writeInt(u16, ch[14..16], dos_date, .little);
        std.mem.writeInt(u32, ch[16..20], crc, .little);
        std.mem.writeInt(u32, ch[20..24], @intCast(body.len), .little);
        std.mem.writeInt(u32, ch[24..28], @intCast(m.data.len), .little);
        std.mem.writeInt(u16, ch[28..30], @intCast(m.name.len), .little);
        std.mem.writeInt(u16, ch[30..32], 0, .little);
        std.mem.writeInt(u16, ch[32..34], 0, .little);
        std.mem.writeInt(u16, ch[34..36], 0, .little);
        std.mem.writeInt(u16, ch[36..38], 0, .little);
        std.mem.writeInt(u32, ch[38..42], if (use_deflate) 0 else (@as(u32, 0o600) << 16), .little);
        std.mem.writeInt(u32, ch[42..46], offset, .little);
        try central.appendSlice(alloc, &ch);
        try central.appendSlice(alloc, m.name);
    }

    var eocd: [22]u8 = undefined;
    std.mem.writeInt(u32, eocd[0..4], 0x06054B50, .little);
    std.mem.writeInt(u16, eocd[4..6], 0, .little);
    std.mem.writeInt(u16, eocd[6..8], 0, .little);
    std.mem.writeInt(u16, eocd[8..10], @intCast(members.len), .little);
    std.mem.writeInt(u16, eocd[10..12], @intCast(members.len), .little);
    std.mem.writeInt(u32, eocd[12..16], @intCast(central.items.len), .little);
    std.mem.writeInt(u32, eocd[16..20], @intCast(local.items.len), .little);
    std.mem.writeInt(u16, eocd[20..22], 0, .little);

    try local.appendSlice(alloc, central.items);
    try local.appendSlice(alloc, &eocd);
    return local.toOwnedSlice(alloc);
}

pub fn emitZigByteRows(alloc: std.mem.Allocator, data: []const u8, bytes_per_row: usize) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < data.len) : (i += bytes_per_row) {
        const end = @min(i + bytes_per_row, data.len);
        try out.appendSlice(alloc, "   ");
        for (data[i..end]) |b| {
            const cell = try std.fmt.allocPrint(alloc, " 0x{X:0>2},", .{b});
            try out.appendSlice(alloc, cell);
        }
        try out.append(alloc, '\n');
    }
    if (out.items.len > 0 and out.items[out.items.len - 1] == '\n') _ = out.pop();
    return out.toOwnedSlice(alloc);
}
