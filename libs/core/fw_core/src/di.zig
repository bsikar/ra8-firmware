//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig dependency-injection seams for `fw_core`: `Logger`, `Clock`,
//! `Assert`, and `ErrorSink`.
//!
//! Each seam supports BOTH:
//! - Runtime vtable DI (pointer-erased `ctx` + `*const VTable`, native Zig
//!   calling convention, zero heap allocation, freestanding-safe), and
//! - Comptime static DI (`validateComptime` + `fromType` adapters for
//!   zero-overhead generic wiring).
//!
//! These interfaces replace link-time weak C-symbol interposition
//! (`ra8_log_emit_*`, `ra8_time_*`, `ra8_fatal_error`, `g_ra8_error_sink_log`,
//! `g_ra8_time_interface_systick`). Thin `externCompat` / `systickCompat` /
//! `fatalCompat` bridges are retained ONLY until `@fw-final-integrator`
//! migrates external libraries and test fixtures off link-time interposition.

/// Severity level for `Logger` records.
pub const Level = enum(u8) {
    err,
    warn,
    info,
    debug,

    /// Canonical wire label matching the existing log framing.
    pub fn name(self: Level) []const u8 {
        return switch (self) {
            .err => "ERROR",
            .warn => "WARN",
            .info => "INFO",
            .debug => "DEBUG",
        };
    }
};

fn formatUnsigned(buf: *[10]u8, value: u32) []const u8 {
    if (value == 0) {
        buf[0] = '0';
        return buf[0..1];
    }
    var rest = value;
    var first: usize = buf.len;
    while (rest != 0) {
        first -= 1;
        buf[first] = '0' + @as(u8, @intCast(rest % 10));
        rest /= 10;
    }
    return buf[first..];
}

fn formatSigned(buf: *[11]u8, value: i32) []const u8 {
    if (value >= 0) {
        var digits: [10]u8 = undefined;
        const written = formatUnsigned(&digits, @intCast(value));
        @memcpy(buf[0..written.len], written);
        return buf[0..written.len];
    }
    buf[0] = '-';
    var digits: [10]u8 = undefined;
    const magnitude: u32 = @intCast(-@as(i64, value));
    const written = formatUnsigned(&digits, magnitude);
    @memcpy(buf[1 .. 1 + written.len], written);
    return buf[0 .. 1 + written.len];
}

fn copyToZBuf(buf: []u8, text: []const u8) [*:0]const u8 {
    const cap = buf.len - 1;
    const n = @min(text.len, cap);
    @memcpy(buf[0..n], text[0..n]);
    buf[n] = 0;
    return @ptrCast(buf.ptr);
}

/// Injectable logging interface (vtable + comptime adapters).
pub const Logger = struct {
    pub const EmitFn = *const fn (ctx: ?*anyopaque, level: Level, tag: []const u8, message: []const u8) void;
    pub const EmitUnsignedFn = *const fn (ctx: ?*anyopaque, level: Level, tag: []const u8, message: []const u8, value: u32) void;
    pub const EmitSignedFn = *const fn (ctx: ?*anyopaque, level: Level, tag: []const u8, message: []const u8, value: i32) void;

    pub const VTable = struct {
        emit: EmitFn,
        emitUnsigned: ?EmitUnsignedFn = null,
        emitSigned: ?EmitSignedFn = null,
    };

    ctx: ?*anyopaque = null,
    vtable: *const VTable,

    const noop_vtable: VTable = .{
        .emit = noopEmit,
        .emitUnsigned = noopEmitUnsigned,
        .emitSigned = noopEmitSigned,
    };

    fn noopEmit(_: ?*anyopaque, _: Level, _: []const u8, _: []const u8) void {}
    fn noopEmitUnsigned(_: ?*anyopaque, _: Level, _: []const u8, _: []const u8, _: u32) void {}
    fn noopEmitSigned(_: ?*anyopaque, _: Level, _: []const u8, _: []const u8, _: i32) void {}

    /// Discard-all logger for silent builds and unit tests.
    pub const noop: Logger = .{ .ctx = null, .vtable = &noop_vtable };

    pub fn emit(self: Logger, level: Level, tag: []const u8, message: []const u8) void {
        self.vtable.emit(self.ctx, level, tag, message);
    }

    pub fn emitUnsigned(self: Logger, level: Level, tag: []const u8, message: []const u8, value: u32) void {
        if (self.vtable.emitUnsigned) |cb| {
            cb(self.ctx, level, tag, message, value);
            return;
        }
        var digits: [10]u8 = undefined;
        const num = formatUnsigned(&digits, value);
        var line_buf: [128]u8 = undefined;
        const max_msg = line_buf.len - 1 - num.len;
        const msg_len = @min(message.len, max_msg);
        @memcpy(line_buf[0..msg_len], message[0..msg_len]);
        line_buf[msg_len] = '=';
        @memcpy(line_buf[msg_len + 1 .. msg_len + 1 + num.len], num);
        self.vtable.emit(self.ctx, level, tag, line_buf[0 .. msg_len + 1 + num.len]);
    }

    pub fn emitSigned(self: Logger, level: Level, tag: []const u8, message: []const u8, value: i32) void {
        if (self.vtable.emitSigned) |cb| {
            cb(self.ctx, level, tag, message, value);
            return;
        }
        var chars: [11]u8 = undefined;
        const num = formatSigned(&chars, value);
        var line_buf: [128]u8 = undefined;
        const max_msg = line_buf.len - 1 - num.len;
        const msg_len = @min(message.len, max_msg);
        @memcpy(line_buf[0..msg_len], message[0..msg_len]);
        line_buf[msg_len] = '=';
        @memcpy(line_buf[msg_len + 1 .. msg_len + 1 + num.len], num);
        self.vtable.emit(self.ctx, level, tag, line_buf[0 .. msg_len + 1 + num.len]);
    }

    pub fn err(self: Logger, tag: []const u8, message: []const u8) void {
        self.emit(.err, tag, message);
    }

    pub fn warn(self: Logger, tag: []const u8, message: []const u8) void {
        self.emit(.warn, tag, message);
    }

    pub fn info(self: Logger, tag: []const u8, message: []const u8) void {
        self.emit(.info, tag, message);
    }

    pub fn debug(self: Logger, tag: []const u8, message: []const u8) void {
        self.emit(.debug, tag, message);
    }

    pub fn errVal(self: Logger, tag: []const u8, message: []const u8, value: u32) void {
        self.emitUnsigned(.err, tag, message, value);
    }

    pub fn warnVal(self: Logger, tag: []const u8, message: []const u8, value: u32) void {
        self.emitUnsigned(.warn, tag, message, value);
    }

    pub fn infoVal(self: Logger, tag: []const u8, message: []const u8, value: u32) void {
        self.emitUnsigned(.info, tag, message, value);
    }

    pub fn debugVal(self: Logger, tag: []const u8, message: []const u8, value: i32) void {
        self.emitSigned(.debug, tag, message, value);
    }

    /// Comptime contract check for static-dispatch generic loggers.
    pub fn validateComptime(comptime Impl: type) void {
        if (!@hasDecl(Impl, "emit")) {
            @compileError("Logger implementation must declare `pub fn emit(self, level, tag, message) void`");
        }
    }

    /// Type-erase any Zig struct implementing `emit` (and optionally
    /// `emitUnsigned` / `emitSigned`) into a runtime `Logger`.
    pub fn fromType(comptime Impl: type, ptr: *Impl) Logger {
        validateComptime(Impl);
        const Adapter = struct {
            fn emitFn(ctx: ?*anyopaque, level: Level, tag: []const u8, message: []const u8) void {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                self.emit(level, tag, message);
            }
            fn emitUnsignedFn(ctx: ?*anyopaque, level: Level, tag: []const u8, message: []const u8, value: u32) void {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                self.emitUnsigned(level, tag, message, value);
            }
            fn emitSignedFn(ctx: ?*anyopaque, level: Level, tag: []const u8, message: []const u8, value: i32) void {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                self.emitSigned(level, tag, message, value);
            }
            const vtable: VTable = .{
                .emit = emitFn,
                .emitUnsigned = if (@hasDecl(Impl, "emitUnsigned")) emitUnsignedFn else null,
                .emitSigned = if (@hasDecl(Impl, "emitSigned")) emitSignedFn else null,
            };
        };
        return .{ .ctx = @ptrCast(ptr), .vtable = &Adapter.vtable };
    }

    /// COMPAT(@fw-final-integrator): bridge onto the legacy link-time weak
    /// `ra8_log_emit_*` symbols until downstream libraries drop link-time
    /// logger interposition.
    pub fn externCompat() Logger {
        const Bridge = struct {
            extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
            extern fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
            extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
            extern fn ra8_log_emit_debug(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
            extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
            extern fn ra8_log_emit_warn_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
            extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
            extern fn ra8_log_emit_debug_val(tag: [*:0]const u8, message: [*:0]const u8, value: i32) callconv(.c) void;

            fn emitFn(_: ?*anyopaque, level: Level, tag: []const u8, message: []const u8) void {
                var tag_buf: [64]u8 = undefined;
                var msg_buf: [192]u8 = undefined;
                const tag_z = copyToZBuf(&tag_buf, tag);
                const msg_z = copyToZBuf(&msg_buf, message);
                switch (level) {
                    .err => ra8_log_emit_error(tag_z, msg_z),
                    .warn => ra8_log_emit_warn(tag_z, msg_z),
                    .info => ra8_log_emit_info(tag_z, msg_z),
                    .debug => ra8_log_emit_debug(tag_z, msg_z),
                }
            }

            fn emitUnsignedFn(_: ?*anyopaque, level: Level, tag: []const u8, message: []const u8, value: u32) void {
                var tag_buf: [64]u8 = undefined;
                var msg_buf: [192]u8 = undefined;
                const tag_z = copyToZBuf(&tag_buf, tag);
                const msg_z = copyToZBuf(&msg_buf, message);
                switch (level) {
                    .err => ra8_log_emit_error_val(tag_z, msg_z, value),
                    .warn => ra8_log_emit_warn_val(tag_z, msg_z, value),
                    .info => ra8_log_emit_info_val(tag_z, msg_z, value),
                    .debug => ra8_log_emit_debug_val(tag_z, msg_z, @bitCast(value)),
                }
            }

            fn emitSignedFn(_: ?*anyopaque, level: Level, tag: []const u8, message: []const u8, value: i32) void {
                var tag_buf: [64]u8 = undefined;
                var msg_buf: [192]u8 = undefined;
                const tag_z = copyToZBuf(&tag_buf, tag);
                const msg_z = copyToZBuf(&msg_buf, message);
                switch (level) {
                    .debug => ra8_log_emit_debug_val(tag_z, msg_z, value),
                    .err => ra8_log_emit_error_val(tag_z, msg_z, @bitCast(value)),
                    .warn => ra8_log_emit_warn_val(tag_z, msg_z, @bitCast(value)),
                    .info => ra8_log_emit_info_val(tag_z, msg_z, @bitCast(value)),
                }
            }

            const vtable: VTable = .{
                .emit = emitFn,
                .emitUnsigned = emitUnsignedFn,
                .emitSigned = emitSignedFn,
            };
        };
        return .{ .ctx = null, .vtable = &Bridge.vtable };
    }
};

/// Native Zig byte sink callback for `ByteSinkLogger`.
pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) void;

/// Framed `[tag] LEVEL: message\r\n` logger writing directly to a byte sink
/// without heap allocation or an intermediate line buffer.
pub const ByteSinkLogger = struct {
    ctx: ?*anyopaque = null,
    put_byte: ByteSink,

    fn putAll(self: *const ByteSinkLogger, bytes: []const u8) void {
        for (bytes) |byte| self.put_byte(self.ctx, byte);
    }

    fn writePrefix(self: *const ByteSinkLogger, level: Level, tag: []const u8, message: []const u8) void {
        self.put_byte(self.ctx, '[');
        self.putAll(tag);
        self.putAll("] ");
        self.putAll(level.name());
        self.putAll(": ");
        self.putAll(message);
    }

    fn writeEol(self: *const ByteSinkLogger) void {
        self.putAll("\r\n");
    }

    pub fn emit(self: *ByteSinkLogger, level: Level, tag: []const u8, message: []const u8) void {
        self.writePrefix(level, tag, message);
        self.writeEol();
    }

    pub fn emitUnsigned(self: *ByteSinkLogger, level: Level, tag: []const u8, message: []const u8, value: u32) void {
        self.writePrefix(level, tag, message);
        self.put_byte(self.ctx, '=');
        var digits: [10]u8 = undefined;
        self.putAll(formatUnsigned(&digits, value));
        self.writeEol();
    }

    pub fn emitSigned(self: *ByteSinkLogger, level: Level, tag: []const u8, message: []const u8, value: i32) void {
        self.writePrefix(level, tag, message);
        self.put_byte(self.ctx, '=');
        var chars: [11]u8 = undefined;
        self.putAll(formatSigned(&chars, value));
        self.writeEol();
    }

    pub fn logger(self: *ByteSinkLogger) Logger {
        return Logger.fromType(ByteSinkLogger, self);
    }
};

/// Injectable monotonic millisecond clock and delay interface.
pub const Clock = struct {
    pub const NowMsFn = *const fn (ctx: ?*anyopaque) u32;
    pub const DelayMsFn = *const fn (ctx: ?*anyopaque, ms: u32) void;

    pub const VTable = struct {
        nowMs: NowMsFn,
        delayMs: DelayMsFn,
    };

    ctx: ?*anyopaque = null,
    vtable: *const VTable,

    const noop_vtable: VTable = .{
        .nowMs = noopNowMs,
        .delayMs = noopDelayMs,
    };

    fn noopNowMs(_: ?*anyopaque) u32 {
        return 0;
    }

    fn noopDelayMs(_: ?*anyopaque, _: u32) void {}

    /// Silent zero-time clock for unit tests and non-timed contexts.
    pub const noop: Clock = .{ .ctx = null, .vtable = &noop_vtable };

    pub fn nowMs(self: Clock) u32 {
        return self.vtable.nowMs(self.ctx);
    }

    pub fn delayMs(self: Clock, ms: u32) void {
        self.vtable.delayMs(self.ctx, ms);
    }

    /// Wrap-safe elapsed milliseconds since `start_ms`.
    pub fn elapsedSince(self: Clock, start_ms: u32) u32 {
        return self.nowMs() -% start_ms;
    }

    /// True once at least `timeout_ms` have elapsed since `start_ms`.
    pub fn hasElapsed(self: Clock, start_ms: u32, timeout_ms: u32) bool {
        return self.elapsedSince(start_ms) >= timeout_ms;
    }

    /// Comptime contract check for static-dispatch generic clocks.
    pub fn validateComptime(comptime Impl: type) void {
        if (!@hasDecl(Impl, "nowMs") or !@hasDecl(Impl, "delayMs")) {
            @compileError("Clock implementation must declare `nowMs` and `delayMs`");
        }
    }

    /// Type-erase any Zig struct implementing `nowMs` and `delayMs`.
    pub fn fromType(comptime Impl: type, ptr: *Impl) Clock {
        validateComptime(Impl);
        const Adapter = struct {
            fn nowFn(ctx: ?*anyopaque) u32 {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                return self.nowMs();
            }
            fn delayFn(ctx: ?*anyopaque, ms: u32) void {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                self.delayMs(ms);
            }
            const vtable: VTable = .{
                .nowMs = nowFn,
                .delayMs = delayFn,
            };
        };
        return .{ .ctx = @ptrCast(ptr), .vtable = &Adapter.vtable };
    }

    /// COMPAT(@fw-final-integrator): bridge onto the legacy link-time weak
    /// `ra8_time_ms` / `ra8_delay_ms` symbols until SysTick ownership moves to
    /// direct Zig DI wiring.
    pub fn systickCompat() Clock {
        const Bridge = struct {
            extern fn ra8_time_ms() callconv(.c) u32;
            extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

            fn nowFn(_: ?*anyopaque) u32 {
                return ra8_time_ms();
            }
            fn delayFn(_: ?*anyopaque, ms: u32) void {
                ra8_delay_ms(ms);
            }
            const vtable: VTable = .{
                .nowMs = nowFn,
                .delayMs = delayFn,
            };
        };
        return .{ .ctx = null, .vtable = &Bridge.vtable };
    }
};

/// Injectable fatal assertion and optional non-fatal error-reporting seam.
pub const Assert = struct {
    pub const FailFn = *const fn (ctx: ?*anyopaque, tag: []const u8, message: []const u8, code: u32) noreturn;
    pub const ReportFn = *const fn (ctx: ?*anyopaque, tag: []const u8, message: []const u8, code: u16) void;

    pub const VTable = struct {
        fail: FailFn,
        report: ?ReportFn = null,
    };

    ctx: ?*anyopaque = null,
    vtable: *const VTable,

    const trap_vtable: VTable = .{
        .fail = trapFail,
        .report = null,
    };

    fn trapFail(_: ?*anyopaque, _: []const u8, _: []const u8, _: u32) noreturn {
        @trap();
    }

    /// Pure-Zig trap handler with zero link-time C symbol dependencies.
    pub const trap: Assert = .{ .ctx = null, .vtable = &trap_vtable };

    pub fn fail(self: Assert, tag: []const u8, message: []const u8, code: u32) noreturn {
        self.vtable.fail(self.ctx, tag, message, code);
    }

    pub fn check(self: Assert, condition: bool, tag: []const u8, message: []const u8, code: u32) void {
        if (!condition) self.fail(tag, message, code);
    }

    pub fn checkNotNull(
        self: Assert,
        comptime T: type,
        value: ?T,
        tag: []const u8,
        message: []const u8,
        code: u32,
    ) T {
        return value orelse self.fail(tag, message, code);
    }

    pub fn report(self: Assert, tag: []const u8, message: []const u8, code: u16) void {
        if (self.vtable.report) |cb| {
            cb(self.ctx, tag, message, code);
        }
    }

    /// Comptime contract check for static-dispatch assertion handlers.
    pub fn validateComptime(comptime Impl: type) void {
        if (!@hasDecl(Impl, "fail")) {
            @compileError("Assert implementation must declare `pub fn fail(self, tag, message, code) noreturn`");
        }
    }

    /// Type-erase any Zig struct implementing `fail` (and optionally `report`).
    pub fn fromType(comptime Impl: type, ptr: *Impl) Assert {
        validateComptime(Impl);
        const Adapter = struct {
            fn failFn(ctx: ?*anyopaque, tag: []const u8, message: []const u8, code: u32) noreturn {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                self.fail(tag, message, code);
            }
            fn reportFn(ctx: ?*anyopaque, tag: []const u8, message: []const u8, code: u16) void {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                self.report(tag, message, code);
            }
            const vtable: VTable = .{
                .fail = failFn,
                .report = if (@hasDecl(Impl, "report")) reportFn else null,
            };
        };
        return .{ .ctx = @ptrCast(ptr), .vtable = &Adapter.vtable };
    }

    /// COMPAT(@fw-final-integrator): bridge onto the legacy link-time weak
    /// `ra8_fatal_error` and `ra8_log_emit_error_val` symbols.
    pub fn fatalCompat() Assert {
        const Bridge = struct {
            extern fn ra8_fatal_error(tag: [*:0]const u8, message: [*:0]const u8, err: u32) callconv(.c) noreturn;
            extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;

            fn failFn(_: ?*anyopaque, tag: []const u8, message: []const u8, code: u32) noreturn {
                var tag_buf: [64]u8 = undefined;
                var msg_buf: [192]u8 = undefined;
                ra8_fatal_error(copyToZBuf(&tag_buf, tag), copyToZBuf(&msg_buf, message), code);
            }

            fn reportFn(_: ?*anyopaque, tag: []const u8, message: []const u8, code: u16) void {
                var tag_buf: [64]u8 = undefined;
                var msg_buf: [192]u8 = undefined;
                const tag_use = if (tag.len == 0) "ERR_SINK" else tag;
                const msg_use = if (message.len == 0) "(no message)" else message;
                ra8_log_emit_error_val(copyToZBuf(&tag_buf, tag_use), copyToZBuf(&msg_buf, msg_use), code);
            }

            const vtable: VTable = .{
                .fail = failFn,
                .report = reportFn,
            };
        };
        return .{ .ctx = null, .vtable = &Bridge.vtable };
    }
};

/// Pure-Zig non-fatal error sink replacing `g_ra8_error_sink_log`.
pub const ErrorSink = struct {
    ctx: ?*anyopaque = null,
    report_fn: Assert.ReportFn,

    fn noopReport(_: ?*anyopaque, _: []const u8, _: []const u8, _: u16) void {}

    pub const noop: ErrorSink = .{ .ctx = null, .report_fn = noopReport };

    pub fn report(self: ErrorSink, tag: []const u8, message: []const u8, code: u16) void {
        self.report_fn(self.ctx, tag, message, code);
    }

    pub fn fromLogger(log: *const Logger) ErrorSink {
        const Adapter = struct {
            fn reportFn(ctx: ?*anyopaque, tag: []const u8, message: []const u8, code: u16) void {
                const l: *const Logger = @ptrCast(@alignCast(ctx.?));
                const tag_use = if (tag.len == 0) "ERR_SINK" else tag;
                const msg_use = if (message.len == 0) "(no message)" else message;
                l.errVal(tag_use, msg_use, code);
            }
        };
        return .{ .ctx = @ptrCast(@constCast(log)), .report_fn = Adapter.reportFn };
    }

    pub fn validateComptime(comptime Impl: type) void {
        if (!@hasDecl(Impl, "report")) {
            @compileError("ErrorSink implementation must declare `pub fn report(self, tag, message, code) void`");
        }
    }

    pub fn fromType(comptime Impl: type, ptr: *Impl) ErrorSink {
        validateComptime(Impl);
        const Adapter = struct {
            fn reportFn(ctx: ?*anyopaque, tag: []const u8, message: []const u8, code: u16) void {
                const self: *Impl = @ptrCast(@alignCast(ctx.?));
                self.report(tag, message, code);
            }
        };
        return .{ .ctx = @ptrCast(ptr), .report_fn = Adapter.reportFn };
    }
};

/// Convenience bundle combining the three core runtime DI seams.
pub const Services = struct {
    logger: Logger = Logger.noop,
    clock: Clock = Clock.noop,
    assert: Assert = Assert.trap,
};
