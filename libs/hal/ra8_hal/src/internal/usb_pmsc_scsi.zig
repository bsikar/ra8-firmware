//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB mass-storage (BBB) SCSI command handlers (RA8FW-594). Pure: the
//! storage callbacks and the CDB are passed in. SPC-4 INQUIRY, SBC-3 READ
//! CAPACITY(10), REQUEST SENSE, MODE SENSE(6), READ(10) and WRITE(10).

pub const ok: u16 = 0;
pub const err_invalid_size: u16 = 0x105;
pub const err_null_ptr: u16 = 0x504;

pub const inquiry_len: u32 = 36;
pub const read_capacity_len: u32 = 8;
pub const request_sense_len: u32 = 18;
pub const mode_sense_len: u32 = 4;
pub const block_size_default: u32 = 512;

const inq_vendor = 8;
const inq_product = 16;
const inq_revision = 32;

pub const ReadFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32, buf: [*]u8) callconv(.c) u16;
pub const WriteFn = *const fn (ctx: ?*anyopaque, lba: u32, count: u32, buf: [*]const u8) callconv(.c) u16;
pub const CapacityFn = *const fn (ctx: ?*anyopaque, count: *u32, size: *u32) callconv(.c) u16;
pub const InquiryFn = *const fn (ctx: ?*anyopaque, vendor8: [*]u8, product16: [*]u8, revision4: [*]u8) callconv(.c) u16;

/// `ra8_usb_pmsc_storage_t`.
pub const Storage = extern struct {
    read_block: ?ReadFn = null,
    write_block: ?WriteFn = null,
    get_capacity: ?CapacityFn = null,
    get_inquiry: ?InquiryFn = null,
    ctx: ?*anyopaque = null,
};

/// `ra8_usb_pmsc_state_data_t`; g_usb_pmsc_state is defined in usb_pmsc.zig.
/// Callbacks are optional so the global zero-initializes; attach_storage
/// rejects null ones, so the handlers unwrap them.
pub const State = extern struct {
    initialized: bool = false,
    storage_attached: bool = false,
    speed: u8 = 0,
    bot_state: u8 = 0,
    storage: Storage = .{},
    cbw_tag: u32 = 0,
    cbw_data_length: u32 = 0,
    cbw_dir_in: bool = false,
    cbw_lun: u8 = 0,
    cbw_cdb: [16]u8 = @splat(0),
    cbw_cdb_len: u8 = 0,
    last_data_len: u32 = 0,
};

/// READ(10)/WRITE(10) LBA (bytes 2..5) and block count (bytes 7..8), big-endian.
pub const Rw10 = struct { lba: u32, count: u32 };

fn decodeRw10(cdb: *const [16]u8) Rw10 {
    const lba = @as(u32, cdb[2]) << 24 | @as(u32, cdb[3]) << 16 | @as(u32, cdb[4]) << 8 | cdb[5];
    return .{ .lba = lba, .count = @as(u32, cdb[7]) << 8 | cdb[8] };
}

fn packBe(v: u32, dst: [*]u8) void {
    dst[0] = @truncate(v >> 24);
    dst[1] = @truncate(v >> 16);
    dst[2] = @truncate(v >> 8);
    dst[3] = @truncate(v);
}

pub fn inquiry(s: *const Storage, buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    if (capacity < inquiry_len) return err_invalid_size;
    @memset(buf[0..inquiry_len], 0);
    buf[1] = 0x80; // removable
    buf[2] = 0x04; // SPC-4
    buf[3] = 0x02; // response format
    buf[4] = 0x1F; // 36 - 5
    // Pad the strings first so a backend that writes fewer bytes still conforms.
    @memset(buf[inq_vendor..inquiry_len], ' ');
    const inquiry_fn = s.get_inquiry orelse return err_null_ptr;
    const err = inquiry_fn(s.ctx, buf + inq_vendor, buf + inq_product, buf + inq_revision);
    if (err != ok) return err;
    out_len.* = inquiry_len;
    return ok;
}

pub fn readCapacity(s: *const Storage, buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    if (capacity < read_capacity_len) return err_invalid_size;
    var count: u32 = 0;
    var size: u32 = 0;
    const cap_fn = s.get_capacity orelse return err_null_ptr;
    const err = cap_fn(s.ctx, &count, &size);
    if (err != ok) return err;
    packBe(if (count == 0) 0 else count - 1, buf);
    packBe(size, buf + 4);
    out_len.* = read_capacity_len;
    return ok;
}

/// Fixed-format sense, response code 0x70, additional length 10.
pub fn requestSense(buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    if (capacity < request_sense_len) return err_invalid_size;
    @memset(buf[0..request_sense_len], 0);
    buf[0] = 0x70;
    buf[7] = 0x0A;
    out_len.* = request_sense_len;
    return ok;
}

/// Header-only MODE SENSE(6) response, mode data length 3.
pub fn modeSense(buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    if (capacity < mode_sense_len) return err_invalid_size;
    @memset(buf[0..mode_sense_len], 0);
    buf[0] = 0x03;
    out_len.* = mode_sense_len;
    return ok;
}

fn blockSize(s: *const Storage, size: *u32) u16 {
    var count: u32 = 0;
    const cap_fn = s.get_capacity orelse return err_null_ptr;
    const err = cap_fn(s.ctx, &count, size);
    if (err == ok and size.* == 0) size.* = block_size_default;
    return err;
}

pub fn read10(s: *const Storage, cdb: *const [16]u8, buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    const rw = decodeRw10(cdb);
    if (rw.count == 0) {
        out_len.* = 0;
        return ok;
    }
    var size: u32 = 0;
    const cap_err = blockSize(s, &size);
    if (cap_err != ok) return cap_err;
    const bytes = std.math.mul(u32, rw.count, size) catch return err_invalid_size;
    if (bytes > capacity) return err_invalid_size;
    const read_fn = s.read_block orelse return err_null_ptr;
    const err = read_fn(s.ctx, rw.lba, rw.count, buf);
    if (err != ok) return err;
    out_len.* = bytes;
    return ok;
}

pub fn write10(s: *const Storage, cdb: *const [16]u8, buf: [*]const u8, capacity: u32, out_len: *u32) u16 {
    const rw = decodeRw10(cdb);
    if (rw.count == 0) {
        out_len.* = 0;
        return ok;
    }
    var size: u32 = 0;
    const cap_err = blockSize(s, &size);
    if (cap_err != ok) return cap_err;
    const bytes = std.math.mul(u32, rw.count, size) catch return err_invalid_size;
    if (bytes > capacity) return err_invalid_size;
    const write_fn = s.write_block orelse return err_null_ptr;
    const err = write_fn(s.ctx, rw.lba, rw.count, buf);
    if (err != ok) return err;
    out_len.* = bytes;
    return ok;
}

const std = @import("std");
const scsi = @This();

/// A fake block device: records the last read/write and can fail on demand.
const Dev = struct {
    count: u32 = 100,
    size: u32 = 512,
    fail: u16 = 0,
    lba: u32 = 0,
    blocks: u32 = 0,

    fn of(ctx: ?*anyopaque) ?*Dev {
        const raw = ctx orelse return null;
        return @ptrCast(@alignCast(raw));
    }
    fn read(ctx: ?*anyopaque, lba: u32, n: u32, buf: [*]u8) callconv(.c) u16 {
        const d = of(ctx) orelse return scsi.err_null_ptr;
        d.lba = lba;
        d.blocks = n;
        buf[0] = 0xAB;
        return d.fail;
    }
    fn write(ctx: ?*anyopaque, lba: u32, n: u32, _: [*]const u8) callconv(.c) u16 {
        const d = of(ctx) orelse return scsi.err_null_ptr;
        d.lba = lba;
        d.blocks = n;
        return d.fail;
    }
    fn capacity(ctx: ?*anyopaque, n: *u32, size: *u32) callconv(.c) u16 {
        const d = of(ctx) orelse return scsi.err_null_ptr;
        n.* = d.count;
        size.* = d.size;
        return d.fail;
    }
    fn inquiry(ctx: ?*anyopaque, v: [*]u8, p: [*]u8, r: [*]u8) callconv(.c) u16 {
        const d = of(ctx) orelse return scsi.err_null_ptr;
        v[0] = 'R';
        p[0] = 'X';
        r[0] = '1';
        return d.fail;
    }
    fn storage(self: *Dev) scsi.Storage {
        return .{ .read_block = read, .write_block = write, .get_capacity = capacity, .get_inquiry = Dev.inquiry, .ctx = self };
    }
};

fn cdb10(lba: u32, n: u16) [16]u8 {
    var c: [16]u8 = @splat(0);
    std.mem.writeInt(u32, c[2..6], lba, .big);
    std.mem.writeInt(u16, c[7..9], n, .big);
    return c;
}

test "decodeRw10 reads the big-endian LBA and count" {
    const c = cdb10(0x0102_0304, 0x0506);
    const rw = scsi.decodeRw10(&c);
    try std.testing.expectEqual(@as(u32, 0x0102_0304), rw.lba);
    try std.testing.expectEqual(@as(u32, 0x0506), rw.count);
}

test "inquiry fills the header, pads with spaces and lets the backend write" {
    var d = Dev{};
    const s = d.storage();
    var buf: [40]u8 = @splat(0xEE);
    var n: u32 = 0;
    try std.testing.expectEqual(scsi.err_invalid_size, scsi.inquiry(&s, &buf, 35, &n));
    try std.testing.expectEqual(scsi.ok, scsi.inquiry(&s, &buf, 40, &n));
    try std.testing.expectEqual(@as(u32, 36), n);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0x80, 0x04, 0x02, 0x1F, 0, 0, 0, 'R', ' ' }, buf[0..10]);
    try std.testing.expectEqual(@as(u8, 'X'), buf[16]);
    try std.testing.expectEqualSlices(u8, "1   ", buf[32..36]);
    try std.testing.expectEqual(@as(u8, 0xEE), buf[36]);
}

test "inquiry passes a backend error through without setting the length" {
    var d = Dev{ .fail = 0x201 };
    const s = d.storage();
    var buf: [36]u8 = @splat(0);
    var n: u32 = 7;
    try std.testing.expectEqual(@as(u16, 0x201), scsi.inquiry(&s, &buf, 36, &n));
    try std.testing.expectEqual(@as(u32, 7), n);
}

test "readCapacity packs last LBA and block size, clamping an empty device" {
    var d = Dev{ .count = 0x1_0000, .size = 512 };
    var s = d.storage();
    var buf: [8]u8 = @splat(0xEE);
    var n: u32 = 0;
    try std.testing.expectEqual(scsi.err_invalid_size, scsi.readCapacity(&s, &buf, 7, &n));
    try std.testing.expectEqual(scsi.ok, scsi.readCapacity(&s, &buf, 8, &n));
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0xFF, 0xFF, 0, 0, 2, 0 }, &buf);
    try std.testing.expectEqual(@as(u32, 8), n);
    d.count = 0;
    s = d.storage();
    _ = scsi.readCapacity(&s, &buf, 8, &n);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, buf[0..4]);
}

test "requestSense and modeSense build fixed responses" {
    var buf: [18]u8 = @splat(0xEE);
    var n: u32 = 0;
    try std.testing.expectEqual(scsi.err_invalid_size, scsi.requestSense(&buf, 17, &n));
    try std.testing.expectEqual(scsi.ok, scsi.requestSense(&buf, 18, &n));
    try std.testing.expectEqual(@as(u32, 18), n);
    try std.testing.expectEqual(@as(u8, 0x70), buf[0]);
    try std.testing.expectEqual(@as(u8, 0x0A), buf[7]);
    try std.testing.expectEqual(@as(u8, 0), buf[17]);
    try std.testing.expectEqual(scsi.err_invalid_size, scsi.modeSense(&buf, 3, &n));
    try std.testing.expectEqual(scsi.ok, scsi.modeSense(&buf, 4, &n));
    try std.testing.expectEqualSlices(u8, &.{ 3, 0, 0, 0 }, buf[0..4]);
    try std.testing.expectEqual(@as(u32, 4), n);
}

test "read10 reads, checks the buffer size and defaults a zero block size" {
    var d = Dev{ .size = 0 };
    const s = d.storage();
    var buf: [1024]u8 = @splat(0);
    var n: u32 = 9;
    var c = cdb10(7, 0);
    try std.testing.expectEqual(scsi.ok, scsi.read10(&s, &c, &buf, 1024, &n));
    try std.testing.expectEqual(@as(u32, 0), n);
    c = cdb10(7, 3);
    try std.testing.expectEqual(scsi.err_invalid_size, scsi.read10(&s, &c, &buf, 1024, &n));
    c = cdb10(7, 2);
    try std.testing.expectEqual(scsi.ok, scsi.read10(&s, &c, &buf, 1024, &n));
    try std.testing.expectEqual(@as(u32, 1024), n);
    try std.testing.expectEqual(@as(u32, 7), d.lba);
    try std.testing.expectEqual(@as(u8, 0xAB), buf[0]);
}

test "write10 writes and reports the byte count, passing errors through" {
    var d = Dev{ .size = 4096 };
    const s = d.storage();
    const buf: [4]u8 = @splat(0);
    var n: u32 = 0;
    const c = cdb10(0x10, 4);
    try std.testing.expectEqual(scsi.err_invalid_size, scsi.write10(&s, &c, &buf, 16383, &n));
    try std.testing.expectEqual(scsi.ok, scsi.write10(&s, &c, &buf, 16384, &n));
    try std.testing.expectEqual(@as(u32, 16384), n);
    try std.testing.expectEqual(@as(u32, 4), d.blocks);
    d.fail = 0x203;
    n = 1;
    try std.testing.expectEqual(@as(u16, 0x203), scsi.write10(&s, &c, &buf, 16384, &n));
    try std.testing.expectEqual(@as(u32, 1), n);
}

test "State and Storage match the C layouts on host" {
    try std.testing.expectEqual(@as(usize, 80), @sizeOf(scsi.State));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(scsi.State, "storage"));
    try std.testing.expectEqual(@as(usize, 58), @offsetOf(scsi.State, "cbw_cdb"));
    try std.testing.expectEqual(@as(usize, 76), @offsetOf(scsi.State, "last_data_len"));
}

test "null storage callbacks return err_null_ptr without trapping" {
    const empty = scsi.Storage{
        .read_block = null,
        .write_block = null,
        .get_capacity = null,
        .get_inquiry = null,
        .ctx = null,
    };
    var buf: [512]u8 = @splat(0);
    var n: u32 = 0;
    const c = cdb10(0, 1);
    try std.testing.expectEqual(scsi.err_null_ptr, scsi.inquiry(&empty, &buf, buf.len, &n));
    try std.testing.expectEqual(scsi.err_null_ptr, scsi.readCapacity(&empty, &buf, buf.len, &n));
    try std.testing.expectEqual(scsi.err_null_ptr, scsi.read10(&empty, &c, &buf, buf.len, &n));
    try std.testing.expectEqual(scsi.err_null_ptr, scsi.write10(&empty, &c, &buf, buf.len, &n));
}
