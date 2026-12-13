//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Baked inflated .rabook gray8 fixture generator (`RA8FW-1579`).
//! Port of `scripts/gen/rabook_gray8_fixture.py`, emitting identical RABOOK1 bytes.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const png_zip = @import("png_zip.zig");

const img_w: usize = 96;
const img_h: usize = 48;
const out_rel = "examples/ek_ra8d2/hw_validated/hil/ereader_rabook/inc/rabook_gray8_fixture.h";

const StringPool = struct {
    alloc: std.mem.Allocator,
    buf: std.ArrayList(u8) = .empty,
    map: std.StringHashMapUnmanaged(u32) = .empty,

    fn init(alloc: std.mem.Allocator) !StringPool {
        var sp = StringPool{ .alloc = alloc };
        _ = try sp.intern("");
        return sp;
    }

    fn intern(self: *StringPool, text: []const u8) !u32 {
        if (self.map.get(text)) |off| return off;
        const off: u32 = @intCast(self.buf.items.len);
        const dup = try self.alloc.dupe(u8, text);
        try self.buf.appendSlice(self.alloc, dup);
        try self.buf.append(self.alloc, 0);
        try self.map.put(self.alloc, dup, off);
        return off;
    }
};

pub fn buildBlob(alloc: std.mem.Allocator) ![]u8 {
    var sp = try StringPool.init(alloc);
    const id_off = try sp.intern("ramp.png");

    const px = try alloc.alloc(u8, img_w * img_h);
    for (0..img_h) |y| {
        for (0..img_w) |x| {
            const hx = (x * 255) / (img_w - 1);
            const vy = (y * 255) / (img_h - 1);
            px[y * img_w + x] = @intCast((hx + vy) / 2);
        }
    }

    const title_off = try sp.intern("gray8 ramp");
    const author_off = try sp.intern("");
    const lang_off = try sp.intern("en");
    const ident_off = try sp.intern("urn:ra8:rabook-gray8-fixture");
    const strings = sp.buf.items;

    // Pack 1 image record (<IHHBBHIII = 24 bytes)
    var img_rec: [24]u8 = undefined;
    std.mem.writeInt(u32, img_rec[0..4], id_off, .little);
    std.mem.writeInt(u16, img_rec[4..6], @intCast(img_w), .little);
    std.mem.writeInt(u16, img_rec[6..8], @intCast(img_h), .little);
    img_rec[8] = 0; // IMG_GRAY4
    img_rec[9] = 1; // PIXFMT_GRAY8
    std.mem.writeInt(u16, img_rec[10..12], 0, .little);
    std.mem.writeInt(u32, img_rec[12..16], 0, .little); // data_off
    std.mem.writeInt(u32, img_rec[16..20], @intCast(px.len), .little);
    std.mem.writeInt(u32, img_rec[20..24], @intCast(px.len), .little);

    const header_size: u32 = 100;
    const off_chap: u32 = header_size;
    const off_node: u32 = off_chap;
    const off_attr: u32 = off_node;
    const off_style: u32 = off_attr;
    const off_image: u32 = off_style;
    const off_string: u32 = off_image + @as(u32, img_rec.len);
    const off_pool: u32 = off_string + @as(u32, @intCast(strings.len));
    const total: u32 = off_pool + @as(u32, @intCast(px.len));

    var body: std.ArrayList(u8) = .empty;
    try body.appendSlice(alloc, &img_rec);
    try body.appendSlice(alloc, strings);
    try body.appendSlice(alloc, px);
    const crc = png_zip.crc32(body.items);

    var hdr: [100]u8 = undefined;
    @memcpy(hdr[0..8], "RABOOK1\x00");
    const vals = [23]u32{
        1, // FORMAT_VERSION
        total,
        0, // flags
        title_off,
        author_off,
        lang_off,
        ident_off,
        0, // cover_index = 0
        0, // chapters count
        off_chap,
        0, // nodes count
        off_node,
        0, // attrs count
        off_attr,
        0, // styles count
        off_style,
        1, // images count
        off_image,
        off_string,
        @intCast(strings.len),
        off_pool,
        @intCast(px.len),
        crc,
    };
    for (vals, 0..) |v, vi| {
        std.mem.writeInt(u32, hdr[8 + vi * 4 ..][0..4], v, .little);
    }

    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(alloc, &hdr);
    try out.appendSlice(alloc, body.items);
    return out.toOwnedSlice(alloc);
}

fn emitArray(alloc: std.mem.Allocator, data: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(alloc, try std.fmt.allocPrint(alloc, "alignas(4) static const uint8_t k_rabook_gray8_fixture[{d}U] = {{\n", .{data.len}));
    var line: std.ArrayList(u8) = .empty;
    try line.appendSlice(alloc, "  ");
    for (data) |b| {
        try line.appendSlice(alloc, try std.fmt.allocPrint(alloc, "0x{X:0>2}U,", .{b}));
        if (line.items.len >= 96) {
            try out.appendSlice(alloc, line.items);
            try out.append(alloc, '\n');
            line.clearRetainingCapacity();
            try line.appendSlice(alloc, "  ");
        }
    }
    if (line.items.len > 2) {
        try out.appendSlice(alloc, line.items);
        try out.append(alloc, '\n');
    }
    try out.appendSlice(alloc, "};");
    return out.toOwnedSlice(alloc);
}

pub fn renderHeader(alloc: std.mem.Allocator, blob: []const u8) ![]u8 {
    const body = try emitArray(alloc, blob);
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file rabook_gray8_fixture.h
        \\ * @brief Baked, INFLATED .rabook flat blob carrying one full-resolution
        \\ *        gray8 image.
        \\ * @generated by scripts/gen/rabook_gray8_fixture.py -- do not edit by hand.
        \\ *
        \\ * @details
        \\ * The compiled-book path retains zoomable rasters at full source resolution
        \\ * in continuous-tone gray8 (1 byte/pixel), never the panel-quantised 4bpp
        \\ * form. This one-image book is the ra8_emulator proof: ereader_rabook validates
        \\ * it, confirms the image is 8bpp and holds more than the 16 distinct tones a
        \\ * 4bpp store could reproduce, then blits it 1:1 at full resolution. The image
        \\ * is a diagonal grayscale ramp whose tones sweep the full 0-255 range, so its
        \\ * survival proves no quantisation occurred. Do not edit by hand; see the
        \\ * generator.
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ * @since Version 0.1.0
        \\ */
        \\#pragma once
        \\
        \\#include <stdint.h>
        \\
        \\/**
        \\ * @enum rabook_gray8_fixture_size_t
        \\ * @brief Byte length of @ref k_rabook_gray8_fixture.
        \\ * @since Version 0.1.0
        \\ */
        \\typedef enum : uint32_t {{
        \\  k_rabook_gray8_fixture_len = {d}U, /**< Inflated flat-blob length. */
        \\}} rabook_gray8_fixture_size_t;
        \\
        \\/** @brief Baked, inflated gray8-image .rabook blob (validate + walk). */
        \\// NOLINTBEGIN(readability-magic-numbers) -- generated byte-table fixture.
        \\{s}
        \\// NOLINTEND(readability-magic-numbers)
        \\
    , .{ blob.len, body });
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    if (args.len > 0) {
        try err_out.print("usage: ra8_gen rabook-gray8\n", .{});
        return 2;
    }
    const root = try fs_util.findRepoRoot(a, io);
    const target = try fs_util.joinRel(a, root, out_rel);
    const blob = try buildBlob(a);
    const hdr = try renderHeader(a, blob);
    try fs_util.writeFile(io, target, hdr);
    try out.print("rabook-gray8: wrote {s} ({d} blob bytes)\n", .{ out_rel, blob.len });
    return 0;
}
