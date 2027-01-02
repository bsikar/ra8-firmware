//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESWM MFWD Layer-3 Ethernet switch forwarding table driver.
//! Register map follows Renesas RA8D2/RA8P1 `R_MFWD` (`0x403C_0000`, CMSIS
//! `R7KA8D2KF_core0.h` / FSP `r_layer3_switch`): port config `FWPC00..02`,
//! L3 table init `FWLTHTIM`, and L3 hash table learn/delete `FWLTHTL0..9`/`FWLTHTLR`.

pub const Cfg = extern struct {
    port_count: u8 = 0,
    _pad0: u8 = 0,
    mtu_bytes: u16 = 0,
    promiscuous: u8 = 0,
    _pad1: u8 = 0,
};

pub const Route = extern struct {
    dst_ip: u32 = 0,
    mask: u32 = 0,
    egress_port: u8 = 0,
    _pad: [3]u8 = .{ 0, 0, 0 },
};

pub const Error = error{ InvalidArg, InvalidState, Exists, NotInitialized, NotSupported };

/// Real RA8D2/RA8P1 `R_MFWD` base address (`regs/ether.zig:ra8_mfwd_base_addr`).
pub const mfwd_base: usize = 0x403C_0000;
/// Maximum switch ports with `FWPC0n` registers (Port 0, Port 1, CPU Agent).
pub const hw_port_slots: usize = 3;

/// Port Configuration Register `FWPC0n` (`0x0100 + 0x10 * n`).
pub const off_fwpc00: usize = 0x0100;
pub const fwpc_stride: usize = 0x0010;
pub const fwpc0_lthta: u32 = 1 << 0; // L3 Table Active
pub const fwpc0_lthrus: u32 = 1 << 1; // L3 Reject Unknown Streams
pub const fwpc0_ip4ue: u32 = 1 << 3; // IPv4 UDP Enabled
pub const fwpc0_ip4te: u32 = 1 << 4; // IPv4 TCP Enabled
pub const fwpc0_ip4oe: u32 = 1 << 5; // IPv4 Other Enabled
pub const fwpc0_l3_mask: u32 = fwpc0_lthta | fwpc0_lthrus | fwpc0_ip4ue | fwpc0_ip4te | fwpc0_ip4oe;

/// L3 Hash Table Learn / Delete / Init registers (`R_MFWD + 0x40A0..0x40E4`).
pub const off_fwlthtl0: usize = 0x40A0; // L3 Table Learn Register 0 (LTHSLP0[2:0], LTHSLL[8], LTHED[16])
pub const off_fwlthtl1: usize = 0x40A4; // L3 Table Learn Register 1 (stream word 0 / dst_ip)
pub const off_fwlthtl2: usize = 0x40A8; // L3 Table Learn Register 2 (stream word 1 / mask)
pub const off_fwlthtl3: usize = 0x40AC; // L3 Table Learn Register 3 (stream word 2)
pub const off_fwlthtl4: usize = 0x40B0; // L3 Table Learn Register 4 (stream word 3)
pub const off_fwlthtl7: usize = 0x40BC; // L3 Table Learn Register 7 (LTHSLVL[22:16])
pub const off_fwlthtl80: usize = 0x40C0; // L3 Table Learn Register 80 (LTHCSDL[6:0])
pub const off_fwlthtl9: usize = 0x40D0; // L3 Table Learn Register 9 (LTHDVL[6:0], write triggers learn/delete)
pub const off_fwlthtlr: usize = 0x40D4; // L3 Table Learn Result Register (LTHTL[31] busy)
pub const off_fwlthtim: usize = 0x40E0; // L3 Table Initialization Monitoring (LTHTIOG[0], LTHTR[1])

pub const fwlthtl0_fmt_ipv4_other: u32 = 0x3;
pub const fwlthtl0_lthed: u32 = 1 << 16;
pub const fwlthtl9_lthdvl_mask: u32 = 0x7F;
pub const fwlthtlr_busy: u32 = 1 << 31;
pub const fwlthtim_iog: u32 = 1 << 0;
pub const fwlthtim_ready: u32 = 1 << 1;

pub const max_hw_routes: usize = 16;
const poll_limit: u32 = 1024;

/// Default MMIO accessor targeting `R_MFWD` (`0x403C_0000`).
pub const DefaultHw = struct {
    base: usize = mfwd_base,

    pub fn read32(self: DefaultHw, off: usize) u32 {
        const ptr: *volatile u32 = @ptrFromInt(self.base + off);
        return ptr.*;
    }

    pub fn write32(self: DefaultHw, off: usize, v: u32) void {
        const ptr: *volatile u32 = @ptrFromInt(self.base + off);
        ptr.* = v;
    }
};

pub const HwEntry = struct {
    valid: bool = false,
    route: Route = .{ .dst_ip = 0, .mask = 0, .egress_port = 0 },
};

fn waitLearnDone(hw: anytype) void {
    var spins: u32 = 0;
    while (spins < poll_limit and (hw.read32(off_fwlthtlr) & fwlthtlr_busy) != 0) : (spins += 1) {}
}

/// MMIO-backed Layer-3 hardware forwarding table over ESWM `R_MFWD`.
pub const HwState = struct {
    opened: bool = false,
    promiscuous: bool = false,
    port_count: u8 = 0,
    mtu_bytes: u16 = 0,
    entries: [max_hw_routes]HwEntry = @splat(.{}),

    pub fn open(self: *HwState, hw: anytype, cfg: Cfg) Error!void {
        if (cfg.port_count == 0 or cfg.mtu_bytes == 0) return error.InvalidArg;
        if (self.opened) return error.Exists;

        // Trigger L3 table hardware initialization if not already ready.
        if ((hw.read32(off_fwlthtim) & fwlthtim_ready) == 0) {
            hw.write32(off_fwlthtim, fwlthtim_iog);
            var spins: u32 = 0;
            while (spins < poll_limit and (hw.read32(off_fwlthtim) & fwlthtim_ready) == 0) : (spins += 1) {}
        }

        const l3_bits: u32 = fwpc0_lthta | fwpc0_ip4ue | fwpc0_ip4te | fwpc0_ip4oe |
            (if (cfg.promiscuous == 0) fwpc0_lthrus else 0);
        const ports: usize = @min(@as(usize, cfg.port_count), hw_port_slots);
        for (0..ports) |p| {
            const off = off_fwpc00 + p * fwpc_stride;
            const prev = hw.read32(off);
            hw.write32(off, (prev & ~fwpc0_l3_mask) | l3_bits);
        }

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
        for (&self.entries, 0..) |e, i| {
            if (e.valid and e.route.dst_ip == route.dst_ip and e.route.mask == route.mask) {
                slot = i;
                break;
            }
            if (!e.valid and slot == null) slot = i;
        }
        const idx = slot orelse return error.InvalidState;
        const dst_vec: u32 = (@as(u32, 1) << @intCast(route.egress_port & 0x1F)) & fwlthtl9_lthdvl_mask;
        hw.write32(off_fwlthtl1, route.dst_ip);
        hw.write32(off_fwlthtl2, route.mask);
        hw.write32(off_fwlthtl3, 0);
        hw.write32(off_fwlthtl4, 0);
        hw.write32(off_fwlthtl0, fwlthtl0_fmt_ipv4_other);
        hw.write32(off_fwlthtl7, 0);
        hw.write32(off_fwlthtl80, 0);
        hw.write32(off_fwlthtl9, dst_vec);
        waitLearnDone(hw);
        self.entries[idx] = .{ .valid = true, .route = route };
    }

    pub fn routeDelete(self: *HwState, hw: anytype, dst_ip: u32, mask: u32) Error!void {
        if (!self.opened) return error.NotInitialized;
        for (&self.entries) |*e| {
            if (e.valid and e.route.dst_ip == dst_ip and e.route.mask == mask) {
                hw.write32(off_fwlthtl1, dst_ip);
                hw.write32(off_fwlthtl2, mask);
                hw.write32(off_fwlthtl3, 0);
                hw.write32(off_fwlthtl4, 0);
                hw.write32(off_fwlthtl0, fwlthtl0_fmt_ipv4_other | fwlthtl0_lthed);
                hw.write32(off_fwlthtl9, 0);
                waitLearnDone(hw);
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
        const ports: usize = @min(@as(usize, self.port_count), hw_port_slots);
        for (0..ports) |p| {
            const off = off_fwpc00 + p * fwpc_stride;
            const prev = hw.read32(off);
            hw.write32(off, prev & ~fwpc0_l3_mask);
        }
        self.* = .{};
    }
};

const std = @import("std");
const l3 = @This();

const MockHw = struct {
    fwpc: [hw_port_slots]u32 = @splat(0),
    l0: u32 = 0,
    l1: u32 = 0,
    l2: u32 = 0,
    l3_w: u32 = 0,
    l4: u32 = 0,
    l7: u32 = 0,
    l80: u32 = 0,
    l9: u32 = 0,
    lr: u32 = 0,
    tim: u32 = 0,
    writes: u32 = 0,

    pub fn read32(self: *const @This(), off: usize) u32 {
        return switch (off) {
            off_fwpc00 => self.fwpc[0],
            off_fwpc00 + fwpc_stride => self.fwpc[1],
            off_fwpc00 + 2 * fwpc_stride => self.fwpc[2],
            off_fwlthtl0 => self.l0,
            off_fwlthtl1 => self.l1,
            off_fwlthtl2 => self.l2,
            off_fwlthtl9 => self.l9,
            off_fwlthtlr => self.lr,
            off_fwlthtim => self.tim,
            else => 0,
        };
    }

    pub fn write32(self: *@This(), off: usize, v: u32) void {
        self.writes += 1;
        switch (off) {
            off_fwpc00 => self.fwpc[0] = v,
            off_fwpc00 + fwpc_stride => self.fwpc[1] = v,
            off_fwpc00 + 2 * fwpc_stride => self.fwpc[2] = v,
            off_fwlthtl0 => self.l0 = v,
            off_fwlthtl1 => self.l1 = v,
            off_fwlthtl2 => self.l2 = v,
            off_fwlthtl3 => self.l3_w = v,
            off_fwlthtl4 => self.l4 = v,
            off_fwlthtl7 => self.l7 = v,
            off_fwlthtl80 => self.l80 = v,
            off_fwlthtl9 => self.l9 = v,
            off_fwlthtim => self.tim = v | fwlthtim_ready,
            else => {},
        }
    }
};

const good: l3.Cfg = .{ .port_count = 3, .mtu_bytes = 1500, .promiscuous = 1 };

test "open refuses zero ports, then a zero MTU, and leaves the switch closed" {
    var hw = MockHw{};
    var state: l3.HwState = .{};
    try std.testing.expectError(error.InvalidArg, state.open(&hw, .{ .port_count = 0, .mtu_bytes = 0, .promiscuous = 0 }));
    try std.testing.expectError(error.InvalidArg, state.open(&hw, .{ .port_count = 1, .mtu_bytes = 0, .promiscuous = 0 }));
    try std.testing.expect(!state.opened);
    try std.testing.expectEqual(@as(u32, 0), hw.writes);
}

test "open records promiscuous mode, configures FWPC0n/FWLTHTIM, and refuses a second open" {
    var hw = MockHw{};
    var state: l3.HwState = .{};
    try state.open(&hw, good);
    try std.testing.expect(state.opened and state.promiscuous);
    try std.testing.expect((hw.tim & l3.fwlthtim_ready) != 0);
    try std.testing.expectEqual(l3.fwpc0_lthta | l3.fwpc0_ip4ue | l3.fwpc0_ip4te | l3.fwpc0_ip4oe, hw.fwpc[0]);
    try std.testing.expectError(error.Exists, state.open(&hw, good));
}

test "close clears FWPC0n L3 bits, resets flags, and refuses a second close" {
    var hw = MockHw{};
    var state: l3.HwState = .{};
    try state.open(&hw, good);
    try state.close(&hw);
    try std.testing.expect(!state.opened and !state.promiscuous);
    try std.testing.expectEqual(@as(u32, 0), hw.fwpc[0]);
    try std.testing.expectError(error.InvalidState, state.close(&hw));
}

test "cfg and route match the C header layouts" {
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(l3.Cfg));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(l3.Cfg, "mtu_bytes"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(l3.Cfg, "promiscuous"));
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(l3.Route));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(l3.Route, "egress_port"));
}

test "MFWD L3 HwState programs real R_MFWD FWLTHTL0..9 registers and performs longest-prefix routing" {
    var hw = MockHw{};
    var st = l3.HwState{};
    try st.open(&hw, .{ .port_count = 3, .mtu_bytes = 1500, .promiscuous = 0 });
    try std.testing.expectEqual(
        l3.fwpc0_lthta | l3.fwpc0_lthrus | l3.fwpc0_ip4ue | l3.fwpc0_ip4te | l3.fwpc0_ip4oe,
        hw.fwpc[0],
    );

    try st.routeAdd(&hw, .{ .dst_ip = 0x0A00_0000, .mask = 0xFF00_0000, .egress_port = 1 });
    try std.testing.expectEqual(@as(u32, 0x0A00_0000), hw.l1);
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), hw.l2);
    try std.testing.expectEqual(l3.fwlthtl0_fmt_ipv4_other, hw.l0);
    try std.testing.expectEqual(@as(u32, 1 << 1), hw.l9);

    try st.routeAdd(&hw, .{ .dst_ip = 0x0A01_0200, .mask = 0xFFFF_FF00, .egress_port = 2 });
    try std.testing.expectEqual(@as(?u8, 2), st.lookup(0x0A01_0205));
    try std.testing.expectEqual(@as(?u8, 1), st.lookup(0x0A09_0001));
    try std.testing.expectEqual(@as(?u8, null), st.lookup(0xC0A8_0101));
    try std.testing.expectError(error.InvalidArg, st.routeAdd(&hw, .{ .dst_ip = 1, .mask = 0xFFFF_FFFF, .egress_port = 3 }));

    try st.routeDelete(&hw, 0x0A01_0200, 0xFFFF_FF00);
    try std.testing.expectEqual(l3.fwlthtl0_fmt_ipv4_other | l3.fwlthtl0_lthed, hw.l0);
    try std.testing.expectEqual(@as(u32, 0), hw.l9);
    try std.testing.expectEqual(@as(?u8, 1), st.lookup(0x0A01_0205));
    try st.close(&hw);
    try std.testing.expectEqual(@as(u32, 0), hw.fwpc[0]);
}
