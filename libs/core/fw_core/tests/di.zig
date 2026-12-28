//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `fw_core`'s pure-Zig comptime and vtable DI seams:
//! `Logger`, `ByteSinkLogger`, `Clock`, `Assert`, `ErrorSink`, and `Services`.

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const di = fw_core.di;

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
    const log = di.Logger.fromType(RecordingLogger, &rec);

    log.info("CORE", "booted");
    try testing.expectEqual(@as(usize, 1), rec.count);
    try testing.expectEqual(di.Level.info, rec.last_level);
    try testing.expectEqualStrings("CORE", rec.tagSlice());
    try testing.expectEqualStrings("booted", rec.msgSlice());

    log.errVal("CRC", "mismatch", 0xFFFF_FFFF);
    try testing.expectEqual(di.Level.err, rec.last_level);
    try testing.expectEqualStrings("mismatch=4294967295", rec.msgSlice());

    log.debugVal("CLK", "drift", std.math.minInt(i32));
    try testing.expectEqual(di.Level.debug, rec.last_level);
    try testing.expectEqualStrings("drift=-2147483648", rec.msgSlice());

    log.warnVal("MEM", "zero", 0);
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
    const log = sink_log.logger();

    log.info("INFRA", "ready");
    try testing.expectEqualStrings("[INFRA] INFO: ready\r\n", cap.slice());

    cap.reset();
    log.errVal("DFU", "code", 42);
    try testing.expectEqualStrings("[DFU] ERROR: code=42\r\n", cap.slice());

    cap.reset();
    log.debugVal("TIME", "skew", -7);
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
    const ptr = assert_if.checkNotNull(*u32, &value, "TEST", "null", 0x504);
    try testing.expectEqual(@as(u32, 99), ptr.*);

    assert_if.report("DRV", "crc", 0x405);
    try testing.expectEqual(@as(u32, 1), rec.reports);
    try testing.expectEqual(@as(u16, 0x405), rec.last_code);

    try testing.expectEqual(noreturn, @typeInfo(@TypeOf(di.Assert.fail)).@"fn".return_type.?);
}

test "ErrorSink.fromLogger forwards non-fatal reports with default substitutes" {
    var rec = RecordingLogger{};
    const log = di.Logger.fromType(RecordingLogger, &rec);
    const sink = di.ErrorSink.fromLogger(&log);

    sink.report("I2C", "nack", 0x407);
    try testing.expectEqualStrings("I2C", rec.tagSlice());
    try testing.expectEqualStrings("nack=1031", rec.msgSlice());

    sink.report("", "", 0x501);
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
    try testing.expectEqual(fw_core.err.ok, fw_core.err.k_ra8_ok);
    try testing.expectEqual(fw_core.err.invalid_arg, fw_core.err.k_ra8_err_invalid_arg);
    try testing.expectEqual(fw_core.err.decomp_entries, fw_core.err.k_ra8_err_decomp_entries);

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
