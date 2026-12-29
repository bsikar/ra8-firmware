//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Frame dispatcher: hands one classified frame in `link.rx` to its consumer
//! according to `rx_route.routeFor`.

const std = @import("std");
const rx_route = @import("internal/rx_route.zig");
const frame = @import("internal/frame.zig");
const consume_mod = @import("fw_c6link_consume.zig");
const emit_mod = @import("fw_c6link_emit.zig");
pub const header = @import("c6link_api.zig");

const c = header.c;

fn bump(link: *c.Link, comptime field: []const u8) void {
    if (link.stats) |stats| @field(stats.*, field) +%= 1;
}

/// Route `view` in `link.rx`. True only when an RPC response satisfied the
/// wait slot and the pump should stop early.
pub fn dispatch(link: *c.Link, view: header.RxView) bool {
    if (@as(usize, view.offset) + view.len > frame.Frame.bytes) return false;
    const payload = link.rx[view.offset..][0..view.len];

    switch (rx_route.routeFor(view.if_type)) {
        .rpc => return consume_mod.consume(link, payload),
        .ethernet => {
            bump(link, "eth_in");
            if (link.rx_cb) |deliver| deliver(link.cb_ctx, payload.ptr, view.len);
        },
        .hci => {
            if (link.hci_rx_cb) |deliver| deliver(link.hci_ctx, payload.ptr, view.len);
        },
        .priv => {
            if (frame.isPrivInitPayload(payload)) {
                var ev: c.Event = .{};
                ev.kind = c.ra8_c6link_event_boot;
                emit_mod.emit(link, &ev);
            } else {
                bump(link, "unrouted");
            }
        },
        .counted => bump(link, "unrouted"),
    }
    return false;
}

/// `dispatchAbi`: route the frame `view` describes in `link.rx`.
pub fn dispatchAbi(link: ?*c.Link, view: ?*const header.RxView) bool {
    const handle = link orelse return false;
    const where = view orelse return false;
    return dispatch(handle, where.*);
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const dispatch_abi = abi_self;
    const test_consume_mod = @import("fw_c6link_consume.zig");

    const c6link_api = dispatch_abi.header;
    const RxView = c6link_api.RxView;

    /// What the stand-in decoder and receive callback saw.
    const Seen = struct {
        rpc_len: u16 = 0,
        rpc_first: u8 = 0,
        eth_len: u16 = 0,
        eth_first: u8 = 0,
        eth_ctx: ?*anyopaque = null,
        hci_len: u16 = 0,
        hci_first: u8 = 0,
        hci_ctx: ?*anyopaque = null,
        emitted_count: usize = 0,
        emitted_kind: u8 = 0xFF,
    };

    var seen: Seen = .{};

    fn consumeHook(_: *c.Link, payload: []const u8) bool {
        seen.rpc_len = @intCast(payload.len);
        seen.rpc_first = payload[0];
        return true;
    }

    fn onEvent(_: ?*anyopaque, ev: ?*const c.Event) void {
        seen.emitted_count += 1;
        seen.emitted_kind = ev.?.kind;
    }

    fn receive(ctx: ?*anyopaque, payload: ?[*]const u8, len: u16) void {
        seen.eth_ctx = ctx;
        seen.eth_len = len;
        seen.eth_first = payload.?[0];
    }

    fn receiveHci(ctx: ?*anyopaque, payload: ?[*]const u8, len: u16) void {
        seen.hci_ctx = ctx;
        seen.hci_len = len;
        seen.hci_first = payload.?[0];
    }

    fn newLink() c.Link {
        test_consume_mod.test_hook = consumeHook;
        var link: c.Link = .{};
        link.rx[12] = 0x7E;
        link.event_cb = onEvent;
        return link;
    }

    test "a serial frame goes to the RPC decoder and its verdict comes back" {
        seen = .{};
        var link = newLink();
        const view: RxView = .{ .offset = 12, .len = 30, .if_type = 3, .if_num = 0 };
        try std.testing.expect(dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(u16, 30), seen.rpc_len);
        try std.testing.expectEqual(@as(u8, 0x7E), seen.rpc_first);
    }

    test "a station frame reaches the receive callback and counts eth_in" {
        seen = .{};
        var link = newLink();
        var stats: c.Stats = .{};
        var marker: u8 = 0;
        link.rx_cb = receive;
        link.cb_ctx = &marker;
        link.stats = &stats;
        const view: RxView = .{ .offset = 12, .len = 64, .if_type = 1, .if_num = 0 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(u16, 64), seen.eth_len);
        try std.testing.expectEqual(@as(u8, 0x7E), seen.eth_first);
        try std.testing.expectEqual(@as(?*anyopaque, &marker), seen.eth_ctx);
        try std.testing.expectEqual(@as(u16, 1), stats.eth_in);
    }

    test "an Ethernet frame with no callback or counters is dropped quietly" {
        var link = newLink();
        const view: RxView = .{ .offset = 12, .len = 64, .if_type = 2, .if_num = 0 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
    }

    test "an HCI frame reaches the HCI callback with its H4 type intact" {
        seen = .{};
        var link = newLink();
        var stats: c.Stats = .{};
        var marker: u8 = 0;
        link.rx[12] = 0x04;
        link.hci_rx_cb = receiveHci;
        link.hci_ctx = &marker;
        link.stats = &stats;
        const view: RxView = .{ .offset = 12, .len = 8, .if_type = 4, .if_num = 0 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(u16, 8), seen.hci_len);
        try std.testing.expectEqual(@as(u8, 0x04), seen.hci_first);
        try std.testing.expectEqual(@as(?*anyopaque, &marker), seen.hci_ctx);
        try std.testing.expectEqual(@as(u16, 0), stats.unrouted);
        try std.testing.expectEqual(@as(u16, 0), stats.eth_in);
    }

    test "an HCI frame with no HCI callback is dropped without counting unrouted" {
        seen = .{};
        var link = newLink();
        var stats: c.Stats = .{};
        link.rx_cb = receive;
        link.stats = &stats;
        const view: RxView = .{ .offset = 12, .len = 6, .if_type = 4, .if_num = 0 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(u16, 0), stats.unrouted);
        try std.testing.expectEqual(@as(u16, 0), seen.eth_len);
    }

    test "an unrouted interface counts unrouted and reaches nobody" {
        seen = .{};
        var link = newLink();
        var stats: c.Stats = .{};
        link.rx_cb = receive;
        link.hci_rx_cb = receiveHci;
        link.stats = &stats;
        const view: RxView = .{ .offset = 12, .len = 4, .if_type = 6, .if_num = 0 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(u16, 1), stats.unrouted);
        try std.testing.expectEqual(@as(u16, 0), seen.eth_len);
        try std.testing.expectEqual(@as(u16, 0), seen.hci_len);
        try std.testing.expectEqual(@as(u16, 0), seen.rpc_len);
    }

    test "a view past the end of the buffer, or a null argument, routes nothing" {
        seen = .{};
        var link = newLink();
        const view: RxView = .{ .offset = 1590, .len = 20, .if_type = 3, .if_num = 0 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(u16, 0), seen.rpc_len);
        try std.testing.expect(!dispatch_abi.dispatchAbi(null, &view));
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, null));
    }

    test "a valid ESP_PRIV_EVENT_INIT frame emits a boot event" {
        seen = .{};
        var link = newLink();
        var stats: c.Stats = .{};
        link.stats = &stats;
        const init_payload = [_]u8{ 0x22, 3, 0x12, 1, 0x0D };
        @memcpy(link.rx[12..][0..init_payload.len], &init_payload);
        const view: RxView = .{ .offset = 12, .len = init_payload.len, .if_type = 5, .if_num = 1 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(usize, 1), seen.emitted_count);
        try std.testing.expectEqual(c.ra8_c6link_event_boot, seen.emitted_kind);
        try std.testing.expectEqual(@as(u16, 0), stats.unrouted);
    }

    test "a non-INIT privileged frame is counted as unrouted and emits nothing" {
        seen = .{};
        var link = newLink();
        var stats: c.Stats = .{};
        link.stats = &stats;
        link.rx[12] = 0x23;
        link.rx[13] = 0x00;
        const view: RxView = .{ .offset = 12, .len = 2, .if_type = 5, .if_num = 0 };
        try std.testing.expect(!dispatch_abi.dispatchAbi(&link, &view));
        try std.testing.expectEqual(@as(usize, 0), seen.emitted_count);
        try std.testing.expectEqual(@as(u16, 1), stats.unrouted);
    }
};
