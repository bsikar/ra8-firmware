//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the two public entry points that drive the pump:
//! `fw_c6link_poll` and `fw_c6link_await_ready`, as `fw_c6link`
//! declares them. The pump itself is `pumpAbi` and the identity
//! request is `fw_c6link_fw_version`; both are reached through the C ABI.

const std = @import("std");
const caps = @import("internal/caps.zig");
const frame = @import("internal/frame.zig");
const rx_route = @import("internal/rx_route.zig");
const Err = @import("abi_err.zig");
const fw_mod = @import("fw_c6link_fw.zig");
const pump_mod = @import("fw_c6link_pump.zig");
const header = @import("c6link_c.zig");

/// The public `fw_c6link` type view of the handle and its results.
const c = header.c;

comptime {
    if (Err.invalid_arg != c.invalid_arg) @compileError("k_ra8_err_invalid_arg drifted");
    if (Err.busy != c.busy) @compileError("k_ra8_err_busy drifted");
    if (Err.hw_timeout != c.hw_timeout) @compileError("k_ra8_err_hw_timeout drifted");
    if (frame.Frame.bytes != c.ra8_c6link_frame_bytes) @compileError("frame size drifted");
}

/// The announcement goes out on `ESP_PRIV_IF`.
const announce_if: u8 = rx_route.If.privileged;

/// The first reason `link` cannot be pumped, or `ok`.
fn pumpable(link: *const c.Link, max_transactions: u16) u16 {
    if (!link.open) return Err.not_initialized;
    if (max_transactions == 0) return Err.invalid_arg;
    return Err.ok;
}

/// `fw_c6link_poll`: run up to `max_transactions` and report the counters.
pub fn fw_c6link_poll(link: ?*c.Link, max_transactions: u16, stats: ?*c.Stats) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const bad = pumpable(handle, max_transactions);
    if (bad != Err.ok) return bad;

    var local: c.Stats = .{};
    const err = pump_mod.runPump(handle, max_transactions, &local);
    if (stats) |out| out.* = local;
    return err;
}

/// Stage the capabilities frame and pump it, retrying only while the pump
/// clocked nothing at all (`hw_timeout`): a busy co-processor never saw the
/// frame, so a retry restates nothing. Any other verdict ends the loop.
fn announce(link: *c.Link, max_transactions: u16) u16 {
    var verdict: u16 = Err.hw_timeout;
    var attempt: u16 = 0;
    while (attempt < c.ra8_c6link_ready_attempts) : (attempt += 1) {
        const payload = link.tx[c.ra8_c6link_header_bytes..];
        const len = caps.write(payload) orelse return Err.invalid_size;
        link.tx_len = len;
        link.tx_if = announce_if;

        var local: c.Stats = .{};
        verdict = pump_mod.runPump(link, max_transactions, &local);
        link.tx_len = 0;
        if (verdict != Err.hw_timeout) break;
    }
    return verdict;
}

/// `fw_c6link_await_ready`: introduce this host, then ask who the peer is.
///
/// Readiness is the answer to the identity request, not the boot event,
/// which fires only when the co-processor (not this host) boots.
pub fn fw_c6link_await_ready(
    link: ?*c.Link,
    max_transactions: u16,
    out: ?*c.FwVersion,
) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    const bad = pumpable(handle, max_transactions);
    if (bad != Err.ok) return bad;
    if (handle.tx_len != 0) return Err.busy;

    const announced = announce(handle, max_transactions);
    if (announced != Err.ok) return announced;
    return fw_mod.fwVersion(handle, dst);
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const ready = abi_self;
    const test_pump_mod = @import("fw_c6link_pump.zig");
    const test_fw_mod = @import("fw_c6link_fw.zig");

    const Code = struct {
        pub const ok: u16 = 0;
        pub const invalid_arg: u16 = 0x103;
        pub const busy: u16 = 0x109;
        pub const not_initialized: u16 = 0x10F;
        pub const hw_timeout: u16 = 0x203;
        pub const spi_error: u16 = 0x402;
        pub const null_ptr: u16 = 0x504;
    };

    const Script = struct {
        verdicts: [4]u16 = .{ Code.ok, Code.ok, Code.ok, Code.ok },
        pumps: usize = 0,
        budget: u16 = 0,
        staged_len: u16 = 0,
        staged_if: u8 = 0,
        fw_calls: usize = 0,
        fw_verdict: u16 = Code.ok,
    };

    var script: Script = .{};

    fn pumpHook(handle: *c.Link, max_transactions: u16, stats: *c.Stats) u16 {
        script.staged_len = handle.tx_len;
        script.staged_if = handle.tx_if;
        script.budget = max_transactions;
        stats.transfers = 3;
        const verdict = script.verdicts[@min(script.pumps, script.verdicts.len - 1)];
        script.pumps += 1;
        return verdict;
    }

    fn fwVersionHook(_: *c.Link, out: *c.FwVersion) c.Ra8Err {
        script.fw_calls += 1;
        out.* = .{};
        return @intCast(script.fw_verdict);
    }

    fn code(err: c.Ra8Err) u16 {
        return @intCast(err);
    }

    fn openLink() c.Link {
        test_pump_mod.test_hook = pumpHook;
        test_fw_mod.test_hook = fwVersionHook;
        var link: c.Link = .{};
        link.open = true;
        return link;
    }

    test "poll pumps with local counters and copies them out" {
        script = .{};
        var link = openLink();
        var stats: c.Stats = .{};
        try std.testing.expectEqual(Code.ok, code(ready.fw_c6link_poll(&link, 7, &stats)));
        try std.testing.expectEqual(@as(u16, 7), script.budget);
        try std.testing.expectEqual(@as(u16, 3), stats.transfers);
        try std.testing.expectEqual(Code.ok, code(ready.fw_c6link_poll(&link, 1, null)));
        script.verdicts[2] = Code.spi_error;
        try std.testing.expectEqual(Code.spi_error, code(ready.fw_c6link_poll(&link, 1, null)));
    }

    test "poll refuses a null or closed handle and a zero budget" {
        script = .{};
        var link = openLink();
        try std.testing.expectEqual(Code.null_ptr, code(ready.fw_c6link_poll(null, 1, null)));
        try std.testing.expectEqual(Code.invalid_arg, code(ready.fw_c6link_poll(&link, 0, null)));
        link.open = false;
        try std.testing.expectEqual(Code.not_initialized, code(ready.fw_c6link_poll(&link, 1, null)));
        try std.testing.expectEqual(@as(usize, 0), script.pumps);
    }

    test "await_ready announces on the privileged interface, then asks for the version" {
        script = .{};
        var link = openLink();
        var version: c.FwVersion = undefined;
        try std.testing.expectEqual(Code.ok, code(ready.fw_c6link_await_ready(&link, 5, &version)));
        try std.testing.expectEqual(@as(usize, 1), script.pumps);
        try std.testing.expectEqual(@as(u16, 17), script.staged_len);
        try std.testing.expectEqual(@as(u8, 5), script.staged_if);
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
        try std.testing.expectEqual(@as(usize, 1), script.fw_calls);
    }

    test "await_ready retries a quiet co-processor and gives up after the attempts" {
        script = .{ .verdicts = .{ Code.hw_timeout, Code.ok, Code.ok, Code.ok } };
        var link = openLink();
        var version: c.FwVersion = undefined;
        try std.testing.expectEqual(Code.ok, code(ready.fw_c6link_await_ready(&link, 5, &version)));
        try std.testing.expectEqual(@as(usize, 2), script.pumps);

        script = .{ .verdicts = .{ Code.hw_timeout, Code.hw_timeout, Code.hw_timeout, Code.hw_timeout } };
        try std.testing.expectEqual(Code.hw_timeout, code(ready.fw_c6link_await_ready(&link, 5, &version)));
        try std.testing.expectEqual(@as(usize, c.ra8_c6link_ready_attempts), script.pumps);
        try std.testing.expectEqual(@as(usize, 0), script.fw_calls);
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
    }

    test "await_ready returns another fault at once and passes on the version verdict" {
        script = .{ .verdicts = .{ Code.spi_error, Code.ok, Code.ok, Code.ok } };
        var link = openLink();
        var version: c.FwVersion = undefined;
        try std.testing.expectEqual(Code.spi_error, code(ready.fw_c6link_await_ready(&link, 5, &version)));
        try std.testing.expectEqual(@as(usize, 1), script.pumps);
        try std.testing.expectEqual(@as(usize, 0), script.fw_calls);

        script = .{ .fw_verdict = Code.busy };
        try std.testing.expectEqual(Code.busy, code(ready.fw_c6link_await_ready(&link, 5, &version)));
        try std.testing.expectEqual(@as(usize, 1), script.fw_calls);
    }

    test "await_ready refuses nulls, a closed handle, a zero budget and a staged payload" {
        script = .{};
        var link = openLink();
        var version: c.FwVersion = undefined;
        try std.testing.expectEqual(Code.null_ptr, code(ready.fw_c6link_await_ready(null, 1, &version)));
        try std.testing.expectEqual(Code.null_ptr, code(ready.fw_c6link_await_ready(&link, 1, null)));
        try std.testing.expectEqual(Code.invalid_arg, code(ready.fw_c6link_await_ready(&link, 0, &version)));
        link.tx_len = 4;
        try std.testing.expectEqual(Code.busy, code(ready.fw_c6link_await_ready(&link, 1, &version)));
        link.tx_len = 0;
        link.open = false;
        try std.testing.expectEqual(Code.not_initialized, code(ready.fw_c6link_await_ready(&link, 1, &version)));
        try std.testing.expectEqual(@as(usize, 0), script.pumps);
    }
};
