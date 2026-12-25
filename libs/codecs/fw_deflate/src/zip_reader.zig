//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap streaming ZIP archive reader (EOCD, Central Directory iterator,
//! Local File Header validation, STORE & DEFLATE streaming extraction with
//! CRC32 and zip-bomb size verification).

const std = @import("std");
const crc32 = @import("crc32.zig");
const inflate = @import("inflate.zig");
const zf = @import("zip_format.zig");

/// Abstract random-access read callback (mirrors embedded VFS / stream media).
pub const ReadFn = *const fn (ctx: ?*anyopaque, offset: u64, dst: []u8) zf.IoError!usize;

/// Abstract streaming extraction output sink callback.
pub const SinkFn = *const fn (ctx: ?*anyopaque, chunk: []const u8) zf.IoError!void;

/// Seekable byte source backing a `ZipReader`.
pub const Media = struct {
    ctx: ?*anyopaque,
    read_fn: ReadFn,
    size: u64,

    pub fn readExact(self: Media, offset: u64, dst: []u8) zf.ZipError!void {
        const end = std.math.add(u64, offset, dst.len) catch return error.TruncatedArchive;
        if (end > self.size) return error.TruncatedArchive;
        var done: usize = 0;
        while (done < dst.len) {
            const got = try self.read_fn(self.ctx, offset + done, dst[done..]);
            if (got == 0) return error.ShortRead;
            done += got;
        }
    }
};

/// Zero-overhead `Media` adapter for an in-memory `[]const u8` ZIP buffer.
pub const SliceMedia = struct {
    bytes: []const u8,

    pub fn init(bytes: []const u8) SliceMedia {
        return .{ .bytes = bytes };
    }

    pub fn media(self: *const SliceMedia) Media {
        return .{
            .ctx = @ptrCast(@constCast(self)),
            .read_fn = readSlice,
            .size = self.bytes.len,
        };
    }

    fn readSlice(ctx: ?*anyopaque, offset: u64, dst: []u8) zf.IoError!usize {
        const raw = ctx orelse return error.IoFailed;
        if (!std.mem.isAligned(@intFromPtr(raw), @alignOf(SliceMedia))) return error.IoFailed;
        const self: *const SliceMedia = @ptrCast(@alignCast(raw));
        if (offset >= self.bytes.len) return 0;
        const off: usize = @intCast(offset);
        const avail = self.bytes.len - off;
        const take = @min(avail, dst.len);
        @memcpy(dst[0..take], self.bytes[off .. off + take]);
        return take;
    }
};

/// Streaming Central Directory entry iterator (zero heap allocation).
pub const CentralDirIter = struct {
    reader: *const ZipReader,
    offset: u64,
    index: u16,

    /// Read the next Central Directory entry, copying its filename into `name_buf`.
    /// Returns `null` when all entries have been yielded.
    pub fn next(self: *CentralDirIter, name_buf: []u8) zf.ZipError!?zf.EntryInfo {
        if (self.index >= self.reader.total_entries) return null;

        const cd_end = self.reader.cd_offset + self.reader.cd_size;
        const hdr_end = std.math.add(u64, self.offset, zf.central_dir_header_size) catch {
            return error.CorruptHeader;
        };
        if (hdr_end > cd_end) return error.TruncatedArchive;

        var hdr: [zf.central_dir_header_size]u8 = undefined;
        try self.reader.media.readExact(self.offset, &hdr);

        if (zf.readU32Le(&hdr, 0) != zf.sig_central_dir_header) {
            return error.InvalidSignature;
        }

        const version_made_by = zf.readU16Le(&hdr, 4);
        const version_needed = zf.readU16Le(&hdr, 6);
        const flags = zf.readU16Le(&hdr, 8);
        const method_raw = zf.readU16Le(&hdr, 10);
        const dos_time = zf.readU16Le(&hdr, 12);
        const dos_date = zf.readU16Le(&hdr, 14);
        const entry_crc = zf.readU32Le(&hdr, 16);
        const comp_size = zf.readU32Le(&hdr, 20);
        const uncomp_size = zf.readU32Le(&hdr, 24);
        const name_len = zf.readU16Le(&hdr, 28);
        const extra_len = zf.readU16Le(&hdr, 30);
        const comment_len = zf.readU16Le(&hdr, 32);
        const disk_start = zf.readU16Le(&hdr, 34);
        const external_attrs = zf.readU32Le(&hdr, 38);
        const local_off = zf.readU32Le(&hdr, 42);

        if (disk_start != 0) return error.MultiDiskUnsupported;

        const var_len: u64 = @as(u64, name_len) + @as(u64, extra_len) + @as(u64, comment_len);
        const next_off = std.math.add(u64, hdr_end, var_len) catch return error.CorruptHeader;
        if (next_off > cd_end) return error.TruncatedArchive;
        if (name_len > name_buf.len) return error.NameTooLong;

        if (name_len > 0) {
            try self.reader.media.readExact(hdr_end, name_buf[0..name_len]);
        }

        var comp64: u64 = comp_size;
        var uncomp64: u64 = uncomp_size;
        var local64: u64 = local_off;
        var corrupt_zip64 = false;
        const need_uncomp = (uncomp_size == 0xFFFF_FFFF);
        const need_comp = (comp_size == 0xFFFF_FFFF);
        const need_local = (local_off == 0xFFFF_FFFF);
        if (need_uncomp or need_comp or need_local) {
            var got_zip64 = false;
            var extra_buf: [512]u8 = undefined;
            if (extra_len <= extra_buf.len and extra_len > 0) {
                try self.reader.media.readExact(hdr_end + @as(u64, name_len), extra_buf[0..extra_len]);
                var ep: usize = 0;
                while (ep + 4 <= extra_len) {
                    const tag = zf.readU16Le(&extra_buf, ep);
                    const sz = zf.readU16Le(&extra_buf, ep + 2);
                    const end_ep = ep + 4 + sz;
                    if (end_ep > extra_len) {
                        corrupt_zip64 = true;
                        break;
                    }
                    if (tag == 0x0001) {
                        var fp: usize = ep + 4;
                        if (need_uncomp) {
                            if (fp + 8 > end_ep) {
                                corrupt_zip64 = true;
                                break;
                            }
                            uncomp64 = std.mem.readInt(u64, extra_buf[fp..][0..8], .little);
                            fp += 8;
                        }
                        if (need_comp) {
                            if (fp + 8 > end_ep) {
                                corrupt_zip64 = true;
                                break;
                            }
                            comp64 = std.mem.readInt(u64, extra_buf[fp..][0..8], .little);
                            fp += 8;
                        }
                        if (need_local) {
                            if (fp + 8 > end_ep) {
                                corrupt_zip64 = true;
                                break;
                            }
                            local64 = std.mem.readInt(u64, extra_buf[fp..][0..8], .little);
                        }
                        got_zip64 = true;
                        break;
                    }
                    ep = end_ep;
                }
            }
            if (!got_zip64) corrupt_zip64 = true;
        }

        const entry_index = self.index;
        self.index += 1;
        self.offset = next_off;

        return .{
            .index = entry_index,
            .version_made_by = version_made_by,
            .version_needed = version_needed,
            .flags = flags,
            .method = @fromBackingInt(@intCast(method_raw)),
            .dos_time = dos_time,
            .dos_date = dos_date,
            .crc32 = entry_crc,
            .compressed_size = comp64,
            .uncompressed_size = uncomp64,
            .external_attrs = external_attrs,
            .local_header_offset = local64,
            .corrupt_zip64 = corrupt_zip64,
            .name = name_buf[0..name_len],
        };
    }
};

/// Zero-heap streaming ZIP archive reader.
pub const ZipReader = struct {
    media: Media,
    eocd_offset: u64,
    cd_offset: u64,
    cd_size: u64,
    total_entries: u16,
    comment_len: u16,

    /// Open a ZIP archive by scanning backwards for EOCD within `tail_scratch`
    /// (recommended 256..65557 bytes; minimum 22 bytes).
    pub fn open(media: Media, tail_scratch: []u8) zf.ZipError!ZipReader {
        if (tail_scratch.len < zf.eocd_min_size) return error.ScratchTooSmall;
        if (media.size < zf.eocd_min_size) return error.TruncatedArchive;

        const max_tail: u64 = @min(media.size, @min(@as(u64, tail_scratch.len), zf.max_eocd_search));
        const tail_len: usize = @intCast(max_tail);
        const tail_start = media.size - max_tail;

        try media.readExact(tail_start, tail_scratch[0..tail_len]);

        var pos: usize = tail_len - zf.eocd_min_size;
        while (true) {
            if (zf.readU32Le(tail_scratch, pos) == zf.sig_eocd) {
                const comment_len = zf.readU16Le(tail_scratch, pos + 20);
                if (pos + zf.eocd_min_size + @as(usize, comment_len) == tail_len) {
                    const disk_num = zf.readU16Le(tail_scratch, pos + 4);
                    const cd_disk = zf.readU16Le(tail_scratch, pos + 6);
                    const disk_entries = zf.readU16Le(tail_scratch, pos + 8);
                    const total_entries = zf.readU16Le(tail_scratch, pos + 10);
                    const cd_size = zf.readU32Le(tail_scratch, pos + 12);
                    const cd_offset = zf.readU32Le(tail_scratch, pos + 16);

                    if (disk_num == 0xFFFF or cd_disk == 0xFFFF or
                        disk_entries == 0xFFFF or total_entries == 0xFFFF or
                        cd_size == 0xFFFF_FFFF or cd_offset == 0xFFFF_FFFF)
                    {
                        return error.Zip64Unsupported;
                    }
                    if (disk_num != 0 or cd_disk != 0 or disk_entries != total_entries) {
                        return error.MultiDiskUnsupported;
                    }

                    const eocd_offset = tail_start + @as(u64, pos);
                    const cd_end = std.math.add(u64, cd_offset, cd_size) catch {
                        return error.CorruptHeader;
                    };
                    if (cd_end > eocd_offset) return error.CorruptHeader;

                    return .{
                        .media = media,
                        .eocd_offset = eocd_offset,
                        .cd_offset = cd_offset,
                        .cd_size = cd_size,
                        .total_entries = total_entries,
                        .comment_len = comment_len,
                    };
                }
            }
            if (pos == 0) break;
            pos -= 1;
        }
        return error.EocdNotFound;
    }

    pub fn entryCount(self: *const ZipReader) u16 {
        return self.total_entries;
    }

    pub fn iterate(self: *const ZipReader) CentralDirIter {
        return .{
            .reader = self,
            .offset = self.cd_offset,
            .index = 0,
        };
    }

    /// Find an entry by exact path name without heap allocation.
    pub fn findEntry(self: *const ZipReader, path: []const u8, name_buf: []u8) zf.ZipError!?zf.EntryInfo {
        var it = self.iterate();
        while (try it.next(name_buf)) |entry| {
            if (std.mem.eql(u8, entry.name, path)) return entry;
        }
        return null;
    }

    /// Retrieve the `target_index`-th entry in Central Directory order.
    pub fn entryAt(self: *const ZipReader, target_index: u16, name_buf: []u8) zf.ZipError!zf.EntryInfo {
        if (target_index >= self.total_entries) return error.EntryNotFound;
        var it = self.iterate();
        while (try it.next(name_buf)) |entry| {
            if (entry.index == target_index) return entry;
        }
        return error.EntryNotFound;
    }

    /// Validate the Local File Header for `entry` and return the byte offset where
    /// its compressed payload begins.
    pub fn locateDataOffset(self: *const ZipReader, entry: *const zf.EntryInfo) zf.ZipError!u64 {
        if (entry.corrupt_zip64) return error.CorruptHeader;
        if ((entry.flags & zf.Flags.encrypted) != 0) return error.EncryptedUnsupported;

        const lfh_off: u64 = entry.local_header_offset;
        const lfh_end = std.math.add(u64, lfh_off, zf.local_header_size) catch {
            return error.CorruptHeader;
        };
        if (lfh_end > self.cd_offset) return error.CorruptHeader;

        var hdr: [zf.local_header_size]u8 = undefined;
        try self.media.readExact(lfh_off, &hdr);
        if (zf.readU32Le(&hdr, 0) != zf.sig_local_file_header) {
            return error.InvalidSignature;
        }

        const lfh_flags = zf.readU16Le(&hdr, 6);
        const lfh_method = zf.readU16Le(&hdr, 8);
        const lfh_crc = zf.readU32Le(&hdr, 14);
        const lfh_comp = zf.readU32Le(&hdr, 18);
        const lfh_uncomp = zf.readU32Le(&hdr, 22);
        const lfh_name_len = zf.readU16Le(&hdr, 26);
        const lfh_extra_len = zf.readU16Le(&hdr, 28);

        if ((lfh_flags & zf.Flags.encrypted) != 0) return error.EncryptedUnsupported;
        if (lfh_method != @backingInt(entry.method)) return error.CorruptHeader;

        // When data descriptor (GP bit 3) is NOT set, local header must match central dir.
        if ((lfh_flags & zf.Flags.data_descriptor) == 0) {
            if (lfh_crc != entry.crc32 or
                lfh_comp != entry.compressed_size or
                lfh_uncomp != entry.uncompressed_size)
            {
                return error.CorruptHeader;
            }
        }

        const data_off = std.math.add(
            u64,
            lfh_end,
            @as(u64, lfh_name_len) + @as(u64, lfh_extra_len),
        ) catch return error.CorruptHeader;
        const data_end = std.math.add(u64, data_off, entry.compressed_size) catch {
            return error.CorruptHeader;
        };
        if (data_end > self.cd_offset) return error.CorruptHeader;

        return data_off;
    }

    /// Stream-extract an entry into `sink_fn` using caller-supplied `io_buf`, `out_buf`,
    /// and `inflater`. Verifies exact uncompressed size and IEEE CRC-32.
    pub fn extractStreaming(
        self: *const ZipReader,
        entry: *const zf.EntryInfo,
        io_buf: []u8,
        out_buf: []u8,
        inflater: *inflate.Inflater,
        sink_ctx: ?*anyopaque,
        sink_fn: SinkFn,
    ) zf.ZipError!u64 {
        if (io_buf.len == 0 or out_buf.len == 0) return error.ScratchTooSmall;
        const data_off = try self.locateDataOffset(entry);

        var crc = crc32.Crc32.init();
        var total_out: u64 = 0;

        switch (entry.method) {
            .store => {
                if (entry.compressed_size != entry.uncompressed_size) return error.SizeMismatch;
                var remaining: u64 = entry.compressed_size;
                var off = data_off;
                while (remaining > 0) {
                    const take: usize = @intCast(@min(remaining, @as(u64, io_buf.len)));
                    try self.media.readExact(off, io_buf[0..take]);
                    crc.update(io_buf[0..take]);
                    try sink_fn(sink_ctx, io_buf[0..take]);
                    off += take;
                    remaining -= take;
                    total_out += take;
                }
            },
            .deflate => {
                inflater.initInPlace();
                var remaining_in: u64 = entry.compressed_size;
                var off = data_off;
                var in_pos: usize = 0;
                var in_len: usize = 0;

                while (true) {
                    if (in_pos == in_len and remaining_in > 0) {
                        const take: usize = @intCast(@min(remaining_in, @as(u64, io_buf.len)));
                        try self.media.readExact(off, io_buf[0..take]);
                        off += take;
                        remaining_in -= take;
                        in_pos = 0;
                        in_len = take;
                    }

                    const res = try inflater.step(io_buf[in_pos..in_len], out_buf);
                    in_pos += res.consumed;

                    if (res.written > 0) {
                        const next_total = std.math.add(u64, total_out, res.written) catch {
                            return error.SizeMismatch;
                        };
                        if (next_total > entry.uncompressed_size) return error.SizeMismatch;
                        crc.update(out_buf[0..res.written]);
                        try sink_fn(sink_ctx, out_buf[0..res.written]);
                        total_out = next_total;
                    }

                    switch (res.status) {
                        .done => break,
                        .need_output => continue,
                        .need_input => {
                            if (in_pos == in_len and remaining_in == 0) {
                                return error.UnexpectedEof;
                            }
                        },
                    }
                }
            },
            else => return error.UnsupportedMethod,
        }

        if (total_out != entry.uncompressed_size) return error.SizeMismatch;
        if (crc.final() != entry.crc32) return error.Crc32Mismatch;
        return total_out;
    }

    /// Extract an entry directly into a caller-provided `dst` slice (zero extra copy).
    pub fn extractToSlice(
        self: *const ZipReader,
        entry: *const zf.EntryInfo,
        dst: []u8,
        io_buf: []u8,
        inflater: *inflate.Inflater,
    ) zf.ZipError!usize {
        if (entry.uncompressed_size > dst.len) return error.OutputTooSmall;
        if (io_buf.len == 0) return error.ScratchTooSmall;

        const data_off = try self.locateDataOffset(entry);
        const expected_len: usize = @intCast(entry.uncompressed_size);

        switch (entry.method) {
            .store => {
                if (entry.compressed_size != entry.uncompressed_size) return error.SizeMismatch;
                try self.media.readExact(data_off, dst[0..expected_len]);
                if (crc32.checksum(dst[0..expected_len]) != entry.crc32) {
                    return error.Crc32Mismatch;
                }
                return expected_len;
            },
            .deflate => {
                inflater.initInPlace();
                var remaining_in: u64 = entry.compressed_size;
                var off = data_off;
                var in_pos: usize = 0;
                var in_len: usize = 0;
                var out_pos: usize = 0;

                while (true) {
                    if (in_pos == in_len and remaining_in > 0) {
                        const take: usize = @intCast(@min(remaining_in, @as(u64, io_buf.len)));
                        try self.media.readExact(off, io_buf[0..take]);
                        off += take;
                        remaining_in -= take;
                        in_pos = 0;
                        in_len = take;
                    }

                    const res = try inflater.step(io_buf[in_pos..in_len], dst[out_pos..expected_len]);
                    in_pos += res.consumed;
                    out_pos += res.written;

                    switch (res.status) {
                        .done => break,
                        .need_output => return error.SizeMismatch,
                        .need_input => {
                            if (in_pos == in_len and remaining_in == 0) {
                                return error.UnexpectedEof;
                            }
                        },
                    }
                }

                if (out_pos != expected_len) return error.SizeMismatch;
                if (crc32.checksum(dst[0..expected_len]) != entry.crc32) {
                    return error.Crc32Mismatch;
                }
                return expected_len;
            },
            else => return error.UnsupportedMethod,
        }
    }
};
