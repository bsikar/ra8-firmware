//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! State-free core of `fw_modem_at`: the project-local string utilities the C
//! kept in place of `string.h`, the final-result-code table, the line
//! accumulator, the capture appender and the URC slot table. Nothing in here
//! touches module state or the C ABI, so every decision the C carried in a
//! TU-private helper is reachable from a host test with both inputs varied.

const std = @import("std");

/// Compile-time tunables mirrored from `fw_modem_at.h` and the TU-private
/// `fw_modem_at_internal_const_t` in the C.
const max_unsolicited: u8 = 8;
pub const max_prefix_len: u8 = 16;
pub const min_line_buf_bytes: u16 = 16;
pub const default_timeout_ms: u16 = 1000;

/// Mirror of `ra8_modem_line_kind_t` (public in `fw_modem_at_internal.h`).
pub const LineKind = enum(u8) {
    empty = 0,
    echo = 1,
    urc = 2,
    final_ok = 3,
    final_err = 4,
    payload = 5,
};

/// Mirror of the TU-private `fw_modem_at_state_t`.
pub const State = enum(u8) {
    idle = 0,
    await_echo = 1,
    await_resp = 2,
    done = 3,
};

/// Mirror of the TU-private `ra8_modem_line_action_t`.
pub const LineAction = enum(u8) {
    cont = 0,
    done_ok = 1,
    done_err = 2,
};

/// `priv_modem_str_len`: length of a NUL-terminated string, capped at
/// `UINT16_MAX` exactly as the C loop's `(i < UINT16_MAX) && (s[i] != 0)`.
pub fn strLen(s: [*]const u8) u16 {
    var i: u16 = 0;
    while (i < std.math.maxInt(u16) and s[i] != 0) : (i += 1) {}
    return i;
}

/// `priv_modem_starts_with`: 1 iff `hay` begins with `needle`. An empty needle
/// matches everything, which the C relied on.
pub fn startsWith(hay: [*]const u8, needle: [*]const u8) u8 {
    var i: usize = 0;
    while (needle[i] != 0) : (i += 1) {
        if (hay[i] != needle[i]) return 0;
    }
    return 1;
}

/// `priv_modem_str_eq`: byte-for-byte equality including length.
pub fn strEq(a: [*]const u8, b: [*]const u8) u8 {
    var i: usize = 0;
    while (a[i] != 0 and b[i] != 0) : (i += 1) {
        if (a[i] != b[i]) return 0;
    }
    return @intFromBool(a[i] == 0 and b[i] == 0);
}

/// Final result codes, in the C's decision order. `OK` is the only
/// non-error final code; everything else sets `is_error`.
pub fn classifyFinal(line: [*]const u8, is_error: *u8) u8 {
    is_error.* = 0;
    if (strEq(line, "OK") != 0) return 1;
    if (strEq(line, "ERROR") != 0) {
        is_error.* = 1;
        return 1;
    }
    if (startsWith(line, "+CME ERROR") != 0) {
        is_error.* = 1;
        return 1;
    }
    if (startsWith(line, "+CMS ERROR") != 0) {
        is_error.* = 1;
        return 1;
    }
    if (strEq(line, "BUSY") != 0) {
        is_error.* = 1;
        return 1;
    }
    if (strEq(line, "NO CARRIER") != 0) {
        is_error.* = 1;
        return 1;
    }
    return 0;
}

/// `internal_append_ch`: append one byte when the NUL still fits. The C's
/// `(*used + 1U) < out_len` leaves the last byte for the terminator.
fn appendCh(out: [*]u8, out_len: usize, used: *usize, ch: u8) void {
    if (out_len > 1 and used.* < out_len - 1) {
        out[used.*] = ch;
        used.* += 1;
        out[used.*] = 0;
    }
}

/// `priv_modem_capture_line`: append `line` to `capture`, newline-separated
/// from whatever is already there. A NULL buffer or a zero capacity is a
/// no-op, which is the line-469 OR-decision.
pub fn captureLine(line: [*]const u8, capture: ?[*]u8, capture_len: usize, used: ?*usize) void {
    const buf = capture orelse return;
    if (capture_len == 0) return;
    const used_ptr = used orelse return;
    if (used_ptr.* > 0) appendCh(buf, capture_len, used_ptr, '\n');
    var k: usize = 0;
    while (line[k] != 0) : (k += 1) {
        appendCh(buf, capture_len, used_ptr, line[k]);
    }
}

/// `priv_modem_reset_line_should_clear`: the line-227 AND-decision.
pub fn resetLineShouldClear(line_buf: ?*const anyopaque, line_buf_len: u16) u8 {
    return @intFromBool(line_buf != null and line_buf_len > 0);
}

/// `priv_modem_payload_prefix_matches`: the line-573 three-condition AND.
pub fn payloadPrefixMatches(line: [*]const u8, expected_response: ?[*]const u8) u8 {
    const exp = expected_response orelse return 0;
    if (exp[0] == 0) return 0;
    return @intFromBool(startsWith(line, exp) != 0);
}

/// `priv_modem_capture_should_clear`: the line-664 AND-decision.
pub fn captureShouldClear(capture: ?*const anyopaque, capture_len: usize) u8 {
    return @intFromBool(capture != null and capture_len > 0);
}

/// `internal_effective_timeout`: caller value, else configured default, else
/// the compiled-in 1000 ms.
pub fn effectiveTimeout(requested: u16, configured: u16) u16 {
    if (requested != 0) return requested;
    if (configured != 0) return configured;
    return default_timeout_ms;
}

/// `seen_exp` seed from `internal_wait_response`: a caller that asked for no
/// prefix has already "seen" it.
pub fn seenExpSeed(expected_response: ?[*]const u8) u8 {
    const exp = expected_response orelse return 1;
    return @intFromBool(exp[0] == 0);
}

/// Line accumulator over the caller-owned buffer (`internal_accumulate` plus
/// `internal_reset_line`). CR and LF both close a line; a line that would fill
/// the buffer is emitted early and the byte that overflowed is dropped.
pub const Accumulator = struct {
    buf: ?[*]u8 = null,
    cap: u16 = 0,
    len: u16 = 0,

    /// Empty the accumulator and NUL the caller buffer when one is installed.
    pub fn reset(self: *Accumulator) void {
        self.len = 0;
        if (resetLineShouldClear(self.buf, self.cap) != 0) {
            if (self.buf) |buf| buf[0] = 0;
        }
    }

    /// Feed one received byte. Returns the completed NUL-terminated line when
    /// this byte closed one, else null. A missing or zero-capacity buffer holds
    /// nothing and returns null cleanly.
    pub fn push(self: *Accumulator, byte: u8) ?[*]const u8 {
        const buf = self.buf orelse return null;
        if (self.cap == 0) return null;
        if (self.len >= self.cap) self.len = self.cap - 1;
        if (byte == '\r' or byte == '\n') {
            if (self.len == 0) return null;
            buf[self.len] = 0;
            self.len = 0;
            return buf;
        }
        if ((@as(u32, self.len) + 1) >= @as(u32, self.cap)) {
            buf[self.len] = 0;
            self.len = 0;
            return buf;
        }
        buf[self.len] = byte;
        self.len += 1;
        return null;
    }
};

/// Fixed URC dispatch table. Generic over the handler pointer type so the
/// host test can bind a plain Zig function and the ABI layer can bind the C
/// `fw_modem_at_urc_fn_t`.
pub fn UrcTable(comptime Handler: type) type {
    return struct {
        const Self = @This();

        pub const Slot = struct {
            used: u8 = 0,
            prefix: [max_prefix_len]u8 = @splat(0),
            handler: ?Handler = null,
            ctx: ?*anyopaque = null,
        };

        slots: [max_unsolicited]Slot = @splat(.{}),

        /// `internal_clear_urc_table`: drop every registration.
        pub fn clear(self: *Self) void {
            for (&self.slots) |*slot| {
                slot.used = 0;
                slot.handler = null;
                slot.ctx = null;
            }
        }

        /// `internal_urc_replace`: rebind an existing prefix in place.
        pub fn replace(self: *Self, prefix: [*]const u8, handler: Handler, ctx: ?*anyopaque) u8 {
            for (&self.slots) |*slot| {
                if (slot.used == 0) continue;
                if (strEq(&slot.prefix, prefix) != 0) {
                    slot.handler = handler;
                    slot.ctx = ctx;
                    return 1;
                }
            }
            return 0;
        }

        /// `internal_urc_insert`: take the first free slot, registration order
        /// preserved.
        pub fn insert(self: *Self, prefix: [*]const u8, plen: u16, handler: Handler, ctx: ?*anyopaque) u8 {
            if (plen >= max_prefix_len) return 0;
            for (&self.slots) |*slot| {
                if (slot.used != 0) continue;
                var k: u16 = 0;
                while (k < plen) : (k += 1) {
                    slot.prefix[k] = prefix[k];
                }
                slot.prefix[plen] = 0;
                slot.handler = handler;
                slot.ctx = ctx;
                slot.used = 1;
                return 1;
            }
            return 0;
        }

        /// `internal_dispatch_urc`, split: the first used slot whose prefix the
        /// line carries. The caller invokes the handler so this stays pure.
        pub fn match(self: *Self, line: [*]const u8) ?*Slot {
            for (&self.slots) |*slot| {
                if (slot.used == 0) continue;
                if (startsWith(line, &slot.prefix) != 0) return slot;
            }
            return null;
        }

        /// Occupied slot count, for tests and the full-table guard.
        pub fn used(self: *const Self) u8 {
            var n: u8 = 0;
            for (self.slots) |slot| {
                if (slot.used != 0) n += 1;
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

    fn z(comptime s: []const u8) [*]const u8 {
        return @ptrCast(s.ptr);
    }

    test "strLen counts to the first NUL" {
        try std.testing.expectEqual(@as(u16, 0), core.strLen(z("")));
        try std.testing.expectEqual(@as(u16, 2), core.strLen(z("OK")));
        try std.testing.expectEqual(@as(u16, 5), core.strLen(z("+CSQ:")));
    }

    test "strLen handles an embedded NUL as the terminator" {
        const buf = [_]u8{ 'A', 'T', 0, 'X', 0 };
        try std.testing.expectEqual(@as(u16, 2), core.strLen(&buf));
    }

    test "startsWith matches a leading prefix" {
        try std.testing.expectEqual(@as(u8, 1), core.startsWith(z("+CSQ: 20,99"), z("+CSQ:")));
        try std.testing.expectEqual(@as(u8, 0), core.startsWith(z("+CREG: 1"), z("+CSQ:")));
    }

    test "startsWith treats an empty needle as a match" {
        try std.testing.expectEqual(@as(u8, 1), core.startsWith(z("anything"), z("")));
        try std.testing.expectEqual(@as(u8, 1), core.startsWith(z(""), z("")));
    }

    test "startsWith rejects a needle longer than the haystack" {
        try std.testing.expectEqual(@as(u8, 0), core.startsWith(z("+CS"), z("+CSQ:")));
    }

    test "strEq is exact including length" {
        try std.testing.expectEqual(@as(u8, 1), core.strEq(z("OK"), z("OK")));
        try std.testing.expectEqual(@as(u8, 0), core.strEq(z("OK"), z("OKAY")));
        try std.testing.expectEqual(@as(u8, 0), core.strEq(z("OKAY"), z("OK")));
        try std.testing.expectEqual(@as(u8, 0), core.strEq(z("OK"), z("NO")));
        try std.testing.expectEqual(@as(u8, 1), core.strEq(z(""), z("")));
        try std.testing.expectEqual(@as(u8, 0), core.strEq(z(""), z("OK")));
    }

    test "classifyFinal recognises OK as the only non-error final code" {
        var is_err: u8 = 9;
        try std.testing.expectEqual(@as(u8, 1), core.classifyFinal(z("OK"), &is_err));
        try std.testing.expectEqual(@as(u8, 0), is_err);
    }

    test "classifyFinal recognises every error final code" {
        const cases = [_][]const u8{ "ERROR", "BUSY", "NO CARRIER" };
        for (cases) |c| {
            var is_err: u8 = 0;
            const line = try std.testing.allocator.dupeSentinel(u8, c, 0);
            defer std.testing.allocator.free(line);
            try std.testing.expectEqual(@as(u8, 1), core.classifyFinal(line.ptr, &is_err));
            try std.testing.expectEqual(@as(u8, 1), is_err);
        }
    }

    test "classifyFinal treats CME and CMS ERROR as prefixes" {
        var is_err: u8 = 0;
        try std.testing.expectEqual(@as(u8, 1), core.classifyFinal(z("+CME ERROR: 10"), &is_err));
        try std.testing.expectEqual(@as(u8, 1), is_err);
        is_err = 0;
        try std.testing.expectEqual(@as(u8, 1), core.classifyFinal(z("+CMS ERROR: 321"), &is_err));
        try std.testing.expectEqual(@as(u8, 1), is_err);
    }

    test "classifyFinal rejects payload lines and clears is_error first" {
        var is_err: u8 = 1;
        try std.testing.expectEqual(@as(u8, 0), core.classifyFinal(z("+CSQ: 20,99"), &is_err));
        try std.testing.expectEqual(@as(u8, 0), is_err);
    }

    test "classifyFinal does not match a longer line with an OK prefix" {
        var is_err: u8 = 0;
        try std.testing.expectEqual(@as(u8, 0), core.classifyFinal(z("OKAY"), &is_err));
    }

    test "appendCh keeps room for the terminator" {
        var buf: [4]u8 = @splat(0);
        var used: usize = 0;
        appendCh(&buf, buf.len, &used, 'a');
        appendCh(&buf, buf.len, &used, 'b');
        appendCh(&buf, buf.len, &used, 'c');
        appendCh(&buf, buf.len, &used, 'd');
        try std.testing.expectEqual(@as(usize, 3), used);
        try std.testing.expectEqualStrings("abc", buf[0..3]);
        try std.testing.expectEqual(@as(u8, 0), buf[3]);
    }

    test "appendCh writes nothing into a one-byte buffer" {
        var buf = [_]u8{0xAA};
        var used: usize = 0;
        appendCh(&buf, buf.len, &used, 'z');
        try std.testing.expectEqual(@as(usize, 0), used);
        try std.testing.expectEqual(@as(u8, 0xAA), buf[0]);
    }

    test "captureLine newline-separates successive lines" {
        var buf: [32]u8 = @splat(0);
        var used: usize = 0;
        core.captureLine(z("+CSQ: 20,99"), &buf, buf.len, &used);
        core.captureLine(z("second"), &buf, buf.len, &used);
        try std.testing.expectEqualStrings("+CSQ: 20,99\nsecond", buf[0..used]);
        try std.testing.expectEqual(@as(u8, 0), buf[used]);
    }

    test "captureLine truncates silently and stays NUL terminated" {
        var buf: [6]u8 = @splat(0);
        var used: usize = 0;
        core.captureLine(z("0123456789"), &buf, buf.len, &used);
        try std.testing.expectEqual(@as(usize, 5), used);
        try std.testing.expectEqualStrings("01234", buf[0..5]);
        try std.testing.expectEqual(@as(u8, 0), buf[5]);
    }

    test "captureLine is a no-op for a NULL buffer or a zero capacity" {
        var used: usize = 0;
        core.captureLine(z("x"), null, 8, &used);
        try std.testing.expectEqual(@as(usize, 0), used);
        var buf: [2]u8 = @splat(0xAA);
        core.captureLine(z("x"), &buf, 0, &used);
        try std.testing.expectEqual(@as(usize, 0), used);
        try std.testing.expectEqual(@as(u8, 0xAA), buf[0]);
    }

    test "resetLineShouldClear covers all four input combinations" {
        var byte: u8 = 0;
        try std.testing.expectEqual(@as(u8, 1), core.resetLineShouldClear(&byte, 16));
        try std.testing.expectEqual(@as(u8, 0), core.resetLineShouldClear(&byte, 0));
        try std.testing.expectEqual(@as(u8, 0), core.resetLineShouldClear(null, 16));
        try std.testing.expectEqual(@as(u8, 0), core.resetLineShouldClear(null, 0));
    }

    test "payloadPrefixMatches covers all four short-circuit vectors" {
        try std.testing.expectEqual(@as(u8, 1), core.payloadPrefixMatches(z("+CSQ: 20"), z("+CSQ:")));
        try std.testing.expectEqual(@as(u8, 0), core.payloadPrefixMatches(z("+CSQ: 20"), z("+CREG:")));
        try std.testing.expectEqual(@as(u8, 0), core.payloadPrefixMatches(z("+CSQ: 20"), z("")));
        try std.testing.expectEqual(@as(u8, 0), core.payloadPrefixMatches(z("+CSQ: 20"), null));
    }

    test "captureShouldClear covers all four input combinations" {
        var byte: u8 = 0;
        try std.testing.expectEqual(@as(u8, 1), core.captureShouldClear(&byte, 4));
        try std.testing.expectEqual(@as(u8, 0), core.captureShouldClear(&byte, 0));
        try std.testing.expectEqual(@as(u8, 0), core.captureShouldClear(null, 4));
        try std.testing.expectEqual(@as(u8, 0), core.captureShouldClear(null, 0));
    }

    test "effectiveTimeout prefers the request, then the config, then the default" {
        try std.testing.expectEqual(@as(u16, 250), core.effectiveTimeout(250, 2000));
        try std.testing.expectEqual(@as(u16, 2000), core.effectiveTimeout(0, 2000));
        try std.testing.expectEqual(core.default_timeout_ms, core.effectiveTimeout(0, 0));
    }

    test "seenExpSeed starts satisfied when no prefix was asked for" {
        try std.testing.expectEqual(@as(u8, 1), core.seenExpSeed(null));
        try std.testing.expectEqual(@as(u8, 1), core.seenExpSeed(z("")));
        try std.testing.expectEqual(@as(u8, 0), core.seenExpSeed(z("+CSQ:")));
    }

    test "accumulator emits a line on CR and on LF" {
        var buf: [32]u8 = @splat(0);
        var acc = core.Accumulator{ .buf = &buf, .cap = buf.len };
        try std.testing.expect(acc.push('O') == null);
        try std.testing.expect(acc.push('K') == null);
        const line = acc.push('\r') orelse return error.NoLine;
        try std.testing.expectEqualStrings("OK", std.mem.sliceTo(@as([*:0]const u8, @ptrCast(line)), 0));
        try std.testing.expectEqual(@as(u16, 0), acc.len);
        try std.testing.expect(acc.push('A') == null);
        const second = acc.push('\n') orelse return error.NoLine;
        try std.testing.expectEqualStrings("A", std.mem.sliceTo(@as([*:0]const u8, @ptrCast(second)), 0));
    }

    test "accumulator swallows a bare CRLF pair without emitting an empty line" {
        var buf: [16]u8 = @splat(0);
        var acc = core.Accumulator{ .buf = &buf, .cap = buf.len };
        try std.testing.expect(acc.push('\r') == null);
        try std.testing.expect(acc.push('\n') == null);
    }

    test "accumulator emits early on overflow and drops the overflowing byte" {
        var buf: [4]u8 = @splat(0);
        var acc = core.Accumulator{ .buf = &buf, .cap = buf.len };
        try std.testing.expect(acc.push('a') == null);
        try std.testing.expect(acc.push('b') == null);
        try std.testing.expect(acc.push('c') == null);
        const line = acc.push('d') orelse return error.NoLine;
        try std.testing.expectEqualStrings("abc", std.mem.sliceTo(@as([*:0]const u8, @ptrCast(line)), 0));
        try std.testing.expectEqual(@as(u16, 0), acc.len);
    }

    test "accumulator reset empties the buffer and holds nothing without one" {
        var buf = [_]u8{ 'x', 'y', 0 };
        var acc = core.Accumulator{ .buf = &buf, .cap = buf.len, .len = 2 };
        acc.reset();
        try std.testing.expectEqual(@as(u16, 0), acc.len);
        try std.testing.expectEqual(@as(u8, 0), buf[0]);

        var empty = core.Accumulator{};
        empty.reset();
        try std.testing.expect(empty.push('a') == null);
    }

    const TestFn = *const fn (line: [*:0]const u8, ctx: ?*anyopaque) callconv(.c) void;
    const TestTable = core.UrcTable(TestFn);

    var seen_calls: u32 = 0;
    fn handlerA(line: [*:0]const u8, ctx: ?*anyopaque) callconv(.c) void {
        _ = line;
        _ = ctx;
        seen_calls += 1;
    }
    fn handlerB(line: [*:0]const u8, ctx: ?*anyopaque) callconv(.c) void {
        _ = line;
        _ = ctx;
        seen_calls += 100;
    }

    test "table insert takes the first free slot and match finds by prefix" {
        var table = TestTable{};
        try std.testing.expectEqual(@as(u8, 1), table.insert(z("+CMTI:"), 6, handlerA, null));
        try std.testing.expectEqual(@as(u8, 1), table.insert(z("+CREG:"), 6, handlerB, null));
        try std.testing.expectEqual(@as(u8, 2), table.used());
        const slot = table.match(z("+CREG: 1,\"1A2B\"")) orelse return error.NoMatch;
        try std.testing.expectEqual(@as(?TestFn, handlerB), slot.handler);
        try std.testing.expect(table.match(z("+CSQ: 20,99")) == null);
    }

    test "table replace rebinds an existing prefix without consuming a slot" {
        var table = TestTable{};
        _ = table.insert(z("+CMTI:"), 6, handlerA, null);
        try std.testing.expectEqual(@as(u8, 1), table.replace(z("+CMTI:"), handlerB, null));
        try std.testing.expectEqual(@as(u8, 1), table.used());
        const slot = table.match(z("+CMTI: \"SM\",3")) orelse return error.NoMatch;
        try std.testing.expectEqual(@as(?TestFn, handlerB), slot.handler);
        try std.testing.expectEqual(@as(u8, 0), table.replace(z("+CREG:"), handlerA, null));
    }

    test "table fills at eight slots and clear empties it" {
        var table = TestTable{};
        var i: u8 = 0;
        while (i < max_unsolicited) : (i += 1) {
            const prefix = [_]u8{ '+', 'A' + i, ':', 0 };
            try std.testing.expectEqual(@as(u8, 1), table.insert(&prefix, 3, handlerA, null));
        }
        try std.testing.expectEqual(max_unsolicited, table.used());
        try std.testing.expectEqual(@as(u8, 0), table.insert(z("+ZZ:"), 4, handlerA, null));
        table.clear();
        try std.testing.expectEqual(@as(u8, 0), table.used());
        try std.testing.expect(table.match(z("+A:")) == null);
    }

    test "table match keeps registration order when two prefixes both fit" {
        var table = TestTable{};
        _ = table.insert(z("+C"), 2, handlerA, null);
        _ = table.insert(z("+CREG:"), 6, handlerB, null);
        const slot = table.match(z("+CREG: 1")) orelse return error.NoMatch;
        try std.testing.expectEqual(@as(?TestFn, handlerA), slot.handler);
    }

    test "accumulator cap=0 and oversized URC prefix fail safely" {
        var buf = [_]u8{0x5A};
        var acc = core.Accumulator{ .buf = &buf, .cap = 0 };
        try std.testing.expect(acc.push('A') == null);
        try std.testing.expectEqual(@as(u8, 0x5A), buf[0]);

        var table = TestTable{};
        try std.testing.expectEqual(@as(u8, 0), table.insert(z("0123456789ABCDEF"), core.max_prefix_len, handlerA, null));
        try std.testing.expectEqual(@as(u8, 0), table.used());
    }
};
