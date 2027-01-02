//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI DSI command path (RA8FW-630).
//! Registers and the pending-RX globals (mipi_dsi_lifecycle.zig) are reached
//! through a `dsi` ops value so host tests can use a fake register file.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const busy: u16 = 0x109;
pub const null_ptr: u16 = 0x504;

pub const off_linksr: u16 = 0x010;
const off_txppd0r: u16 = 0x160;
const off_sqch0set0r: u16 = 0x5C0;
const off_sqch1set0r: u16 = 0x600;
const off_sqch0dsc: u16 = 0x780;
const off_sqch1dsc: u16 = 0x800;

const link_sq0run: u32 = 1 << 0;
const link_sq1run: u32 = 1 << 4;
const link_vrun: u32 = 1 << 8;
const sqch_start: u32 = 1 << 0;
const sqch_chsel: u32 = 1 << 23;
const dsc_b_dtsel_seqrm: u32 = 1 << 24;
const dsc_c_finact: u32 = 1 << 0;
const dsc_c_auxop: u32 = 1 << 22;
pub const dsc_c_actcode_mask: u32 = 0xFF << 24;

pub const payload_max: u16 = 16;
pub const max_lp_bytes: u16 = 128;
pub const max_hs_bytes: u16 = 1024;
pub const vc_max: u8 = 3;
const bta_none: u8 = 0;
pub const bta_read: u8 = 2;

/// Mirrors ra8_mipi_dsi_command_t.
pub const Command = extern struct {
    cmd_id: u8 = 0,
    virtual_channel: u8 = 0,
    bta: u8 = 0,
    low_power: bool = false,
    ack_request: bool = false,
    aux_operation: bool = false,
    action_code: u8 = 0,
    tx_len: u16 = 0,
    p_tx_buffer: ?[*]const u8 = null,
    p_rx_buffer: ?[*]u8 = null,
};

/// Data types whose low nibble is above 8 are long packets.
fn isLong(cmd_id: u8) bool {
    return (cmd_id & 0x0F) > 0x08;
}

fn makeDscA(cmd: *const Command) u32 {
    var data0: u32 = 0;
    var data1: u32 = 0;
    const long = isLong(cmd.cmd_id);
    if (long) {
        data0 = cmd.tx_len & 0xFF;
        data1 = (cmd.tx_len >> 8) & 0xFF;
    } else if (cmd.p_tx_buffer) |tx| {
        if (cmd.tx_len > 0) data0 = tx[0];
        if (cmd.tx_len > 1) data1 = tx[1];
    }
    var v: u32 = data0 | (data1 << 8) |
        ((@as(u32, cmd.cmd_id) & 0x3F) << 16) |
        ((@as(u32, cmd.virtual_channel) & 0x3) << 22);
    if (long) v |= 1 << 24;
    if (cmd.low_power) v |= 1 << 25;
    return v | ((@as(u32, cmd.bta) & 0x3) << 26);
}

fn makeDscC(cmd: *const Command) u32 {
    var v = dsc_c_finact;
    if (cmd.aux_operation) {
        v |= dsc_c_auxop | ((@as(u32, cmd.action_code) << 24) & dsc_c_actcode_mask);
    }
    return v;
}

pub fn validate(cmd: *const Command) u16 {
    if (cmd.virtual_channel > vc_max) return invalid_arg;
    if (cmd.tx_len > 0 and cmd.p_tx_buffer == null) return null_ptr;
    const cap = if (cmd.low_power) max_lp_bytes else max_hs_bytes;
    if (cmd.tx_len > cap) return invalid_arg;
    return ok;
}

fn checkLinkState(dsi: anytype, cmd: *const Command) u16 {
    const link = dsi.read32(off_linksr);
    if (cmd.low_power and (link & link_vrun) != 0) {
        dsi.errMsg("send_command: LP not allowed during video mode");
        return invalid_state;
    }
    if ((link & (link_sq0run | link_sq1run)) != 0) {
        dsi.errMsg("send_command: sequence busy");
        return busy;
    }
    if (cmd.aux_operation and (link & link_vrun) != 0) return invalid_state;
    return ok;
}

/// Packs up to 16 payload bytes little-endian into TXPPD0R..TXPPD3R.
fn stagePayload(dsi: anytype, data: []const u8) void {
    var words = [4]u32{ 0, 0, 0, 0 };
    const eff = @min(data.len, payload_max);
    for (0..eff) |i| words[i / 4] |= @as(u32, data[i]) << @intCast((i % 4) * 8);
    for (words, 0..) |w, i| dsi.write32(off_txppd0r + @as(u16, @intCast(i)) * 4, w);
}

fn bufferAddr(cmd: *const Command) u32 {
    const use_rx = cmd.bta == bta_read or cmd.p_rx_buffer != null;
    const addr: usize = if (use_rx) @intFromPtr(cmd.p_rx_buffer) else @intFromPtr(cmd.p_tx_buffer);
    return @truncate(addr);
}

/// LP goes out on sequence channel 0, HS on channel 1.
fn stageAndPulse(dsi: anytype, cmd: *const Command) void {
    const channel: u8 = if (cmd.low_power) 0 else 1;
    if (isLong(cmd.cmd_id) and cmd.tx_len > 0) {
        if (cmd.p_tx_buffer) |tx_buf| stagePayload(dsi, tx_buf[0..cmd.tx_len]);
    }
    const dsc = if (channel == 0) off_sqch0dsc else off_sqch1dsc;
    dsi.write32(dsc, makeDscA(cmd));
    dsi.write32(dsc + 4, dsc_b_dtsel_seqrm);
    dsi.write32(dsc + 8, makeDscC(cmd));
    dsi.write32(dsc + 12, bufferAddr(cmd));
    dsi.write32(off_sqch0set0r, sqch_chsel | (if (channel == 0) sqch_start else 0));
    dsi.write32(off_sqch1set0r, sqch_chsel | (if (channel == 1) sqch_start else 0));
}

fn sendCommandWithRxLen(dsi: anytype, maybe_cmd: ?*const Command, rx_len: u16) u16 {
    const cmd = maybe_cmd orelse {
        dsi.errMsg("cmd must not be nullptr");
        return null_ptr;
    };
    const v_err = validate(cmd);
    if (v_err != ok) {
        dsi.errVal("send_command: validate", v_err);
        return v_err;
    }
    const link_err = checkLinkState(dsi, cmd);
    if (link_err != ok) {
        dsi.errVal("send_command: link state", link_err);
        return link_err;
    }
    stageAndPulse(dsi, cmd);
    if (cmd.p_rx_buffer) |rx| dsi.setPendingRx(rx, rx_len);
    return ok;
}

pub fn sendCommand(dsi: anytype, maybe_cmd: ?*const Command) u16 {
    return sendCommandWithRxLen(dsi, maybe_cmd, payload_max);
}

pub fn sendShortPacket(dsi: anytype, cmd_id: u8, vc: u8, p0: u8, p1: u8) u16 {
    const buf = [2]u8{ p0, p1 };
    const cmd = Command{
        .cmd_id = cmd_id,
        .virtual_channel = vc,
        .bta = bta_none,
        .low_power = true,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = 2,
        .p_tx_buffer = &buf,
        .p_rx_buffer = null,
    };
    return sendCommand(dsi, &cmd);
}

pub fn sendLongPacket(dsi: anytype, cmd_id: u8, vc: u8, data: ?[*]const u8, tx_len: u16, low_power: bool) u16 {
    if (tx_len > 0 and data == null) return null_ptr;
    const cmd = Command{
        .cmd_id = cmd_id,
        .virtual_channel = vc,
        .bta = bta_none,
        .low_power = low_power,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = tx_len,
        .p_tx_buffer = data,
        .p_rx_buffer = null,
    };
    return sendCommand(dsi, &cmd);
}

/// Arms the pending-RX sink with the caller's length before the kick.
pub fn readPacket(dsi: anytype, cmd_id: u8, vc: u8, p0: u8, p1: u8, rx: ?[*]u8, rx_len: u16) u16 {
    const sink = rx orelse {
        dsi.errMsg("p_rx_buffer must not be nullptr");
        return null_ptr;
    };
    if (rx_len == 0) return invalid_arg;
    const tx = [2]u8{ p0, p1 };
    const cmd = Command{
        .cmd_id = cmd_id,
        .virtual_channel = vc,
        .bta = bta_read,
        .low_power = true,
        .ack_request = true,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = 2,
        .p_tx_buffer = &tx,
        .p_rx_buffer = sink,
    };
    return sendCommandWithRxLen(dsi, &cmd, rx_len);
}

const std = @import("std");
const test_sut = @This();

const Fake = struct {
    regs: [0x810 / 4]u32 = @splat(0),
    msgs: u8 = 0,
    vals: u8 = 0,
    pending: ?[*]u8 = null,
    pending_len: u16 = 0,

    pub fn read32(f: *Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
    pub fn write32(f: *Fake, off: u16, value: u32) void {
        f.regs[off / 4] = value;
    }
    pub fn errMsg(f: *Fake, _: [:0]const u8) void {
        f.msgs += 1;
    }
    pub fn errVal(f: *Fake, _: [:0]const u8, _: u16) void {
        f.vals += 1;
    }
    pub fn setPendingRx(f: *Fake, buf: [*]u8, len: u16) void {
        f.pending = buf;
        f.pending_len = len;
    }
    fn at(f: *const Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
};

fn base(cmd_id: u8) test_sut.Command {
    return .{
        .cmd_id = cmd_id,
        .virtual_channel = 0,
        .bta = test_sut.bta_none,
        .low_power = true,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = 0,
        .p_tx_buffer = null,
        .p_rx_buffer = null,
    };
}

test "short packet goes out on channel 0 with both params in descriptor A" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.ok, test_sut.sendShortPacket(&f, 0x15, 1, 0x36, 0x48));
    const a = f.at(test_sut.off_sqch0dsc);
    try std.testing.expectEqual(@as(u32, 0x36 | 0x48 << 8 | 0x15 << 16 | 1 << 22 | 1 << 25), a);
    try std.testing.expectEqual(test_sut.dsc_b_dtsel_seqrm, f.at(test_sut.off_sqch0dsc + 4));
    try std.testing.expectEqual(test_sut.dsc_c_finact, f.at(test_sut.off_sqch0dsc + 8));
    try std.testing.expectEqual(test_sut.sqch_chsel | test_sut.sqch_start, f.at(test_sut.off_sqch0set0r));
    try std.testing.expectEqual(test_sut.sqch_chsel, f.at(test_sut.off_sqch1set0r));
    try std.testing.expectEqual(@as(?[*]u8, null), f.pending);
}

test "long HS packet stages payload, sets FMT and uses channel 1" {
    var f = Fake{};
    var data: [18]u8 = undefined;
    for (&data, 0..) |*b, i| b.* = @intCast(i + 1);
    try std.testing.expectEqual(test_sut.ok, test_sut.sendLongPacket(&f, 0x39, 0, &data, 18, false));
    try std.testing.expectEqual(@as(u32, 0x04030201), f.at(test_sut.off_txppd0r));
    try std.testing.expectEqual(@as(u32, 0x100F0E0D), f.at(test_sut.off_txppd0r + 12));
    const a = f.at(test_sut.off_sqch1dsc);
    try std.testing.expectEqual(@as(u32, 18 | 0x39 << 16 | 1 << 24), a);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&data))), f.at(test_sut.off_sqch1dsc + 12));
    try std.testing.expectEqual(test_sut.sqch_chsel, f.at(test_sut.off_sqch0set0r));
    try std.testing.expectEqual(test_sut.sqch_chsel | test_sut.sqch_start, f.at(test_sut.off_sqch1set0r));
}

test "validate rejects bad VC, missing buffer and oversize payloads" {
    var c = base(0x39);
    c.virtual_channel = 4;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(&c));
    c = base(0x39);
    c.tx_len = 1;
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.validate(&c));
    var buf: [4]u8 = @splat(0);
    c.p_tx_buffer = &buf;
    c.tx_len = 129;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(&c));
    c.low_power = false;
    try std.testing.expectEqual(test_sut.ok, test_sut.validate(&c));
    c.tx_len = 1025;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validate(&c));
}

test "send_command logs and refuses a null command or a bad one" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.sendCommand(&f, null));
    try std.testing.expectEqual(@as(u8, 1), f.msgs);
    var c = base(0x05);
    c.virtual_channel = 7;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.sendCommand(&f, &c));
    try std.testing.expectEqual(@as(u8, 1), f.vals);
    try std.testing.expectEqual(@as(u32, 0), f.at(test_sut.off_sqch0set0r));
}

test "link state blocks LP during video and any running sequence" {
    var f = Fake{};
    var c = base(0x05);
    f.regs[test_sut.off_linksr / 4] = test_sut.link_vrun;
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.sendCommand(&f, &c));
    c.low_power = false;
    try std.testing.expectEqual(test_sut.ok, test_sut.sendCommand(&f, &c));
    c.aux_operation = true;
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.sendCommand(&f, &c));
    f.regs[test_sut.off_linksr / 4] = test_sut.link_sq1run;
    try std.testing.expectEqual(test_sut.busy, test_sut.sendCommand(&f, &c));
    try std.testing.expectEqual(@as(u8, 2), f.msgs);
    try std.testing.expectEqual(@as(u8, 3), f.vals);
}

test "aux operation packs ACTCODE into descriptor C" {
    var c = base(0x05);
    c.aux_operation = true;
    c.action_code = 0xA5;
    try std.testing.expectEqual(test_sut.dsc_c_finact | test_sut.dsc_c_auxop | 0xA500_0000, test_sut.makeDscC(&c));
    c.bta = 3;
    c.cmd_id = 0x7F;
    try std.testing.expectEqual(@as(u32, 0x3F << 16 | 1 << 24 | 1 << 25 | 3 << 26), test_sut.makeDscA(&c));
}

test "short packet descriptor A takes one byte when tx_len is 1" {
    var c = base(0x05);
    const buf = [_]u8{ 0x11, 0x22 };
    c.p_tx_buffer = &buf;
    c.tx_len = 1;
    try std.testing.expectEqual(@as(u32, 0x11 | 0x05 << 16 | 1 << 25), test_sut.makeDscA(&c));
    try std.testing.expect(!test_sut.isLong(0x08) and test_sut.isLong(0x09) and test_sut.isLong(0x29));
}

test "read_packet arms pending RX with the caller length and points D at it" {
    var f = Fake{};
    var rx: [8]u8 = @splat(0);
    try std.testing.expectEqual(test_sut.ok, test_sut.readPacket(&f, 0x06, 0, 0x0A, 0, &rx, 8));
    try std.testing.expectEqual(@as(?[*]u8, &rx), f.pending);
    try std.testing.expectEqual(@as(u16, 8), f.pending_len);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&rx))), f.at(test_sut.off_sqch0dsc + 12));
    try std.testing.expectEqual(@as(u32, 0x0A | 0x06 << 16 | 1 << 25 | 2 << 26), f.at(test_sut.off_sqch0dsc));
}

test "read_packet rejects a null sink and a zero length" {
    var f = Fake{};
    var rx: [2]u8 = @splat(0);
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.readPacket(&f, 0x06, 0, 0, 0, null, 2));
    try std.testing.expectEqual(@as(u8, 1), f.msgs);
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.readPacket(&f, 0x06, 0, 0, 0, &rx, 0));
    try std.testing.expectEqual(@as(?[*]u8, null), f.pending);
}

test "send_long_packet rejects data-less payloads before validating" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.sendLongPacket(&f, 0x39, 0, null, 3, true));
    try std.testing.expectEqual(@as(u8, 0), f.vals);
    try std.testing.expectEqual(test_sut.ok, test_sut.sendLongPacket(&f, 0x39, 0, null, 0, true));
    try std.testing.expectEqual(@as(u32, 0), f.at(test_sut.off_txppd0r));
}

test "read_packet preserves small rx_len (< payload_max) and skips pending RX on busy" {
    var f = Fake{};
    var small_rx: [2]u8 = @splat(0);
    try std.testing.expectEqual(test_sut.ok, test_sut.readPacket(&f, 0x06, 0, 0x0A, 0, &small_rx, 2));
    try std.testing.expectEqual(@as(?[*]u8, &small_rx), f.pending);
    try std.testing.expectEqual(@as(u16, 2), f.pending_len);

    var busy_fake = Fake{};
    busy_fake.regs[test_sut.off_linksr / 4] = test_sut.link_sq0run;
    try std.testing.expectEqual(test_sut.busy, test_sut.readPacket(&busy_fake, 0x06, 0, 0x0A, 0, &small_rx, 2));
    try std.testing.expectEqual(@as(?[*]u8, null), busy_fake.pending);
    try std.testing.expectEqual(@as(u16, 0), busy_fake.pending_len);

    var direct_cmd = base(0x06);
    direct_cmd.bta = test_sut.bta_read;
    direct_cmd.p_rx_buffer = &small_rx;
    try std.testing.expectEqual(test_sut.ok, test_sut.sendCommand(&f, &direct_cmd));
    try std.testing.expectEqual(test_sut.payload_max, f.pending_len);
}
