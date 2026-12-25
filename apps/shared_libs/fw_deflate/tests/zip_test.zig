//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const zd = @import("fw_deflate");

const ChunkedReadMedia = struct {
    bytes: []const u8,
    max_chunk: usize,
    read_calls: usize = 0,

    fn media(self: *ChunkedReadMedia) zd.zip_reader.Media {
        return .{
            .ctx = @ptrCast(self),
            .read_fn = readFn,
            .size = self.bytes.len,
        };
    }

    fn readFn(ctx: ?*anyopaque, offset: u64, dst: []u8) zd.zip_format.IoError!usize {
        const self: *ChunkedReadMedia = @ptrCast(@alignCast(ctx orelse return error.IoFailed));
        self.read_calls += 1;
        if (offset >= self.bytes.len) return 0;
        const off: usize = @intCast(offset);
        const take = @min(@min(self.bytes.len - off, dst.len), self.max_chunk);
        @memcpy(dst[0..take], self.bytes[off .. off + take]);
        return take;
    }
};

const CollectSink = struct {
    buf: []u8,
    pos: usize = 0,
    calls: usize = 0,

    fn sinkFn(ctx: ?*anyopaque, chunk: []const u8) zd.zip_format.IoError!void {
        const self: *CollectSink = @ptrCast(@alignCast(ctx orelse return error.IoFailed));
        self.calls += 1;
        if (chunk.len > self.buf.len - self.pos) return error.IoFailed;
        @memcpy(self.buf[self.pos .. self.pos + chunk.len], chunk);
        self.pos += chunk.len;
    }
};

test "empty ZIP archive with comment roundtrip" {
    var archive_buf: [256]u8 = undefined;
    var cd_scratch: [256]u8 = undefined;
    var sink = zd.zip_writer.SliceSink.init(&archive_buf);
    var writer = zd.ZipWriter.init(sink.sink(), &cd_scratch);

    const total = try writer.finish("RA8 empty zip comment");
    try std.testing.expectEqual(@as(u64, 22 + "RA8 empty zip comment".len), total);

    var sm = zd.zip_reader.SliceMedia.init(sink.written());
    var tail: [128]u8 = undefined;
    const reader = try zd.ZipReader.open(sm.media(), &tail);
    try std.testing.expectEqual(@as(u16, 0), reader.entryCount());
    try std.testing.expectEqual(@as(u16, "RA8 empty zip comment".len), reader.comment_len);

    var name_buf: [64]u8 = undefined;
    var it = reader.iterate();
    try std.testing.expectEqual(@as(?zd.ZipEntryInfo, null), try it.next(&name_buf));
}

test "multi-entry ZIP writer + streaming reader (STORE, DEFLATE, auto, directory, large wrap)" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const big_chapter = try allocator.alloc(u8, 48 * 1024);
    defer allocator.free(big_chapter);
    const line = "<p>Chapter 1: Streaming EPUB reader over zero-heap Zig DEFLATE.</p>\n";
    for (big_chapter, 0..) |*b, i| b.* = line[i % line.len];

    var random_blob: [256]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(0x1605_BEEF);
    prng.random().bytes(&random_blob);

    const archive_buf = try allocator.alloc(u8, 128 * 1024);
    defer allocator.free(archive_buf);
    const comp_scratch = try allocator.alloc(u8, 64 * 1024);
    defer allocator.free(comp_scratch);
    var cd_scratch: [4096]u8 = undefined;

    var sink = zd.zip_writer.SliceSink.init(archive_buf);
    var writer = zd.ZipWriter.init(sink.sink(), &cd_scratch);

    // 0: EPUB mimetype (must be STORED)
    try writer.addEntry("mimetype", "application/epub+zip", .{ .compression = .store }, null, &.{});
    // 1: Directory entry
    try writer.addEntry("OEBPS/", "", .{ .compression = .store }, null, &.{});
    // 2: Large compressible XHTML chapter (DEFLATE)
    try writer.addEntry("OEBPS/ch1.xhtml", big_chapter, .{ .compression = .deflate }, deflater, comp_scratch);
    // 3: High-entropy blob in auto mode (should auto-select STORE)
    try writer.addEntry("OEBPS/noise.bin", &random_blob, .{ .compression = .auto }, deflater, comp_scratch);
    // 4: Pure streaming DEFLATE entry with Data Descriptor (GP bit 3)
    try writer.beginStreamingEntry("OEBPS/streamed.txt", .{ .compression = .deflate }, deflater);
    const stream_unit = "Streaming chunk A! Streaming chunk B! Streaming chunk C! ";
    var stream_text_buf: [stream_unit.len * 40]u8 = undefined;
    for (0..40) |k| @memcpy(stream_text_buf[k * stream_unit.len .. (k + 1) * stream_unit.len], stream_unit);
    const stream_text: []const u8 = &stream_text_buf;
    var off: usize = 0;
    while (off < stream_text.len) {
        const end = @min(off + 113, stream_text.len);
        try writer.writeStreamingChunk(stream_text[off..end], comp_scratch);
        off = end;
    }
    try writer.endStreamingEntry(comp_scratch);

    _ = try writer.finish("ra8-epub-test");
    const zip_bytes = sink.written();

    // Read back using tiny 7-byte short-read media callback!
    var chunked = ChunkedReadMedia{ .bytes = zip_bytes, .max_chunk = 7 };
    var tail: [128]u8 = undefined;
    const reader = try zd.ZipReader.open(chunked.media(), &tail);
    try std.testing.expectEqual(@as(u16, 5), reader.entryCount());
    try std.testing.expect(chunked.read_calls > 1);

    var name_buf: [256]u8 = undefined;
    var io_buf: [64]u8 = undefined;

    // Verify entry 0 (mimetype)
    const e0 = (try reader.findEntry("mimetype", &name_buf)).?;
    try std.testing.expectEqual(zd.ZipMethod.store, e0.method);
    var mime_out: [64]u8 = undefined;
    const mime_len = try reader.extractToSlice(&e0, &mime_out, &io_buf, inflater);
    try std.testing.expectEqualStrings("application/epub+zip", mime_out[0..mime_len]);

    // Verify entry 1 (directory)
    const e1 = try reader.entryAt(1, &name_buf);
    try std.testing.expect(e1.isDirectory());

    // Verify entry 2 (large 48 KiB DEFLATE chapter via extractStreaming with small 37-byte out_buf)
    const e2 = (try reader.findEntry("OEBPS/ch1.xhtml", &name_buf)).?;
    try std.testing.expectEqual(zd.ZipMethod.deflate, e2.method);
    try std.testing.expect(e2.compressed_size < e2.uncompressed_size / 10);

    const ch_out = try allocator.alloc(u8, big_chapter.len);
    defer allocator.free(ch_out);
    var collect = CollectSink{ .buf = ch_out };
    var tiny_out: [37]u8 = undefined;
    const streamed_n = try reader.extractStreaming(&e2, &io_buf, &tiny_out, inflater, @ptrCast(&collect), CollectSink.sinkFn);
    try std.testing.expectEqual(@as(u64, big_chapter.len), streamed_n);
    try std.testing.expect(collect.calls > 100);
    try std.testing.expectEqualSlices(u8, big_chapter, ch_out);

    // Verify entry 3 (noise auto-selected STORE)
    const e3 = (try reader.findEntry("OEBPS/noise.bin", &name_buf)).?;
    try std.testing.expectEqual(zd.ZipMethod.store, e3.method);
    var noise_out: [256]u8 = undefined;
    const noise_len = try reader.extractToSlice(&e3, &noise_out, &io_buf, inflater);
    try std.testing.expectEqualSlices(u8, &random_blob, noise_out[0..noise_len]);

    // Verify entry 4 (streaming Data Descriptor entry)
    const e4 = (try reader.findEntry("OEBPS/streamed.txt", &name_buf)).?;
    try std.testing.expect(e4.hasDataDescriptor());
    try std.testing.expectEqual(zd.ZipMethod.deflate, e4.method);
    const s_out = try allocator.alloc(u8, stream_text.len);
    defer allocator.free(s_out);
    const s_len = try reader.extractToSlice(&e4, s_out, &io_buf, inflater);
    try std.testing.expectEqualStrings(stream_text, s_out[0..s_len]);
}

test "ZIP reader rejects corrupted CRC, zip-bomb size lie, encrypted flag, and bad signatures" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    var archive_buf: [4096]u8 = undefined;
    var comp_scratch: [1024]u8 = undefined;
    var cd_scratch: [512]u8 = undefined;

    var sink = zd.zip_writer.SliceSink.init(&archive_buf);
    var writer = zd.ZipWriter.init(sink.sink(), &cd_scratch);
    const payload_unit = "Verify CRC and size bomb defenses!";
    var payload_buf: [payload_unit.len * 8]u8 = undefined;
    for (0..8) |k| @memcpy(payload_buf[k * payload_unit.len .. (k + 1) * payload_unit.len], payload_unit);
    const payload: []const u8 = &payload_buf;
    try writer.addEntry("test.txt", payload, .{ .compression = .deflate }, deflater, &comp_scratch);
    _ = try writer.finish("");

    var mutable_zip: [4096]u8 = undefined;
    const zip_len = sink.written().len;
    @memcpy(mutable_zip[0..zip_len], sink.written());

    var tail: [128]u8 = undefined;
    var name_buf: [64]u8 = undefined;
    var io_buf: [64]u8 = undefined;
    var out_buf: [1024]u8 = undefined;

    // 1. Corrupt CRC32 in both LFH and CD -> Crc32Mismatch.
    {
        var copy = mutable_zip;
        var sm = zd.zip_reader.SliceMedia.init(copy[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        const bad_crc = e.crc32 ^ 0xDEAD_BEEF;
        std.mem.writeInt(u32, copy[14..18], bad_crc, .little);
        e.crc32 = bad_crc;
        try std.testing.expectError(error.Crc32Mismatch, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 2. Zip-bomb lie: declare uncompressed_size smaller than actual inflated stream -> SizeMismatch.
    {
        var copy = mutable_zip;
        var sm = zd.zip_reader.SliceMedia.init(copy[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        e.uncompressed_size = 10;
        std.mem.writeInt(u32, copy[22..26], 10, .little);
        try std.testing.expectError(error.SizeMismatch, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 3. OutputTooSmall when dst < uncompressed_size.
    {
        var sm = zd.zip_reader.SliceMedia.init(mutable_zip[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        const e = try r.entryAt(0, &name_buf);
        try std.testing.expectError(error.OutputTooSmall, r.extractToSlice(&e, out_buf[0..10], &io_buf, inflater));
    }

    // 4. Encrypted flag rejected.
    {
        var sm = zd.zip_reader.SliceMedia.init(mutable_zip[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        e.flags |= zd.zip_format.Flags.encrypted;
        try std.testing.expectError(error.EncryptedUnsupported, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 5. Unsupported method rejected.
    {
        var copy = mutable_zip;
        var sm = zd.zip_reader.SliceMedia.init(copy[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        e.method = @fromBackingInt(@intCast(14)); // LZMA
        std.mem.writeInt(u16, copy[8..10], 14, .little);
        try std.testing.expectError(error.UnsupportedMethod, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 6. Missing EOCD rejected.
    {
        var garbage: [64]u8 = @splat(0x42);
        var sm = zd.zip_reader.SliceMedia.init(&garbage);
        try std.testing.expectError(error.EocdNotFound, zd.ZipReader.open(sm.media(), &tail));
    }
}

test "zip SliceMedia and SliceSink reject misaligned opaque ctx" {
    var raw: [64]u8 align(16) = @splat(0);
    var dst: [8]u8 = @splat(0);
    var sm = zd.zip_reader.SliceMedia.init(&dst);
    var ss = zd.zip_writer.SliceSink.init(&dst);
    try std.testing.expectError(error.IoFailed, sm.media().read_fn(@ptrCast(&raw[1]), 0, &dst));
    try std.testing.expectError(error.IoFailed, ss.sink().write_fn(@ptrCast(&raw[1]), &dst));
}
