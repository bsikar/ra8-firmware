//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal freestanding pluggable stream transport trait for `ra8_tcpip`
//! application protocols (HTTP/1.1, WebSocket, MQTT). Allows plain TCP or
//! externally supplied TLS transports (e.g. `fw_tls`) without coupling crates.

const std = @import("std");
const types = @import("types.zig");
const tcp = @import("tcp.zig");
const stack_mod = @import("stack.zig");

/// Pluggable byte-stream transport (plain TCP, TLS wrapper, or mock pipe).
pub const StreamTransport = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque, out: []u8) types.Error!usize,
        write: *const fn (ctx: *anyopaque, data: []const u8) types.Error!usize,
        close: *const fn (ctx: *anyopaque) void,
        isEncrypted: *const fn (ctx: *anyopaque) bool,
    };

    pub fn read(self: StreamTransport, out: []u8) types.Error!usize {
        return self.vtable.read(self.ctx, out);
    }

    pub fn write(self: StreamTransport, data: []const u8) types.Error!usize {
        return self.vtable.write(self.ctx, data);
    }

    pub fn writeAll(self: StreamTransport, data: []const u8) types.Error!void {
        var sent: usize = 0;
        while (sent < data.len) {
            const n = try self.write(data[sent..]);
            if (n == 0) return error.WouldBlock;
            sent += n;
        }
    }

    pub fn close(self: StreamTransport) void {
        self.vtable.close(self.ctx);
    }

    pub fn isEncrypted(self: StreamTransport) bool {
        return self.vtable.isEncrypted(self.ctx);
    }
};

/// Pluggable connection factory (plain TCP or TLS dialer) for HTTP/MQTT clients.
pub const Dialer = struct {
    ctx: *anyopaque,
    connectFn: *const fn (
        ctx: *anyopaque,
        host: []const u8,
        port: u16,
        use_tls: bool,
        now_ms: u64,
    ) types.Error!StreamTransport,

    pub fn connect(
        self: Dialer,
        host: []const u8,
        port: u16,
        use_tls: bool,
        now_ms: u64,
    ) types.Error!StreamTransport {
        return self.connectFn(self.ctx, host, port, use_tls, now_ms);
    }
};

/// Adapter exposing a `Stack` + `tcp.SocketHandle` as a `StreamTransport`.
pub const TcpStreamAdapter = struct {
    net_stack: *stack_mod.Stack,
    handle: tcp.SocketHandle,
    closed: bool = false,
    last_close_error: ?types.Error = null,

    pub fn transport(self: *TcpStreamAdapter) StreamTransport {
        return .{ .ctx = self, .vtable = &vtable };
    }

    const vtable: StreamTransport.VTable = .{
        .read = readImpl,
        .write = writeImpl,
        .close = closeImpl,
        .isEncrypted = isEncryptedImpl,
    };

    fn readImpl(ctx: *anyopaque, out: []u8) types.Error!usize {
        const self: *TcpStreamAdapter = @ptrCast(@alignCast(ctx));
        if (self.closed) return error.NotConnected;
        return self.net_stack.tcpRecv(self.handle, out);
    }

    fn writeImpl(ctx: *anyopaque, data: []const u8) types.Error!usize {
        const self: *TcpStreamAdapter = @ptrCast(@alignCast(ctx));
        if (self.closed) return error.NotConnected;
        return self.net_stack.tcpSend(self.handle, data);
    }

    fn closeImpl(ctx: *anyopaque) void {
        const self: *TcpStreamAdapter = @ptrCast(@alignCast(ctx));
        if (!self.closed) {
            self.closed = true;
            self.net_stack.tcpClose(self.handle) catch |err| {
                self.last_close_error = err;
            };
        }
    }

    fn isEncryptedImpl(_: *anyopaque) bool {
        return false;
    }
};

/// Static bounded bidirectional in-memory pipe implementing `StreamTransport`
/// for zero-alloc freestanding unit and protocol-state tests (including mock TLS).
pub fn MemoryPipe(comptime cap: usize) type {
    return struct {
        const Self = @This();

        const Ring = struct {
            buf: [cap]u8 = @splat(0),
            head: usize = 0,
            len: usize = 0,

            fn push(self: *Ring, data: []const u8) usize {
                const n = @min(data.len, cap - self.len);
                if (n == 0) return 0;
                const tail = (self.head + self.len) % cap;
                const first = @min(n, cap - tail);
                @memcpy(self.buf[tail .. tail + first], data[0..first]);
                if (n > first) @memcpy(self.buf[0 .. n - first], data[first..n]);
                self.len += n;
                return n;
            }

            fn pop(self: *Ring, out: []u8) usize {
                const n = @min(out.len, self.len);
                if (n == 0) return 0;
                const first = @min(n, cap - self.head);
                @memcpy(out[0..first], self.buf[self.head .. self.head + first]);
                if (n > first) @memcpy(out[first..n], self.buf[0 .. n - first]);
                self.head = (self.head + n) % cap;
                self.len -= n;
                return n;
            }
        };

        pub const End = struct {
            pipe: *Self,
            is_a: bool,

            pub fn transport(self: *End) StreamTransport {
                return .{ .ctx = self, .vtable = &end_vtable };
            }

            const end_vtable: StreamTransport.VTable = .{
                .read = endRead,
                .write = endWrite,
                .close = endClose,
                .isEncrypted = endIsEncrypted,
            };

            fn endRead(ctx: *anyopaque, out: []u8) types.Error!usize {
                const self: *End = @ptrCast(@alignCast(ctx));
                const rx = if (self.is_a) &self.pipe.b_to_a else &self.pipe.a_to_b;
                const n = rx.pop(out);
                if (n == 0 and self.pipe.closed) return error.NotConnected;
                return n;
            }

            fn endWrite(ctx: *anyopaque, data: []const u8) types.Error!usize {
                const self: *End = @ptrCast(@alignCast(ctx));
                if (self.pipe.closed) return error.NotConnected;
                const tx = if (self.is_a) &self.pipe.a_to_b else &self.pipe.b_to_a;
                return tx.push(data);
            }

            fn endClose(ctx: *anyopaque) void {
                const self: *End = @ptrCast(@alignCast(ctx));
                self.pipe.closed = true;
            }

            fn endIsEncrypted(ctx: *anyopaque) bool {
                const self: *End = @ptrCast(@alignCast(ctx));
                return self.pipe.encrypted;
            }
        };

        a_to_b: Ring = .{},
        b_to_a: Ring = .{},
        closed: bool = false,
        encrypted: bool = false,

        pub fn init(encrypted: bool) Self {
            return .{ .encrypted = encrypted };
        }

        pub fn endA(self: *Self) End {
            return .{ .pipe = self, .is_a = true };
        }

        pub fn endB(self: *Self) End {
            return .{ .pipe = self, .is_a = false };
        }

        pub fn reset(self: *Self, encrypted: bool) void {
            self.* = .{ .encrypted = encrypted };
        }
    };
}

const testing = std.testing;

test "MemoryPipe StreamTransport bidirectional read/write and TLS flag" {
    var pipe = MemoryPipe(256).init(true);
    var a_end = pipe.endA();
    var b_end = pipe.endB();
    const ta = a_end.transport();
    const tb = b_end.transport();

    try testing.expect(ta.isEncrypted());
    try ta.writeAll("hello-tls");
    var buf: [32]u8 = undefined;
    const n = try tb.read(&buf);
    try testing.expectEqualStrings("hello-tls", buf[0..n]);

    ta.close();
    try testing.expectError(error.NotConnected, tb.read(&buf));
}

test "TcpStreamAdapter records tcpClose errors instead of dropping them" {
    var net_stack = stack_mod.Stack.init(.{
        .mac = types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 }),
        .ip = types.Ipv4Addr.init(192, 0, 2, 10),
        .subnet_mask = types.Ipv4Addr.init(255, 255, 255, 0),
        .gateway = types.Ipv4Addr.init(192, 0, 2, 1),
    });
    const stale_handle: tcp.SocketHandle = .{ .index = 0, .generation = 99 };
    var adapter: TcpStreamAdapter = .{ .net_stack = &net_stack, .handle = stale_handle };
    const st = adapter.transport();
    st.close();
    try testing.expect(adapter.closed);
    try testing.expectEqual(@as(?types.Error, error.InvalidHandle), adapter.last_close_error);
}
