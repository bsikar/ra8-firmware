//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `fw_core`: zero `export fn`, zero `extern fn`.

const zig_api = @import("zig_api");
const secure_internal = @import("secure");

pub const di = zig_api.di;
pub const Logger = di.Logger;
pub const Clock = di.Clock;
pub const Assert = di.Assert;
pub const ErrorSink = di.ErrorSink;
pub const Services = di.Services;

pub const err = @import("err");
pub const decomp = @import("decomp");

pub const boot_region = zig_api.boot_region;
pub const crashlog = zig_api.crashlog;
pub const error_interface = zig_api.error_interface;
pub const fatal = zig_api.runtime.fatal;
pub const infrastructure = zig_api.infrastructure;
pub const pin_validator = zig_api.pin_validator;
pub const sbrk = zig_api.sbrk;
pub const time_interface = zig_api.time_interface;

pub const secure = struct {
    pub const compare = secure_internal.compare;
    pub const scrub = secure_internal.scrub;
    pub const zeroize = secure_internal.zeroize;

    pub fn ctEqual(a: ?*const anyopaque, b: ?*const anyopaque, len: usize) bool {
        const lhs = a orelse return false;
        const rhs = b orelse return false;
        const first: [*]const u8 = @ptrCast(lhs);
        const second: [*]const u8 = @ptrCast(rhs);
        return secure_internal.compare.equal(first[0..len], second[0..len]);
    }

    pub fn memzero(ptr: ?*anyopaque, len: usize) void {
        const target = ptr orelse return;
        const bytes: [*]u8 = @ptrCast(target);
        secure_internal.scrub.zeroize(bytes[0..len]);
    }
};

pub const log = struct {
    pub const ByteSinkFn = zig_api.runtime.log.ByteSink;
    pub const level = zig_api.runtime.log.level;

    pub const init = zig_api.runtime.log.init;
    pub const emitPlainSlice = zig_api.runtime.log.emitPlainSlice;
    pub const emitUnsignedSlice = zig_api.runtime.log.emitUnsignedSlice;
    pub const emitSignedSlice = zig_api.runtime.log.emitSignedSlice;
    pub const logError = zig_api.runtime.log.logError;
    pub const logWarn = zig_api.runtime.log.logWarn;
    pub const logInfo = zig_api.runtime.log.logInfo;
    pub const logDebug = zig_api.runtime.log.logDebug;
    pub const logErrorVal = zig_api.runtime.log.logErrorVal;
    pub const logWarnVal = zig_api.runtime.log.logWarnVal;
    pub const logInfoVal = zig_api.runtime.log.logInfoVal;
    pub const logDebugVal = zig_api.runtime.log.logDebugVal;
    pub const emitError = zig_api.runtime.log.emitError;
    pub const emitWarn = zig_api.runtime.log.emitWarn;
    pub const emitInfo = zig_api.runtime.log.emitInfo;
    pub const emitErrorVal = zig_api.runtime.log.emitErrorVal;
    pub const emitWarnVal = zig_api.runtime.log.emitWarnVal;
    pub const emitInfoVal = zig_api.runtime.log.emitInfoVal;
    pub const emitDebug = zig_api.runtime.log.emitDebug;
    pub const emitDebugVal = zig_api.runtime.log.emitDebugVal;
    pub const setByteSink = zig_api.runtime.log.setByteSink;

    pub inline fn errToStrSlice(code: err.Err) [:0]const u8 {
        return err.toStr(code);
    }

    pub inline fn errToStr(code: err.Err) [*:0]const u8 {
        return err.toStr(code).ptr;
    }

    pub fn compatLogger() Logger {
        return Logger.externCompat();
    }
};

pub const logError = log.logError;
pub const logWarn = log.logWarn;
pub const logInfo = log.logInfo;
pub const logDebug = log.logDebug;
pub const logErrorVal = log.logErrorVal;
pub const logWarnVal = log.logWarnVal;
pub const logInfoVal = log.logInfoVal;
pub const logDebugVal = log.logDebugVal;

pub inline fn errToStrSlice(code: err.Err) [:0]const u8 {
    return log.errToStrSlice(code);
}

pub inline fn errToStr(code: err.Err) [*:0]const u8 {
    return log.errToStr(code);
}

pub const boot = struct {
    pub inline fn zeroSdramBss() err.Err {
        return zig_api.boot_region.zeroSdramBss();
    }
};

pub const time = struct {
    pub const HwHooks = zig_api.runtime.time.HwHooks;
    pub const setHwHooks = zig_api.runtime.time.setHwHooks;
    pub const resetHwHooks = zig_api.runtime.time.resetHwHooks;
    pub const setRtosTickHook = zig_api.runtime.time.setRtosTickHook;
    pub const setUsbHook = zig_api.runtime.time.setUsbHook;

    pub inline fn init(cpuclk_hz: u32) err.Err {
        return zig_api.runtime.time.init(cpuclk_hz);
    }
    pub inline fn ms() u32 {
        return zig_api.runtime.time.ms();
    }
    pub inline fn delayMs(duration_ms: u32) void {
        zig_api.runtime.time.delayMs(duration_ms);
    }
    pub inline fn onTick() void {
        zig_api.runtime.time.onTick();
    }
    pub inline fn systickHandler() void {
        zig_api.runtime.time.systickHandler();
    }
    pub fn compatClock() Clock {
        return Clock.systickCompat();
    }
};

pub const secure_abi = secure;

test "Logger.noop discards all severities cleanly" {
    di.Logger.noop.err("T", "e");
    di.Logger.noop.warn("T", "w");
    di.Logger.noop.info("T", "i");
    di.Logger.noop.debug("T", "d");
    di.Logger.noop.errVal("T", "ev", 1);
    di.Logger.noop.warnVal("T", "wv", 2);
    di.Logger.noop.infoVal("T", "iv", 3);
    di.Logger.noop.debugVal("T", "dv", -4);
}

test "Logger.fromType dispatches plain and fallback-formatted numeric logs" {
    var rec = RecordingLogger{};
    const logger = di.Logger.fromType(RecordingLogger, &rec);

    logger.info("CORE", "booted");
    try testing.expectEqual(@as(usize, 1), rec.count);
    try testing.expectEqual(di.Level.info, rec.last_level);
    try testing.expectEqualStrings("CORE", rec.tagSlice());
    try testing.expectEqualStrings("booted", rec.msgSlice());

    logger.errVal("CRC", "mismatch", 0xFFFF_FFFF);
    try testing.expectEqual(di.Level.err, rec.last_level);
    try testing.expectEqualStrings("mismatch=4294967295", rec.msgSlice());

    logger.debugVal("CLK", "drift", std.math.minInt(i32));
    try testing.expectEqual(di.Level.debug, rec.last_level);
    try testing.expectEqualStrings("drift=-2147483648", rec.msgSlice());

    logger.warnVal("MEM", "zero", 0);
    try testing.expectEqual(di.Level.warn, rec.last_level);
    try testing.expectEqualStrings("zero=0", rec.msgSlice());
}

test "ByteSinkLogger frames plain, unsigned, and signed records" {
    const Capture = struct {
        buf: [128]u8 = @splat(0),
        len: usize = 0,

        fn put(ctx: ?*anyopaque, byte: u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (self.len < self.buf.len) {
                self.buf[self.len] = byte;
                self.len += 1;
            }
        }

        fn reset(self: *@This()) void {
            self.len = 0;
        }

        fn slice(self: *const @This()) []const u8 {
            return self.buf[0..self.len];
        }
    };

    var cap = Capture{};
    var sink_log = di.ByteSinkLogger{
        .ctx = @ptrCast(&cap),
        .put_byte = Capture.put,
    };
    const logger = sink_log.logger();

    logger.info("INFRA", "ready");
    try testing.expectEqualStrings("[INFRA] INFO: ready\r\n", cap.slice());

    cap.reset();
    logger.errVal("DFU", "code", 42);
    try testing.expectEqualStrings("[DFU] ERROR: code=42\r\n", cap.slice());

    cap.reset();
    logger.debugVal("TIME", "skew", -7);
    try testing.expectEqualStrings("[TIME] DEBUG: skew=-7\r\n", cap.slice());
}

test "Clock.fromType tracks monotonic time, delays, and u32 wraparound" {
    var fake = FakeClock{ .now = 0xFFFF_FFFC };
    const clk = di.Clock.fromType(FakeClock, &fake);

    const start = clk.nowMs();
    try testing.expectEqual(@as(u32, 0xFFFF_FFFC), start);
    try testing.expect(!clk.hasElapsed(start, 10));

    clk.delayMs(10);
    try testing.expectEqual(@as(u32, 1), fake.delay_calls);
    try testing.expectEqual(@as(u64, 10), fake.delayed_ms);
    try testing.expectEqual(@as(u32, 10), clk.elapsedSince(start));
    try testing.expect(clk.hasElapsed(start, 10));
    try testing.expect(!clk.hasElapsed(start, 11));
}

test "Clock.noop returns zero and ignores delays" {
    try testing.expectEqual(@as(u32, 0), di.Clock.noop.nowMs());
    di.Clock.noop.delayMs(50);
    try testing.expectEqual(@as(u32, 0), di.Clock.noop.nowMs());
}

test "Assert checks passing invariants, unwraps non-null, and routes reports" {
    var rec = RecordingAssert{};
    const assert_if = di.Assert.fromType(RecordingAssert, &rec);

    assert_if.check(true, "TEST", "ok", 0);
    var value: u32 = 99;
    const ptr = assert_if.checkNotNull(*u32, &value, "TEST", "null", fw_core.err.null_ptr);
    try testing.expectEqual(@as(u32, 99), ptr.*);

    assert_if.report("DRV", "crc", fw_core.err.crc_mismatch);
    try testing.expectEqual(@as(u32, 1), rec.reports);
    try testing.expectEqual(fw_core.err.crc_mismatch, rec.last_code);

    try testing.expectEqual(noreturn, @typeInfo(@TypeOf(di.Assert.fail)).@"fn".return_type.?);
}

test "ErrorSink.fromLogger forwards non-fatal reports with default substitutes" {
    var rec = RecordingLogger{};
    const logger = di.Logger.fromType(RecordingLogger, &rec);
    const sink = di.ErrorSink.fromLogger(&logger);

    sink.report("I2C", "nack", fw_core.err.nack);
    try testing.expectEqualStrings("I2C", rec.tagSlice());
    try testing.expectEqualStrings("nack=1031", rec.msgSlice());

    sink.report("", "", fw_core.err.validation_failed);
    try testing.expectEqualStrings("ERR_SINK", rec.tagSlice());
    try testing.expectEqualStrings("(no message)=1281", rec.msgSlice());

    di.ErrorSink.noop.report("X", "y", 1);
}

test "Services defaults and comptime validation" {
    comptime {
        di.Logger.validateComptime(RecordingLogger);
        di.Logger.validateComptime(di.ByteSinkLogger);
        di.Clock.validateComptime(FakeClock);
        di.Assert.validateComptime(RecordingAssert);
        di.ErrorSink.validateComptime(RecordingAssert);
    }

    const svc = di.Services{};
    svc.logger.info("SVC", "ok");
    try testing.expectEqual(@as(u32, 0), svc.clock.nowMs());
    svc.assert.check(true, "SVC", "ok", 0);
}

test "fw_core facade routes DI, err, decomp, and native secure without C archive" {
    try testing.expectEqual(fw_core.err.ok, fw_core.err.ok);
    try testing.expectEqual(fw_core.err.invalid_arg, fw_core.err.invalid_arg);
    try testing.expectEqual(fw_core.err.decomp_entries, fw_core.err.decomp_entries);

    const lim = fw_core.decomp.defaultLimits();
    try testing.expect(lim.usable());

    const a = [_]u8{ 1, 2, 3, 4 };
    var b = [_]u8{ 1, 2, 3, 4 };
    try testing.expect(fw_core.secure.ctEqual(&a, &b, a.len));
    try testing.expect(!fw_core.secure.ctEqual(null, &b, a.len));
    fw_core.secure.memzero(&b, b.len);
    for (b) |byte| try testing.expectEqual(@as(u8, 0), byte);
    try testing.expect(!fw_core.secure.ctEqual(&a, &b, a.len));
    fw_core.secure_abi.memzero(null, 0);

    const svc = fw_core.Services{};
    svc.logger.debug("FACADE", "ok");
    try testing.expectEqual(@as(u32, 0), svc.clock.nowMs());
    svc.assert.check(true, "FACADE", "ok", 0);
}

test "fw_core slice-native logging frames sub-slices and preserves [*:0] compat" {
    const Capture = struct {
        buf: [128]u8 = @splat(0),
        len: usize = 0,

        fn put(ctx: ?*anyopaque, byte: u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (self.len < self.buf.len) {
                self.buf[self.len] = byte;
                self.len += 1;
            }
        }

        fn reset(self: *@This()) void {
            self.len = 0;
        }

        fn slice(self: *const @This()) []const u8 {
            return self.buf[0..self.len];
        }
    };

    var cap = Capture{};
    fw_core.log.setByteSink(Capture.put, @ptrCast(&cap));
    defer fw_core.log.setByteSink(null, null);

    // Non-NUL-terminated sub-slices prove slice-native APIs never read past .len.
    const raw = [_]u8{ 'S', 'P', 'I', 'b', 'u', 's', 'y', '!' };
    const tag = raw[0..3];
    const msg = raw[3..7];

    fw_core.logError(tag, msg);
    try testing.expectEqualStrings("[SPI] ERROR: busy\r\n", cap.slice());

    cap.reset();
    fw_core.logWarn(tag, msg);
    try testing.expectEqualStrings("[SPI] WARN: busy\r\n", cap.slice());

    cap.reset();
    fw_core.logInfo(tag, msg);
    try testing.expectEqualStrings("[SPI] INFO: busy\r\n", cap.slice());

    cap.reset();
    fw_core.logDebug(tag, msg);
    try testing.expectEqualStrings("[SPI] DEBUG: busy\r\n", cap.slice());

    cap.reset();
    fw_core.logErrorVal(tag, msg, 0xFFFF_FFFF);
    try testing.expectEqualStrings("[SPI] ERROR: busy=4294967295\r\n", cap.slice());

    cap.reset();
    fw_core.logWarnVal(tag, msg, 42);
    try testing.expectEqualStrings("[SPI] WARN: busy=42\r\n", cap.slice());

    cap.reset();
    fw_core.logInfoVal(tag, msg, 0);
    try testing.expectEqualStrings("[SPI] INFO: busy=0\r\n", cap.slice());

    cap.reset();
    fw_core.logDebugVal(tag, msg, std.math.minInt(i32));
    try testing.expectEqualStrings("[SPI] DEBUG: busy=-2147483648\r\n", cap.slice());

    cap.reset();
    fw_core.log.emitPlainSlice("TRACE", tag, msg);
    try testing.expectEqualStrings("[SPI] TRACE: busy\r\n", cap.slice());

    cap.reset();
    fw_core.log.emitInfo("COMPAT", "legacy");
    try testing.expectEqualStrings("[COMPAT] INFO: legacy\r\n", cap.slice());

    try testing.expectEqualStrings("invalid_arg", fw_core.errToStrSlice(fw_core.err.invalid_arg));
    try testing.expectEqualStrings("invalid_arg", std.mem.span(fw_core.errToStr(fw_core.err.invalid_arg)));
}

const std = @import("std");
const testing = std.testing;
const fw_core = @This();

const RecordingLogger = struct {
    count: usize = 0,
    last_level: di.Level = .debug,
    last_tag: [32]u8 = @splat(0),
    last_tag_len: usize = 0,
    last_msg: [128]u8 = @splat(0),
    last_msg_len: usize = 0,

    pub fn emit(self: *RecordingLogger, level: di.Level, tag: []const u8, message: []const u8) void {
        self.count += 1;
        self.last_level = level;
        const tn = @min(tag.len, self.last_tag.len);
        @memcpy(self.last_tag[0..tn], tag[0..tn]);
        self.last_tag_len = tn;
        const mn = @min(message.len, self.last_msg.len);
        @memcpy(self.last_msg[0..mn], message[0..mn]);
        self.last_msg_len = mn;
    }

    fn tagSlice(self: *const RecordingLogger) []const u8 {
        return self.last_tag[0..self.last_tag_len];
    }

    fn msgSlice(self: *const RecordingLogger) []const u8 {
        return self.last_msg[0..self.last_msg_len];
    }
};

const FakeClock = struct {
    now: u32 = 0,
    delay_calls: u32 = 0,
    delayed_ms: u64 = 0,

    pub fn nowMs(self: *FakeClock) u32 {
        return self.now;
    }

    pub fn delayMs(self: *FakeClock, ms: u32) void {
        self.delay_calls += 1;
        self.delayed_ms += ms;
        self.now +%= ms;
    }
};

const RecordingAssert = struct {
    reports: u32 = 0,
    last_code: u16 = 0,

    pub fn fail(_: *RecordingAssert, _: []const u8, _: []const u8, _: u32) noreturn {
        @trap();
    }

    pub fn report(self: *RecordingAssert, _: []const u8, _: []const u8, code: u16) void {
        self.reports += 1;
        self.last_code = code;
    }
};
