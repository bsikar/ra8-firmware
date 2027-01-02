//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Concrete RA8 SCI UART, `ra8_io.ByteStream`, and `ra8_io.stream.Stream`
//! transport adapters for `fw_diag` (`RA8FW-2695`).
//!
//! Zero heap allocation; compiles cleanly for freestanding Cortex-M85 targets.

const std = @import("std");
const services = @import("services.zig");
const shell = @import("shell.zig");

/// `ra8_err_t` status codes matching `ra8_hal` / `ra8_io`.
pub const err_ok: u16 = 0;
pub const err_timeout: u16 = 0x108;
pub const err_would_block: u16 = 0x10B;

/// Low-level RA8 SCI UART operations matching `ra8_hal.sci`.
pub const SciOps = struct {
    ctx: ?*anyopaque = null,
    writePolling: *const fn (ctx: ?*anyopaque, channel: u8, data: [*]const u8, len: u32) u16,
    getcPolling: ?*const fn (ctx: ?*anyopaque, channel: u8, out_byte: *u8) u16 = null,
    flush: ?*const fn (ctx: ?*anyopaque, channel: u8) u16 = null,

    /// Bind directly to `ra8_hal` (typed `ra8_hal.sci` facade or compatible test double).
    pub fn bindHal(comptime Hal: type) SciOps {
        const Sci = if (@hasDecl(Hal, "sci")) Hal.sci else Hal;
        const Impl = struct {
            fn write(_: ?*anyopaque, channel: u8, data: [*]const u8, len: u32) u16 {
                if (@hasDecl(Sci, "writePolling")) return Sci.writePolling(channel, data, len);
                return Sci.ra8_sci_write_polling(channel, data, len);
            }
            fn getc(_: ?*anyopaque, channel: u8, out_byte: *u8) u16 {
                if (@hasDecl(Sci, "getcPolling")) return Sci.getcPolling(channel, out_byte);
                return Sci.ra8_sci_getc_polling(channel, out_byte);
            }
            fn doFlush(_: ?*anyopaque, channel: u8) u16 {
                if (@hasDecl(Sci, "flush")) return Sci.flush(channel);
                return Sci.ra8_sci_flush(channel);
            }
        };
        return .{
            .ctx = null,
            .writePolling = Impl.write,
            .getcPolling = if (@hasDecl(Sci, "getcPolling") or @hasDecl(Sci, "ra8_sci_getc_polling")) Impl.getc else null,
            .flush = if (@hasDecl(Sci, "flush") or @hasDecl(Sci, "ra8_sci_flush")) Impl.doFlush else null,
        };
    }
};

/// Concrete `fw_diag` UART transport backed by an RA8 SCI channel.
pub const SciUartTransport = struct {
    channel: u8,
    ops: SciOps,
    auto_flush: bool = false,
    skip_next_lf: bool = false,
    tx_bytes: u64 = 0,
    rx_bytes: u64 = 0,
    tx_errors: u32 = 0,
    rx_errors: u32 = 0,
    last_err: u16 = err_ok,

    pub fn init(channel: u8, ops: SciOps) SciUartTransport {
        return .{
            .channel = channel,
            .ops = ops,
        };
    }

    pub fn initHal(comptime Hal: type, channel: u8) SciUartTransport {
        return init(channel, SciOps.bindHal(Hal));
    }

    pub fn writeSlice(self: *SciUartTransport, data: []const u8) usize {
        if (data.len == 0) return 0;
        const len_u32 = std.math.cast(u32, data.len) orelse std.math.maxInt(u32);
        const rc = self.ops.writePolling(self.ops.ctx, self.channel, data.ptr, len_u32);
        self.last_err = rc;
        if (rc != err_ok) {
            self.tx_errors +|= 1;
            return 0;
        }
        self.tx_bytes +|= len_u32;
        if (self.auto_flush) {
            _ = self.flush();
        }
        return @intCast(len_u32);
    }

    pub fn flush(self: *SciUartTransport) u16 {
        const flush_fn = self.ops.flush orelse return err_ok;
        const rc = flush_fn(self.ops.ctx, self.channel);
        self.last_err = rc;
        if (rc != err_ok) self.tx_errors +|= 1;
        return rc;
    }

    /// Poll a single received byte without heap allocation.
    /// Returns `null` when no byte is available (`would_block` / `timeout`) or on error.
    pub fn pollByte(self: *SciUartTransport) ?u8 {
        const getc = self.ops.getcPolling orelse return null;
        var byte: u8 = 0;
        const rc = getc(self.ops.ctx, self.channel, &byte);
        if (rc == err_ok) {
            self.rx_bytes +|= 1;
            return byte;
        }
        if (rc != err_would_block and rc != err_timeout) {
            self.last_err = rc;
            self.rx_errors +|= 1;
        }
        return null;
    }

    /// Drain up to `max_bytes` from UART into `sh`, returning executed command count.
    pub fn pumpShell(self: *SciUartTransport, sh: *shell.Shell, max_bytes: usize) usize {
        var cmds: usize = 0;
        for (0..max_bytes) |_| {
            const b = self.pollByte() orelse break;
            if (sh.feedByte(b) != null) cmds += 1;
        }
        return cmds;
    }

    /// Read a line terminated by CR, LF, or CRLF into `buf`, performing bounded
    /// polling and basic backspace editing (`0x08` / `0x7F`). Returns `null` if
    /// no full line completed within `max_polls` reads.
    pub fn readLine(self: *SciUartTransport, buf: []u8, max_polls: usize) ?[]const u8 {
        var len: usize = 0;
        for (0..max_polls) |_| {
            const b = self.pollByte() orelse return null;
            if (self.skip_next_lf) {
                self.skip_next_lf = false;
                if (b == '\n') continue;
            }
            if (b == '\r') {
                self.skip_next_lf = true;
                return buf[0..len];
            }
            if (b == '\n') {
                return buf[0..len];
            }
            if (b == 0x08 or b == 0x7F) {
                if (len > 0) len -= 1;
                continue;
            }
            if (b >= 0x20 and b <= 0x7E and len < buf.len) {
                buf[len] = b;
                len += 1;
            }
        }
        return null;
    }

    fn outputWriteFn(ctx: ?*anyopaque, data: []const u8) usize {
        const raw = ctx orelse return 0;
        const self: *SciUartTransport = @ptrCast(@alignCast(raw));
        return self.writeSlice(data);
    }

    /// Expose this UART transport as a `fw_diag.Output`.
    pub fn output(self: *SciUartTransport) services.Output {
        return .{
            .ctx = self,
            .writeFn = outputWriteFn,
        };
    }
};

/// Generic non-blocking byte stream transport (suitable for RTT, USB-CDC, or `ra8_io`).
pub const StreamOps = struct {
    ctx: ?*anyopaque = null,
    writeFn: *const fn (ctx: ?*anyopaque, data: []const u8) usize,
    flushFn: ?*const fn (ctx: ?*anyopaque) void = null,
    readByteFn: ?*const fn (ctx: ?*anyopaque) ?u8 = null,
};

pub const StreamTransport = struct {
    ops: StreamOps,
    tx_bytes: u64 = 0,
    rx_bytes: u64 = 0,

    pub fn init(ops: StreamOps) StreamTransport {
        return .{ .ops = ops };
    }

    fn writeCb(ctx: ?*anyopaque, data: []const u8) usize {
        const raw = ctx orelse return 0;
        const self: *StreamTransport = @ptrCast(@alignCast(raw));
        const n = self.ops.writeFn(self.ops.ctx, data);
        self.tx_bytes +|= n;
        return n;
    }

    pub fn output(self: *StreamTransport) services.Output {
        return .{
            .ctx = self,
            .writeFn = writeCb,
        };
    }

    pub fn flush(self: *StreamTransport) void {
        if (self.ops.flushFn) |f| f(self.ops.ctx);
    }

    pub fn pollByte(self: *StreamTransport) ?u8 {
        const read_fn = self.ops.readByteFn orelse return null;
        const b = read_fn(self.ops.ctx) orelse return null;
        self.rx_bytes +|= 1;
        return b;
    }

    pub fn pumpShell(self: *StreamTransport, sh: *shell.Shell, max_bytes: usize) usize {
        var cmds: usize = 0;
        for (0..max_bytes) |_| {
            const b = self.pollByte() orelse break;
            if (sh.feedByte(b) != null) cmds += 1;
        }
        return cmds;
    }
};

/// Structural adapter binding `ra8_io.ByteStream` (which exposes `write([]const u8) !usize`
/// and optional `flush() !void`) directly to `fw_diag.Output` and line-input pumping.
pub fn ByteStreamAdapter(comptime ByteStreamT: type) type {
    return struct {
        const Self = @This();

        stream: ByteStreamT,
        readByteFn: ?*const fn (ctx: ?*anyopaque) ?u8 = null,
        read_ctx: ?*anyopaque = null,
        tx_bytes: u64 = 0,
        rx_bytes: u64 = 0,
        write_errors: u32 = 0,

        pub fn init(stream: ByteStreamT) Self {
            return .{ .stream = stream };
        }

        pub fn withReader(
            stream: ByteStreamT,
            read_ctx: ?*anyopaque,
            readByteFn: *const fn (ctx: ?*anyopaque) ?u8,
        ) Self {
            return .{
                .stream = stream,
                .read_ctx = read_ctx,
                .readByteFn = readByteFn,
            };
        }

        fn writeCb(ctx: ?*anyopaque, data: []const u8) usize {
            const raw = ctx orelse return 0;
            const self: *Self = @ptrCast(@alignCast(raw));
            const n = self.stream.write(data) catch {
                self.write_errors +|= 1;
                return 0;
            };
            self.tx_bytes +|= n;
            return n;
        }

        pub fn flush(self: *Self) void {
            if (@hasDecl(ByteStreamT, "flush")) {
                self.stream.flush() catch {
                    self.write_errors +|= 1;
                };
            }
        }

        pub fn output(self: *Self) services.Output {
            return .{
                .ctx = self,
                .writeFn = writeCb,
            };
        }

        pub fn pollByte(self: *Self) ?u8 {
            const read_fn = self.readByteFn orelse return null;
            const b = read_fn(self.read_ctx) orelse return null;
            self.rx_bytes +|= 1;
            return b;
        }

        pub fn pumpShell(self: *Self, sh: *shell.Shell, max_bytes: usize) usize {
            var cmds: usize = 0;
            for (0..max_bytes) |_| {
                const b = self.pollByte() orelse break;
                if (sh.feedByte(b) != null) cmds += 1;
            }
            return cmds;
        }
    };
}

/// Structural adapter binding `ra8_io.stream` (`ra8_io.Stream` handle + `ra8_io.stream.write` /
/// `ra8_io.stream.flush`) directly to `fw_diag.Output`.
pub fn Ra8IoStreamAdapter(comptime Ra8Io: type) type {
    return struct {
        const Self = @This();
        const StreamHandle = Ra8Io.Stream;

        handle: *StreamHandle,
        tx_bytes: u64 = 0,
        write_errors: u32 = 0,
        last_err: u16 = err_ok,

        pub fn init(handle: *StreamHandle) Self {
            return .{ .handle = handle };
        }

        fn writeCb(ctx: ?*anyopaque, data: []const u8) usize {
            const raw = ctx orelse return 0;
            const self: *Self = @ptrCast(@alignCast(raw));
            if (data.len == 0) return 0;
            const len_u32 = std.math.cast(u32, data.len) orelse std.math.maxInt(u32);
            var written: u32 = 0;
            const rc = Ra8Io.stream.write(self.handle, data[0..len_u32], &written);
            self.last_err = rc;
            if (rc != err_ok) {
                self.write_errors +|= 1;
                return @intCast(written);
            }
            self.tx_bytes +|= written;
            return @intCast(written);
        }

        pub fn flush(self: *Self) u16 {
            if (@hasDecl(Ra8Io.stream, "flush")) {
                const rc = Ra8Io.stream.flush(self.handle);
                self.last_err = rc;
                if (rc != err_ok) self.write_errors +|= 1;
                return rc;
            }
            return err_ok;
        }

        pub fn output(self: *Self) services.Output {
            return .{
                .ctx = self,
                .writeFn = writeCb,
            };
        }
    };
}

// ============================================================================
// Unit tests
// ============================================================================

const MockSci = struct {
    tx_buf: [1024]u8 = @splat(0),
    tx_len: usize = 0,
    rx_data: []const u8 = &.{},
    rx_pos: usize = 0,
    last_channel: u8 = 0xFF,
    flush_count: u32 = 0,
    write_status: u16 = err_ok,
    rx_empty_status: u16 = err_would_block,

    fn writePolling(ctx: ?*anyopaque, channel: u8, data: [*]const u8, len: u32) u16 {
        const self: *MockSci = @ptrCast(@alignCast(ctx.?));
        self.last_channel = channel;
        if (self.write_status != err_ok) return self.write_status;
        const n: usize = @min(@as(usize, len), self.tx_buf.len - self.tx_len);
        @memcpy(self.tx_buf[self.tx_len .. self.tx_len + n], data[0..n]);
        self.tx_len += n;
        return err_ok;
    }

    fn getcPolling(ctx: ?*anyopaque, channel: u8, out_byte: *u8) u16 {
        const self: *MockSci = @ptrCast(@alignCast(ctx.?));
        self.last_channel = channel;
        if (self.rx_pos >= self.rx_data.len) return self.rx_empty_status;
        out_byte.* = self.rx_data[self.rx_pos];
        self.rx_pos += 1;
        return err_ok;
    }

    fn flushFn(ctx: ?*anyopaque, channel: u8) u16 {
        const self: *MockSci = @ptrCast(@alignCast(ctx.?));
        self.last_channel = channel;
        self.flush_count += 1;
        return err_ok;
    }

    fn ops(self: *MockSci) SciOps {
        return .{
            .ctx = self,
            .writePolling = writePolling,
            .getcPolling = getcPolling,
            .flush = flushFn,
        };
    }

    fn txSlice(self: *const MockSci) []const u8 {
        return self.tx_buf[0..self.tx_len];
    }
};

test "SciUartTransport drives fw_diag.Shell over polled SCI RX/TX" {
    var hw = MockSci{ .rx_data = "help\r\n" };
    var transport = SciUartTransport.init(4, hw.ops());
    transport.auto_flush = true;

    var sh = shell.Shell.init(.{}, transport.output(), .{ .echo = true });
    sh.start();

    const executed = transport.pumpShell(&sh, 32);
    try std.testing.expectEqual(@as(usize, 1), executed);
    try std.testing.expectEqual(@as(u8, 4), hw.last_channel);
    try std.testing.expectEqual(@as(u64, 6), transport.rx_bytes);
    try std.testing.expect(transport.tx_bytes > 0);
    try std.testing.expect(hw.flush_count > 0);
    try std.testing.expect(std.mem.indexOf(u8, hw.txSlice(), "Commands:") != null);
    try std.testing.expectEqual(@as(u32, 0), transport.tx_errors);
    try std.testing.expectEqual(@as(u32, 0), transport.rx_errors);
}

test "SciUartTransport readLine handles backspace editing, CRLF pairs, empty polls, and errors" {
    var hw = MockSci{ .rx_data = "stax\x7Ftus\r\nmem\r\n" };
    var transport = SciUartTransport.init(2, hw.ops());
    var line_buf: [32]u8 = undefined;

    const line1 = transport.readLine(&line_buf, 32);
    try std.testing.expect(line1 != null);
    try std.testing.expectEqualStrings("status", line1.?);

    const line2 = transport.readLine(&line_buf, 32);
    try std.testing.expect(line2 != null);
    try std.testing.expectEqualStrings("mem", line2.?);

    // Exhaust trailing LF paired with the second CR, then confirm empty poll has zero rx_errors.
    try std.testing.expectEqual(@as(?[]const u8, null), transport.readLine(&line_buf, 4));
    try std.testing.expectEqual(@as(?u8, null), transport.pollByte());
    try std.testing.expectEqual(@as(u32, 0), transport.rx_errors);

    hw.rx_empty_status = 0x204;
    try std.testing.expectEqual(@as(?u8, null), transport.pollByte());
    try std.testing.expectEqual(@as(u32, 1), transport.rx_errors);

    hw.write_status = 0x204;
    try std.testing.expectEqual(@as(usize, 0), transport.writeSlice("abc"));
    try std.testing.expectEqual(@as(u32, 1), transport.tx_errors);
}

test "ByteStreamAdapter binds ra8_io.ByteStream-shaped sink to fw_diag.Shell" {
    const FakeByteStream = struct {
        buf: [512]u8 = @splat(0),
        len: usize = 0,
        flushes: u32 = 0,

        pub fn write(self: *@This(), data: []const u8) error{NoMem}!usize {
            const avail = self.buf.len - self.len;
            const n = @min(avail, data.len);
            if (n == 0 and data.len > 0) return error.NoMem;
            @memcpy(self.buf[self.len .. self.len + n], data[0..n]);
            self.len += n;
            return n;
        }

        pub fn flush(self: *@This()) error{NoMem}!void {
            self.flushes += 1;
        }
    };

    const RxState = struct {
        data: []const u8 = "help\r",
        pos: usize = 0,

        fn readByte(ctx: ?*anyopaque) ?u8 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (self.pos >= self.data.len) return null;
            const b = self.data[self.pos];
            self.pos += 1;
            return b;
        }
    };

    var rx = RxState{};
    var adapter = ByteStreamAdapter(FakeByteStream).withReader(.{}, &rx, RxState.readByte);
    var sh = shell.Shell.init(.{}, adapter.output(), .{ .echo = false });
    try std.testing.expectEqual(@as(usize, 1), adapter.pumpShell(&sh, 16));
    adapter.flush();

    try std.testing.expectEqual(@as(u32, 1), adapter.stream.flushes);
    try std.testing.expect(std.mem.indexOf(u8, adapter.stream.buf[0..adapter.stream.len], "Commands:") != null);
}

test "SciOps.bindHal and Ra8IoStreamAdapter resolve ra8_hal and ra8_io facades cleanly" {
    const FakeHal = struct {
        var tx_count: usize = 0;
        pub const sci = struct {
            pub fn writePolling(_: u8, _: [*]const u8, len: u32) u16 {
                tx_count += len;
                return err_ok;
            }
            pub fn getcPolling(_: u8, _: *u8) u16 {
                return err_would_block;
            }
            pub fn flush(_: u8) u16 {
                return err_ok;
            }
        };
    };

    FakeHal.tx_count = 0;
    var uart = SciUartTransport.initHal(FakeHal, 0);
    const out = uart.output();
    out.writeAll("ra8_diag");
    try std.testing.expectEqual(@as(usize, 8), FakeHal.tx_count);
    try std.testing.expectEqual(err_ok, uart.flush());

    const FakeRa8Io = struct {
        pub const Stream = struct {
            buf: [64]u8 = @splat(0),
            len: usize = 0,
            flushed: bool = false,
        };
        pub const stream = struct {
            pub fn write(s: *Stream, data: []const u8, out_written: *u32) u16 {
                const n = @min(s.buf.len - s.len, data.len);
                @memcpy(s.buf[s.len .. s.len + n], data[0..n]);
                s.len += n;
                out_written.* = @intCast(n);
                return err_ok;
            }
            pub fn flush(s: *Stream) u16 {
                s.flushed = true;
                return err_ok;
            }
        };
    };

    var io_stream = FakeRa8Io.Stream{};
    var io_adapter = Ra8IoStreamAdapter(FakeRa8Io).init(&io_stream);
    const io_out = io_adapter.output();
    io_out.writeAll("ok-stream");
    try std.testing.expectEqual(err_ok, io_adapter.flush());
    try std.testing.expect(io_stream.flushed);
    try std.testing.expectEqualStrings("ok-stream", io_stream.buf[0..io_stream.len]);
}
