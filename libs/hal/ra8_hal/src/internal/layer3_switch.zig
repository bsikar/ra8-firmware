//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Layer-3 switch driver state (RA8FW-535).
//! Open/close bookkeeping only: route programming is not supported yet, so
//! route add/delete on an open switch answer not_supported, as before.

/// `ra8_layer3_switch_cfg_t`.
pub const Cfg = extern struct {
    port_count: u8,
    mtu_bytes: u16,
    promiscuous: u8,
};

/// `ra8_layer3_switch_route_t`.
pub const Route = extern struct {
    dst_ip: u32,
    mask: u32,
    egress_port: u8,
};

pub const Error = error{ InvalidArg, Exists, NotInitialized, NotSupported, InvalidState };

pub const State = struct {
    opened: bool = false,
    promiscuous: bool = false,

    /// Validate `cfg` (port count, then MTU), then refuse a second open.
    pub fn open(self: *State, cfg: Cfg) Error!void {
        if (cfg.port_count == 0) return error.InvalidArg;
        if (cfg.mtu_bytes == 0) return error.InvalidArg;
        if (self.opened) return error.Exists;
        self.opened = true;
        self.promiscuous = cfg.promiscuous != 0;
    }

    /// Route add and delete share one rule: closed is not_initialized, open
    /// is not_supported.
    pub fn route(self: *const State) Error!void {
        if (!self.opened) return error.NotInitialized;
        return error.NotSupported;
    }

    pub fn close(self: *State) Error!void {
        if (!self.opened) return error.InvalidState;
        self.* = .{};
    }
};

/// MFWD Layer-3 routing table MMIO window (`0x402C_4000 + 0x4400`, `RA8FW-2473`).
pub const mfwd_l3_base: usize = 0x402C_8400;
pub const off_fwl3c: usize = 0x0000; // L3 forwarding control (bit 0 = enable, bit 1 = promisc)
pub const off_fwl3tc: usize = 0x0004; // L3 table command (bit 0 = write, bit 1 = delete, [7:4] = index)
pub const off_fwl3tip: usize = 0x0008; // L3 destination IPv4 address
pub const off_fwl3tmsk: usize = 0x000C; // L3 subnet mask
pub const off_fwl3tdv: usize = 0x0010; // L3 egress port vector (1 << egress_port)
pub const off_fwl3mtu: usize = 0x0014; // L3 MTU bytes
pub const max_hw_routes: usize = 16;

pub const fwl3c_enable: u32 = 1 << 0;
pub const fwl3c_promisc: u32 = 1 << 1;
pub const fwl3tc_write: u32 = 1 << 0;
pub const fwl3tc_delete: u32 = 1 << 1;

pub const HwEntry = struct {
    valid: bool = false,
    route: Route = .{ .dst_ip = 0, .mask = 0, .egress_port = 0 },
};

/// MMIO-backed Layer-3 hardware forwarding table over MFWD (`RA8FW-2473`).
pub const HwState = struct {
    opened: bool = false,
    promiscuous: bool = false,
    port_count: u8 = 0,
    mtu_bytes: u16 = 0,
    entries: [max_hw_routes]HwEntry = @splat(.{}),

    pub fn open(self: *HwState, hw: anytype, cfg: Cfg) Error!void {
        if (cfg.port_count == 0 or cfg.mtu_bytes == 0) return error.InvalidArg;
        if (self.opened) return error.Exists;
        const ctrl: u32 = fwl3c_enable | (if (cfg.promiscuous != 0) fwl3c_promisc else 0);
        hw.write32(off_fwl3mtu, cfg.mtu_bytes);
        hw.write32(off_fwl3c, ctrl);
        self.opened = true;
        self.promiscuous = cfg.promiscuous != 0;
        self.port_count = cfg.port_count;
        self.mtu_bytes = cfg.mtu_bytes;
        self.entries = @splat(.{});
    }

    pub fn routeAdd(self: *HwState, hw: anytype, route: Route) Error!void {
        if (!self.opened) return error.NotInitialized;
        if (route.egress_port >= self.port_count) return error.InvalidArg;
        var slot: ?usize = null;
        for (&self.entries, 0..) |*e, i| {
            if (e.valid and e.route.dst_ip == route.dst_ip and e.route.mask == route.mask) {
                slot = i;
                break;
            }
            if (!e.valid and slot == null) slot = i;
        }
        const idx = slot orelse return error.InvalidState;
        hw.write32(off_fwl3tip, route.dst_ip);
        hw.write32(off_fwl3tmsk, route.mask);
        hw.write32(off_fwl3tdv, @as(u32, 1) << @intCast(route.egress_port & 0x1F));
        hw.write32(off_fwl3tc, fwl3tc_write | (@as(u32, @intCast(idx)) << 4));
        self.entries[idx] = .{ .valid = true, .route = route };
    }

    pub fn routeDelete(self: *HwState, hw: anytype, dst_ip: u32, mask: u32) Error!void {
        if (!self.opened) return error.NotInitialized;
        for (&self.entries, 0..) |*e, i| {
            if (e.valid and e.route.dst_ip == dst_ip and e.route.mask == mask) {
                hw.write32(off_fwl3tip, dst_ip);
                hw.write32(off_fwl3tmsk, mask);
                hw.write32(off_fwl3tc, fwl3tc_delete | (@as(u32, @intCast(i)) << 4));
                e.* = .{};
                return;
            }
        }
        return error.InvalidArg;
    }

    /// Longest-prefix lookup matching programmed hardware table entries.
    pub fn lookup(self: *const HwState, dst_ip: u32) ?u8 {
        if (!self.opened) return null;
        var best_port: ?u8 = null;
        var best_bits: u32 = 0;
        for (self.entries) |e| {
            if (!e.valid) continue;
            if ((dst_ip & e.route.mask) == (e.route.dst_ip & e.route.mask)) {
                const bits: u32 = @popCount(e.route.mask);
                if (best_port == null or bits >= best_bits) {
                    best_bits = bits;
                    best_port = e.route.egress_port;
                }
            }
        }
        return best_port;
    }

    pub fn close(self: *HwState, hw: anytype) Error!void {
        if (!self.opened) return error.InvalidState;
        hw.write32(off_fwl3c, 0);
        self.* = .{};
    }
};

const std = @import("std");
const l3 = @This();

const good: l3.Cfg = .{ .port_count = 3, .mtu_bytes = 1500, .promiscuous = 1 };

test "open refuses zero ports, then a zero MTU, and leaves the switch closed" {
    var state: l3.State = .{};
    try std.testing.expectError(error.InvalidArg, state.open(.{ .port_count = 0, .mtu_bytes = 0, .promiscuous = 0 }));
    try std.testing.expectError(error.InvalidArg, state.open(.{ .port_count = 1, .mtu_bytes = 0, .promiscuous = 0 }));
    try std.testing.expect(!state.opened);
}

test "open records promiscuous mode and refuses a second open" {
    var state: l3.State = .{};
    try state.open(good);
    try std.testing.expect(state.opened and state.promiscuous);
    try std.testing.expectError(error.Exists, state.open(good));
}

test "close resets both flags and refuses a second close" {
    var state: l3.State = .{};
    try state.open(good);
    try state.close();
    try std.testing.expect(!state.opened and !state.promiscuous);
    try std.testing.expectError(error.InvalidState, state.close());
}

test "routes are not_initialized while closed and not_supported once open" {
    var state: l3.State = .{};
    try std.testing.expectError(error.NotInitialized, state.route());
    try state.open(.{ .port_count = 1, .mtu_bytes = 64, .promiscuous = 0 });
    try std.testing.expect(!state.promiscuous);
    try std.testing.expectError(error.NotSupported, state.route());
}

test "cfg and route match the C header layouts" {
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(l3.Cfg));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(l3.Cfg, "mtu_bytes"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(l3.Cfg, "promiscuous"));
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(l3.Route));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(l3.Route, "egress_port"));
}

test "RA8FW-2473: MFWD L3 HwState writes MMIO registers and performs longest-prefix routing" {
    const MockHw = struct {
        regs: [8]u32 = @splat(0),
        writes: u32 = 0,
        pub fn write32(self: *@This(), off: usize, v: u32) void {
            self.regs[off / 4] = v;
            self.writes += 1;
        }
    };
    var hw = MockHw{};
    var st = l3.HwState{};
    try st.open(&hw, .{ .port_count = 3, .mtu_bytes = 1500, .promiscuous = 1 });
    try std.testing.expectEqual(@as(u32, 1500), hw.regs[l3.off_fwl3mtu / 4]);
    try std.testing.expectEqual(l3.fwl3c_enable | l3.fwl3c_promisc, hw.regs[l3.off_fwl3c / 4]);

    try st.routeAdd(&hw, .{ .dst_ip = 0x0A00_0000, .mask = 0xFF00_0000, .egress_port = 1 });
    try st.routeAdd(&hw, .{ .dst_ip = 0x0A01_0200, .mask = 0xFFFF_FF00, .egress_port = 2 });
    try std.testing.expectEqual(@as(?u8, 2), st.lookup(0x0A01_0205));
    try std.testing.expectEqual(@as(?u8, 1), st.lookup(0x0A09_0001));
    try std.testing.expectEqual(@as(?u8, null), st.lookup(0xC0A8_0101));
    try std.testing.expectError(error.InvalidArg, st.routeAdd(&hw, .{ .dst_ip = 1, .mask = 0xFFFF_FFFF, .egress_port = 3 }));

    try st.routeDelete(&hw, 0x0A01_0200, 0xFFFF_FF00);
    try std.testing.expectEqual(@as(?u8, 1), st.lookup(0x0A01_0205));
    try st.close(&hw);
    try std.testing.expectEqual(@as(u32, 0), hw.regs[l3.off_fwl3c / 4]);
}
