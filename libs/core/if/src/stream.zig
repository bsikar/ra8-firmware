//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable byte-stream sink seam: native Zig `ByteStream` vtable DI seam plus
//! C-ABI compat structs (`Stream`, `Iface`) for external callers.

const std = @import("std");

pub const Error = error{
    NoMem,
    InvalidArg,
    InvalidState,
    InvalidSize,
    NotFound,
    NotSupported,
    Busy,
    Exists,
    NotInitialized,
    NotEmpty,
    AccessDenied,
    HwError,
    OutOfRange,
    ProtocolError,
    ValidationFailed,
    NullPtr,
    Unknown,
};

fn fromCode(code: u16) Error!void {
    return switch (code) {
        0 => {},
        0x102 => error.NoMem,
        0x103 => error.InvalidArg,
        0x104 => error.InvalidState,
        0x105 => error.InvalidSize,
        0x106 => error.NotFound,
        0x107 => error.NotSupported,
        0x109 => error.Busy,
        0x10C => error.Exists,
        0x10F => error.NotInitialized,
        0x111 => error.NotEmpty,
        0x112 => error.AccessDenied,
        0x204 => error.HwError,
        0x208 => error.OutOfRange,
        0x406 => error.ProtocolError,
        0x501 => error.ValidationFailed,
        0x504 => error.NullPtr,
        else => error.Unknown,
    };
}

pub const err_ok: u16 = 0;
pub const err_not_initialized: u16 = 0x10F;
pub const err_null_ptr: u16 = 0x504;

/// Idiomatic Zig vtable DI seam for byte-stream sinks.
pub const ByteStream = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, data: []const u8) Error!usize,
        flush: ?*const fn (ctx: *anyopaque) Error!void = null,
    };

    /// Bind any pointer `*T` implementing `write` (and optional `flush`) to a
    /// `ByteStream` vtable at comptime.
    pub fn init(pointer: anytype) ByteStream {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("ByteStream.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn writeFn(ctx: *anyopaque, data: []const u8) Error!usize {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(data);
            }
            fn flushFn(ctx: *anyopaque) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.flush();
            }
            const vtable: VTable = .{
                .write = writeFn,
                .flush = if (@hasDecl(T, "flush")) flushFn else null,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    /// Adapt a legacy C-ABI `Stream` handle into a native Zig `ByteStream`.
    pub fn fromAbi(stream: *const Stream) Error!ByteStream {
        if (stream.iface == null) return error.NotInitialized;
        const Bridge = struct {
            fn writeFn(ctx: *anyopaque, data: []const u8) Error!usize {
                if (data.len > std.math.maxInt(u32)) return error.InvalidSize;
                const s: *const Stream = @ptrCast(@alignCast(ctx));
                var written: u32 = 0;
                try fromCode(dispatchWrite(s, data.ptr, @intCast(data.len), &written));
                return written;
            }
            fn flushFn(ctx: *anyopaque) Error!void {
                const s: *const Stream = @ptrCast(@alignCast(ctx));
                return fromCode(dispatchFlush(s));
            }
            const vtable: VTable = .{
                .write = writeFn,
                .flush = flushFn,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(stream)),
            .vtable = &Bridge.vtable,
        };
    }

    pub fn write(self: ByteStream, data: []const u8) Error!usize {
        return self.vtable.write(self.ptr, data);
    }

    pub fn writeAll(self: ByteStream, data: []const u8) Error!void {
        var offset: usize = 0;
        while (offset < data.len) {
            const n = try self.write(data[offset..]);
            if (n == 0) return error.NoMem;
            offset += n;
        }
    }

    pub fn flush(self: ByteStream) Error!void {
        const op = self.vtable.flush orelse return;
        return op(self.ptr);
    }
};

// C-ABI compat surface for external callers until final integration.

pub const WriteFn = *const fn (
    ctx: ?*anyopaque,
    buf: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) u16;

pub const FlushFn = *const fn (ctx: ?*anyopaque) callconv(.c) u16;

pub const Iface = extern struct {
    write: ?WriteFn = null,
    flush: ?FlushFn = null,
};

pub const Stream = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
};

comptime {
    std.debug.assert(@offsetOf(Stream, "ctx") == @sizeOf(usize));
    std.debug.assert(@sizeOf(Stream) == 2 * @sizeOf(usize));
    std.debug.assert(@sizeOf(Iface) == 2 * @sizeOf(usize));
}

/// Dispatch one raw write through `stream`'s bound vtable without altering the
/// backend's return code or accepted byte count.
pub fn dispatchWrite(
    stream: ?*const Stream,
    buf: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) u16 {
    const s = stream orelse return err_null_ptr;
    const vtable = s.iface orelse return err_not_initialized;
    const op = vtable.write orelse return err_null_ptr;
    return op(s.ctx, buf, len, out_written);
}

/// Flush any sink buffering when the bound vtable provides `flush`.
pub fn dispatchFlush(stream: ?*const Stream) u16 {
    const s = stream orelse return err_null_ptr;
    const vtable = s.iface orelse return err_not_initialized;
    const op = vtable.flush orelse return err_ok;
    return op(s.ctx);
}

test "ByteStream comptime vtable DI seam" {
    const testing = std.testing;
    const BufSink = struct {
        buf: [16]u8 = @splat(0),
        pos: usize = 0,
        flushes: u32 = 0,

        pub fn write(self: *@This(), data: []const u8) Error!usize {
            const avail = self.buf.len - self.pos;
            const n = @min(avail, data.len);
            if (n == 0 and data.len > 0) return error.NoMem;
            @memcpy(self.buf[self.pos .. self.pos + n], data[0..n]);
            self.pos += n;
            return n;
        }

        pub fn flush(self: *@This()) Error!void {
            self.flushes += 1;
        }
    };

    var sink: BufSink = .{};
    const s = ByteStream.init(&sink);
    try s.writeAll("hello");
    try s.flush();
    try testing.expectEqualStrings("hello", sink.buf[0..sink.pos]);
    try testing.expectEqual(@as(u32, 1), sink.flushes);
}
