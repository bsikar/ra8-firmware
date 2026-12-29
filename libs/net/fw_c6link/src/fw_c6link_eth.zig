//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the Ethernet send path: `fw_c6link_eth_send`, as
//! `fw_c6link` exposes it. Admission comes from `tx_admit.zig`; the
//! frame goes out through `pumpAbi`, reached over the C ABI.

const std = @import("std");
const tx_admit = @import("internal/tx_admit.zig");
const rx_route = @import("internal/rx_route.zig");
const Err = @import("abi_err.zig");
const pump_mod = @import("fw_c6link_pump.zig");
const header = @import("c6link_c.zig");

/// The public `fw_c6link` type view of the handle.
const c = header.c;

comptime {
    if (tx_admit.Bound.max != c.ra8_c6link_max_payload) @compileError("max_payload drifted");
}

/// Station traffic goes out on `ESP_STA_IF`.
const send_if: u8 = rx_route.If.sta;

/// The admission verdict as a C error code.
fn admitted(open: bool, len: u16, tx_len: u16) u16 {
    tx_admit.admit(open, len, tx_len) catch |refusal| return switch (refusal) {
        error.NotInitialized => Err.not_initialized,
        error.InvalidSize => Err.invalid_size,
        error.Busy => Err.busy,
    };
    return Err.ok;
}

/// `fw_c6link_eth_send`: stage one 802.3 frame and clock it out.
///
/// Returns the pump's fault if it failed, `k_ra8_err_hw_timeout` if the
/// frame is still staged when the handshake budget runs out, else `ok`.
/// The staged length is always clear on return.
pub fn fw_c6link_eth_send(link: ?*c.Link, frame: ?[*]const u8, len: u16) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const bytes = frame orelse return Err.null_ptr;
    const verdict = admitted(handle.open, len, handle.tx_len);
    if (verdict != Err.ok) return verdict;

    const at = c.ra8_c6link_header_bytes;
    @memcpy(handle.tx[at .. at + len], bytes[0..len]);
    handle.tx_len = len;
    handle.tx_if = send_if;

    var local: c.Stats = .{};
    const pumped = pump_mod.runPump(handle, c.ra8_c6link_hs_giveup, &local);
    const unsent = handle.tx_len != 0;
    handle.tx_len = 0;
    if (pumped != Err.ok) return pumped;
    if (unsent) return Err.hw_timeout;
    return Err.ok;
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const eth = abi_self;
    const test_pump_mod = @import("fw_c6link_pump.zig");

    const Code = struct {
        pub const ok: u16 = 0;
        pub const invalid_size: u16 = 0x105;
        pub const busy: u16 = 0x109;
        pub const not_initialized: u16 = 0x10F;
        pub const hw_timeout: u16 = 0x203;
        pub const spi_error: u16 = 0x402;
        pub const null_ptr: u16 = 0x504;
    };

    const Script = struct {
        verdict: u16 = Code.ok,
        drain: bool = true,
        pumps: usize = 0,
        budget: u16 = 0,
        staged_len: u16 = 0,
        staged_if: u8 = 0,
        staged: [4]u8 = .{ 0, 0, 0, 0 },
    };

    var script: Script = .{};

    fn pumpHook(handle: *c.Link, max_transactions: u16, _: *c.Stats) u16 {
        script.pumps += 1;
        script.budget = max_transactions;
        script.staged_len = handle.tx_len;
        script.staged_if = handle.tx_if;
        const at = c.ra8_c6link_header_bytes;
        @memcpy(&script.staged, handle.tx[at .. at + 4]);
        if (script.drain) handle.tx_len = 0;
        return script.verdict;
    }

    fn code(err: c.Ra8Err) u16 {
        return @intCast(err);
    }

    fn openLink() c.Link {
        test_pump_mod.test_hook = pumpHook;
        var link: c.Link = .{};
        link.open = true;
        return link;
    }

    const payload = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };

    test "a frame is staged after the header on the station interface and sent" {
        script = .{};
        var link = openLink();
        try std.testing.expectEqual(Code.ok, code(eth.fw_c6link_eth_send(&link, &payload, payload.len)));
        try std.testing.expectEqual(@as(usize, 1), script.pumps);
        try std.testing.expectEqual(@as(u16, c.ra8_c6link_hs_giveup), script.budget);
        try std.testing.expectEqual(@as(u16, payload.len), script.staged_len);
        try std.testing.expectEqual(@as(u8, 1), script.staged_if);
        try std.testing.expectEqualSlices(u8, &payload, &script.staged);
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
    }

    test "a pump fault is returned and the slot is cleared" {
        script = .{ .verdict = Code.spi_error, .drain = false };
        var link = openLink();
        try std.testing.expectEqual(Code.spi_error, code(eth.fw_c6link_eth_send(&link, &payload, payload.len)));
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
    }

    test "a frame still staged after the budget is a timeout and the slot is cleared" {
        script = .{ .drain = false };
        var link = openLink();
        try std.testing.expectEqual(Code.hw_timeout, code(eth.fw_c6link_eth_send(&link, &payload, payload.len)));
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
    }

    test "nulls, a closed link, a bad length and a busy slot are refused before the pump" {
        script = .{};
        var link = openLink();
        try std.testing.expectEqual(Code.null_ptr, code(eth.fw_c6link_eth_send(null, &payload, payload.len)));
        try std.testing.expectEqual(Code.null_ptr, code(eth.fw_c6link_eth_send(&link, null, payload.len)));
        try std.testing.expectEqual(Code.invalid_size, code(eth.fw_c6link_eth_send(&link, &payload, 0)));
        try std.testing.expectEqual(Code.invalid_size, code(eth.fw_c6link_eth_send(&link, &payload, c.ra8_c6link_max_payload + 1)));
        link.tx_len = 9;
        try std.testing.expectEqual(Code.busy, code(eth.fw_c6link_eth_send(&link, &payload, payload.len)));
        try std.testing.expectEqual(@as(u16, 9), link.tx_len);
        link.tx_len = 0;
        link.open = false;
        try std.testing.expectEqual(Code.not_initialized, code(eth.fw_c6link_eth_send(&link, &payload, payload.len)));
        try std.testing.expectEqual(@as(usize, 0), script.pumps);
    }
};
