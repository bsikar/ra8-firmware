//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ra8_gen = @import("ra8_gen");

test "driver_status selftest" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var seed: [8]u8 = undefined;
    std.testing.io.random(&seed);
    const tmp = try std.fmt.allocPrint(a, "/tmp/ra8_gen_t_ds_{x}", .{std.mem.readInt(u64, &seed, .little)});
    defer std.Io.Dir.cwd().deleteTree(std.testing.io, tmp) catch {};
    try std.testing.expectEqual(@as(usize, 0), try ra8_gen.driver_status.runSelftestOnRoot(a, std.testing.io, tmp));
}

test "sbom selftest" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var seed: [8]u8 = undefined;
    std.testing.io.random(&seed);
    const tmp = try std.fmt.allocPrint(a, "/tmp/ra8_gen_t_sbom_{x}", .{std.mem.readInt(u64, &seed, .little)});
    defer std.Io.Dir.cwd().deleteTree(std.testing.io, tmp) catch {};
    try std.testing.expectEqual(@as(usize, 0), try ra8_gen.sbom_selftest.runOnDir(a, std.testing.io, tmp));
}

test "bluenoise mask generates 4096 bytes" {
    const tex = try ra8_gen.bluenoise_mask.generateTexture(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 4096), tex.len);
}

test "pinouts selftest" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(@as(usize, 0), try ra8_gen.pinouts.runSelftest(arena.allocator()));
}

test "flate gzip round-trip and ppm validator" {
    const alloc = std.testing.allocator;
    const ppm = "P6\n2 2\n255\n\x10\x20\x30\x10\x20\x30\x10\x20\x30\x10\x20\x30";
    _ = try ra8_gen.ereader_golden.validatePpm(ppm);
    const gz = try ra8_gen.png_zip.compressFlate(alloc, ppm, .gzip);
    defer alloc.free(gz);
    const plain = try ra8_gen.png_zip.decompressFlate(alloc, gz, .gzip);
    defer alloc.free(plain);
    try std.testing.expectEqualStrings(ppm, plain);
}

test "comic and manga and rabook_gray8 emitters" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cbz = try ra8_gen.comic_fixture.generateCbz(a);
    try std.testing.expect(cbz.len > 100);
    const lcbz = try ra8_gen.comic_large_fixture.generateCbz(a);
    try std.testing.expect(lcbz.len > 100);
    const mpng = try ra8_gen.manga_fixture.generatePng(a);
    try std.testing.expect(std.mem.startsWith(u8, mpng, "\x89PNG\r\n\x1a\n"));
    const blob = try ra8_gen.rabook_gray8.buildBlob(a);
    try std.testing.expectEqual(@as(usize, 4785), blob.len);
}

test "pure-Zig fixture renderers emit ASCII Zig without C headers" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const cbz = try ra8_gen.comic_fixture.generateCbz(a);
    const comic_zig = try ra8_gen.comic_fixture.renderZig(a, cbz);
    try std.testing.expect(ra8_gen.fs_util.isAsciiString(comic_zig));
    try std.testing.expect(std.mem.indexOf(u8, comic_zig, "pub const bytes =") != null);
    try std.testing.expect(std.mem.indexOf(u8, comic_zig, "#include") == null);

    const lcbz = try ra8_gen.comic_large_fixture.generateCbz(a);
    const comic_large_zig = try ra8_gen.comic_large_fixture.renderZig(a, lcbz);
    try std.testing.expect(ra8_gen.fs_util.isAsciiString(comic_large_zig));
    try std.testing.expect(std.mem.indexOf(u8, comic_large_zig, "pub const bytes =") != null);
    try std.testing.expect(std.mem.indexOf(u8, comic_large_zig, "#pragma once") == null);

    const ds_zig = try ra8_gen.rabook_parity.generateDownscaleZig(a);
    try std.testing.expect(ra8_gen.fs_util.isAsciiString(ds_zig));
    try std.testing.expect(std.mem.indexOf(u8, ds_zig, "pub const s_ds_golden =") != null);
    try std.testing.expect(std.mem.indexOf(u8, ds_zig, "#include") == null);

    const color_zig = try ra8_gen.rabook_parity.generateColorZig(a);
    try std.testing.expect(ra8_gen.fs_util.isAsciiString(color_zig));
    try std.testing.expect(std.mem.indexOf(u8, color_zig, "pub const s_color_golden =") != null);
    try std.testing.expect(std.mem.indexOf(u8, color_zig, "#include") == null);
}
