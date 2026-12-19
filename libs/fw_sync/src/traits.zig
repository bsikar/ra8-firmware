//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pluggable freestanding vtable traits for `fw_sync`: network transport
//! (TCP/TLS HTTP/HTTPS connections), resumable storage sinks, LAN library
//! storage, clock/backoff hooks, and shared authentication descriptors.

const std = @import("std");

/// Transport URI scheme.
pub const Scheme = enum {
    http,
    https,

    pub fn defaultPort(self: Scheme) u16 {
        return switch (self) {
            .http => 80,
            .https => 443,
        };
    }

    pub fn name(self: Scheme) []const u8 {
        return switch (self) {
            .http => "http",
            .https => "https",
        };
    }
};

/// Resolved remote network endpoint passed to `Transport.open`.
pub const Endpoint = struct {
    scheme: Scheme,
    host: []const u8,
    port: u16,
};

/// Transport-layer error set shared across HTTP/HTTPS clients and LAN server.
pub const TransportError = error{
    ConnectFailed,
    TlsHandshakeFailed,
    ConnectionReset,
    BrokenPipe,
    TimedOut,
    UnexpectedEof,
    UnsupportedScheme,
    IoError,
};

/// Active bidirectional byte stream (TCP socket or TLS 1.3 session).
pub const Connection = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// Write up to `data.len` bytes; returns number of bytes written (>0).
        write: *const fn (ctx: *anyopaque, data: []const u8) TransportError!usize,
        /// Read up to `buf.len` bytes; returns 0 on clean peer EOF.
        read: *const fn (ctx: *anyopaque, buf: []u8) TransportError!usize,
        /// Close the stream and release underlying handle (idempotent).
        close: *const fn (ctx: *anyopaque) void,
    };

    pub fn write(self: Connection, data: []const u8) TransportError!usize {
        return self.vtable.write(self.ctx, data);
    }

    pub fn writeAll(self: Connection, data: []const u8) TransportError!void {
        var sent: usize = 0;
        while (sent < data.len) {
            const n = try self.vtable.write(self.ctx, data[sent..]);
            if (n == 0) return error.BrokenPipe;
            sent += n;
        }
    }

    pub fn read(self: Connection, buf: []u8) TransportError!usize {
        return self.vtable.read(self.ctx, buf);
    }

    pub fn close(self: Connection) void {
        self.vtable.close(self.ctx);
    }
};

/// Pluggable outbound HTTP/HTTPS stream factory (TCP or TLS 1.3).
pub const Transport = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        open: *const fn (ctx: *anyopaque, endpoint: Endpoint) TransportError!Connection,
    };

    pub fn open(self: Transport, endpoint: Endpoint) TransportError!Connection {
        return self.vtable.open(self.ctx, endpoint);
    }
};

/// Storage-layer error set for download sinks and LAN library persistence.
pub const StorageError = error{
    WriteFailed,
    ReadFailed,
    OutOfSpace,
    InvalidOffset,
    CommitFailed,
    NotFound,
    AlreadyExists,
    InvalidName,
    LimitExceeded,
    IoError,
};

/// Resumable random-access storage destination for streamed downloads/uploads.
pub const StorageSink = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        writeAt: *const fn (ctx: *anyopaque, offset: u64, data: []const u8) StorageError!usize,
        readAt: *const fn (ctx: *anyopaque, offset: u64, buf: []u8) StorageError!usize,
        size: *const fn (ctx: *anyopaque) u64,
        truncate: *const fn (ctx: *anyopaque, new_size: u64) StorageError!void,
        flush: *const fn (ctx: *anyopaque) StorageError!void,
        commit: *const fn (ctx: *anyopaque, final_size: u64, sha256: [32]u8) StorageError!void,
        abort: *const fn (ctx: *anyopaque) void,
    };

    pub fn writeAt(self: StorageSink, offset: u64, data: []const u8) StorageError!usize {
        return self.vtable.writeAt(self.ctx, offset, data);
    }

    pub fn writeAllAt(self: StorageSink, offset: u64, data: []const u8) StorageError!void {
        var pos: usize = 0;
        while (pos < data.len) {
            const n = try self.vtable.writeAt(self.ctx, offset + pos, data[pos..]);
            if (n == 0) return error.WriteFailed;
            pos += n;
        }
    }

    pub fn readAt(self: StorageSink, offset: u64, buf: []u8) StorageError!usize {
        return self.vtable.readAt(self.ctx, offset, buf);
    }

    pub fn size(self: StorageSink) u64 {
        return self.vtable.size(self.ctx);
    }

    pub fn truncate(self: StorageSink, new_size: u64) StorageError!void {
        return self.vtable.truncate(self.ctx, new_size);
    }

    pub fn flush(self: StorageSink) StorageError!void {
        return self.vtable.flush(self.ctx);
    }

    pub fn commit(self: StorageSink, final_size: u64, sha256: [32]u8) StorageError!void {
        return self.vtable.commit(self.ctx, final_size, sha256);
    }

    pub fn abort(self: StorageSink) void {
        self.vtable.abort(self.ctx);
    }
};

/// Bounded library metadata record exposed to the LAN Web-UI book manager.
pub const BookEntry = struct {
    id_buf: [64]u8 = @splat(0),
    id_len: usize = 0,
    filename_buf: [160]u8 = @splat(0),
    filename_len: usize = 0,
    title_buf: [160]u8 = @splat(0),
    title_len: usize = 0,
    content_type_buf: [64]u8 = @splat(0),
    content_type_len: usize = 0,
    size_bytes: u64 = 0,
    sha256: [32]u8 = @splat(0),

    pub fn id(self: *const BookEntry) []const u8 {
        return self.id_buf[0..self.id_len];
    }

    pub fn filename(self: *const BookEntry) []const u8 {
        return self.filename_buf[0..self.filename_len];
    }

    pub fn title(self: *const BookEntry) []const u8 {
        return self.title_buf[0..self.title_len];
    }

    pub fn contentType(self: *const BookEntry) []const u8 {
        return self.content_type_buf[0..self.content_type_len];
    }

    pub fn setId(self: *BookEntry, val: []const u8) void {
        self.id_len = copyBounded(&self.id_buf, val);
    }

    pub fn setFilename(self: *BookEntry, val: []const u8) void {
        self.filename_len = copyBounded(&self.filename_buf, val);
    }

    pub fn setTitle(self: *BookEntry, val: []const u8) void {
        self.title_len = copyBounded(&self.title_buf, val);
    }

    pub fn setContentType(self: *BookEntry, val: []const u8) void {
        self.content_type_len = copyBounded(&self.content_type_buf, val);
    }
};

/// Pluggable device library store used by the embedded LAN Web-UI server.
pub const LibraryStore = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        count: *const fn (ctx: *anyopaque) usize,
        getBook: *const fn (ctx: *anyopaque, index: usize, out: *BookEntry) StorageError!void,
        beginUpload: *const fn (
            ctx: *anyopaque,
            filename: []const u8,
            content_type: []const u8,
            expected_size: ?u64,
        ) StorageError!StorageSink,
        deleteBook: *const fn (ctx: *anyopaque, id: []const u8) StorageError!void,
    };

    pub fn count(self: LibraryStore) usize {
        return self.vtable.count(self.ctx);
    }

    pub fn getBook(self: LibraryStore, index: usize, out: *BookEntry) StorageError!void {
        return self.vtable.getBook(self.ctx, index, out);
    }

    pub fn beginUpload(
        self: LibraryStore,
        filename: []const u8,
        content_type: []const u8,
        expected_size: ?u64,
    ) StorageError!StorageSink {
        return self.vtable.beginUpload(self.ctx, filename, content_type, expected_size);
    }

    pub fn deleteBook(self: LibraryStore, id: []const u8) StorageError!void {
        return self.vtable.deleteBook(self.ctx, id);
    }
};

/// Optional clock & retry-sleep provider (for backoff and KOSync timestamps).
pub const Clock = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        nowUnixSeconds: *const fn (ctx: *anyopaque) i64,
        sleepMs: *const fn (ctx: *anyopaque, ms: u32) void,
    };

    pub fn nowUnixSeconds(self: Clock) i64 {
        return self.vtable.nowUnixSeconds(self.ctx);
    }

    pub fn sleepMs(self: Clock, ms: u32) void {
        self.vtable.sleepMs(self.ctx, ms);
    }
};

/// Authentication mechanism attached to outgoing HTTP/HTTPS requests.
pub const AuthConfig = union(enum) {
    none,
    basic: struct {
        username: []const u8,
        password: []const u8,
    },
    bearer: []const u8,
    api_key_header: struct {
        header_name: []const u8,
        value: []const u8,
    },
    kosync: struct {
        user: []const u8,
        key: []const u8,
    },
};

/// Single HTTP header name/value pair.
pub const Header = struct {
    name: []const u8,
    value: []const u8,
};

/// Copy up to `dst.len` bytes from `src` and return the copied length.
pub fn copyBounded(dst: []u8, src: []const u8) usize {
    const n = @min(dst.len, src.len);
    @memcpy(dst[0..n], src[0..n]);
    return n;
}

// --- tests ---

test "Scheme default ports and names" {
    try std.testing.expectEqual(@as(u16, 80), Scheme.http.defaultPort());
    try std.testing.expectEqual(@as(u16, 443), Scheme.https.defaultPort());
    try std.testing.expectEqualStrings("http", Scheme.http.name());
    try std.testing.expectEqualStrings("https", Scheme.https.name());
}

test "BookEntry bounded setters truncate safely" {
    var entry: BookEntry = .{};
    entry.setId("book-42");
    entry.setFilename("the_odyssey.epub");
    entry.setTitle("The Odyssey");
    entry.setContentType("application/epub+zip");
    try std.testing.expectEqualStrings("book-42", entry.id());
    try std.testing.expectEqualStrings("the_odyssey.epub", entry.filename());
    try std.testing.expectEqualStrings("The Odyssey", entry.title());
    try std.testing.expectEqualStrings("application/epub+zip", entry.contentType());
}
