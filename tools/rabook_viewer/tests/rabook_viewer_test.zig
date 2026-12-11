//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const tool_options = @import("tool_options");

const sample_cbz_ppm_sha256 = "003c60d6ff5b4f1ea4671193c278817878223605aabcafc2dab7e47927a4665d";

fn runTool(dir: std.Io.Dir, argv: []const []const u8) !std.process.RunResult {
    const io = std.testing.io;
    const cwd = std.Io.Dir.cwd();
    const exe_abs = try cwd.realPathFileAlloc(io, tool_options.tool_exe, std.testing.allocator);
    defer std.testing.allocator.free(exe_abs);
    const cbz_abs = try cwd.realPathFileAlloc(io, tool_options.sample_cbz, std.testing.allocator);
    defer std.testing.allocator.free(cbz_abs);

    const resolved = try std.testing.allocator.dupe([]const u8, argv);
    defer std.testing.allocator.free(resolved);
    for (resolved, 0..) |arg, idx| {
        if (idx == 0 and std.mem.eql(u8, arg, tool_options.tool_exe)) {
            resolved[idx] = exe_abs;
        } else if (std.mem.eql(u8, arg, tool_options.sample_cbz)) {
            resolved[idx] = cbz_abs;
        }
    }

    return std.process.run(std.testing.allocator, io, .{
        .argv = resolved,
        .cwd = .{ .dir = dir },
        .stderr_limit = .limited(1024 * 1024),
        .stdout_limit = .limited(1024 * 1024),
    });
}

fn freeResult(result: std.process.RunResult) void {
    std.testing.allocator.free(result.stdout);
    std.testing.allocator.free(result.stderr);
}

fn fileSha256(dir: std.Io.Dir, sub_path: []const u8) ![64]u8 {
    const io = std.testing.io;
    const file = try dir.openFile(io, sub_path, .{});
    defer file.close(io);

    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    var buf: [65_536]u8 = undefined;
    while (true) {
        const n = file.readStreaming(io, &.{&buf}) catch |err| switch (err) {
            error.EndOfStream => break,
            else => |other| return other,
        };
        if (n == 0) break;
        hasher.update(buf[0..n]);
    }
    var digest: [32]u8 = undefined;
    hasher.final(&digest);
    return std.fmt.bytesToHex(digest, .lower);
}

fn readPrefix(dir: std.Io.Dir, sub_path: []const u8, out: []u8) ![]u8 {
    const io = std.testing.io;
    const file = try dir.openFile(io, sub_path, .{});
    defer file.close(io);
    var total: usize = 0;
    while (total < out.len) {
        const n = file.readStreaming(io, &.{out[total..]}) catch |err| switch (err) {
            error.EndOfStream => break,
            else => |other| return other,
        };
        if (n == 0) break;
        total += n;
    }
    return out[0..total];
}

test "headless CBZ render writes golden P6 PPM" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const result = try runTool(tmp.dir, &.{
        tool_options.tool_exe,
        tool_options.sample_cbz,
        "--headless",
        "--dump-ppm",
        "page0.ppm",
    });
    defer freeResult(result);

    try std.testing.expectEqual(@as(u8, 0), result.term.exited);
    var head: [3]u8 = undefined;
    const prefix = try readPrefix(tmp.dir, "page0.ppm", &head);
    try std.testing.expectEqualStrings("P6\n", prefix);
    const hex = try fileSha256(tmp.dir, "page0.ppm");
    try std.testing.expectEqualStrings(sample_cbz_ppm_sha256, &hex);
}

test "out-of-range --page clamps cleanly to final CBZ page" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const result = try runTool(tmp.dir, &.{
        tool_options.tool_exe,
        tool_options.sample_cbz,
        "--page",
        "999999",
        "--headless",
        "--dump-ppm",
        "clamped.ppm",
    });
    defer freeResult(result);

    try std.testing.expectEqual(@as(u8, 0), result.term.exited);
    var head: [3]u8 = undefined;
    const prefix = try readPrefix(tmp.dir, "clamped.ppm", &head);
    try std.testing.expectEqualStrings("P6\n", prefix);
}

test "missing CLI arguments exit with status 2 and usage" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const result = try runTool(tmp.dir, &.{tool_options.tool_exe});
    defer freeResult(result);

    try std.testing.expectEqual(@as(u8, 2), result.term.exited);
    try std.testing.expect(result.stderr.len > 0);
}

test "unknown or incomplete CLI flags exit with status 2" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const r_unk = try runTool(tmp.dir, &.{ tool_options.tool_exe, tool_options.sample_cbz, "--bogus" });
    defer freeResult(r_unk);
    try std.testing.expectEqual(@as(u8, 2), r_unk.term.exited);

    const r_val = try runTool(tmp.dir, &.{ tool_options.tool_exe, tool_options.sample_cbz, "--dump-ppm" });
    defer freeResult(r_val);
    try std.testing.expectEqual(@as(u8, 2), r_val.term.exited);
}

test "missing input file exits with status 1 without creating PPM" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const result = try runTool(tmp.dir, &.{
        tool_options.tool_exe,
        "missing.cbz",
        "--headless",
        "--dump-ppm",
        "out.ppm",
    });
    defer freeResult(result);

    try std.testing.expectEqual(@as(u8, 1), result.term.exited);
    try std.testing.expectError(
        error.FileNotFound,
        tmp.dir.statFile(std.testing.io, "out.ppm", .{ .follow_symlinks = false }),
    );
}

test "directory --dump-ppm target fails cleanly without damaging directory" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.createDir(std.testing.io, "ppm_dir", .default_dir);
    const result = try runTool(tmp.dir, &.{
        tool_options.tool_exe,
        tool_options.sample_cbz,
        "--headless",
        "--dump-ppm",
        "ppm_dir",
    });
    defer freeResult(result);

    try std.testing.expectEqual(@as(u8, 1), result.term.exited);
    const stat = try tmp.dir.statFile(std.testing.io, "ppm_dir", .{ .follow_symlinks = false });
    try std.testing.expectEqual(std.Io.File.Kind.directory, stat.kind);
}

fn readPackageOrRepoFile(
    allocator: std.mem.Allocator,
    pkg_rel: []const u8,
    repo_rel: []const u8,
) ![]u8 {
    const dir = std.Io.Dir.cwd();
    return dir.readFileAlloc(std.testing.io, pkg_rel, allocator, .limited(1024 * 1024)) catch
        try dir.readFileAlloc(std.testing.io, repo_rel, allocator, .limited(1024 * 1024));
}

test "reader header declares device-portable source API and pragma once" {
    const allocator = std.testing.allocator;
    const reader_h = try readPackageOrRepoFile(
        allocator,
        "inc/ra8_viewer_reader.h",
        "tools/rabook_viewer/inc/ra8_viewer_reader.h",
    );
    defer allocator.free(reader_h);

    try std.testing.expect(std.mem.indexOf(u8, reader_h, "#pragma once") != null);
    try std.testing.expect(std.mem.indexOf(u8, reader_h, "extern \"C\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, reader_h, "ra8_viewer_classify_path") != null);
    try std.testing.expect(std.mem.indexOf(u8, reader_h, "ra8_viewer_reader_requirements_source") != null);
    try std.testing.expect(std.mem.indexOf(u8, reader_h, "ra8_viewer_open_source") != null);
}

test "production surface gate enforces non-vacuity and forbids heap and POSIX leaks" {
    const allocator = std.testing.allocator;
    const gate_sh = try readPackageOrRepoFile(
        allocator,
        "tests/check_production_surface.sh",
        "tools/rabook_viewer/tests/check_production_surface.sh",
    );
    defer allocator.free(gate_sh);

    try std.testing.expect(std.mem.indexOf(u8, gate_sh, "scanned=$(find") != null);
    try std.testing.expect(std.mem.indexOf(u8, gate_sh, "malloc|calloc|realloc|free") != null);
    try std.testing.expect(std.mem.indexOf(u8, gate_sh, "nm -u") != null);
    try std.testing.expect(std.mem.indexOf(u8, gate_sh, "posix_hdr_pattern") != null);
}

const ZipEntry = struct {
    name: []const u8,
    data: []const u8,
};

fn appendIntLe(comptime T: type, list: *std.ArrayList(u8), allocator: std.mem.Allocator, value: T) !void {
    var bytes: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &bytes, value, .little);
    try list.appendSlice(allocator, &bytes);
}

fn buildStoredZip(allocator: std.mem.Allocator, entries: []const ZipEntry) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var offs: [8]u32 = undefined;
    var crcs: [8]u32 = undefined;
    std.debug.assert(entries.len <= offs.len);

    for (entries, 0..) |ent, idx| {
        const crc = std.hash.Crc32.hash(ent.data);
        offs[idx] = @intCast(out.items.len);
        crcs[idx] = crc;
        try appendIntLe(u32, &out, allocator, 0x04034B50);
        try appendIntLe(u16, &out, allocator, 20);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u32, &out, allocator, crc);
        try appendIntLe(u32, &out, allocator, @intCast(ent.data.len));
        try appendIntLe(u32, &out, allocator, @intCast(ent.data.len));
        try appendIntLe(u16, &out, allocator, @intCast(ent.name.len));
        try appendIntLe(u16, &out, allocator, 0);
        try out.appendSlice(allocator, ent.name);
        try out.appendSlice(allocator, ent.data);
    }

    const cd_off: u32 = @intCast(out.items.len);
    for (entries, 0..) |ent, idx| {
        try appendIntLe(u32, &out, allocator, 0x02014B50);
        try appendIntLe(u16, &out, allocator, 20);
        try appendIntLe(u16, &out, allocator, 20);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u32, &out, allocator, crcs[idx]);
        try appendIntLe(u32, &out, allocator, @intCast(ent.data.len));
        try appendIntLe(u32, &out, allocator, @intCast(ent.data.len));
        try appendIntLe(u16, &out, allocator, @intCast(ent.name.len));
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u16, &out, allocator, 0);
        try appendIntLe(u32, &out, allocator, 0);
        try appendIntLe(u32, &out, allocator, offs[idx]);
        try out.appendSlice(allocator, ent.name);
    }

    const cd_len: u32 = @intCast(out.items.len - cd_off);
    try appendIntLe(u32, &out, allocator, 0x06054B50);
    try appendIntLe(u16, &out, allocator, 0);
    try appendIntLe(u16, &out, allocator, 0);
    try appendIntLe(u16, &out, allocator, @intCast(entries.len));
    try appendIntLe(u16, &out, allocator, @intCast(entries.len));
    try appendIntLe(u32, &out, allocator, cd_len);
    try appendIntLe(u32, &out, allocator, cd_off);
    try appendIntLe(u16, &out, allocator, 0);
    return out.toOwnedSlice(allocator);
}

fn buildTwoChapterEpub(allocator: std.mem.Allocator) ![]u8 {
    const entries = [_]ZipEntry{
        .{ .name = "mimetype", .data = "application/epub+zip" },
        .{
            .name = "META-INF/container.xml",
            .data = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
                "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" " ++
                "media-type=\"application/oebps-package+xml\"/></rootfiles></container>\n",
        },
        .{
            .name = "OEBPS/content.opf",
            .data = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
                "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
                "<dc:identifier id=\"id\">urn:uuid:cli-epub</dc:identifier>" ++
                "<dc:title>CLI EPUB</dc:title><dc:language>en</dc:language></metadata>\n" ++
                "<manifest>" ++
                "<item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
                "<item id=\"c2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
                "</manifest>\n" ++
                "<spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>\n",
        },
        .{
            .name = "OEBPS/ch1.xhtml",
            .data = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>" ++
                "<h1>First Chapter</h1><p>Opening CLI integration page.</p></body></html>\n",
        },
        .{
            .name = "OEBPS/ch2.xhtml",
            .data = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
                "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>" ++
                "<h1>Second Chapter</h1><p>Distinct second chapter body text.</p></body></html>\n",
        },
    };
    return buildStoredZip(allocator, &entries);
}

fn buildTwoChapterFlatRabook(allocator: std.mem.Allocator) ![]u8 {
    // 100-byte header + 2*12-byte chapters + 6*24-byte nodes + 128-byte string pool = 396 bytes.
    const hdr_bytes: u32 = 100;
    const ch_off: u32 = hdr_bytes;
    const node_off: u32 = ch_off + 2 * 12;
    const str_off: u32 = node_off + 6 * 24;
    const str_len: u32 = 128;
    const total_size: u32 = str_off + str_len;
    const nil: u32 = 0xFFFFFFFF;

    var buf = try allocator.alloc(u8, total_size);
    errdefer allocator.free(buf);
    @memset(buf, 0);

    const strings =
        "CLI Book\x00CLI Author\x00en\x00urn:cli-rbk\x00ch1.xhtml\x00ch2.xhtml\x00body\x00p\x00First RABOOK page.\x00Second RABOOK page.\x00";
    @memcpy(buf[str_off .. str_off + strings.len], strings);

    const o_title: u32 = 0;
    const o_author: u32 = 9;
    const o_lang: u32 = 20;
    const o_id: u32 = 23;
    const o_ch1: u32 = 35;
    const o_ch2: u32 = 45;
    const o_body: u32 = 55;
    const o_p: u32 = 60;
    const o_t1: u32 = 62;
    const o_t2: u32 = 81;

    @memcpy(buf[0..8], "RABOOK1\x00");
    std.mem.writeInt(u32, buf[8..12], 1, .little); // format_version
    std.mem.writeInt(u32, buf[12..16], total_size, .little);
    std.mem.writeInt(u32, buf[16..20], 0, .little); // flags
    std.mem.writeInt(u32, buf[20..24], o_title, .little);
    std.mem.writeInt(u32, buf[24..28], o_author, .little);
    std.mem.writeInt(u32, buf[28..32], o_lang, .little);
    std.mem.writeInt(u32, buf[32..36], o_id, .little);
    std.mem.writeInt(u32, buf[36..40], nil, .little); // cover_image_index
    std.mem.writeInt(u32, buf[40..44], 2, .little); // chapter_count
    std.mem.writeInt(u32, buf[44..48], ch_off, .little);
    std.mem.writeInt(u32, buf[48..52], 6, .little); // node_count
    std.mem.writeInt(u32, buf[52..56], node_off, .little);
    std.mem.writeInt(u32, buf[56..60], 0, .little); // attr_count
    std.mem.writeInt(u32, buf[60..64], str_off, .little); // attr_off
    std.mem.writeInt(u32, buf[64..68], 0, .little); // stylesheet_count
    std.mem.writeInt(u32, buf[68..72], str_off, .little); // stylesheet_off
    std.mem.writeInt(u32, buf[72..76], 0, .little); // image_count
    std.mem.writeInt(u32, buf[76..80], str_off, .little); // image_off
    std.mem.writeInt(u32, buf[80..84], str_off, .little);
    std.mem.writeInt(u32, buf[84..88], str_len, .little);
    std.mem.writeInt(u32, buf[88..92], total_size, .little); // image_pool_off
    std.mem.writeInt(u32, buf[92..96], 0, .little); // image_pool_size

    // Chapters: {title_off, href_off, root_node}
    std.mem.writeInt(u32, buf[ch_off + 0 .. ch_off + 4], o_title, .little);
    std.mem.writeInt(u32, buf[ch_off + 4 .. ch_off + 8], o_ch1, .little);
    std.mem.writeInt(u32, buf[ch_off + 8 .. ch_off + 12], 0, .little);
    std.mem.writeInt(u32, buf[ch_off + 12 .. ch_off + 16], o_title, .little);
    std.mem.writeInt(u32, buf[ch_off + 16 .. ch_off + 20], o_ch2, .little);
    std.mem.writeInt(u32, buf[ch_off + 20 .. ch_off + 24], 3, .little);

    const writeNode = struct {
        fn put(dst: []u8, idx: u32, kind: u8, name_off: u32, text_off: u32, first_child: u32) void {
            const base = node_off + idx * 24;
            dst[base] = kind;
            std.mem.writeInt(u32, dst[base + 4 ..][0..4], name_off, .little);
            std.mem.writeInt(u32, dst[base + 8 ..][0..4], text_off, .little);
            std.mem.writeInt(u32, dst[base + 12 ..][0..4], nil, .little);
            std.mem.writeInt(u32, dst[base + 16 ..][0..4], first_child, .little);
            std.mem.writeInt(u32, dst[base + 20 ..][0..4], nil, .little);
        }
    }.put;

    writeNode(buf, 0, 0, o_body, 0, 1);
    writeNode(buf, 1, 0, o_p, 0, 2);
    writeNode(buf, 2, 1, 0, o_t1, nil);
    writeNode(buf, 3, 0, o_body, 0, 4);
    writeNode(buf, 4, 0, o_p, 0, 5);
    writeNode(buf, 5, 1, 0, o_t2, nil);

    const crc = std.hash.Crc32.hash(buf[hdr_bytes..total_size]);
    std.mem.writeInt(u32, buf[96..100], crc, .little);
    return buf;
}

fn ppmHasNonWhiteInk(dir: std.Io.Dir, sub_path: []const u8) !bool {
    const io = std.testing.io;
    const data = try dir.readFileAlloc(io, sub_path, std.testing.allocator, .limited(4 * 1024 * 1024));
    defer std.testing.allocator.free(data);

    var newlines: usize = 0;
    var body_off: usize = 0;
    for (data, 0..) |b, idx| {
        if (b == '\n') {
            newlines += 1;
            if (newlines == 3) {
                body_off = idx + 1;
                break;
            }
        }
    }
    if (body_off == 0 or body_off >= data.len) return false;
    for (data[body_off..]) |b| {
        if (b != 0xFF) return true;
    }
    return false;
}

test "headless multi-chapter EPUB renders deterministic distinct pages and matching tile" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const epub_bytes = try buildTwoChapterEpub(std.testing.allocator);
    defer std.testing.allocator.free(epub_bytes);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "book.epub", .data = epub_bytes });

    const r0 = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "book.epub", "--headless", "--page", "0", "--dump-ppm", "p0.ppm",
    });
    defer freeResult(r0);
    try std.testing.expectEqual(@as(u8, 0), r0.term.exited);
    try std.testing.expect(std.mem.indexOf(u8, r0.stderr, "2 page(s)") != null);

    const r1 = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "book.epub", "--headless", "--page", "1", "--dump-ppm", "p1.ppm",
    });
    defer freeResult(r1);
    try std.testing.expectEqual(@as(u8, 0), r1.term.exited);

    const r_clamp = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "book.epub", "--headless", "--page", "999", "--dump-ppm", "clamp.ppm",
    });
    defer freeResult(r_clamp);
    try std.testing.expectEqual(@as(u8, 0), r_clamp.term.exited);

    const r_tile = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "book.epub", "--headless", "--dump-tile", "0", "--dump-ppm", "t0.ppm",
    });
    defer freeResult(r_tile);
    try std.testing.expectEqual(@as(u8, 0), r_tile.term.exited);

    try std.testing.expect(try ppmHasNonWhiteInk(tmp.dir, "p0.ppm"));
    try std.testing.expect(try ppmHasNonWhiteInk(tmp.dir, "p1.ppm"));
    const h0 = try fileSha256(tmp.dir, "p0.ppm");
    const h1 = try fileSha256(tmp.dir, "p1.ppm");
    const hc = try fileSha256(tmp.dir, "clamp.ppm");
    const ht = try fileSha256(tmp.dir, "t0.ppm");
    try std.testing.expect(!std.mem.eql(u8, &h0, &h1));
    try std.testing.expectEqualStrings(&h1, &hc);
    try std.testing.expectEqualStrings(&h0, &ht);
}

test "headless multi-chapter RABOOK renders deterministic distinct pages and matching tile" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const rbk_bytes = try buildTwoChapterFlatRabook(std.testing.allocator);
    defer std.testing.allocator.free(rbk_bytes);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "book.rabook", .data = rbk_bytes });

    const r0 = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "book.rabook", "--headless", "--page", "0", "--dump-ppm", "p0.ppm",
    });
    defer freeResult(r0);
    try std.testing.expectEqual(@as(u8, 0), r0.term.exited);
    try std.testing.expect(std.mem.indexOf(u8, r0.stderr, "2 page(s)") != null);

    const r1 = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "book.rabook", "--headless", "--page", "1", "--dump-ppm", "p1.ppm",
    });
    defer freeResult(r1);
    try std.testing.expectEqual(@as(u8, 0), r1.term.exited);

    const r_tile = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "book.rabook", "--headless", "--dump-tile", "0", "--dump-ppm", "t0.ppm",
    });
    defer freeResult(r_tile);
    try std.testing.expectEqual(@as(u8, 0), r_tile.term.exited);

    try std.testing.expect(try ppmHasNonWhiteInk(tmp.dir, "p0.ppm"));
    try std.testing.expect(try ppmHasNonWhiteInk(tmp.dir, "p1.ppm"));
    const h0 = try fileSha256(tmp.dir, "p0.ppm");
    const h1 = try fileSha256(tmp.dir, "p1.ppm");
    const ht = try fileSha256(tmp.dir, "t0.ppm");
    try std.testing.expect(!std.mem.eql(u8, &h0, &h1));
    try std.testing.expectEqualStrings(&h0, &ht);
}

test "corrupt EPUB and RABOOK inputs exit with status 1 without creating PPM" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "bad.epub", .data = "not a zip" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "bad.rabook", .data = "RBKC\x00\x00\x00\x00" });

    const r_epub = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "bad.epub", "--headless", "--dump-ppm", "bad_epub.ppm",
    });
    defer freeResult(r_epub);
    try std.testing.expectEqual(@as(u8, 1), r_epub.term.exited);
    try std.testing.expectError(
        error.FileNotFound,
        tmp.dir.statFile(std.testing.io, "bad_epub.ppm", .{ .follow_symlinks = false }),
    );

    const r_rbk = try runTool(tmp.dir, &.{
        tool_options.tool_exe, "bad.rabook", "--headless", "--dump-ppm", "bad_rbk.ppm",
    });
    defer freeResult(r_rbk);
    try std.testing.expectEqual(@as(u8, 1), r_rbk.term.exited);
    try std.testing.expectError(
        error.FileNotFound,
        tmp.dir.statFile(std.testing.io, "bad_rbk.ppm", .{ .follow_symlinks = false }),
    );
}
