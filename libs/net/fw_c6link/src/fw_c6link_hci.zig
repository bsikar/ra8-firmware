//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the BLE HCI H4 transport plane: `fw_c6link_set_hci_rx` and
//! `fw_c6link_hci_send`, as `fw_c6link` exposes them.

const std = @import("std");
const tx_admit = @import("internal/tx_admit.zig");
const rx_route = @import("internal/rx_route.zig");
const Err = @import("abi_err.zig");
const pump_mod = @import("fw_c6link_pump.zig");
const header = @import("c6link_api.zig");

/// The public `fw_c6link` type view of the handle.
const c = header.c;

comptime {
    if (tx_admit.HciBound.max != c.ra8_c6link_hci_max_packet) {
        @compileError("hci_max_packet drifted");
    }
}

/// BLE HCI traffic rides on `ESP_HCI_IF`.
const send_if: u8 = rx_route.If.hci;

/// Admission check guarding the H4 indicator read until bounds pass.
fn admitted(handle: *const c.Link, bytes: []const u8) u16 {
    if (!handle.open) return Err.not_initialized;
    if (bytes.len < tx_admit.HciBound.min or bytes.len > tx_admit.HciBound.max) return Err.invalid_size;
    tx_admit.admitHci(handle.open, @intCast(bytes.len), bytes[0], handle.tx_len) catch |refusal| return switch (refusal) {
        error.NotInitialized => Err.not_initialized,
        error.InvalidSize => Err.invalid_size,
        error.InvalidArg => Err.invalid_arg,
        error.Busy => Err.busy,
    };
    return Err.ok;
}

/// `fw_c6link_set_hci_rx`: attach or detach the inbound H4 HCI callback.
pub fn fw_c6link_set_hci_rx(
    link: ?*c.Link,
    cb: c.RxCb,
    ctx: ?*anyopaque,
) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    if (!handle.open) return Err.not_initialized;
    handle.hci_rx_cb = cb;
    handle.hci_ctx = if (cb != null) ctx else null;
    return Err.ok;
}

/// `fw_c6link_hci_send`: stage one H4 HCI packet and clock it out.
///
/// The H4 type indicator (`h4_pkt[0]`) goes into `esp_payload_header.hci_pkt_type`
/// (octet 11) and `h4_pkt[1..len]` is copied to payload offset 12, matching
/// esp-hosted's `slave_bt.c` TX/RX expectations.
pub fn fw_c6link_hci_send(
    link: ?*c.Link,
    h4_pkt: ?[*]const u8,
    len: u16,
) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const bytes = h4_pkt orelse return Err.null_ptr;
    const verdict = admitted(handle, bytes[0..len]);
    if (verdict != Err.ok) return verdict;

    const at = c.ra8_c6link_header_bytes;
    const body_len: u16 = len - 1;
    @memcpy(handle.tx[at .. at + body_len], bytes[1..len]);
    handle.tx_len = body_len;
    handle.tx_if = send_if;
    handle.tx_pkt_type = bytes[0];

    var local: c.Stats = .{};
    const pumped = pump_mod.runPump(handle, c.ra8_c6link_hs_giveup, &local);
    const unsent = handle.tx_len != 0;
    handle.tx_len = 0;
    handle.tx_pkt_type = 0;
    if (pumped != Err.ok) return pumped;
    if (unsent) return Err.hw_timeout;
    return Err.ok;
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const hci = abi_self;
    const test_pump_mod = @import("fw_c6link_pump.zig");

    const Code = struct {
        pub const ok: u16 = 0;
        pub const invalid_arg: u16 = 0x103;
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
        staged_pkt_type: u8 = 0,
        staged: [4]u8 = .{ 0, 0, 0, 0 },
    };

    var script: Script = .{};

    fn pumpHook(handle: *c.Link, max_transactions: u16, _: *c.Stats) u16 {
        script.pumps += 1;
        script.budget = max_transactions;
        script.staged_len = handle.tx_len;
        script.staged_if = handle.tx_if;
        script.staged_pkt_type = handle.tx_pkt_type;
        const at = c.ra8_c6link_header_bytes;
        const copy_len = @min(script.staged.len, handle.tx_len);
        @memcpy(script.staged[0..copy_len], handle.tx[at .. at + copy_len]);
        if (script.drain) {
            handle.tx_len = 0;
            handle.tx_pkt_type = 0;
        }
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

    fn onHciRx(ctx: ?*anyopaque, pkt: ?[*]const u8, len: u16) void {
        _ = ctx;
        _ = pkt;
        _ = len;
    }

    const hci_cmd = [_]u8{ 0x01, 0x03, 0x0C, 0x00 };
    const hci_acl = [_]u8{ 0x02, 0x01, 0x20, 0x02, 0x00 };

    test "set_hci_rx validates link state and attaches or clears context" {
        var link = openLink();
        var marker: u8 = 0;
        try std.testing.expectEqual(Code.null_ptr, code(hci.fw_c6link_set_hci_rx(null, onHciRx, &marker)));
        link.open = false;
        try std.testing.expectEqual(Code.not_initialized, code(hci.fw_c6link_set_hci_rx(&link, onHciRx, &marker)));
        link.open = true;
        try std.testing.expectEqual(Code.ok, code(hci.fw_c6link_set_hci_rx(&link, onHciRx, &marker)));
        try std.testing.expect(link.hci_rx_cb != null);
        try std.testing.expectEqual(@as(?*anyopaque, &marker), link.hci_ctx);
        try std.testing.expectEqual(Code.ok, code(hci.fw_c6link_set_hci_rx(&link, null, &marker)));
        try std.testing.expect(link.hci_rx_cb == null);
        try std.testing.expect(link.hci_ctx == null);
    }

    test "an H4 command stages pkt_type in handle and body after header" {
        script = .{};
        var link = openLink();
        try std.testing.expectEqual(Code.ok, code(hci.fw_c6link_hci_send(&link, &hci_cmd, hci_cmd.len)));
        try std.testing.expectEqual(@as(usize, 1), script.pumps);
        try std.testing.expectEqual(@as(u16, c.ra8_c6link_hs_giveup), script.budget);
        try std.testing.expectEqual(@as(u16, hci_cmd.len - 1), script.staged_len);
        try std.testing.expectEqual(@as(u8, 4), script.staged_if);
        try std.testing.expectEqual(@as(u8, 0x01), script.staged_pkt_type);
        try std.testing.expectEqualSlices(u8, hci_cmd[1..], script.staged[0 .. hci_cmd.len - 1]);
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
        try std.testing.expectEqual(@as(u8, 0), link.tx_pkt_type);
    }

    test "ACL, SCO, ISO and max-length H4 packets are admitted" {
        var link = openLink();
        var max_pkt: [c.ra8_c6link_hci_max_packet]u8 = @splat(0x5A);
        max_pkt[0] = 0x02;

        script = .{};
        try std.testing.expectEqual(Code.ok, code(hci.fw_c6link_hci_send(&link, &hci_acl, hci_acl.len)));
        try std.testing.expectEqual(@as(u8, 0x02), script.staged_pkt_type);

        const sco = [_]u8{ 0x03, 0x11, 0x22 };
        script = .{};
        try std.testing.expectEqual(Code.ok, code(hci.fw_c6link_hci_send(&link, &sco, sco.len)));
        try std.testing.expectEqual(@as(u8, 0x03), script.staged_pkt_type);

        const iso = [_]u8{ 0x05, 0x33 };
        script = .{};
        try std.testing.expectEqual(Code.ok, code(hci.fw_c6link_hci_send(&link, &iso, iso.len)));
        try std.testing.expectEqual(@as(u8, 0x05), script.staged_pkt_type);

        script = .{};
        try std.testing.expectEqual(Code.ok, code(hci.fw_c6link_hci_send(&link, &max_pkt, max_pkt.len)));
        try std.testing.expectEqual(@as(u16, c.ra8_c6link_max_payload), script.staged_len);
    }

    test "pump faults and unsent timeouts clear tx_len and tx_pkt_type" {
        script = .{ .verdict = Code.spi_error, .drain = false };
        var link = openLink();
        try std.testing.expectEqual(Code.spi_error, code(hci.fw_c6link_hci_send(&link, &hci_cmd, hci_cmd.len)));
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
        try std.testing.expectEqual(@as(u8, 0), link.tx_pkt_type);

        script = .{ .drain = false };
        try std.testing.expectEqual(Code.hw_timeout, code(hci.fw_c6link_hci_send(&link, &hci_cmd, hci_cmd.len)));
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
        try std.testing.expectEqual(@as(u8, 0), link.tx_pkt_type);
    }

    test "nulls, closed link, bad length, invalid H4 type and busy slot are refused cleanly" {
        script = .{};
        var link = openLink();
        const bad_evt = [_]u8{ 0x04, 0x0E, 0x04 };
        const bad_zero = [_]u8{ 0x00, 0x01 };
        try std.testing.expectEqual(Code.null_ptr, code(hci.fw_c6link_hci_send(null, &hci_cmd, hci_cmd.len)));
        try std.testing.expectEqual(Code.null_ptr, code(hci.fw_c6link_hci_send(&link, null, hci_cmd.len)));
        try std.testing.expectEqual(Code.invalid_size, code(hci.fw_c6link_hci_send(&link, &hci_cmd, 0)));
        try std.testing.expectEqual(Code.invalid_size, code(hci.fw_c6link_hci_send(&link, &hci_cmd, 1)));
        try std.testing.expectEqual(
            Code.invalid_size,
            code(hci.fw_c6link_hci_send(&link, &hci_cmd, c.ra8_c6link_hci_max_packet + 1)),
        );
        try std.testing.expectEqual(Code.invalid_arg, code(hci.fw_c6link_hci_send(&link, &bad_evt, bad_evt.len)));
        try std.testing.expectEqual(Code.invalid_arg, code(hci.fw_c6link_hci_send(&link, &bad_zero, bad_zero.len)));
        link.tx_len = 9;
        link.tx_pkt_type = 0x02;
        try std.testing.expectEqual(Code.busy, code(hci.fw_c6link_hci_send(&link, &hci_cmd, hci_cmd.len)));
        try std.testing.expectEqual(@as(u16, 9), link.tx_len);
        try std.testing.expectEqual(@as(u8, 0x02), link.tx_pkt_type);
        link.tx_len = 0;
        link.tx_pkt_type = 0;
        link.open = false;
        try std.testing.expectEqual(Code.not_initialized, code(hci.fw_c6link_hci_send(&link, &hci_cmd, hci_cmd.len)));
        try std.testing.expectEqual(@as(usize, 0), script.pumps);
    }
};
