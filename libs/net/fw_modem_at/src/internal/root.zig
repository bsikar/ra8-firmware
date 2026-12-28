//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! State-free core of `fw_modem_at`: string helpers, the final-result-code
//! table, the line accumulator, the capture appender, and the URC slot table.
//! All internal helpers operate on Zig slices rather than raw pointers.

const std = @import("std");

const max_unsolicited: u8 = 8;
pub const max_prefix_len: u8 = 16;
pub const min_line_buf_bytes: u16 = 16;
pub const default_timeout_ms: u16 = 1000;

/// Mirror of `ra8_modem_line_kind_t`.
pub const LineKind = enum(u8) {
    empty = 0,
    echo = 1,
    urc = 2,
    final_ok = 3,
    final_err = 4,
    payload = 5,
};

/// Mirror of `fw_modem_at_state_t`.
pub const State = enum(u8) {
    idle = 0,
    await_echo = 1,
    await_resp = 2,
    done = 3,
};

/// Mirror of `ra8_modem_line_action_t`.
pub const LineAction = enum(u8) {
    cont = 0,
    done_ok = 1,
    done_err = 2,
};

/// Final result code classification.
pub const FinalKind = enum {
    none,
    ok,
    err,
};

/// Length of a string slice capped at `UINT16_MAX`.
pub fn strLen(s: []const u8) u16 {
    return @intCast(@min(s.len, std.math.maxInt(u16)));
}

/// True iff `hay` begins with `needle`. An empty needle matches everything.
pub fn startsWith(hay: []const u8, needle: []const u8) bool {
    return std.mem.startsWith(u8, hay, needle);
}

/// Byte-for-byte equality including length.
pub fn strEq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// Final result codes, in decision order. `OK` is the only non-error final code.
pub fn classifyFinal(line: []const u8) FinalKind {
    if (strEq(line, "OK")) return .ok;
    if (strEq(line, "ERROR")) return .err;
    if (startsWith(line, "+CME ERROR")) return .err;
    if (startsWith(line, "+CMS ERROR")) return .err;
    if (strEq(line, "BUSY")) return .err;
    if (strEq(line, "NO CARRIER")) return .err;
    return .none;
}

/// Append one byte when the NUL terminator still fits.
fn appendCh(out: []u8, used: *usize, ch: u8) void {
    if (out.len > 1 and used.* < out.len - 1) {
        out[used.*] = ch;
        used.* += 1;
        out[used.*] = 0;
    }
}

/// Append `line` to `capture`, newline-separated from whatever is already there.
pub fn captureLine(line: []const u8, capture: ?[]u8, used: ?*usize) void {
    const buf = capture orelse return;
    if (buf.len == 0) return;
    const used_ptr = used orelse return;
    if (used_ptr.* > 0) appendCh(buf, used_ptr, '\n');
    for (line) |ch| {
        appendCh(buf, used_ptr, ch);
    }
}

/// True iff the line buffer pointer is non-null and has non-zero capacity.
pub fn resetLineShouldClear(line_buf: ?*const anyopaque, line_buf_len: u16) bool {
    return line_buf != null and line_buf_len > 0;
}

/// True iff `expected_response` is non-empty and prefixes `line`.
pub fn payloadPrefixMatches(line: []const u8, expected_response: ?[]const u8) bool {
    const exp = expected_response orelse return false;
    if (exp.len == 0) return false;
    return startsWith(line, exp);
}

/// True iff the capture buffer pointer is non-null and has non-zero capacity.
pub fn captureShouldClear(capture: ?*const anyopaque, capture_len: usize) bool {
    return capture != null and capture_len > 0;
}

/// Caller value, else configured default, else the compiled-in 1000 ms.
pub fn effectiveTimeout(requested: u16, configured: u16) u16 {
    if (requested != 0) return requested;
    if (configured != 0) return configured;
    return default_timeout_ms;
}

/// A caller that asked for no prefix has already "seen" it.
pub fn seenExpSeed(expected_response: ?[]const u8) bool {
    const exp = expected_response orelse return true;
    return exp.len == 0;
}

/// Line accumulator over the caller-owned buffer. CR and LF both close a line;
/// a line that would fill the buffer is emitted early and the overflowing byte
/// is dropped.
pub const Accumulator = struct {
    buf: ?[]u8 = null,
    len: u16 = 0,

    /// Empty the accumulator and NUL the caller buffer when one is installed.
    pub fn reset(self: *Accumulator) void {
        self.len = 0;
        if (self.buf) |buf| {
            if (buf.len > 0) buf[0] = 0;
        }
    }

    /// Feed one received byte. Returns the completed NUL-terminated line slice
    /// when this byte closed one, else null.
    pub fn push(self: *Accumulator, byte: u8) ?[:0]const u8 {
        const buf = self.buf orelse return null;
        if (buf.len == 0) return null;
        const cap: u16 = @intCast(@min(buf.len, std.math.maxInt(u16)));
        if (self.len >= cap) self.len = cap - 1;
        if (byte == '\r' or byte == '\n') {
            if (self.len == 0) return null;
            const n = self.len;
            buf[n] = 0;
            self.len = 0;
            return buf[0..n :0];
        }
        if ((@as(u32, self.len) + 1) >= @as(u32, cap)) {
            const n = self.len;
            buf[n] = 0;
            self.len = 0;
            return buf[0..n :0];
        }
        buf[self.len] = byte;
        self.len += 1;
        return null;
    }
};

/// Fixed URC dispatch table, generic over the handler pointer type.
pub fn UrcTable(comptime Handler: type) type {
    return struct {
        const Self = @This();

        pub const Slot = struct {
            used: bool = false,
            prefix: [max_prefix_len]u8 = @splat(0),
            prefix_len: u8 = 0,
            handler: ?Handler = null,
            ctx: ?*anyopaque = null,

            pub fn prefixSlice(self: *const Slot) []const u8 {
                return self.prefix[0..self.prefix_len];
            }
        };

        slots: [max_unsolicited]Slot = @splat(.{}),

        /// Drop every registration.
        pub fn clear(self: *Self) void {
            for (&self.slots) |*slot| {
                slot.used = false;
                slot.prefix_len = 0;
                slot.handler = null;
                slot.ctx = null;
            }
        }

        /// Rebind an existing prefix in place.
        pub fn replace(self: *Self, prefix: []const u8, handler: Handler, ctx: ?*anyopaque) bool {
            for (&self.slots) |*slot| {
                if (!slot.used) continue;
                if (strEq(slot.prefixSlice(), prefix)) {
                    slot.handler = handler;
                    slot.ctx = ctx;
                    return true;
                }
            }
            return false;
        }

        /// Take the first free slot, registration order preserved.
        pub fn insert(self: *Self, prefix: []const u8, handler: Handler, ctx: ?*anyopaque) bool {
            if (prefix.len >= max_prefix_len) return false;
            for (&self.slots) |*slot| {
                if (slot.used) continue;
                @memcpy(slot.prefix[0..prefix.len], prefix);
                slot.prefix[prefix.len] = 0;
                slot.prefix_len = @intCast(prefix.len);
                slot.handler = handler;
                slot.ctx = ctx;
                slot.used = true;
                return true;
            }
            return false;
        }

        /// Return the first used slot whose prefix `line` carries.
        pub fn match(self: *Self, line: []const u8) ?*Slot {
            for (&self.slots) |*slot| {
                if (!slot.used) continue;
                if (startsWith(line, slot.prefixSlice())) return slot;
            }
            return null;
        }

        /// Occupied slot count.
        pub fn used(self: *const Self) u8 {
            var n: u8 = 0;
            for (self.slots) |slot| {
                if (slot.used) n += 1;
            }
            return n;
        }
    };
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const core = @import("root.zig");

    test "strLen counts bytes capped at u16 max" {
        try std.testing.expectEqual(@as(u16, 0), core.strLen(""));
        try std.testing.expectEqual(@as(u16, 2), core.strLen("OK"));
        try std.testing.expectEqual(@as(u16, 5), core.strLen("+CSQ:"));
    }

    test "startsWith matches a leading prefix" {
        try std.testing.expect(core.startsWith("+CSQ: 20,99", "+CSQ:"));
        try std.testing.expect(!core.startsWith("+CREG: 1", "+CSQ:"));
    }

    test "startsWith treats an empty needle as a match" {
        try std.testing.expect(core.startsWith("anything", ""));
        try std.testing.expect(core.startsWith("", ""));
    }

    test "startsWith rejects a needle longer than the haystack" {
        try std.testing.expect(!core.startsWith("+CS", "+CSQ:"));
    }

    test "strEq is exact including length" {
        try std.testing.expect(core.strEq("OK", "OK"));
        try std.testing.expect(!core.strEq("OK", "OKAY"));
        try std.testing.expect(!core.strEq("OKAY", "OK"));
        try std.testing.expect(!core.strEq("OK", "NO"));
        try std.testing.expect(core.strEq("", ""));
        try std.testing.expect(!core.strEq("", "OK"));
    }

    test "classifyFinal recognises OK as the only non-error final code" {
        try std.testing.expectEqual(core.FinalKind.ok, core.classifyFinal("OK"));
    }

    test "classifyFinal recognises every error final code" {
        const cases = [_][]const u8{ "ERROR", "BUSY", "NO CARRIER" };
        for (cases) |c| {
            try std.testing.expectEqual(core.FinalKind.err, core.classifyFinal(c));
        }
    }

    test "classifyFinal treats CME and CMS ERROR as prefixes" {
        try std.testing.expectEqual(core.FinalKind.err, core.classifyFinal("+CME ERROR: 10"));
        try std.testing.expectEqual(core.FinalKind.err, core.classifyFinal("+CMS ERROR: 321"));
    }

    test "classifyFinal rejects payload lines" {
        try std.testing.expectEqual(core.FinalKind.none, core.classifyFinal("+CSQ: 20,99"));
    }

    test "classifyFinal does not match a longer line with an OK prefix" {
        try std.testing.expectEqual(core.FinalKind.none, core.classifyFinal("OKAY"));
    }

    test "appendCh keeps room for the terminator" {
        var buf: [4]u8 = @splat(0);
        var used: usize = 0;
        appendCh(&buf, &used, 'a');
        appendCh(&buf, &used, 'b');
        appendCh(&buf, &used, 'c');
        appendCh(&buf, &used, 'd');
        try std.testing.expectEqual(@as(usize, 3), used);
        try std.testing.expectEqualStrings("abc", buf[0..3]);
        try std.testing.expectEqual(@as(u8, 0), buf[3]);
    }

    test "appendCh writes nothing into a one-byte buffer" {
        var buf = [_]u8{0xAA};
        var used: usize = 0;
        appendCh(&buf, &used, 'z');
        try std.testing.expectEqual(@as(usize, 0), used);
        try std.testing.expectEqual(@as(u8, 0xAA), buf[0]);
    }

    test "captureLine newline-separates successive lines" {
        var buf: [32]u8 = @splat(0);
        var used: usize = 0;
        core.captureLine("+CSQ: 20,99", &buf, &used);
        core.captureLine("second", &buf, &used);
        try std.testing.expectEqualStrings("+CSQ: 20,99\nsecond", buf[0..used]);
        try std.testing.expectEqual(@as(u8, 0), buf[used]);
    }

    test "captureLine truncates silently and stays NUL terminated" {
        var buf: [6]u8 = @splat(0);
        var used: usize = 0;
        core.captureLine("0123456789", &buf, &used);
        try std.testing.expectEqual(@as(usize, 5), used);
        try std.testing.expectEqualStrings("01234", buf[0..5]);
        try std.testing.expectEqual(@as(u8, 0), buf[5]);
    }

    test "captureLine is a no-op for a null buffer or a zero capacity" {
        var used: usize = 0;
        core.captureLine("x", null, &used);
        try std.testing.expectEqual(@as(usize, 0), used);
        var buf: [2]u8 = @splat(0xAA);
        core.captureLine("x", buf[0..0], &used);
        try std.testing.expectEqual(@as(usize, 0), used);
        try std.testing.expectEqual(@as(u8, 0xAA), buf[0]);
    }

    test "resetLineShouldClear covers all four input combinations" {
        var byte: u8 = 0;
        try std.testing.expect(core.resetLineShouldClear(&byte, 16));
        try std.testing.expect(!core.resetLineShouldClear(&byte, 0));
        try std.testing.expect(!core.resetLineShouldClear(null, 16));
        try std.testing.expect(!core.resetLineShouldClear(null, 0));
    }

    test "payloadPrefixMatches covers all four short-circuit vectors" {
        try std.testing.expect(core.payloadPrefixMatches("+CSQ: 20", "+CSQ:"));
        try std.testing.expect(!core.payloadPrefixMatches("+CSQ: 20", "+CREG:"));
        try std.testing.expect(!core.payloadPrefixMatches("+CSQ: 20", ""));
        try std.testing.expect(!core.payloadPrefixMatches("+CSQ: 20", null));
    }

    test "captureShouldClear covers all four input combinations" {
        var byte: u8 = 0;
        try std.testing.expect(core.captureShouldClear(&byte, 4));
        try std.testing.expect(!core.captureShouldClear(&byte, 0));
        try std.testing.expect(!core.captureShouldClear(null, 4));
        try std.testing.expect(!core.captureShouldClear(null, 0));
    }

    test "effectiveTimeout prefers the request, then the config, then the default" {
        try std.testing.expectEqual(@as(u16, 250), core.effectiveTimeout(250, 2000));
        try std.testing.expectEqual(@as(u16, 2000), core.effectiveTimeout(0, 2000));
        try std.testing.expectEqual(core.default_timeout_ms, core.effectiveTimeout(0, 0));
    }

    test "seenExpSeed starts satisfied when no prefix was asked for" {
        try std.testing.expect(core.seenExpSeed(null));
        try std.testing.expect(core.seenExpSeed(""));
        try std.testing.expect(!core.seenExpSeed("+CSQ:"));
    }

    test "accumulator emits a line on CR and on LF" {
        var buf: [32]u8 = @splat(0);
        var acc = core.Accumulator{ .buf = &buf };
        try std.testing.expect(acc.push('O') == null);
        try std.testing.expect(acc.push('K') == null);
        const line = acc.push('\r') orelse return error.NoLine;
        try std.testing.expectEqualStrings("OK", line);
        try std.testing.expectEqual(@as(u16, 0), acc.len);
        try std.testing.expect(acc.push('A') == null);
        const second = acc.push('\n') orelse return error.NoLine;
        try std.testing.expectEqualStrings("A", second);
    }

    test "accumulator swallows a bare CRLF pair without emitting an empty line" {
        var buf: [16]u8 = @splat(0);
        var acc = core.Accumulator{ .buf = &buf };
        try std.testing.expect(acc.push('\r') == null);
        try std.testing.expect(acc.push('\n') == null);
    }

    test "accumulator emits early on overflow and drops the overflowing byte" {
        var buf: [4]u8 = @splat(0);
        var acc = core.Accumulator{ .buf = &buf };
        try std.testing.expect(acc.push('a') == null);
        try std.testing.expect(acc.push('b') == null);
        try std.testing.expect(acc.push('c') == null);
        const line = acc.push('d') orelse return error.NoLine;
        try std.testing.expectEqualStrings("abc", line);
        try std.testing.expectEqual(@as(u16, 0), acc.len);
    }

    test "accumulator reset empties the buffer and holds nothing without one" {
        var buf = [_]u8{ 'x', 'y', 0 };
        var acc = core.Accumulator{ .buf = &buf, .len = 2 };
        acc.reset();
        try std.testing.expectEqual(@as(u16, 0), acc.len);
        try std.testing.expectEqual(@as(u8, 0), buf[0]);

        var empty = core.Accumulator{};
        empty.reset();
        try std.testing.expect(empty.push('a') == null);
    }

    const TestFn = *const fn (line: []const u8, ctx: ?*anyopaque) void;
    const TestTable = core.UrcTable(TestFn);

    var seen_calls: u32 = 0;
    fn handlerA(line: []const u8, ctx: ?*anyopaque) void {
        _ = line;
        _ = ctx;
        seen_calls += 1;
    }
    fn handlerB(line: []const u8, ctx: ?*anyopaque) void {
        _ = line;
        _ = ctx;
        seen_calls += 100;
    }

    test "table insert takes the first free slot and match finds by prefix" {
        var table = TestTable{};
        try std.testing.expect(table.insert("+CMTI:", handlerA, null));
        try std.testing.expect(table.insert("+CREG:", handlerB, null));
        try std.testing.expectEqual(@as(u8, 2), table.used());
        const slot = table.match("+CREG: 1,\"1A2B\"") orelse return error.NoMatch;
        try std.testing.expectEqual(@as(?TestFn, handlerB), slot.handler);
        try std.testing.expect(table.match("+CSQ: 20,99") == null);
    }

    test "table replace rebinds an existing prefix without consuming a slot" {
        var table = TestTable{};
        _ = table.insert("+CMTI:", handlerA, null);
        try std.testing.expect(table.replace("+CMTI:", handlerB, null));
        try std.testing.expectEqual(@as(u8, 1), table.used());
        const slot = table.match("+CMTI: \"SM\",3") orelse return error.NoMatch;
        try std.testing.expectEqual(@as(?TestFn, handlerB), slot.handler);
        try std.testing.expect(!table.replace("+CREG:", handlerA, null));
    }

    test "table fills at eight slots and clear empties it" {
        var table = TestTable{};
        var i: u8 = 0;
        while (i < max_unsolicited) : (i += 1) {
            const prefix = [_]u8{ '+', 'A' + i, ':' };
            try std.testing.expect(table.insert(&prefix, handlerA, null));
        }
        try std.testing.expectEqual(max_unsolicited, table.used());
        try std.testing.expect(!table.insert("+ZZ:", handlerA, null));
        table.clear();
        try std.testing.expectEqual(@as(u8, 0), table.used());
        try std.testing.expect(table.match("+A:") == null);
    }

    test "table match keeps registration order when two prefixes both fit" {
        var table = TestTable{};
        _ = table.insert("+C", handlerA, null);
        _ = table.insert("+CREG:", handlerB, null);
        const slot = table.match("+CREG: 1") orelse return error.NoMatch;
        try std.testing.expectEqual(@as(?TestFn, handlerA), slot.handler);
    }

    test "accumulator cap=0 and oversized URC prefix fail safely" {
        var buf = [_]u8{0x5A};
        var acc = core.Accumulator{ .buf = buf[0..0] };
        try std.testing.expect(acc.push('A') == null);
        try std.testing.expectEqual(@as(u8, 0x5A), buf[0]);

        var table = TestTable{};
        try std.testing.expect(!table.insert("0123456789ABCDEF", handlerA, null));
        try std.testing.expectEqual(@as(u8, 0), table.used());
    }
};
