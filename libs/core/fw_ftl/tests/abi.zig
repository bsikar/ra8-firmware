//! Tests for the fw_ftl exported API, driven over a fake underlying
//! erase-before-write block device. The fake counts erases, programs and
//! syncs, and can be told to fail a specific operation, so the guard order,
//! the copy-on-write relocation and the error propagation are all exercised
//! host-side with no hardware and no C archive.

const std = @import("std");
const abi = @import("abi");
const core = abi.core;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

const block = core.block_size_bytes;

/// The log sink the archive calls: counts lines and records the last one.
var log_count: usize = 0;
var last_tag: []const u8 = "";
var last_message: []const u8 = "";

fn recordLog(tag: [*:0]const u8, message: [*:0]const u8) void {
    log_count += 1;
    last_tag = std.mem.span(tag);
    last_message = std.mem.span(message);
}

fn resetLog() void {
    abi.setErrorLogHook(&recordLog);
    log_count = 0;
    last_tag = "";
    last_message = "";
}

/// A fake erase-before-write device over an in-memory medium.
const Fake = struct {
    const total_blocks: u32 = 6;

    medium: [total_blocks * block]u8 = undefined,
    caps: abi.Caps = .{
        .block_count = total_blocks,
        .erase_unit_blocks = 1,
        .program_size_bytes = block,
        .logical_block_bytes = @intCast(block),
        .erase_value = 0xFF,
        .must_erase_before_write = true,
        .read_only = false,
    },
    erases: u32 = 0,
    programs: u32 = 0,
    reads: u32 = 0,
    syncs: u32 = 0,
    caps_status: core.Err = core.ok,
    erase_status: core.Err = core.ok,
    write_status: core.Err = core.ok,
    read_status: core.Err = core.ok,
    sync_status: core.Err = core.ok,
    /// Let the first N erases succeed, then fail. -1 disables the knob.
    fail_erase_after: i32 = -1,

    fn init(self: *Fake) void {
        @memset(&self.medium, 0xFF);
    }

    fn devRead(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) core.Err {
        const self: *Fake = @ptrCast(@alignCast(ctx.?));
        const output = buf orelse return core.err_null_ptr;
        self.reads += 1;
        if (self.read_status != core.ok) return self.read_status;
        const off = @as(usize, lba) * block;
        @memcpy(output[0 .. count * block], self.medium[off .. off + count * block]);
        return core.ok;
    }

    fn devWrite(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) core.Err {
        const self: *Fake = @ptrCast(@alignCast(ctx.?));
        const input = buf orelse return core.err_null_ptr;
        self.programs += 1;
        if (self.write_status != core.ok) return self.write_status;
        const off = @as(usize, lba) * block;
        @memcpy(self.medium[off .. off + count * block], input[0 .. count * block]);
        return core.ok;
    }

    fn devErase(ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) core.Err {
        const self: *Fake = @ptrCast(@alignCast(ctx.?));
        if (self.fail_erase_after >= 0 and self.erases >= @as(u32, @intCast(self.fail_erase_after))) {
            self.erases += 1;
            return 0x301;
        }
        self.erases += 1;
        if (self.erase_status != core.ok) return self.erase_status;
        const off = @as(usize, lba) * block;
        @memset(self.medium[off .. off + count * block], self.caps.erase_value);
        return core.ok;
    }

    fn devGetCaps(ctx: ?*const anyopaque, out: ?*abi.Caps) callconv(.c) core.Err {
        const self: *const Fake = @ptrCast(@alignCast(ctx.?));
        const output = out orelse return core.err_null_ptr;
        if (self.caps_status != core.ok) return self.caps_status;
        output.* = self.caps;
        return core.ok;
    }

    fn devSync(ctx: ?*anyopaque) callconv(.c) core.Err {
        const self: *Fake = @ptrCast(@alignCast(ctx.?));
        self.syncs += 1;
        return self.sync_status;
    }

    const iface: abi.BlockdevIface = .{
        .read = devRead,
        .write = devWrite,
        .erase = devErase,
        .get_caps = devGetCaps,
        .sync = devSync,
    };
};

/// One fully wired FTL over a fake device: 4 logical over 6 physical.
const Rig = struct {
    fake: Fake = .{},
    raw: abi.Blockdev = .{},
    ftl: abi.Ftl = .{},
    map: [4]u16 = undefined,
    pblocks: [6]core.Pblock = undefined,
    scratch: [block]u8 = undefined,
    bd: abi.Blockdev = .{},

    fn init(self: *Rig) core.Err {
        self.fake = .{};
        self.fake.init();
        self.raw = .{ .iface = &Fake.iface, .ctx = &self.fake };
        self.map = undefined;
        self.pblocks = @splat(.{});
        self.ftl = .{};
        return abi.fw_ftl_init(&self.ftl, &self.raw, &self.map, 4, &self.pblocks, 6, &self.scratch);
    }

    fn bind(self: *Rig) core.Err {
        return abi.fw_ftl_as_blockdev(&self.ftl, &self.bd);
    }
};

test "layout: the handle matches the C ABI" {
    // fw_ftl declares eleven fields: five pointers (raw, map, pblocks,
    // scratch, checkpoint) then ck_bytes, logical_blocks, physical_blocks,
    // reserved_lba, reserved_blocks, erase_value. These offsets are read off
    // that header, not off the Zig struct, which is the whole point: the
    // mount path writes these fields from the other side of the ABI.
    const ptr = @sizeOf(usize);
    try expectEqual(ptr * 4, @offsetOf(abi.Ftl, "checkpoint"));
    try expectEqual(ptr * 5, @offsetOf(abi.Ftl, "ck_bytes"));
    try expectEqual(ptr * 5 + 4, @offsetOf(abi.Ftl, "logical_blocks"));
    try expectEqual(ptr * 5 + 8, @offsetOf(abi.Ftl, "physical_blocks"));
    try expectEqual(ptr * 5 + 12, @offsetOf(abi.Ftl, "reserved_lba"));
    try expectEqual(ptr * 5 + 16, @offsetOf(abi.Ftl, "reserved_blocks"));
    try expectEqual(ptr * 5 + 20, @offsetOf(abi.Ftl, "erase_value"));
    try expectEqual(ptr * 2, @sizeOf(abi.Blockdev));
}

test "layout: the mount config matches the C ABI" {
    const ptr = @sizeOf(usize);
    try expectEqual(ptr * 4, @offsetOf(abi.Cfg, "checkpoint"));
    try expectEqual(ptr * 5, @offsetOf(abi.Cfg, "checkpoint_bytes"));
    try expectEqual(ptr * 5 + 4, @offsetOf(abi.Cfg, "logical_blocks"));
    try expectEqual(ptr * 5 + 8, @offsetOf(abi.Cfg, "reserved_tail_blocks"));
}

test "init: every NULL argument answers null_ptr with its own log line" {
    var rig: Rig = .{};
    rig.fake.init();
    rig.raw = .{ .iface = &Fake.iface, .ctx = &rig.fake };

    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_init(null, &rig.raw, &rig.map, 4, &rig.pblocks, 6, &rig.scratch));
    try std.testing.expectEqualStrings("bd must not be nullptr", last_message);

    try expectEqual(core.err_null_ptr, abi.fw_ftl_init(&rig.ftl, null, &rig.map, 4, &rig.pblocks, 6, &rig.scratch));
    try std.testing.expectEqualStrings("raw must not be nullptr", last_message);

    try expectEqual(core.err_null_ptr, abi.fw_ftl_init(&rig.ftl, &rig.raw, null, 4, &rig.pblocks, 6, &rig.scratch));
    try std.testing.expectEqualStrings("map must not be nullptr", last_message);

    try expectEqual(core.err_null_ptr, abi.fw_ftl_init(&rig.ftl, &rig.raw, &rig.map, 4, null, 6, &rig.scratch));
    try std.testing.expectEqualStrings("pblocks must not be nullptr", last_message);

    try expectEqual(core.err_null_ptr, abi.fw_ftl_init(&rig.ftl, &rig.raw, &rig.map, 4, &rig.pblocks, 6, null));
    try std.testing.expectEqualStrings("scratch must not be nullptr", last_message);

    try expectEqual(@as(usize, 5), log_count);
}

test "init: the sizing rejections are judged after the NULL guards" {
    var rig: Rig = .{};
    rig.fake.init();
    rig.raw = .{ .iface = &Fake.iface, .ctx = &rig.fake };
    try expectEqual(core.err_invalid_size, abi.fw_ftl_init(&rig.ftl, &rig.raw, &rig.map, 0, &rig.pblocks, 6, &rig.scratch));
    try expectEqual(core.err_invalid_size, abi.fw_ftl_init(&rig.ftl, &rig.raw, &rig.map, 4, &rig.pblocks, core.max_pblocks + 1, &rig.scratch));
}

test "init: a failing caps query propagates before any table is touched" {
    var rig: Rig = .{};
    rig.fake.init();
    rig.fake.caps_status = 0x201;
    rig.raw = .{ .iface = &Fake.iface, .ctx = &rig.fake };
    rig.pblocks = @splat(.{});
    try expectEqual(@as(core.Err, 0x201), abi.fw_ftl_init(&rig.ftl, &rig.raw, &rig.map, 4, &rig.pblocks, 6, &rig.scratch));
    try expect(rig.ftl.raw == null);
}

test "init: an unsuitable device is invalid_arg and leaves the handle unbound" {
    var rig: Rig = .{};
    rig.fake.init();
    rig.fake.caps.read_only = true;
    rig.raw = .{ .iface = &Fake.iface, .ctx = &rig.fake };
    try expectEqual(core.err_invalid_arg, abi.fw_ftl_init(&rig.ftl, &rig.raw, &rig.map, 4, &rig.pblocks, 6, &rig.scratch));
    try expect(rig.ftl.raw == null);
}

test "init: success records the geometry and cold-starts both tables" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(@as(u32, 4), rig.ftl.logical_blocks);
    try expectEqual(@as(u32, 6), rig.ftl.physical_blocks);
    try expectEqual(@as(u8, 0xFF), rig.ftl.erase_value);
    for (rig.map) |entry| try expectEqual(core.unmapped, entry);
    for (rig.pblocks) |pb| try expectEqual(core.pstate_free, pb.state);
    try expectEqual(@as(u32, 0), rig.fake.erases);
}

test "as_blockdev: NULL arguments and an uninitialised handle" {
    var rig: Rig = .{};
    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_as_blockdev(null, &rig.bd));
    try std.testing.expectEqualStrings("ftl must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, abi.fw_ftl_as_blockdev(&rig.ftl, null));
    try std.testing.expectEqualStrings("out must not be nullptr", last_message);
    try expectEqual(core.err_not_initialized, abi.fw_ftl_as_blockdev(&rig.ftl, &rig.bd));
    try expect(rig.bd.iface == null);
}

test "as_blockdev: binds the presented vtable with the handle as context" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    try expect(rig.bd.iface == &abi.ftl_iface);
    try expect(rig.bd.ctx == @as(?*anyopaque, @ptrCast(&rig.ftl)));
}

test "presented caps: the FTL hides erase-before-write" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var caps: abi.Caps = .{};
    try expectEqual(core.ok, rig.bd.iface.?.get_caps.?(rig.bd.ctx, &caps));
    try expectEqual(@as(u32, 4), caps.block_count);
    try expect(!caps.must_erase_before_write);
    try expect(!caps.read_only);
    try expectEqual(@as(u8, 0xFF), caps.erase_value);
}

test "vtable: a NULL ctx answers null_ptr on every entry point" {
    var caps: abi.Caps = .{};
    var buf: [block]u8 = undefined;
    resetLog();
    try expectEqual(core.err_null_ptr, abi.ftl_iface.read.?(null, 0, 1, &buf));
    try std.testing.expectEqualStrings("ctx must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, abi.ftl_iface.write.?(null, 0, 1, &buf));
    try expectEqual(core.err_null_ptr, abi.ftl_iface.erase.?(null, 0, 1));
    try expectEqual(core.err_null_ptr, abi.ftl_iface.get_caps.?(null, &caps));
    try expectEqual(core.err_null_ptr, abi.ftl_iface.sync.?(null));
    try expectEqual(@as(usize, 5), log_count);
}

test "vtable: NULL buffers and caps output are rejected after ctx" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    resetLog();

    // The old C callbacks check ctx, then the data pointer, before bounds.
    // Invalid ranges keep the NULL guard's precedence observable.
    try expectEqual(core.err_null_ptr, rig.bd.iface.?.read.?(rig.bd.ctx, 4, 1, null));
    try std.testing.expectEqualStrings("buf must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, rig.bd.iface.?.write.?(rig.bd.ctx, 4, 1, null));
    try std.testing.expectEqualStrings("buf must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, rig.bd.iface.?.get_caps.?(rig.bd.ctx, null));
    try std.testing.expectEqualStrings("out must not be nullptr", last_message);

    // When both inputs are NULL, the C guard order reports ctx first.
    try expectEqual(core.err_null_ptr, abi.ftl_iface.read.?(null, 4, 1, null));
    try std.testing.expectEqualStrings("ctx must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, abi.ftl_iface.write.?(null, 4, 1, null));
    try expectEqual(core.err_null_ptr, abi.ftl_iface.get_caps.?(null, null));
    try std.testing.expectEqualStrings("ctx must not be nullptr", last_message);
    try expectEqual(@as(usize, 6), log_count);
    try expectEqual(@as(u32, 0), rig.fake.reads);
    try expectEqual(@as(u32, 0), rig.fake.programs);
}

test "read: an unmapped block reads back as the erase value" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var buf: [block]u8 = undefined;
    @memset(&buf, 0x00);
    try expectEqual(core.ok, rig.bd.iface.?.read.?(rig.bd.ctx, 0, 1, &buf));
    for (buf) |byte| try expectEqual(@as(u8, 0xFF), byte);
    try expectEqual(@as(u32, 0), rig.fake.reads);
}

test "read/write: a written block round-trips through the map" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var src: [block]u8 = undefined;
    @memset(&src, 0xA5);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 2, 1, &src));

    var phys: u16 = core.unmapped;
    try expectEqual(core.ok, abi.fw_ftl_phys_of(&rig.ftl, 2, &phys));
    try expect(phys != core.unmapped);
    try expectEqual(core.pstate_live, rig.pblocks[phys].state);

    var dst: [block]u8 = undefined;
    @memset(&dst, 0x00);
    try expectEqual(core.ok, rig.bd.iface.?.read.?(rig.bd.ctx, 2, 1, &dst));
    for (dst) |byte| try expectEqual(@as(u8, 0xA5), byte);
}

test "write: copy-on-write relocates and stales the old block" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var src: [block]u8 = undefined;
    @memset(&src, 0x11);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 1, &src));
    var first: u16 = 0;
    try expectEqual(core.ok, abi.fw_ftl_phys_of(&rig.ftl, 0, &first));

    @memset(&src, 0x22);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 1, &src));
    var second: u16 = 0;
    try expectEqual(core.ok, abi.fw_ftl_phys_of(&rig.ftl, 0, &second));

    try expect(first != second);
    try expectEqual(core.pstate_stale, rig.pblocks[first].state);
    try expectEqual(core.pstate_live, rig.pblocks[second].state);
}

test "write: exhausting the free blocks reclaims the stale ones" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var src: [block]u8 = undefined;
    var round: u8 = 0;
    while (round < 10) : (round += 1) {
        @memset(&src, round);
        try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 1, 1, &src));
    }
    var dst: [block]u8 = undefined;
    try expectEqual(core.ok, rig.bd.iface.?.read.?(rig.bd.ctx, 1, 1, &dst));
    for (dst) |byte| try expectEqual(@as(u8, 9), byte);

    var hi: u32 = 0;
    var lo: u32 = 0;
    try expectEqual(core.ok, abi.fw_ftl_wear_stats(&rig.ftl, &hi, &lo));
    try expect(hi >= 2);
}

test "write: a failed program leaves the prior mapping intact" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var src: [block]u8 = undefined;
    @memset(&src, 0x33);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 3, 1, &src));
    var before: u16 = 0;
    try expectEqual(core.ok, abi.fw_ftl_phys_of(&rig.ftl, 3, &before));

    rig.fake.write_status = 0x302;
    @memset(&src, 0x44);
    try expectEqual(@as(core.Err, 0x302), rig.bd.iface.?.write.?(rig.bd.ctx, 3, 1, &src));
    var after: u16 = 0;
    try expectEqual(core.ok, abi.fw_ftl_phys_of(&rig.ftl, 3, &after));
    try expectEqual(before, after);
    try expectEqual(core.pstate_live, rig.pblocks[before].state);
}

test "write: a failed erase propagates the device code" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    rig.fake.erase_status = 0x303;
    var src: [block]u8 = undefined;
    @memset(&src, 0x55);
    try expectEqual(@as(core.Err, 0x303), rig.bd.iface.?.write.?(rig.bd.ctx, 0, 1, &src));
    try expectEqual(core.unmapped, rig.map[0]);
}

test "bounds: the presented device rejects ranges past the logical size" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var buf: [block * 2]u8 = undefined;
    try expectEqual(core.err_out_of_range, rig.bd.iface.?.read.?(rig.bd.ctx, 3, 2, &buf));
    try expectEqual(core.err_out_of_range, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 5, &buf));
    try expectEqual(core.err_out_of_range, rig.bd.iface.?.erase.?(rig.bd.ctx, 4, 1));
}

test "erase: unmapping makes the block read as the erase value again" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var src: [block]u8 = undefined;
    @memset(&src, 0x66);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 1, 1, &src));
    var phys: u16 = 0;
    try expectEqual(core.ok, abi.fw_ftl_phys_of(&rig.ftl, 1, &phys));

    try expectEqual(core.ok, rig.bd.iface.?.erase.?(rig.bd.ctx, 1, 1));
    try expectEqual(core.pstate_stale, rig.pblocks[phys].state);

    var dst: [block]u8 = undefined;
    @memset(&dst, 0x00);
    try expectEqual(core.ok, rig.bd.iface.?.read.?(rig.bd.ctx, 1, 1, &dst));
    for (dst) |byte| try expectEqual(@as(u8, 0xFF), byte);
}

test "sync: forwarded to the underlying device, faults propagate" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    try expectEqual(core.ok, rig.bd.iface.?.sync.?(rig.bd.ctx));
    try expectEqual(@as(u32, 1), rig.fake.syncs);
    rig.fake.sync_status = 0x304;
    try expectEqual(@as(core.Err, 0x304), rig.bd.iface.?.sync.?(rig.bd.ctx));
}

test "read: an underlying read fault propagates" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var src: [block]u8 = undefined;
    @memset(&src, 0x77);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 1, &src));
    rig.fake.read_status = 0x305;
    var dst: [block]u8 = undefined;
    try expectEqual(@as(core.Err, 0x305), rig.bd.iface.?.read.?(rig.bd.ctx, 0, 1, &dst));
}

test "wear_stats: NULL guards, then the uninitialised handle" {
    var rig: Rig = .{};
    var hi: u32 = 0;
    var lo: u32 = 0;
    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_wear_stats(null, &hi, &lo));
    try std.testing.expectEqualStrings("ftl must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, abi.fw_ftl_wear_stats(&rig.ftl, null, &lo));
    try std.testing.expectEqualStrings("max_out must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, abi.fw_ftl_wear_stats(&rig.ftl, &hi, null));
    try std.testing.expectEqualStrings("min_out must not be nullptr", last_message);
    try expectEqual(core.err_not_initialized, abi.fw_ftl_wear_stats(&rig.ftl, &hi, &lo));
}

test "wear_stats: a cold-start FTL reports zero spread" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    var hi: u32 = 9;
    var lo: u32 = 9;
    try expectEqual(core.ok, abi.fw_ftl_wear_stats(&rig.ftl, &hi, &lo));
    try expectEqual(@as(u32, 0), hi);
    try expectEqual(@as(u32, 0), lo);
}

test "phys_of: NULL guards, uninitialised handle, then the range check" {
    var rig: Rig = .{};
    var phys: u16 = 0;
    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_phys_of(null, 0, &phys));
    try std.testing.expectEqualStrings("ftl must not be nullptr", last_message);
    try expectEqual(core.err_null_ptr, abi.fw_ftl_phys_of(&rig.ftl, 0, null));
    try std.testing.expectEqualStrings("phys_out must not be nullptr", last_message);
    try expectEqual(core.err_not_initialized, abi.fw_ftl_phys_of(&rig.ftl, 0, &phys));

    try expectEqual(core.ok, rig.init());
    try expectEqual(core.err_out_of_range, abi.fw_ftl_phys_of(&rig.ftl, 4, &phys));
    try expectEqual(core.ok, abi.fw_ftl_phys_of(&rig.ftl, 3, &phys));
    try expectEqual(core.unmapped, phys);
}

test "multi-block transfers stride 512 bytes per block" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var src: [block * 3]u8 = undefined;
    @memset(src[0..block], 0xA1);
    @memset(src[block .. block * 2], 0xB2);
    @memset(src[block * 2 ..], 0xC3);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 3, &src));

    var dst: [block * 3]u8 = undefined;
    @memset(&dst, 0x00);
    try expectEqual(core.ok, rig.bd.iface.?.read.?(rig.bd.ctx, 0, 3, &dst));
    try expectEqual(@as(u8, 0xA1), dst[0]);
    try expectEqual(@as(u8, 0xB2), dst[block]);
    try expectEqual(@as(u8, 0xC3), dst[block * 2]);
}

test "zero-count transfers are accepted and touch nothing" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var buf: [block]u8 = undefined;
    try expectEqual(core.ok, rig.bd.iface.?.read.?(rig.bd.ctx, 0, 0, &buf));
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 0, &buf));
    try expectEqual(core.ok, rig.bd.iface.?.erase.?(rig.bd.ctx, 0, 0));
    try expectEqual(@as(u32, 0), rig.fake.programs);
    try expectEqual(@as(u32, 0), rig.fake.erases);
}

// Checkpoint persistence.

/// A rig plus the caller-owned checkpoint buffer the C suite uses.
const CkRig = struct {
    rig: Rig = .{},
    buf: [128]u8 = undefined,
    need: u32 = 0,

    fn init(self: *CkRig) !void {
        try expectEqual(core.ok, self.rig.init());
        @memset(&self.buf, 0);
        try expectEqual(core.ok, abi.fw_ftl_checkpoint_size(&self.rig.ftl, &self.need));
    }
};

test "checkpoint_size: NULL guards log under the checkpoint tag" {
    var rig: Rig = .{};
    var size: u32 = 0;

    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_checkpoint_size(null, &size));
    try expect(std.mem.eql(u8, last_tag, "fw_ftl_checkpoint"));
    try expect(std.mem.eql(u8, last_message, "ftl must not be nullptr"));

    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_checkpoint_size(&rig.ftl, null));
    try expect(std.mem.eql(u8, last_tag, "fw_ftl_checkpoint"));
    try expect(std.mem.eql(u8, last_message, "size_out must not be nullptr"));
}

test "checkpoint_size: an unbound handle is not_initialized, and never logged" {
    var rig: Rig = .{};
    var size: u32 = 0;
    resetLog();
    try expectEqual(core.err_not_initialized, abi.fw_ftl_checkpoint_size(&rig.ftl, &size));
    try expect(std.mem.eql(u8, last_message, ""));
    try expectEqual(@as(u32, 0), size);
}

test "checkpoint_size: every bound span is required" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    var size: u32 = 0;

    const saved_map = rig.ftl.map;
    rig.ftl.map = null;
    try expectEqual(core.err_not_initialized, abi.fw_ftl_checkpoint_size(&rig.ftl, &size));
    rig.ftl.map = saved_map;

    const saved_pblocks = rig.ftl.pblocks;
    rig.ftl.pblocks = null;
    try expectEqual(core.err_not_initialized, abi.fw_ftl_checkpoint_size(&rig.ftl, &size));
    rig.ftl.pblocks = saved_pblocks;

    const saved_scratch = rig.ftl.scratch;
    rig.ftl.scratch = null;
    try expectEqual(core.err_not_initialized, abi.fw_ftl_checkpoint_size(&rig.ftl, &size));
    rig.ftl.scratch = saved_scratch;

    try expectEqual(core.ok, abi.fw_ftl_checkpoint_size(&rig.ftl, &size));
    try expectEqual(@as(u32, 24 + 4 * 2 + 6 * 5), size);
}

test "checkpoint_save: NULL guards, then the sizing status is propagated" {
    var rig: Rig = .{};
    var buf: [128]u8 = @splat(0);

    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_checkpoint_save(null, &buf, buf.len));
    try expect(std.mem.eql(u8, last_message, "ftl must not be nullptr"));

    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_checkpoint_save(&rig.ftl, null, buf.len));
    try expect(std.mem.eql(u8, last_message, "buf must not be nullptr"));

    try expectEqual(core.err_not_initialized, abi.fw_ftl_checkpoint_save(&rig.ftl, &buf, buf.len));
}

test "checkpoint_save: a buffer one byte short is invalid_size" {
    var ck: CkRig = .{};
    try ck.init();
    try expectEqual(core.err_invalid_size, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, ck.need - 1));
    try expectEqual(core.ok, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, ck.need));
}

test "checkpoint_save: a destination aliasing FTL state is invalid_arg" {
    var ck: CkRig = .{};
    try ck.init();

    const over_map: [*]u8 = @ptrCast(&ck.rig.map);
    try expectEqual(core.err_invalid_arg, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, over_map, ck.need));

    const over_pblocks: [*]u8 = @ptrCast(&ck.rig.pblocks);
    try expectEqual(
        core.err_invalid_arg,
        abi.fw_ftl_checkpoint_save(&ck.rig.ftl, over_pblocks, ck.need),
    );

    const over_scratch: [*]u8 = @ptrCast(&ck.rig.scratch);
    try expectEqual(
        core.err_invalid_arg,
        abi.fw_ftl_checkpoint_save(&ck.rig.ftl, over_scratch, ck.need),
    );
}

test "checkpoint_save: inconsistent live tables are invalid_state, nothing written" {
    var ck: CkRig = .{};
    try ck.init();
    ck.rig.map[0] = 2; // mapped, but physical block 2 is still FREE
    try expectEqual(core.err_invalid_state, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, ck.need));
    for (ck.buf) |byte| {
        try expectEqual(@as(u8, 0), byte);
    }
}

test "checkpoint_save: the encoded header is the canonical wire format" {
    var ck: CkRig = .{};
    try ck.init();
    try expectEqual(core.ok, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, @intCast(ck.buf.len)));

    try expectEqual(@as(u8, 'R'), ck.buf[0]);
    try expectEqual(@as(u8, 'F'), ck.buf[1]);
    try expectEqual(@as(u8, 'T'), ck.buf[2]);
    try expectEqual(@as(u8, 'L'), ck.buf[3]);
    try expectEqual(core.ck_version, core.getLe16(ck.buf[core.ck_off_version..]));
    try expectEqual(ck.need, core.getLe32(ck.buf[core.ck_off_total_bytes..]));
    try expectEqual(@as(u32, 4), core.getLe32(ck.buf[core.ck_off_logical_blocks..]));
    try expectEqual(@as(u32, 6), core.getLe32(ck.buf[core.ck_off_physical_blocks..]));
    // Bytes past the checkpoint are never touched.
    for (ck.buf[ck.need..]) |byte| {
        try expectEqual(@as(u8, 0), byte);
    }
}

test "checkpoint: a power cycle survives save, discard and load" {
    var ck: CkRig = .{};
    try ck.init();
    try expectEqual(core.ok, ck.rig.bind());

    var payload: [block]u8 = @splat(0);
    for (&payload, 0..) |*byte, i| {
        byte.* = @truncate(i *% 17 +% 100);
    }
    try expectEqual(core.ok, abi.ftl_iface.write.?(&ck.rig.ftl, 1, 1, &payload));
    const mapped = ck.rig.map[1];
    try expect(mapped != core.unmapped);

    try expectEqual(core.ok, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, @intCast(ck.buf.len)));

    // SRAM loss: the handle and both caller tables go, the medium stays.
    const medium = ck.rig.fake.medium;
    ck.rig.ftl = .{};
    try expectEqual(core.ok, abi.fw_ftl_init(
        &ck.rig.ftl,
        &ck.rig.raw,
        &ck.rig.map,
        4,
        &ck.rig.pblocks,
        6,
        &ck.rig.scratch,
    ));
    ck.rig.fake.medium = medium;
    try expectEqual(core.unmapped, ck.rig.map[1]);

    try expectEqual(core.ok, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &ck.buf, ck.need));
    try expectEqual(mapped, ck.rig.map[1]);
    try expectEqual(core.pstate_live, ck.rig.pblocks[mapped].state);

    var read_back: [block]u8 = @splat(0);
    try expectEqual(core.ok, abi.ftl_iface.read.?(&ck.rig.ftl, 1, 1, &read_back));
    try expect(std.mem.eql(u8, &payload, &read_back));
}

test "checkpoint_load: NULL guards and an unbound handle" {
    var rig: Rig = .{};
    var buf: [64]u8 = @splat(0);

    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_checkpoint_load(null, &buf, buf.len));
    try expect(std.mem.eql(u8, last_message, "ftl must not be nullptr"));

    resetLog();
    try expectEqual(core.err_null_ptr, abi.fw_ftl_checkpoint_load(&rig.ftl, null, buf.len));
    try expect(std.mem.eql(u8, last_message, "buf must not be nullptr"));

    try expectEqual(core.err_not_initialized, abi.fw_ftl_checkpoint_load(&rig.ftl, &buf, buf.len));
}

test "checkpoint_load: a source aliasing FTL state is invalid_arg" {
    var ck: CkRig = .{};
    try ck.init();
    const over_map: [*]const u8 = @ptrCast(&ck.rig.map);
    try expectEqual(core.err_invalid_arg, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, over_map, ck.need));
}

test "checkpoint_load: a rejected checkpoint leaves both live tables alone" {
    var ck: CkRig = .{};
    try ck.init();
    try expectEqual(core.ok, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, @intCast(ck.buf.len)));

    // Make the live state differ from the saved one, then feed in damaged
    // copies: every arm must refuse without touching map or pblocks.
    ck.rig.map[3] = 4;
    ck.rig.pblocks[4].state = core.pstate_live;
    const map_before = ck.rig.map;
    const pblocks_before = ck.rig.pblocks;

    var edit = ck.buf;
    edit[core.ck_header_bytes] ^= 0xFF; // payload edited, trailer stale
    try expectEqual(core.err_crc_mismatch, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &edit, ck.need));

    edit = ck.buf;
    core.putLe32(edit[0..], 0x11223344); // foreign magic
    try expectEqual(core.err_invalid_state, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &edit, ck.need));

    edit = ck.buf;
    core.putLe32(edit[0..], core.ck_legacy_magic_le); // legacy native layout
    try expectEqual(core.err_not_supported, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &edit, ck.need));

    edit = ck.buf;
    core.putLe32(edit[0..], core.ck_legacy_magic_swapped); // legacy, other order
    try expectEqual(core.err_not_supported, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &edit, ck.need));

    // Short of the exact length for this geometry.
    try expectEqual(core.err_invalid_size, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &ck.buf, ck.need - 1));

    try expectEqual(map_before, ck.rig.map);
    for (pblocks_before, ck.rig.pblocks) |want, got| {
        try expectEqual(want.erase_count, got.erase_count);
        try expectEqual(want.state, got.state);
    }
}

test "checkpoint_load: a checkpoint of another geometry is invalid_arg" {
    var ck: CkRig = .{};
    try ck.init();
    try expectEqual(core.ok, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, @intCast(ck.buf.len)));

    var edit = ck.buf;
    core.putLe32(edit[core.ck_off_logical_blocks..], 3);
    core.putLe32(edit[ck.need - core.ck_crc_bytes ..], core.crc32(edit[0 .. ck.need - core.ck_crc_bytes]));
    try expectEqual(core.err_invalid_arg, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &edit, ck.need));
}

test "checkpoint_load: a payload whose mapping contradicts itself is invalid_state" {
    var ck: CkRig = .{};
    try ck.init();
    try expectEqual(core.ok, abi.fw_ftl_checkpoint_save(&ck.rig.ftl, &ck.buf, @intCast(ck.buf.len)));

    // Map logical 0 onto a physical block the payload still calls FREE.
    var edit = ck.buf;
    core.putLe16(edit[core.ck_header_bytes..], 2);
    core.putLe32(edit[ck.need - core.ck_crc_bytes ..], core.crc32(edit[0 .. ck.need - core.ck_crc_bytes]));
    try expectEqual(core.err_invalid_state, abi.fw_ftl_checkpoint_load(&ck.rig.ftl, &edit, ck.need));
}

test "partially initialized handle with null tables returns err_not_initialized without trapping" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    var buf: [core.block_size_bytes]u8 = @splat(0x5A);

    rig.ftl.map = null;
    try expectEqual(core.err_not_initialized, rig.bd.iface.?.read.?(rig.bd.ctx, 0, 1, &buf));
    try expectEqual(core.err_not_initialized, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 1, &buf));
    try expectEqual(core.err_not_initialized, rig.bd.iface.?.erase.?(rig.bd.ctx, 0, 1));

    rig.ftl.map = &rig.map;
    rig.ftl.pblocks = null;
    try expectEqual(core.err_not_initialized, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 1, &buf));
    try expectEqual(core.err_not_initialized, rig.bd.iface.?.erase.?(rig.bd.ctx, 0, 1));
}

test "erase_count saturates at maxInt(u32) on wear-heavy writes without overflowing" {
    var rig: Rig = .{};
    try expectEqual(core.ok, rig.init());
    try expectEqual(core.ok, rig.bind());
    for (&rig.pblocks) |*pb| {
        pb.erase_count = std.math.maxInt(u32);
    }
    var buf: [core.block_size_bytes]u8 = @splat(0x33);
    try expectEqual(core.ok, rig.bd.iface.?.write.?(rig.bd.ctx, 0, 1, &buf));
    var hi: u32 = 0;
    var lo: u32 = 0;
    try expectEqual(core.ok, abi.fw_ftl_wear_stats(&rig.ftl, &hi, &lo));
    try expectEqual(std.math.maxInt(u32), hi);
    try expectEqual(std.math.maxInt(u32), lo);
}
