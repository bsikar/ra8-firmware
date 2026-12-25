//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap streaming ZIP archive writer supporting both known-size entries
//! (STORE / DEFLATE / auto-select) and pure forward-streaming entries via
//! PKWARE Data Descriptors (GP flag bit 3). Central Directory records are
//! staged in a caller-owned bounded scratch slice.

const std = @import("std");
const crc32 = @import("crc32.zig");
const deflate = @import("deflate.zig");
const zf = @import("zip_format.zig");

/// Abstract forward-only output write callback.
pub const WriteFn = *const fn (ctx: ?*anyopaque, data: []const u8) zf.IoError!void;

pub const Sink = struct {
    ctx: ?*anyopaque,
    write_fn: WriteFn,

    pub fn writeAll(self: Sink, data: []const u8) zf.IoError!void {
        if (data.len == 0) return;
        try self.write_fn(self.ctx, data);
    }
};

/// Zero-overhead `Sink` adapter targeting a bounded `[]u8` buffer.
pub const SliceSink = struct {
    buf: []u8,
    pos: usize = 0,

    pub fn init(buf: []u8) SliceSink {
        return .{ .buf = buf, .pos = 0 };
    }

    pub fn sink(self: *SliceSink) Sink {
        return .{
            .ctx = @ptrCast(self),
            .write_fn = writeSlice,
        };
    }

    pub fn written(self: *const SliceSink) []const u8 {
        return self.buf[0..self.pos];
    }

    fn writeSlice(ctx: ?*anyopaque, data: []const u8) zf.IoError!void {
        const raw = ctx orelse return error.IoFailed;
        if (!std.mem.isAligned(@intFromPtr(raw), @alignOf(SliceSink))) return error.IoFailed;
        const self: *SliceSink = @ptrCast(@alignCast(raw));
        if (self.pos > self.buf.len or data.len > self.buf.len - self.pos) return error.IoFailed;
        @memcpy(self.buf[self.pos .. self.pos + data.len], data);
        self.pos += data.len;
    }
};

pub const CompressionChoice = enum {
    /// Store uncompressed (method 0).
    store,
    /// Compress with DEFLATE (method 8).
    deflate,
    /// Compress with DEFLATE if smaller than raw, otherwise STORE.
    auto,
};

pub const EntryOptions = struct {
    compression: CompressionChoice = .auto,
    deflate_opts: deflate.Options = .{},
    dos_time: u16 = 0,
    dos_date: u16 = 0x0021, // 1980-01-01 (valid DOS date)
    external_attrs: u32 = 0,
    utf8: bool = true,
};

const ActiveStream = struct {
    method: zf.Method,
    flags: u16,
    dos_time: u16,
    dos_date: u16,
    external_attrs: u32,
    local_header_offset: u32,
    cd_record_offset: usize,
    name_len: u16,
    crc: crc32.Crc32,
    comp_size: u64,
    uncomp_size: u64,
    deflater: ?*deflate.Deflater,
};

/// Zero-heap streaming ZIP archive writer.
pub const ZipWriter = struct {
    sink: Sink,
    cd_scratch: []u8,
    cd_len: usize = 0,
    bytes_written: u64 = 0,
    entry_count: u16 = 0,
    finished: bool = false,
    active_stream: ?ActiveStream = null,

    pub fn init(sink: Sink, cd_scratch: []u8) ZipWriter {
        return .{
            .sink = sink,
            .cd_scratch = cd_scratch,
        };
    }

    fn emit(self: *ZipWriter, data: []const u8) zf.ZipError!void {
        try self.sink.writeAll(data);
        self.bytes_written += data.len;
    }

    /// Add a complete in-memory entry to the archive (no data descriptor needed).
    pub fn addEntry(
        self: *ZipWriter,
        name: []const u8,
        data: []const u8,
        opts: EntryOptions,
        deflater: ?*deflate.Deflater,
        comp_scratch: []u8,
    ) zf.ZipError!void {
        if (self.finished) return error.ArchiveFinished;
        if (self.active_stream != null) return error.StreamActive;
        if (self.entry_count == 0xFFFF) return error.TooManyEntries;
        if (name.len > 0xFFFF) return error.NameTooLong;
        if (data.len > 0xFFFF_FFFF) return error.EntryTooLarge;
        if (self.bytes_written > 0xFFFF_FFFF) return error.EntryTooLarge;

        const cd_record_size = zf.central_dir_header_size + name.len;
        if (self.cd_len > self.cd_scratch.len or cd_record_size > self.cd_scratch.len - self.cd_len) return error.ScratchTooSmall;

        const entry_crc = crc32.checksum(data);
        var method: zf.Method = .store;
        var payload: []const u8 = data;

        switch (opts.compression) {
            .store => {},
            .deflate => {
                const d = deflater orelse return error.MissingDeflater;
                const comp_len = try d.compress(data, comp_scratch, opts.deflate_opts);
                method = .deflate;
                payload = comp_scratch[0..comp_len];
            },
            .auto => {
                if (deflater) |d| {
                    if (comp_scratch.len >= data.len and data.len > 0) {
                        if (d.compress(data, comp_scratch, opts.deflate_opts)) |comp_len| {
                            if (comp_len < data.len) {
                                method = .deflate;
                                payload = comp_scratch[0..comp_len];
                            }
                        } else |err| switch (err) {
                            error.OutputTooSmall => {},
                            else => return err,
                        }
                    }
                }
            },
        }

        if (payload.len > 0xFFFF_FFFF) return error.EntryTooLarge;

        const local_off: u32 = @intCast(self.bytes_written);
        const flags: u16 = if (opts.utf8) zf.Flags.utf8 else 0;
        const ver_needed: u16 = if (method == .deflate) zf.version_needed_deflate else zf.version_needed_store;

        var lfh: [zf.local_header_size]u8 = undefined;
        zf.writeU32Le(&lfh, 0, zf.sig_local_file_header);
        zf.writeU16Le(&lfh, 4, ver_needed);
        zf.writeU16Le(&lfh, 6, flags);
        zf.writeU16Le(&lfh, 8, @backingInt(method));
        zf.writeU16Le(&lfh, 10, opts.dos_time);
        zf.writeU16Le(&lfh, 12, opts.dos_date);
        zf.writeU32Le(&lfh, 14, entry_crc);
        zf.writeU32Le(&lfh, 18, @intCast(payload.len));
        zf.writeU32Le(&lfh, 22, @intCast(data.len));
        zf.writeU16Le(&lfh, 26, @intCast(name.len));
        zf.writeU16Le(&lfh, 28, 0);

        try self.emit(&lfh);
        try self.emit(name);
        try self.emit(payload);

        self.appendCdRecord(
            ver_needed,
            flags,
            method,
            opts.dos_time,
            opts.dos_date,
            entry_crc,
            @intCast(payload.len),
            @intCast(data.len),
            opts.external_attrs,
            local_off,
            name,
        );
        self.entry_count += 1;
    }

    /// Begin a forward-streaming entry using a PKWARE Data Descriptor (GP flag bit 3).
    /// Supports arbitrarily large entries without knowing size or CRC upfront.
    pub fn beginStreamingEntry(
        self: *ZipWriter,
        name: []const u8,
        opts: EntryOptions,
        deflater: ?*deflate.Deflater,
    ) zf.ZipError!void {
        if (self.finished) return error.ArchiveFinished;
        if (self.active_stream != null) return error.StreamActive;
        if (self.entry_count == 0xFFFF) return error.TooManyEntries;
        if (name.len > 0xFFFF) return error.NameTooLong;
        if (self.bytes_written > 0xFFFF_FFFF) return error.EntryTooLarge;

        const cd_record_size = zf.central_dir_header_size + name.len;
        if (self.cd_len > self.cd_scratch.len or cd_record_size > self.cd_scratch.len - self.cd_len) return error.ScratchTooSmall;

        const method: zf.Method = switch (opts.compression) {
            .store => .store,
            .deflate, .auto => if (deflater != null) .deflate else .store,
        };
        if (opts.compression == .deflate and deflater == null) return error.MissingDeflater;

        if (method == .deflate) {
            const d = deflater orelse return error.MissingDeflater;
            d.initInPlace(opts.deflate_opts);
        }

        const local_off: u32 = @intCast(self.bytes_written);
        const flags: u16 = zf.Flags.data_descriptor | (if (opts.utf8) zf.Flags.utf8 else 0);
        const ver_needed: u16 = if (method == .deflate) zf.version_needed_deflate else zf.version_needed_store;

        var lfh: [zf.local_header_size]u8 = undefined;
        zf.writeU32Le(&lfh, 0, zf.sig_local_file_header);
        zf.writeU16Le(&lfh, 4, ver_needed);
        zf.writeU16Le(&lfh, 6, flags);
        zf.writeU16Le(&lfh, 8, @backingInt(method));
        zf.writeU16Le(&lfh, 10, opts.dos_time);
        zf.writeU16Le(&lfh, 12, opts.dos_date);
        zf.writeU32Le(&lfh, 14, 0); // CRC filled in data descriptor
        zf.writeU32Le(&lfh, 18, 0); // comp_size filled in data descriptor
        zf.writeU32Le(&lfh, 22, 0); // uncomp_size filled in data descriptor
        zf.writeU16Le(&lfh, 26, @intCast(name.len));
        zf.writeU16Le(&lfh, 28, 0);

        try self.emit(&lfh);
        try self.emit(name);

        // Reserve Central Directory slot now and copy the filename into it.
        const cd_off = self.cd_len;
        @memcpy(self.cd_scratch[cd_off + zf.central_dir_header_size .. cd_off + cd_record_size], name);
        self.cd_len += cd_record_size;

        self.active_stream = .{
            .method = method,
            .flags = flags,
            .dos_time = opts.dos_time,
            .dos_date = opts.dos_date,
            .external_attrs = opts.external_attrs,
            .local_header_offset = local_off,
            .cd_record_offset = cd_off,
            .name_len = @intCast(name.len),
            .crc = crc32.Crc32.init(),
            .comp_size = 0,
            .uncomp_size = 0,
            .deflater = if (method == .deflate) deflater else null,
        };
    }

    /// Write one chunk of uncompressed bytes into the currently active streaming entry.
    pub fn writeStreamingChunk(self: *ZipWriter, chunk: []const u8, comp_buf: []u8) zf.ZipError!void {
        const st = &(self.active_stream orelse return error.NoActiveStream);
        if (chunk.len == 0) return;

        const next_uncomp = std.math.add(u64, st.uncomp_size, chunk.len) catch return error.EntryTooLarge;
        if (next_uncomp > 0xFFFF_FFFF) return error.EntryTooLarge;

        st.crc.update(chunk);
        st.uncomp_size = next_uncomp;

        switch (st.method) {
            .store => {
                const next_comp = std.math.add(u64, st.comp_size, chunk.len) catch return error.EntryTooLarge;
                if (next_comp > 0xFFFF_FFFF) return error.EntryTooLarge;
                try self.emit(chunk);
                st.comp_size = next_comp;
            },
            .deflate => {
                const d = st.deflater orelse return error.MissingDeflater;
                const written = try d.update(chunk, comp_buf);
                if (written > 0) {
                    const next_comp = std.math.add(u64, st.comp_size, written) catch return error.EntryTooLarge;
                    if (next_comp > 0xFFFF_FFFF) return error.EntryTooLarge;
                    try self.emit(comp_buf[0..written]);
                    st.comp_size = next_comp;
                }
            },
            else => return error.UnsupportedMethod,
        }
    }

    /// Finish the active streaming entry, emit its 16-byte Data Descriptor, and
    /// finalize its staged Central Directory header.
    pub fn endStreamingEntry(self: *ZipWriter, comp_buf: []u8) zf.ZipError!void {
        const st = &(self.active_stream orelse return error.NoActiveStream);

        if (st.method == .deflate) {
            const d = st.deflater orelse return error.MissingDeflater;
            const written = try d.finish(comp_buf);
            if (written > 0) {
                const next_comp = std.math.add(u64, st.comp_size, written) catch return error.EntryTooLarge;
                if (next_comp > 0xFFFF_FFFF) return error.EntryTooLarge;
                try self.emit(comp_buf[0..written]);
                st.comp_size = next_comp;
            }
        }

        const final_crc = st.crc.final();
        const comp32: u32 = @intCast(st.comp_size);
        const uncomp32: u32 = @intCast(st.uncomp_size);

        var dd: [zf.data_descriptor_size]u8 = undefined;
        zf.writeU32Le(&dd, 0, zf.sig_data_descriptor);
        zf.writeU32Le(&dd, 4, final_crc);
        zf.writeU32Le(&dd, 8, comp32);
        zf.writeU32Le(&dd, 12, uncomp32);
        try self.emit(&dd);

        const ver_needed: u16 = if (st.method == .deflate) zf.version_needed_deflate else zf.version_needed_store;
        writeCdHeaderAt(
            self.cd_scratch[st.cd_record_offset..][0..zf.central_dir_header_size],
            ver_needed,
            st.flags,
            st.method,
            st.dos_time,
            st.dos_date,
            final_crc,
            comp32,
            uncomp32,
            st.name_len,
            st.external_attrs,
            st.local_header_offset,
        );

        self.active_stream = null;
        self.entry_count += 1;
    }

    /// Emit the Central Directory and End-of-Central-Directory record.
    /// Returns the total byte length of the completed ZIP archive.
    pub fn finish(self: *ZipWriter, comment: []const u8) zf.ZipError!u64 {
        if (self.finished) return error.ArchiveFinished;
        if (self.active_stream != null) return error.StreamActive;
        if (comment.len > 0xFFFF) return error.CommentTooLong;
        if (self.bytes_written > 0xFFFF_FFFF or self.cd_len > 0xFFFF_FFFF) {
            return error.EntryTooLarge;
        }

        const cd_offset: u32 = @intCast(self.bytes_written);
        const cd_size: u32 = @intCast(self.cd_len);

        try self.emit(self.cd_scratch[0..self.cd_len]);

        var eocd: [zf.eocd_min_size]u8 = undefined;
        zf.writeU32Le(&eocd, 0, zf.sig_eocd);
        zf.writeU16Le(&eocd, 4, 0); // disk number
        zf.writeU16Le(&eocd, 6, 0); // disk with CD start
        zf.writeU16Le(&eocd, 8, self.entry_count);
        zf.writeU16Le(&eocd, 10, self.entry_count);
        zf.writeU32Le(&eocd, 12, cd_size);
        zf.writeU32Le(&eocd, 16, cd_offset);
        zf.writeU16Le(&eocd, 20, @intCast(comment.len));

        try self.emit(&eocd);
        if (comment.len > 0) {
            try self.emit(comment);
        }

        self.finished = true;
        return self.bytes_written;
    }

    fn appendCdRecord(
        self: *ZipWriter,
        ver_needed: u16,
        flags: u16,
        method: zf.Method,
        dos_time: u16,
        dos_date: u16,
        entry_crc: u32,
        comp_size: u32,
        uncomp_size: u32,
        external_attrs: u32,
        local_off: u32,
        name: []const u8,
    ) void {
        const off = self.cd_len;
        writeCdHeaderAt(
            self.cd_scratch[off..][0..zf.central_dir_header_size],
            ver_needed,
            flags,
            method,
            dos_time,
            dos_date,
            entry_crc,
            comp_size,
            uncomp_size,
            @intCast(name.len),
            external_attrs,
            local_off,
        );
        @memcpy(self.cd_scratch[off + zf.central_dir_header_size .. off + zf.central_dir_header_size + name.len], name);
        self.cd_len += zf.central_dir_header_size + name.len;
    }
};

fn writeCdHeaderAt(
    dst: *[zf.central_dir_header_size]u8,
    ver_needed: u16,
    flags: u16,
    method: zf.Method,
    dos_time: u16,
    dos_date: u16,
    entry_crc: u32,
    comp_size: u32,
    uncomp_size: u32,
    name_len: u16,
    external_attrs: u32,
    local_off: u32,
) void {
    zf.writeU32Le(dst, 0, zf.sig_central_dir_header);
    zf.writeU16Le(dst, 4, zf.version_made_by_default);
    zf.writeU16Le(dst, 6, ver_needed);
    zf.writeU16Le(dst, 8, flags);
    zf.writeU16Le(dst, 10, @backingInt(method));
    zf.writeU16Le(dst, 12, dos_time);
    zf.writeU16Le(dst, 14, dos_date);
    zf.writeU32Le(dst, 16, entry_crc);
    zf.writeU32Le(dst, 20, comp_size);
    zf.writeU32Le(dst, 24, uncomp_size);
    zf.writeU16Le(dst, 28, name_len);
    zf.writeU16Le(dst, 30, 0); // extra len
    zf.writeU16Le(dst, 32, 0); // comment len
    zf.writeU16Le(dst, 34, 0); // disk start
    zf.writeU16Le(dst, 36, 0); // internal attrs
    zf.writeU32Le(dst, 38, external_attrs);
    zf.writeU32Le(dst, 42, local_off);
}
