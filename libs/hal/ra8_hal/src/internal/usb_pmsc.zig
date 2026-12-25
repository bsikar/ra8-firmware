//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB device mass-storage Bulk-Only Transport state machine (RA8FW-756):
//! CBW parse, SCSI dispatch, CSW build and the BOT phase steps. Pure: the
//! caller passes the state; the controller calls stay in usb_pmsc.zig.

const std = @import("std");
const scsi = @import("usb_pmsc_scsi.zig");

const State = scsi.State;
const Storage = scsi.Storage;

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_invalid_size: u16 = 0x105;

/// `ra8_usb_pmsc_state_t`.
pub const state_idle: u8 = 0;
pub const state_cbw_rx: u8 = 1;
pub const state_cdb_decode: u8 = 2;
pub const state_data_tx: u8 = 3;
pub const state_data_rx: u8 = 4;
pub const state_csw_tx: u8 = 5;

/// `ra8_usb_pmsc_csw_status_t`.
const csw_passed: u8 = 0x00;
const csw_failed: u8 = 0x01;

pub const speed_fs: u8 = 0;
pub const speed_hs: u8 = 1;

pub const cbw_len: u32 = 31;
pub const csw_len: u32 = 13;
pub const cdb_max_len: u32 = 16;
pub const cbw_signature: u32 = 0x43425355;
pub const csw_signature: u32 = 0x53425355;

const cbw_off_tag = 4;
const cbw_off_data_length = 8;
const cbw_off_flags = 12;
const cbw_off_lun = 13;
const cbw_off_cdb_length = 14;
const cbw_off_cdb = 15;
const csw_off_tag = 4;
const csw_off_residue = 8;
const csw_off_status = 12;
const flag_data_in: u8 = 0x80;
const lun_mask: u8 = 0x0F;
const cdb_len_mask: u8 = 0x1F;

pub fn bulkMaxPacket(speed: u8) u16 {
    return if (speed == speed_hs) 512 else 64;
}

fn unpackLe(src: [*]const u8) u32 {
    return std.mem.readInt(u32, src[0..4], .little);
}

fn packLe(v: u32, dst: [*]u8) void {
    std.mem.writeInt(u32, dst[0..4], v, .little);
}

/// Initialized and storage attached, else invalid_state.
pub fn ready(st: *const State) u16 {
    if (!st.initialized or !st.storage_attached) return err_invalid_state;
    return ok;
}

pub fn feedCbw(st: *State, cbw: [*]const u8) u16 {
    const r = ready(st);
    if (r != ok) return r;
    if (unpackLe(cbw) != cbw_signature) {
        st.bot_state = state_csw_tx;
        st.cbw_tag = unpackLe(cbw + cbw_off_tag);
        return err_invalid_arg;
    }
    st.cbw_tag = unpackLe(cbw + cbw_off_tag);
    st.cbw_data_length = unpackLe(cbw + cbw_off_data_length);
    st.cbw_dir_in = (cbw[cbw_off_flags] & flag_data_in) != 0;
    st.cbw_lun = cbw[cbw_off_lun] & lun_mask;
    st.cbw_cdb_len = cbw[cbw_off_cdb_length] & cdb_len_mask;
    @memcpy(&st.cbw_cdb, cbw[cbw_off_cdb..][0..cdb_max_len]);
    st.bot_state = state_cdb_decode;
    st.last_data_len = 0;
    return ok;
}

fn dispatchScsi(st: *State, buf: [*]u8, capacity: u32, data_len: *u32, csw: *u8) u16 {
    return switch (st.cbw_cdb[0]) {
        0x00 => ok, // TEST UNIT READY
        0x12 => scsi.inquiry(&st.storage, buf, capacity, data_len),
        0x25 => scsi.readCapacity(&st.storage, buf, capacity, data_len),
        0x03 => scsi.requestSense(buf, capacity, data_len),
        0x1A => scsi.modeSense(buf, capacity, data_len),
        0x28 => scsi.read10(&st.storage, &st.cbw_cdb, buf, capacity, data_len),
        0x2A => scsi.write10(&st.storage, &st.cbw_cdb, buf, capacity, data_len),
        else => blk: {
            csw.* = csw_failed;
            break :blk ok;
        },
    };
}

/// Runs the cached CDB; a handler error becomes a failed CSW, not a return.
pub fn dispatch(st: *State, buf: [*]u8, capacity: u32, data_len: *u32, csw: *u8) u16 {
    const r = ready(st);
    if (r != ok) return r;
    if (st.bot_state != state_cdb_decode) return err_invalid_state;
    if (capacity == 0) return err_invalid_size;
    data_len.* = 0;
    csw.* = csw_passed;
    if (dispatchScsi(st, buf, capacity, data_len, csw) != ok) {
        csw.* = csw_failed;
        data_len.* = 0;
    }
    st.last_data_len = data_len.*;
    st.bot_state = if (data_len.* == 0)
        state_csw_tx
    else if (st.cbw_dir_in) state_data_tx else state_data_rx;
    return ok;
}

pub fn buildCsw(st: *State, status: u8, residue: u32, out: [*]u8) u16 {
    if (!st.initialized) return err_invalid_state;
    @memset(out[0..csw_len], 0);
    packLe(csw_signature, out);
    packLe(st.cbw_tag, out + csw_off_tag);
    packLe(residue, out + csw_off_residue);
    out[csw_off_status] = status;
    st.bot_state = state_idle;
    return ok;
}

pub fn step(st: *State) u16 {
    const r = ready(st);
    if (r != ok) return r;
    st.bot_state = switch (st.bot_state) {
        state_idle => state_cbw_rx,
        state_cbw_rx, state_cdb_decode => st.bot_state,
        state_data_tx, state_data_rx => state_csw_tx,
        else => state_idle,
    };
    return ok;
}

pub fn attach(st: *State, storage: *const Storage) void {
    st.storage = storage.*;
    st.storage_attached = true;
    st.bot_state = state_idle;
}

/// The state after a successful ra8_usb_device_init on `speed`.
pub fn resetForInit(st: *State, speed: u8) void {
    st.* = std.mem.zeroes(State);
    st.speed = speed;
    st.bot_state = state_idle;
    st.initialized = true;
}

pub fn markClosed(st: *State) void {
    st.initialized = false;
    st.storage_attached = false;
    st.bot_state = state_idle;
}

const pmsc = @This();

const Dev = struct {
    blocks: u32 = 64,
    reads: u32 = 0,

    fn of(ctx: ?*anyopaque) ?*Dev {
        const c = ctx orelse return null;
        return @ptrCast(@alignCast(c));
    }
    fn read(ctx: ?*anyopaque, _: u32, n: u32, buf: [*]u8) callconv(.c) u16 {
        const d = of(ctx) orelse return pmsc.err_invalid_arg;
        d.reads += n;
        @memset(buf[0 .. n * 512], 0xA5);
        return 0;
    }
    fn write(_: ?*anyopaque, _: u32, _: u32, _: [*]const u8) callconv(.c) u16 {
        return 0;
    }
    fn capacity(ctx: ?*anyopaque, n: *u32, size: *u32) callconv(.c) u16 {
        const d = of(ctx) orelse return pmsc.err_invalid_arg;
        n.* = d.blocks;
        size.* = 512;
        return 0;
    }
    fn inquiry(_: ?*anyopaque, v: [*]u8, _: [*]u8, _: [*]u8) callconv(.c) u16 {
        v[0] = 'R';
        return 0;
    }
    fn storage(self: *Dev) pmsc.Storage {
        return .{ .read_block = read, .write_block = write, .get_capacity = capacity, .get_inquiry = inquiry, .ctx = self };
    }
};

fn makeCbw(tag: u32, len: u32, dir_in: bool, cdb: []const u8) [31]u8 {
    var b: [31]u8 = @splat(0);
    std.mem.writeInt(u32, b[0..4], pmsc.cbw_signature, .little);
    std.mem.writeInt(u32, b[4..8], tag, .little);
    std.mem.writeInt(u32, b[8..12], len, .little);
    b[12] = if (dir_in) 0x80 else 0x00;
    b[13] = 0xF3; // LUN 3 plus reserved high bits
    b[14] = 0xEA; // CB length 10 plus reserved high bits
    @memcpy(b[15..][0..cdb.len], cdb);
    return b;
}

fn testReady(dev: *Dev) pmsc.State {
    var st = std.mem.zeroes(pmsc.State);
    pmsc.resetForInit(&st, pmsc.speed_hs);
    const s = dev.storage();
    pmsc.attach(&st, &s);
    return st;
}

test "uninitialized or unattached state is rejected" {
    var st = std.mem.zeroes(pmsc.State);
    const b = makeCbw(1, 0, false, &.{0x00});
    try std.testing.expectEqual(pmsc.err_invalid_state, pmsc.feedCbw(&st, &b));
    try std.testing.expectEqual(pmsc.err_invalid_state, pmsc.step(&st));
    var out: [13]u8 = undefined;
    try std.testing.expectEqual(pmsc.err_invalid_state, pmsc.buildCsw(&st, 0, 0, &out));
    pmsc.resetForInit(&st, pmsc.speed_fs);
    try std.testing.expectEqual(pmsc.err_invalid_state, pmsc.feedCbw(&st, &b));
}

test "resetForInit clears everything but speed and flags" {
    var st = std.mem.zeroes(pmsc.State);
    st.cbw_tag = 9;
    st.storage_attached = true;
    st.cbw_cdb[3] = 7;
    pmsc.resetForInit(&st, pmsc.speed_hs);
    try std.testing.expect(st.initialized and !st.storage_attached);
    try std.testing.expectEqual(pmsc.speed_hs, st.speed);
    try std.testing.expectEqual(@as(u32, 0), st.cbw_tag);
    try std.testing.expectEqual(@as(u8, 0), st.cbw_cdb[3]);
    try std.testing.expect(st.storage.read_block == null);
}

test "feedCbw parses fields and masks LUN and CB length" {
    var dev = Dev{};
    var st = testReady(&dev);
    const b = makeCbw(0x11223344, 512, true, &.{ 0x28, 0, 0, 0, 0, 1, 0, 0, 1, 0 });
    try std.testing.expectEqual(pmsc.ok, pmsc.feedCbw(&st, &b));
    try std.testing.expectEqual(@as(u32, 0x11223344), st.cbw_tag);
    try std.testing.expectEqual(@as(u32, 512), st.cbw_data_length);
    try std.testing.expect(st.cbw_dir_in);
    try std.testing.expectEqual(@as(u8, 3), st.cbw_lun);
    try std.testing.expectEqual(@as(u8, 10), st.cbw_cdb_len);
    try std.testing.expectEqual(@as(u8, 0x28), st.cbw_cdb[0]);
    try std.testing.expectEqual(pmsc.state_cdb_decode, st.bot_state);
}

test "bad signature latches the tag and moves to CSW" {
    var dev = Dev{};
    var st = testReady(&dev);
    var b = makeCbw(0xCAFE, 0, false, &.{0x00});
    b[0] = 0;
    try std.testing.expectEqual(pmsc.err_invalid_arg, pmsc.feedCbw(&st, &b));
    try std.testing.expectEqual(@as(u32, 0xCAFE), st.cbw_tag);
    try std.testing.expectEqual(pmsc.state_csw_tx, st.bot_state);
}

test "dispatch preconditions" {
    var dev = Dev{};
    var st = testReady(&dev);
    var buf: [512]u8 = undefined;
    var len: u32 = 99;
    var csw: u8 = 9;
    try std.testing.expectEqual(pmsc.err_invalid_state, pmsc.dispatch(&st, &buf, buf.len, &len, &csw));
    const b = makeCbw(1, 0, false, &.{0x00});
    _ = pmsc.feedCbw(&st, &b);
    try std.testing.expectEqual(pmsc.err_invalid_size, pmsc.dispatch(&st, &buf, 0, &len, &csw));
    try std.testing.expectEqual(@as(u32, 99), len);
}

test "TEST UNIT READY passes with no data and goes to CSW" {
    var dev = Dev{};
    var st = testReady(&dev);
    const b = makeCbw(1, 0, false, &.{0x00});
    _ = pmsc.feedCbw(&st, &b);
    var buf: [64]u8 = undefined;
    var len: u32 = 5;
    var csw: u8 = 9;
    try std.testing.expectEqual(pmsc.ok, pmsc.dispatch(&st, &buf, buf.len, &len, &csw));
    try std.testing.expectEqual(@as(u32, 0), len);
    try std.testing.expectEqual(pmsc.csw_passed, csw);
    try std.testing.expectEqual(pmsc.state_csw_tx, st.bot_state);
}

test "READ(10) fills data and moves to data_tx" {
    var dev = Dev{};
    var st = testReady(&dev);
    const b = makeCbw(2, 1024, true, &.{ 0x28, 0, 0, 0, 0, 4, 0, 0, 2, 0 });
    _ = pmsc.feedCbw(&st, &b);
    var buf: [1024]u8 = undefined;
    var len: u32 = 0;
    var csw: u8 = 9;
    try std.testing.expectEqual(pmsc.ok, pmsc.dispatch(&st, &buf, buf.len, &len, &csw));
    try std.testing.expectEqual(@as(u32, 1024), len);
    try std.testing.expectEqual(@as(u32, 2), dev.reads);
    try std.testing.expectEqual(pmsc.state_data_tx, st.bot_state);
    try std.testing.expectEqual(@as(u32, 1024), st.last_data_len);
}

test "INQUIRY into a short buffer fails the CSW with no data" {
    var dev = Dev{};
    var st = testReady(&dev);
    const b = makeCbw(3, 36, true, &.{ 0x12, 0, 0, 0, 36, 0 });
    _ = pmsc.feedCbw(&st, &b);
    var buf: [8]u8 = undefined;
    var len: u32 = 0;
    var csw: u8 = 9;
    try std.testing.expectEqual(pmsc.ok, pmsc.dispatch(&st, &buf, buf.len, &len, &csw));
    try std.testing.expectEqual(pmsc.csw_failed, csw);
    try std.testing.expectEqual(@as(u32, 0), len);
    try std.testing.expectEqual(pmsc.state_csw_tx, st.bot_state);
}

test "unknown opcode fails the CSW" {
    var dev = Dev{};
    var st = testReady(&dev);
    const b = makeCbw(4, 0, false, &.{0xFF});
    _ = pmsc.feedCbw(&st, &b);
    var buf: [16]u8 = undefined;
    var len: u32 = 0;
    var csw: u8 = 9;
    try std.testing.expectEqual(pmsc.ok, pmsc.dispatch(&st, &buf, buf.len, &len, &csw));
    try std.testing.expectEqual(pmsc.csw_failed, csw);
}

test "buildCsw packs signature, tag, residue and status" {
    var dev = Dev{};
    var st = testReady(&dev);
    st.cbw_tag = 0xA1B2C3D4;
    st.bot_state = pmsc.state_csw_tx;
    var out: [13]u8 = @splat(0xEE);
    try std.testing.expectEqual(pmsc.ok, pmsc.buildCsw(&st, pmsc.csw_failed, 0x10, &out));
    try std.testing.expectEqualSlices(u8, &.{ 0x55, 0x53, 0x42, 0x53, 0xD4, 0xC3, 0xB2, 0xA1, 0x10, 0, 0, 0, 1 }, &out);
    try std.testing.expectEqual(pmsc.state_idle, st.bot_state);
}

test "step walks the BOT phases" {
    var dev = Dev{};
    var st = testReady(&dev);
    const cases = [_][2]u8{
        .{ pmsc.state_idle, pmsc.state_cbw_rx },
        .{ pmsc.state_cbw_rx, pmsc.state_cbw_rx },
        .{ pmsc.state_cdb_decode, pmsc.state_cdb_decode },
        .{ pmsc.state_data_tx, pmsc.state_csw_tx },
        .{ pmsc.state_data_rx, pmsc.state_csw_tx },
        .{ pmsc.state_csw_tx, pmsc.state_idle },
        .{ 0x7F, pmsc.state_idle },
    };
    for (cases) |c| {
        st.bot_state = c[0];
        try std.testing.expectEqual(pmsc.ok, pmsc.step(&st));
        try std.testing.expectEqual(c[1], st.bot_state);
    }
}

test "bulk max packet and close" {
    try std.testing.expectEqual(@as(u16, 512), pmsc.bulkMaxPacket(pmsc.speed_hs));
    try std.testing.expectEqual(@as(u16, 64), pmsc.bulkMaxPacket(pmsc.speed_fs));
    var dev = Dev{};
    var st = testReady(&dev);
    st.bot_state = pmsc.state_data_rx;
    pmsc.markClosed(&st);
    try std.testing.expect(!st.initialized and !st.storage_attached);
    try std.testing.expectEqual(pmsc.state_idle, st.bot_state);
}
