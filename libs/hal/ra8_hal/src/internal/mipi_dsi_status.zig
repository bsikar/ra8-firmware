//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI DSI-2 status and IRQ-enable surface (RA8FW-648): ISR/LINKSR reads,
//! status clears, ack/error report, receive-result slots, payload read,
//! tearing-effect events and per-source interrupt enables, ported from
//! ra8_mipi_dsi_dispatch. Registers and logging go through a `dsi` ops
//! value (offsets from the DSI base) so host tests can use a fake.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const no_data: u16 = 0x10A;
pub const null_ptr: u16 = 0x504;

pub const off_isr: u16 = 0x000;
pub const off_linksr: u16 = 0x010;
pub const off_rxsr: u16 = 0x200;
pub const off_rxscr: u16 = 0x204;
const off_rxier: u16 = 0x208;
const off_akepacmsr: u16 = 0x224;
const off_akepscr: u16 = 0x228;
const off_rxrssr: u16 = 0x230;
const off_rxrsscr: u16 = 0x234;
pub const off_rxrinfoowscr: u16 = 0x23C;
const off_rxrss0r: u16 = 0x240;
pub const off_rxppd0r: u16 = 0x2C0;
pub const off_ferrscr: u16 = 0x304;
const off_ferrier: u16 = 0x308;
pub const off_plscr: u16 = 0x324;
const off_plier: u16 = 0x328;
pub const off_vmscr: u16 = 0x414;
const off_vmier: u16 = 0x418;
pub const off_sqch0scr: u16 = 0x5D4;
const off_sqch0ier: u16 = 0x5D8;
pub const off_sqch1scr: u16 = 0x614;
const off_sqch1ier: u16 = 0x618;

pub const isr_sq0: u32 = 1 << 0;
pub const isr_sq1: u32 = 1 << 4;
pub const isr_vm: u32 = 1 << 8;
pub const isr_rcv: u32 = 1 << 12;
pub const isr_ferr: u32 = 1 << 16;
pub const isr_ppi: u32 = 1 << 20;

pub const sqch_clear_all: u32 = 0x7D09_0110;
pub const vmsr_clear_all: u32 = 0x00D0_0111;
pub const rxsr_clear_all: u32 = 0x57F7_E507;
pub const ferrsr_clear_all: u32 = 0x001F_0007;
pub const plsr_clear_all: u32 = 0x3F00_3000;

const rxsr_te_mask: u32 = (1 << 13) | (1 << 15);
pub const rx_slots: u8 = 4;
pub const payload_max: u16 = 16;

/// `ra8_mipi_dsi_event_t` values (1-byte enum).
pub const event_seq0: u8 = 0;
pub const event_seq1: u8 = 1;
pub const event_video: u8 = 2;
pub const event_receive: u8 = 3;
pub const event_fatal: u8 = 4;
pub const event_phy: u8 = 5;

/// Mirrors `ra8_mipi_dsi_link_status_t` (5 B).
pub const LinkStatus = extern struct {
    sequence_ch0_running: bool = false,
    sequence_ch1_running: bool = false,
    video_running: bool = false,
    hs_busy: bool = false,
    lp_busy: bool = false,
};

/// Mirrors `ra8_mipi_dsi_ack_error_t` (4 B, vc at offset 2).
pub const AckError = extern struct {
    error_report: u16 = 0,
    virtual_channel: u8 = 0,
};

/// Mirrors `ra8_mipi_dsi_rx_result_t` (12 B).
pub const RxResult = extern struct {
    data: [2]u8 = @splat(0),
    cmd_id: u8 = 0,
    virtual_channel: u8 = 0,
    long_packet: bool = false,
    rx_success: bool = false,
    rx_fatal_error: bool = false,
    rx_fail: bool = false,
    rx_packet_data_fail: bool = false,
    rx_correctable_error: bool = false,
    rx_ack_and_error: bool = false,
    info_overwritten: bool = false,
};

fn bit(v: u32, comptime n: u5) bool {
    return v & (@as(u32, 1) << n) != 0;
}

pub fn getStatus(dsi: anytype, out: ?*u32) u16 {
    const o = out orelse {
        dsi.err("out_mask must not be nullptr");
        return null_ptr;
    };
    o.* = dsi.read32(off_isr);
    return ok;
}

pub fn linkStatusGet(dsi: anytype, out: ?*LinkStatus) u16 {
    const o = out orelse {
        dsi.err("out_status must not be nullptr");
        return null_ptr;
    };
    const v = dsi.read32(off_linksr);
    o.* = .{
        .sequence_ch0_running = bit(v, 0),
        .sequence_ch1_running = bit(v, 4),
        .video_running = bit(v, 8),
        .hs_busy = bit(v, 12),
        .lp_busy = bit(v, 13),
    };
    return ok;
}

const ClearEntry = struct { isr: u32, off: u16, value: u32 };
const clear_table = [_]ClearEntry{
    .{ .isr = isr_sq0, .off = off_sqch0scr, .value = sqch_clear_all },
    .{ .isr = isr_sq1, .off = off_sqch1scr, .value = sqch_clear_all },
    .{ .isr = isr_vm, .off = off_vmscr, .value = vmsr_clear_all },
    .{ .isr = isr_rcv, .off = off_rxscr, .value = rxsr_clear_all },
    .{ .isr = isr_ferr, .off = off_ferrscr, .value = ferrsr_clear_all },
    .{ .isr = isr_ppi, .off = off_plscr, .value = plsr_clear_all },
};

pub fn clearStatus(dsi: anytype, mask: u32) u16 {
    for (clear_table) |e| {
        if (mask & e.isr != 0) dsi.write32(e.off, e.value);
    }
    return ok;
}

pub fn ackErrorGet(dsi: anytype, out: ?*AckError) u16 {
    const o = out orelse {
        dsi.err("out_err must not be nullptr");
        return null_ptr;
    };
    const v = dsi.read32(off_akepacmsr);
    o.error_report = @truncate(v);
    o.virtual_channel = @truncate(((v & 0x000F_0000) >> 16) & 0x3);
    dsi.write32(off_akepscr, v);
    return ok;
}

fn decodeRx(raw: u32) RxResult {
    return .{
        .data = .{ @truncate(raw), @truncate(raw >> 8) },
        .cmd_id = @truncate((raw & 0x003F_0000) >> 16),
        .virtual_channel = @truncate((raw & 0x00C0_0000) >> 22),
        .long_packet = bit(raw, 24),
        .rx_success = bit(raw, 25),
        .rx_fatal_error = bit(raw, 26),
        .rx_fail = bit(raw, 27),
        .rx_packet_data_fail = bit(raw, 28),
        .rx_correctable_error = bit(raw, 29),
        .rx_ack_and_error = bit(raw, 30),
        .info_overwritten = bit(raw, 31),
    };
}

pub fn rxResultGet(dsi: anytype, slot: u8, out: ?*RxResult) u16 {
    const o = out orelse {
        dsi.err("out_result must not be nullptr");
        return null_ptr;
    };
    if (slot >= rx_slots) return invalid_arg;
    const valid_bit = @as(u32, 1) << @as(u5, @intCast(slot));
    if (dsi.read32(off_rxrssr) & valid_bit == 0) return no_data;
    const raw = dsi.read32(off_rxrss0r + @as(u16, slot) * 4);
    o.* = decodeRx(raw);
    dsi.write32(off_rxrsscr, valid_bit);
    dsi.write32(off_rxrinfoowscr, valid_bit);
    return ok;
}

pub fn rxPayloadRead(dsi: anytype, dest: ?[*]u8, max_len: u16, out_len: ?*u16) u16 {
    const d = dest orelse {
        dsi.err("dest must not be nullptr");
        return null_ptr;
    };
    const n = out_len orelse {
        dsi.err("out_len must not be nullptr");
        return null_ptr;
    };
    var words: [4]u32 = undefined;
    for (&words, 0..) |*w, i| w.* = dsi.read32(off_rxppd0r + @as(u16, @intCast(i)) * 4);
    const eff = @min(max_len, payload_max);
    var i: u16 = 0;
    while (i < eff) : (i += 1) {
        const shift: u5 = @intCast((i % 4) * 8);
        d[i] = @truncate(words[i / 4] >> shift);
    }
    n.* = eff;
    return ok;
}

pub fn teEventPending(dsi: anytype, out: ?*bool) u16 {
    const o = out orelse {
        dsi.err("out_pending must not be nullptr");
        return null_ptr;
    };
    o.* = dsi.read32(off_rxsr) & rxsr_te_mask != 0;
    return ok;
}

pub fn teEventClear(dsi: anytype) u16 {
    dsi.write32(off_rxscr, rxsr_te_mask);
    return ok;
}

fn ierOffset(event: u8) ?u16 {
    return switch (event) {
        event_seq0 => off_sqch0ier,
        event_seq1 => off_sqch1ier,
        event_video => off_vmier,
        event_receive => off_rxier,
        event_fatal => off_ferrier,
        event_phy => off_plier,
        else => null,
    };
}

pub fn irqEnable(dsi: anytype, event: u8, mask: u32, enable: bool) u16 {
    const off = ierOffset(event) orelse return invalid_arg;
    const cur = dsi.read32(off);
    dsi.write32(off, if (enable) cur | mask else cur & ~mask);
    return ok;
}

const std = @import("std");
const st = @This();

const Fake = struct {
    regs: [0x620 / 4]u32 = @splat(0),
    errs: u8 = 0,

    pub fn read32(f: *Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
    pub fn write32(f: *Fake, off: u16, value: u32) void {
        f.regs[off / 4] = value;
    }
    pub fn err(f: *Fake, _: [:0]const u8) void {
        f.errs += 1;
    }
    fn set(f: *Fake, off: u16, value: u32) void {
        f.regs[off / 4] = value;
    }
    fn reg(f: *const Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
};

test "get_status reads ISR and rejects null" {
    var f = Fake{};
    f.set(st.off_isr, 0x0010_1011);
    var out: u32 = 0;
    try std.testing.expectEqual(st.ok, st.getStatus(&f, &out));
    try std.testing.expectEqual(@as(u32, 0x0010_1011), out);
    try std.testing.expectEqual(st.null_ptr, st.getStatus(&f, null));
    try std.testing.expectEqual(@as(u8, 1), f.errs);
}

test "link_status_get decodes LINKSR bits" {
    var f = Fake{};
    f.set(st.off_linksr, (1 << 4) | (1 << 13));
    var out: st.LinkStatus = undefined;
    try std.testing.expectEqual(st.ok, st.linkStatusGet(&f, &out));
    try std.testing.expect(!out.sequence_ch0_running);
    try std.testing.expect(out.sequence_ch1_running);
    try std.testing.expect(!out.video_running);
    try std.testing.expect(!out.hs_busy);
    try std.testing.expect(out.lp_busy);
    try std.testing.expectEqual(st.null_ptr, st.linkStatusGet(&f, null));
}

test "clear_status writes only the selected clear registers" {
    var f = Fake{};
    try std.testing.expectEqual(st.ok, st.clearStatus(&f, st.isr_sq1 | st.isr_rcv | st.isr_ppi));
    try std.testing.expectEqual(@as(u32, 0), f.reg(st.off_sqch0scr));
    try std.testing.expectEqual(st.sqch_clear_all, f.reg(st.off_sqch1scr));
    try std.testing.expectEqual(@as(u32, 0), f.reg(st.off_vmscr));
    try std.testing.expectEqual(st.rxsr_clear_all, f.reg(st.off_rxscr));
    try std.testing.expectEqual(@as(u32, 0), f.reg(st.off_ferrscr));
    try std.testing.expectEqual(st.plsr_clear_all, f.reg(st.off_plscr));
}

test "ack_error_get splits report and VC, then write-clears" {
    var f = Fake{};
    f.set(st.off_akepacmsr, 0x000E_ABCD);
    var out: st.AckError = undefined;
    try std.testing.expectEqual(st.ok, st.ackErrorGet(&f, &out));
    try std.testing.expectEqual(@as(u16, 0xABCD), out.error_report);
    try std.testing.expectEqual(@as(u8, 2), out.virtual_channel);
    try std.testing.expectEqual(@as(u32, 0x000E_ABCD), f.reg(st.off_akepscr));
}

test "decodeRx unpacks every RXRSS field" {
    const r = st.decodeRx(0xA5C0_1234 | (0x2A << 16));
    try std.testing.expectEqual(@as(u8, 0x34), r.data[0]);
    try std.testing.expectEqual(@as(u8, 0x12), r.data[1]);
    try std.testing.expectEqual(@as(u8, 0x2A), r.cmd_id);
    try std.testing.expectEqual(@as(u8, 3), r.virtual_channel);
    try std.testing.expect(r.long_packet);
    try std.testing.expect(!r.rx_success);
    try std.testing.expect(r.rx_fatal_error);
    try std.testing.expect(!r.rx_fail);
    try std.testing.expect(!r.rx_packet_data_fail);
    try std.testing.expect(r.rx_correctable_error);
    try std.testing.expect(!r.rx_ack_and_error);
    try std.testing.expect(r.info_overwritten);
}

test "rx_result_get: bad slot, empty slot, valid slot" {
    var f = Fake{};
    var out: st.RxResult = undefined;
    try std.testing.expectEqual(st.invalid_arg, st.rxResultGet(&f, 4, &out));
    try std.testing.expectEqual(st.no_data, st.rxResultGet(&f, 2, &out));
    f.set(st.off_rxrssr, 1 << 2);
    f.set(st.off_rxrss0r + 8, 0x0200_0077);
    try std.testing.expectEqual(st.ok, st.rxResultGet(&f, 2, &out));
    try std.testing.expectEqual(@as(u8, 0x77), out.data[0]);
    try std.testing.expect(out.rx_success);
    try std.testing.expectEqual(@as(u32, 1 << 2), f.reg(st.off_rxrsscr));
    try std.testing.expectEqual(@as(u32, 1 << 2), f.reg(st.off_rxrinfoowscr));
    try std.testing.expectEqual(st.null_ptr, st.rxResultGet(&f, 0, null));
}

test "rx_payload_read copies little-endian bytes capped at 16" {
    var f = Fake{};
    for (0..4) |i| f.set(st.off_rxppd0r + @as(u16, @intCast(i)) * 4, 0x0302_0100 + @as(u32, @intCast(i)) * 0x0404_0404);
    var buf: [20]u8 = @splat(0xEE);
    var n: u16 = 0;
    try std.testing.expectEqual(st.ok, st.rxPayloadRead(&f, &buf, 20, &n));
    try std.testing.expectEqual(@as(u16, 16), n);
    for (0..16) |i| try std.testing.expectEqual(@as(u8, @intCast(i)), buf[i]);
    try std.testing.expectEqual(@as(u8, 0xEE), buf[16]);
    try std.testing.expectEqual(st.ok, st.rxPayloadRead(&f, &buf, 3, &n));
    try std.testing.expectEqual(@as(u16, 3), n);
    try std.testing.expectEqual(st.null_ptr, st.rxPayloadRead(&f, null, 3, &n));
    try std.testing.expectEqual(st.null_ptr, st.rxPayloadRead(&f, &buf, 3, null));
}

test "te_event pending and clear" {
    var f = Fake{};
    var pending = true;
    try std.testing.expectEqual(st.ok, st.teEventPending(&f, &pending));
    try std.testing.expect(!pending);
    f.set(st.off_rxsr, 1 << 15);
    try std.testing.expectEqual(st.ok, st.teEventPending(&f, &pending));
    try std.testing.expect(pending);
    try std.testing.expectEqual(st.ok, st.teEventClear(&f));
    try std.testing.expectEqual(st.rxsr_te_mask, f.reg(st.off_rxscr));
    try std.testing.expectEqual(st.null_ptr, st.teEventPending(&f, null));
}

test "irq_enable sets and clears bits per event, rejects unknown" {
    var f = Fake{};
    const cases = [_][2]u16{
        .{ st.event_seq0, st.off_sqch0ier }, .{ st.event_seq1, st.off_sqch1ier },
        .{ st.event_video, st.off_vmier },   .{ st.event_receive, st.off_rxier },
        .{ st.event_fatal, st.off_ferrier }, .{ st.event_phy, st.off_plier },
    };
    for (cases) |c| {
        f.set(c[1], 0x10);
        try std.testing.expectEqual(st.ok, st.irqEnable(&f, @intCast(c[0]), 0x3, true));
        try std.testing.expectEqual(@as(u32, 0x13), f.reg(c[1]));
        try std.testing.expectEqual(st.ok, st.irqEnable(&f, @intCast(c[0]), 0x11, false));
        try std.testing.expectEqual(@as(u32, 0x02), f.reg(c[1]));
    }
    try std.testing.expectEqual(st.invalid_arg, st.irqEnable(&f, 6, 1, true));
}
