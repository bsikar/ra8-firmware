//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure core of the USB PAL: the per-endpoint packet ring, the two
//! MC/DC-promoted predicates, and the INTSTS0 -> PAL event
//! translation. Nothing here touches the C ABI, the ra8_usb driver, or
//! the logger, so every rule is testable on its own.

const std = @import("std");

// =============================================================================
// Limits (mirror ra8_usb_pal_limits_t and the private ring dimensions)
// =============================================================================

pub const ep_max: u8 = 10;
pub const ep0_max_packet: u16 = 64;
const bulk_max_fs: u16 = 64;
const bulk_max_hs: u16 = 512;
pub const xfer_max: u16 = 1024;
pub const ep_addr_mask: u8 = 0x7F;

const ep_table_len: u16 = 11;
pub const ring_slots: u16 = 4;
pub const pkt_max: u16 = 1024;

// =============================================================================
// Enumerations carried across the C ABI
// =============================================================================

const EpDir = enum(u8) { out = 0, in = 1 };
const EpType = enum(u8) { control = 0, iso = 1, bulk = 2, intr = 3 };

pub const PalState = enum(u8) {
    detached = 0,
    attached = 1,
    default = 2,
    addressed = 3,
    configd = 4,
    suspended = 5,
};

pub const Speed = enum(u8) { fs = 0, hs = 1 };

pub const event_none: u16 = 0x0000;
const event_reset: u16 = 0x0001;
const event_suspend: u16 = 0x0002;
const event_resume: u16 = 0x0004;
const event_setup: u16 = 0x0008;
pub const event_ep_in: u16 = 0x0010;
const event_ep_out: u16 = 0x0020;
const event_sof: u16 = 0x0040;
const event_attach: u16 = 0x0080;
const event_detach: u16 = 0x0100;
pub const event_error: u16 = 0x8000;

comptime {
    std.debug.assert(@sizeOf(EpDir) == 1);
    std.debug.assert(@sizeOf(EpType) == 1);
    std.debug.assert(@sizeOf(PalState) == 1);
    std.debug.assert(@sizeOf(Speed) == 1);
    std.debug.assert(pkt_max == xfer_max);
    std.debug.assert(ep_table_len == @as(u16, ep_max) + 1);
}

// =============================================================================
// Promoted predicates (the C exposes these so MC/DC vectors can drive them)
// =============================================================================

/// Dispatch gate for the ra8_usb event handler: a callback must be installed
/// AND the translated mask must be something other than "no event".
pub fn shouldDispatchEvent(event_fn: ?*const anyopaque, mask: u16, none_value: u16) bool {
    return (event_fn != null) and (mask != none_value);
}

/// Endpoint-number reject predicate. EP0 is reserved (the PAL's table is
/// 1-based for callers) and anything above `limit` has no slot.
pub fn epOutOfRange(ep_addr: u8, limit: u8) bool {
    return (ep_addr == 0) or (ep_addr > limit);
}

/// INTSTS0 layout the translation reads (HUM Ch 36.2.14). Positions are bit
/// indices; the field values are already shifted for a masked compare.
pub const intsts0 = struct {
    pub const bit_brdy: u4 = 8;
    pub const bit_nrdy: u4 = 9;
    pub const bit_bemp: u4 = 10;
    pub const bit_ctrt: u4 = 11;
    pub const bit_dvst: u4 = 12;
    pub const bit_sofr: u4 = 13;
    pub const bit_rsme: u4 = 14;
    pub const bit_vbse: u4 = 15;

    pub const mask_ctsq: u16 = 0x0007;
    pub const mask_valid: u16 = 0x0008;
    pub const mask_dvsq: u16 = 0x0070;
    pub const mask_vbsts: u16 = 0x0080;

    pub const dvsq_default: u16 = 0x0010;
    pub const dvsq_suspend: u16 = 0x0040;
    pub const ctsq_sqer: u16 = 0x0006;

    fn raised(snapshot: u16, position: u4) bool {
        return (snapshot & (@as(u16, 1) << position)) != 0;
    }
};

/// DVSQ half of a device-state transition. The suspend flag rides alongside
/// the three-bit state, so it is tested first; Default is the post-bus-reset
/// state. Powered, Address and Configured have no bit in the taxonomy, so
/// they translate to nothing and the caller stays silent rather than
/// reporting a state change it cannot name.
fn dvsqEvent(snapshot: u16) u16 {
    if ((snapshot & intsts0.dvsq_suspend) != 0) return event_suspend;
    if ((snapshot & intsts0.mask_dvsq) == intsts0.dvsq_default) return event_reset;
    return event_none;
}

/// CTRT half of a control-transfer stage transition. A transition means a
/// SETUP packet only while VALID is still latched: the SETUP readers clear
/// VALID once they drain the request registers, so a transition with VALID
/// already gone is a data or status step. CTSQ == SQER is the hardware's own
/// sequence-error report, the one control-path condition called an error.
fn ctrtEvent(snapshot: u16) u16 {
    var evt: u16 = event_none;
    if ((snapshot & intsts0.mask_valid) != 0) evt |= event_setup;
    if ((snapshot & intsts0.mask_ctsq) == intsts0.ctsq_sqer) evt |= event_error;
    return evt;
}

/// Raw INTSTS0 snapshot -> PAL event mask, one arm per source bit. Bits are
/// ORed, so one snapshot can raise several at once. BRDY is the coarse arm:
/// it asserts for either direction and reports as `event_ep_out`, because
/// resolving it per pipe needs BRDYSTS, which the PAL is never given.
pub fn translateEvent(snapshot: u16) u16 {
    var evt: u16 = event_none;
    if (intsts0.raised(snapshot, intsts0.bit_sofr)) evt |= event_sof;
    if (intsts0.raised(snapshot, intsts0.bit_rsme)) evt |= event_resume;
    if (intsts0.raised(snapshot, intsts0.bit_vbse)) {
        evt |= if ((snapshot & intsts0.mask_vbsts) != 0) event_attach else event_detach;
    }
    if (intsts0.raised(snapshot, intsts0.bit_dvst)) evt |= dvsqEvent(snapshot);
    if (intsts0.raised(snapshot, intsts0.bit_ctrt)) evt |= ctrtEvent(snapshot);
    if (intsts0.raised(snapshot, intsts0.bit_brdy)) evt |= event_ep_out;
    if (intsts0.raised(snapshot, intsts0.bit_bemp)) evt |= event_ep_in;
    if (intsts0.raised(snapshot, intsts0.bit_nrdy)) evt |= event_error;
    return evt;
}

/// Strip the USB descriptor direction bit so callers may pass either the
/// descriptor form (0x83) or the bare endpoint number (3).
pub fn maskEpAddr(ep_addr: u8) u8 {
    return ep_addr & ep_addr_mask;
}

/// `ra8_usb_pal_init` accepts exactly the two controller selectors.
pub fn speedValid(raw: u8) bool {
    return raw == @backingInt(Speed.fs) or raw == @backingInt(Speed.hs);
}

/// Direction byte carried into `ra8_usb_pal_ep_open` by value.
pub fn dirValid(raw: u8) bool {
    return raw == @backingInt(EpDir.out) or raw == @backingInt(EpDir.in);
}

/// Transfer type plus packet-size rule, exactly the C's single `if`.
pub fn typeAndPacketValid(raw_type: u8, max_packet: u16) bool {
    return !(raw_type > @backingInt(EpType.intr) or max_packet == 0 or max_packet > xfer_max);
}

// =============================================================================
// Per-endpoint ring
// =============================================================================

pub const Packet = struct {
    len: u16 = 0,
    data: [pkt_max]u8 = undefined,
};

const PushFault = error{Full};
const PopFault = error{Empty};

const EpSlot = struct {
    opened: bool = false,
    dir: EpDir = .out,
    type: EpType = .control,
    max_packet: u16 = 0,
    head: u16 = 0,
    tail: u16 = 0,
    count: u16 = 0,
    ring: [ring_slots]Packet = @splat(.{}),

    /// Cursor + length reset. Leaves payload bytes alone, as the C did.
    pub fn resetRing(self: *EpSlot) void {
        self.head = 0;
        self.tail = 0;
        self.count = 0;
        for (&self.ring) |*pkt| pkt.len = 0;
    }

    /// Full reset to the unopened OUT/control defaults.
    pub fn reset(self: *EpSlot) void {
        self.opened = false;
        self.dir = .out;
        self.type = .control;
        self.max_packet = 0;
        self.resetRing();
    }

    pub fn open(self: *EpSlot, dir: EpDir, ep_type: EpType, max_packet: u16) void {
        self.opened = true;
        self.dir = dir;
        self.type = ep_type;
        self.max_packet = max_packet;
        self.resetRing();
    }

    pub fn isFull(self: *const EpSlot) bool {
        return self.count >= ring_slots;
    }

    pub fn isEmpty(self: *const EpSlot) bool {
        return self.count == 0;
    }

    /// Queue one packet. `data` may be empty (zero-length packet is legal).
    pub fn push(self: *EpSlot, data: []const u8) PushFault!void {
        if (self.isFull()) return PushFault.Full;
        const pkt = &self.ring[self.tail];
        for (data, 0..) |byte, i| pkt.data[i] = byte;
        pkt.len = @intCast(data.len);
        self.tail = (self.tail + 1) % ring_slots;
        self.count += 1;
    }

    /// Pop the head packet into `out`, truncating to `out.len`. Returns the
    /// number of bytes written.
    pub fn pop(self: *EpSlot, out: []u8) PopFault!u16 {
        if (self.isEmpty()) return PopFault.Empty;
        const pkt = &self.ring[self.head];
        const n: u16 = if (pkt.len < out.len) pkt.len else @intCast(out.len);
        var i: u16 = 0;
        while (i < n) : (i += 1) out[i] = pkt.data[i];
        pkt.len = 0;
        self.head = (self.head + 1) % ring_slots;
        self.count -= 1;
        return n;
    }
};

pub const Table = struct {
    eps: [ep_table_len]EpSlot = @splat(.{}),

    pub fn resetAll(self: *Table) void {
        for (&self.eps) |*slot| slot.reset();
    }

    pub fn at(self: *Table, ep_addr: u8) *EpSlot {
        return &self.eps[ep_addr];
    }
};

// --- tests ---

test {
    _ = @import("descriptor.zig");
    _ = @import("compose.zig");
    _ = @import("device_open.zig");
}

test "shouldDispatchEvent: both conditions true dispatches" {
    var sink: u8 = 0;
    try std.testing.expect(shouldDispatchEvent(&sink, 0x0001, 0x0000));
}

test "shouldDispatchEvent: null callback blocks (MC/DC condition 1)" {
    try std.testing.expect(!shouldDispatchEvent(null, 0x0001, 0x0000));
}

test "shouldDispatchEvent: mask equal to none blocks (MC/DC condition 2)" {
    var sink: u8 = 0;
    try std.testing.expect(!shouldDispatchEvent(&sink, 0x0000, 0x0000));
}

test "shouldDispatchEvent: none_value is a parameter, not a constant" {
    var sink: u8 = 0;
    try std.testing.expect(!shouldDispatchEvent(&sink, 0x8000, 0x8000));
    try std.testing.expect(shouldDispatchEvent(&sink, 0x0000, 0x8000));
}

test "epOutOfRange: in-range endpoint accepted" {
    try std.testing.expect(!epOutOfRange(1, 10));
    try std.testing.expect(!epOutOfRange(10, 10));
}

test "epOutOfRange: endpoint zero rejected (MC/DC condition 1)" {
    try std.testing.expect(epOutOfRange(0, 10));
}

test "epOutOfRange: above limit rejected (MC/DC condition 2)" {
    try std.testing.expect(epOutOfRange(11, 10));
}

test "epOutOfRange: every 8-bit address against the PAL limit" {
    var addr: u16 = 0;
    while (addr <= 255) : (addr += 1) {
        const byte: u8 = @intCast(addr);
        const expected = (byte == 0) or (byte > ep_max);
        try std.testing.expectEqual(expected, epOutOfRange(byte, ep_max));
    }
}

test "translateEvent: a zero snapshot names nothing" {
    try std.testing.expectEqual(event_none, translateEvent(0));
}

test "translateEvent: one arm per edge bit" {
    const bits = intsts0;
    const cases = [_]struct { snapshot: u16, expected: u16 }{
        .{ .snapshot = @as(u16, 1) << bits.bit_sofr, .expected = event_sof },
        .{ .snapshot = @as(u16, 1) << bits.bit_rsme, .expected = event_resume },
        .{ .snapshot = @as(u16, 1) << bits.bit_bemp, .expected = event_ep_in },
        .{ .snapshot = @as(u16, 1) << bits.bit_brdy, .expected = event_ep_out },
        .{ .snapshot = @as(u16, 1) << bits.bit_nrdy, .expected = event_error },
    };
    for (cases) |case| {
        try std.testing.expectEqual(case.expected, translateEvent(case.snapshot));
    }
}

test "translateEvent: VBSE reads the cable from VBSTS" {
    const vbse = @as(u16, 1) << intsts0.bit_vbse;
    try std.testing.expectEqual(
        event_attach,
        translateEvent(vbse | intsts0.mask_vbsts),
    );
    try std.testing.expectEqual(event_detach, translateEvent(vbse));
}

test "translateEvent: DVST names only suspend and reset" {
    const dvst = @as(u16, 1) << intsts0.bit_dvst;
    try std.testing.expectEqual(
        event_reset,
        translateEvent(dvst | intsts0.dvsq_default),
    );
    try std.testing.expectEqual(
        event_suspend,
        translateEvent(dvst | intsts0.dvsq_suspend),
    );
    // Suspend rides alongside the state, so it wins over Configured.
    try std.testing.expectEqual(
        event_suspend,
        translateEvent(dvst | intsts0.dvsq_suspend | 0x0030),
    );
    // Address, Configured and Powered have no bit in the taxonomy.
    for ([_]u16{ 0x0020, 0x0030, 0x0000 }) |state| {
        try std.testing.expectEqual(event_none, translateEvent(dvst | state));
    }
    // A DVSQ value with no transition bit reports nothing at all.
    try std.testing.expectEqual(event_none, translateEvent(intsts0.dvsq_default));
}

test "translateEvent: CTRT reports SETUP only while VALID is latched" {
    const ctrt = @as(u16, 1) << intsts0.bit_ctrt;
    try std.testing.expectEqual(
        event_setup,
        translateEvent(ctrt | intsts0.mask_valid),
    );
    try std.testing.expectEqual(event_none, translateEvent(ctrt));
    try std.testing.expectEqual(event_none, translateEvent(intsts0.mask_valid));
    try std.testing.expectEqual(
        event_error,
        translateEvent(ctrt | intsts0.ctsq_sqer),
    );
    try std.testing.expectEqual(
        event_setup | event_error,
        translateEvent(ctrt | intsts0.mask_valid | intsts0.ctsq_sqer),
    );
    // A benign data stage (CTSQ = control read data) is not an error.
    try std.testing.expectEqual(event_none, translateEvent(ctrt | 0x0001));
}

test "translateEvent: one snapshot can raise several bits" {
    const bits = intsts0;
    const snapshot = (@as(u16, 1) << bits.bit_sofr) |
        (@as(u16, 1) << bits.bit_bemp) |
        (@as(u16, 1) << bits.bit_dvst) | bits.dvsq_default;
    try std.testing.expectEqual(
        event_sof | event_ep_in | event_reset,
        translateEvent(snapshot),
    );
}

test "maskEpAddr: descriptor form and bare number collapse" {
    try std.testing.expectEqual(@as(u8, 3), maskEpAddr(0x83));
    try std.testing.expectEqual(@as(u8, 3), maskEpAddr(3));
    try std.testing.expectEqual(@as(u8, 0), maskEpAddr(0x80));
    try std.testing.expectEqual(@as(u8, 0x7F), maskEpAddr(0xFF));
}

test "speedValid: only the two controller selectors" {
    try std.testing.expect(speedValid(0));
    try std.testing.expect(speedValid(1));
    try std.testing.expect(!speedValid(2));
    try std.testing.expect(!speedValid(255));
}

test "dirValid: only OUT and IN" {
    try std.testing.expect(dirValid(0));
    try std.testing.expect(dirValid(1));
    try std.testing.expect(!dirValid(2));
    try std.testing.expect(!dirValid(200));
}

test "typeAndPacketValid: accepts the four transfer types at a legal size" {
    var raw: u8 = 0;
    while (raw <= 3) : (raw += 1) {
        try std.testing.expect(typeAndPacketValid(raw, 64));
    }
}

test "typeAndPacketValid: rejects a type above intr" {
    try std.testing.expect(!typeAndPacketValid(4, 64));
    try std.testing.expect(!typeAndPacketValid(255, 64));
}

test "typeAndPacketValid: rejects zero and oversize packets" {
    try std.testing.expect(!typeAndPacketValid(2, 0));
    try std.testing.expect(typeAndPacketValid(2, xfer_max));
    try std.testing.expect(!typeAndPacketValid(2, xfer_max + 1));
}

test "slot defaults are unopened OUT/control" {
    const slot = EpSlot{};
    try std.testing.expect(!slot.opened);
    try std.testing.expectEqual(EpDir.out, slot.dir);
    try std.testing.expectEqual(EpType.control, slot.type);
    try std.testing.expectEqual(@as(u16, 0), slot.max_packet);
    try std.testing.expect(slot.isEmpty());
}

test "open records the configuration and empties the ring" {
    var slot = EpSlot{};
    try slot.push(&[_]u8{ 1, 2, 3 });
    slot.open(.in, .bulk, 512);
    try std.testing.expect(slot.opened);
    try std.testing.expectEqual(EpDir.in, slot.dir);
    try std.testing.expectEqual(EpType.bulk, slot.type);
    try std.testing.expectEqual(@as(u16, 512), slot.max_packet);
    try std.testing.expect(slot.isEmpty());
    try std.testing.expectEqual(@as(u16, 0), slot.head);
    try std.testing.expectEqual(@as(u16, 0), slot.tail);
}

test "push then pop returns the same bytes" {
    var slot = EpSlot{};
    slot.open(.in, .bulk, 64);
    try slot.push(&[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF });
    var out: [8]u8 = undefined;
    const n = try slot.pop(out[0..]);
    try std.testing.expectEqual(@as(u16, 4), n);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF }, out[0..4]);
    try std.testing.expect(slot.isEmpty());
}

test "pop truncates to the caller capacity" {
    var slot = EpSlot{};
    slot.open(.out, .bulk, 64);
    try slot.push(&[_]u8{ 1, 2, 3, 4, 5, 6 });
    var out: [3]u8 = undefined;
    const n = try slot.pop(out[0..]);
    try std.testing.expectEqual(@as(u16, 3), n);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 1, 2, 3 }, out[0..]);
    try std.testing.expect(slot.isEmpty());
}

test "zero-length packet round-trips" {
    var slot = EpSlot{};
    slot.open(.in, .intr, 8);
    try slot.push(&[_]u8{});
    var out: [4]u8 = undefined;
    const n = try slot.pop(out[0..]);
    try std.testing.expectEqual(@as(u16, 0), n);
}

test "ring holds exactly ring_slots packets" {
    var slot = EpSlot{};
    slot.open(.in, .bulk, 64);
    var i: u8 = 0;
    while (i < ring_slots) : (i += 1) {
        try slot.push(&[_]u8{i});
    }
    try std.testing.expect(slot.isFull());
    try std.testing.expectError(PushFault.Full, slot.push(&[_]u8{0xFF}));
}

test "pop on an empty ring faults" {
    var slot = EpSlot{};
    slot.open(.out, .bulk, 64);
    var out: [4]u8 = undefined;
    try std.testing.expectError(PopFault.Empty, slot.pop(out[0..]));
}

test "cursors wrap modulo ring_slots" {
    var slot = EpSlot{};
    slot.open(.in, .bulk, 64);
    var out: [4]u8 = undefined;
    var round: u8 = 0;
    while (round < 10) : (round += 1) {
        try slot.push(&[_]u8{round});
        const n = try slot.pop(out[0..]);
        try std.testing.expectEqual(@as(u16, 1), n);
        try std.testing.expectEqual(round, out[0]);
    }
    try std.testing.expect(slot.head < ring_slots);
    try std.testing.expect(slot.tail < ring_slots);
}

test "FIFO order is preserved across a full ring" {
    var slot = EpSlot{};
    slot.open(.in, .bulk, 64);
    try slot.push(&[_]u8{10});
    try slot.push(&[_]u8{20});
    try slot.push(&[_]u8{30});
    var out: [2]u8 = undefined;
    _ = try slot.pop(out[0..]);
    try std.testing.expectEqual(@as(u8, 10), out[0]);
    _ = try slot.pop(out[0..]);
    try std.testing.expectEqual(@as(u8, 20), out[0]);
    _ = try slot.pop(out[0..]);
    try std.testing.expectEqual(@as(u8, 30), out[0]);
}

test "a full-size packet fits the slot" {
    var slot = EpSlot{};
    slot.open(.in, .bulk, xfer_max);
    var payload: [pkt_max]u8 = undefined;
    for (&payload, 0..) |*byte, i| byte.* = @intCast(i & 0xFF);
    try slot.push(payload[0..]);
    var out: [pkt_max]u8 = undefined;
    const n = try slot.pop(out[0..]);
    try std.testing.expectEqual(pkt_max, n);
    try std.testing.expectEqualSlices(u8, payload[0..], out[0..]);
}

test "resetRing clears depth without unopening" {
    var slot = EpSlot{};
    slot.open(.in, .bulk, 64);
    try slot.push(&[_]u8{1});
    slot.resetRing();
    try std.testing.expect(slot.isEmpty());
    try std.testing.expect(slot.opened);
}

test "reset returns a slot to the unopened defaults" {
    var slot = EpSlot{};
    slot.open(.in, .bulk, 512);
    try slot.push(&[_]u8{1});
    slot.reset();
    try std.testing.expect(!slot.opened);
    try std.testing.expectEqual(EpDir.out, slot.dir);
    try std.testing.expectEqual(EpType.control, slot.type);
    try std.testing.expectEqual(@as(u16, 0), slot.max_packet);
    try std.testing.expect(slot.isEmpty());
}

test "table indexes every endpoint slot and resets them all" {
    var table = Table{};
    var ep: u8 = 1;
    while (ep <= ep_max) : (ep += 1) {
        table.at(ep).open(.in, .bulk, 64);
        try table.at(ep).push(&[_]u8{ep});
    }
    table.resetAll();
    ep = 0;
    while (ep < ep_table_len) : (ep += 1) {
        try std.testing.expect(!table.at(ep).opened);
        try std.testing.expect(table.at(ep).isEmpty());
    }
}

test "slots are independent" {
    var table = Table{};
    table.at(1).open(.in, .bulk, 64);
    table.at(2).open(.out, .intr, 8);
    try table.at(1).push(&[_]u8{0xA1});
    try std.testing.expect(table.at(2).isEmpty());
    try std.testing.expectEqual(@as(u16, 1), table.at(1).count);
}

test "event bit values match the public header" {
    try std.testing.expectEqual(@as(u16, 0x0000), event_none);
    try std.testing.expectEqual(@as(u16, 0x0001), event_reset);
    try std.testing.expectEqual(@as(u16, 0x0002), event_suspend);
    try std.testing.expectEqual(@as(u16, 0x0004), event_resume);
    try std.testing.expectEqual(@as(u16, 0x0008), event_setup);
    try std.testing.expectEqual(@as(u16, 0x0010), event_ep_in);
    try std.testing.expectEqual(@as(u16, 0x0020), event_ep_out);
    try std.testing.expectEqual(@as(u16, 0x0040), event_sof);
    try std.testing.expectEqual(@as(u16, 0x0080), event_attach);
    try std.testing.expectEqual(@as(u16, 0x0100), event_detach);
    try std.testing.expectEqual(@as(u16, 0x8000), event_error);
}

test "limit constants match the public header" {
    try std.testing.expectEqual(@as(u8, 10), ep_max);
    try std.testing.expectEqual(@as(u16, 64), ep0_max_packet);
    try std.testing.expectEqual(@as(u16, 64), bulk_max_fs);
    try std.testing.expectEqual(@as(u16, 512), bulk_max_hs);
    try std.testing.expectEqual(@as(u16, 1024), xfer_max);
    try std.testing.expectEqual(@as(u8, 0x7F), ep_addr_mask);
}

test "pal state enumerators match the public header" {
    try std.testing.expectEqual(@as(u8, 0), @backingInt(PalState.detached));
    try std.testing.expectEqual(@as(u8, 1), @backingInt(PalState.attached));
    try std.testing.expectEqual(@as(u8, 2), @backingInt(PalState.default));
    try std.testing.expectEqual(@as(u8, 3), @backingInt(PalState.addressed));
    try std.testing.expectEqual(@as(u8, 4), @backingInt(PalState.configd));
    try std.testing.expectEqual(@as(u8, 5), @backingInt(PalState.suspended));
}
