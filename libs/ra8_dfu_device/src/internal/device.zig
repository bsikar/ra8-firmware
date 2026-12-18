//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The USB-DFU device class's state, with no USB and no MRAM in it.
//!
//! `write` stages one DNLOAD block, pads a short final block to a whole
//! 32-byte MRAM page with the erased value and programs it; the first
//! program error latches. `readSpan` clamps a DFU_UPLOAD to the bytes
//! accepted so far. `workerStep` commits the slot header once, after the
//! host's end-of-download, with a sequence one past the other slot's.
//!
//! The programmer is a parameter so the tests can drive the sequence with a
//! fake: it needs `image(target, offset, bytes) u16`, `commit(target,
//! img_len, seq) u16` and `otherSeq(target) u32`.

const std = @import("std");

/// wTransferSize: bytes per DFU block.
pub const block_bytes: u32 = 64;
/// MRAM programs whole 32-byte pages.
const page_mask: u32 = 0x1F;
/// MRAM's erased value, used to pad a short final block.
const erased_byte: u8 = 0xFF;
/// `k_ra8_ok`.
pub const ok: u16 = 0;

/// The C `ra8_dfu_slot_t` values a device may target.
pub const Slot = enum(u8) {
    a = 0,
    b = 1,
};

/// The part of the target slot a DFU_UPLOAD block reads.
pub const Span = struct {
    offset: u32,
    len: u32,
};

pub const State = struct {
    target: Slot = .b,
    prepared: bool = false,
    manifest: bool = false,
    committed: bool = false,
    img_len: u32 = 0,
    writes: u32 = 0,
    prog_err: u16 = ok,
    stage: [block_bytes]u8 = undefined,

    /// Ignores anything that is not slot A or B, as the C did.
    pub fn setTarget(self: *State, raw: u8) void {
        self.target = std.enums.fromInt(Slot, raw) orelse return;
    }

    /// An empty block is the host's end-of-download.
    pub fn write(self: *State, programmer: anytype, block_number: u32, data: []const u8) void {
        if (data.len == 0) {
            self.manifest = true;
            return;
        }
        const len: u32 = @intCast(@min(data.len, block_bytes));
        @memcpy(self.stage[0..len], data[0..len]);
        const padded = (len + page_mask) & ~page_mask;
        @memset(self.stage[len..padded], erased_byte);
        const offset = block_number *% block_bytes;
        const err = programmer.image(self.target, offset, self.stage[0..padded]);
        if (err != ok) {
            self.prog_err = err;
            return;
        }
        self.writes +%= 1;
        self.img_len = @max(self.img_len, offset +% padded);
    }

    /// Null once `block_number` is past the image.
    pub fn readSpan(self: *const State, block_number: u32, length: u32) ?Span {
        const offset = block_number *% block_bytes;
        if (offset >= self.img_len) return null;
        return .{ .offset = offset, .len = @min(self.img_len - offset, length) };
    }

    pub fn mediaOk(self: *const State) bool {
        return self.prog_err == ok;
    }

    pub fn workerStep(self: *State, programmer: anytype) u16 {
        if (!self.manifest or self.committed or !self.prepared or self.prog_err != ok) {
            return self.prog_err;
        }
        const seq = programmer.otherSeq(self.target) +% 1;
        const err = programmer.commit(self.target, self.img_len, seq);
        if (err != ok) self.prog_err = err;
        self.committed = true;
        return err;
    }
};

// --- tests ---

const device = @This();
const usbx = @import("usbx");

const Call = struct { target: device.Slot, offset: u32, bytes: [device.block_bytes]u8, len: u32 };

const Fake = struct {
    calls: [8]Call = undefined,
    count: usize = 0,
    fail_at: ?usize = null,
    commits: u32 = 0,
    committed_len: u32 = 0,
    committed_seq: u32 = 0,
    other_seq: u32 = 6,

    pub fn image(self: *Fake, target: device.Slot, offset: u32, bytes: []const u8) u16 {
        var call = Call{ .target = target, .offset = offset, .bytes = undefined, .len = @intCast(bytes.len) };
        @memcpy(call.bytes[0..bytes.len], bytes);
        self.calls[self.count] = call;
        self.count += 1;
        if (self.fail_at) |at| if (at + 1 == self.count) return 0x405;
        return device.ok;
    }

    pub fn commit(self: *Fake, _: device.Slot, img_len: u32, seq: u32) u16 {
        self.commits += 1;
        self.committed_len = img_len;
        self.committed_seq = seq;
        return device.ok;
    }

    pub fn otherSeq(self: *Fake, _: device.Slot) u32 {
        return self.other_seq;
    }
};

test "a full block is programmed as is at block * 64" {
    var state = device.State{};
    var fake = Fake{};
    const block: [device.block_bytes]u8 = @splat(0xA5);
    state.write(&fake, 3, &block);
    try std.testing.expectEqual(@as(u32, 192), fake.calls[0].offset);
    try std.testing.expectEqual(device.block_bytes, fake.calls[0].len);
    try std.testing.expectEqual(device.Slot.b, fake.calls[0].target);
    try std.testing.expectEqual(@as(u32, 256), state.img_len);
    try std.testing.expectEqual(@as(u32, 1), state.writes);
}

test "a short final block is padded to a 32-byte page with 0xFF" {
    var state = device.State{};
    var fake = Fake{};
    state.write(&fake, 0, &[_]u8{ 1, 2, 3 });
    const call = fake.calls[0];
    try std.testing.expectEqual(@as(u32, 32), call.len);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3 }, call.bytes[0..3]);
    for (call.bytes[3..32]) |byte| try std.testing.expectEqual(@as(u8, 0xFF), byte);
    try std.testing.expectEqual(@as(u32, 32), state.img_len);
}

test "the first program error latches and stops counting" {
    var state = device.State{};
    var fake = Fake{ .fail_at = 1 };
    const block: [device.block_bytes]u8 = @splat(0);
    state.write(&fake, 0, &block);
    state.write(&fake, 1, &block);
    try std.testing.expectEqual(@as(u16, 0x405), state.prog_err);
    try std.testing.expect(!state.mediaOk());
    try std.testing.expectEqual(@as(u32, 1), state.writes);
    try std.testing.expectEqual(@as(u32, 64), state.img_len);
}

test "an empty block is end-of-download" {
    var state = device.State{};
    var fake = Fake{};
    state.write(&fake, 9, &.{});
    try std.testing.expect(state.manifest);
    try std.testing.expectEqual(@as(usize, 0), fake.count);
}

test "an upload is clamped to the bytes accepted" {
    const state = device.State{ .img_len = 100 };
    try std.testing.expectEqual(device.Span{ .offset = 64, .len = 36 }, state.readSpan(1, 64).?);
    try std.testing.expectEqual(device.Span{ .offset = 0, .len = 16 }, state.readSpan(0, 16).?);
    try std.testing.expectEqual(@as(?device.Span, null), state.readSpan(2, 64));
}

test "the worker commits once, after manifest, one past the other slot" {
    var state = device.State{ .prepared = true, .img_len = 128 };
    var fake = Fake{};
    try std.testing.expectEqual(device.ok, state.workerStep(&fake));
    try std.testing.expectEqual(@as(u32, 0), fake.commits);
    state.manifest = true;
    try std.testing.expectEqual(device.ok, state.workerStep(&fake));
    try std.testing.expectEqual(device.ok, state.workerStep(&fake));
    try std.testing.expectEqual(@as(u32, 1), fake.commits);
    try std.testing.expectEqual(@as(u32, 128), fake.committed_len);
    try std.testing.expectEqual(@as(u32, 7), fake.committed_seq);
    try std.testing.expect(state.committed);
}

test "the worker never commits an unprepared slot or a failed download" {
    var fake = Fake{};
    var unprepared = device.State{ .manifest = true };
    _ = unprepared.workerStep(&fake);
    var failed = device.State{ .manifest = true, .prepared = true, .prog_err = 0x405 };
    try std.testing.expectEqual(@as(u16, 0x405), failed.workerStep(&fake));
    try std.testing.expectEqual(@as(u32, 0), fake.commits);
}

test "set_target accepts only slot A or B" {
    var state = device.State{};
    state.setTarget(0);
    try std.testing.expectEqual(device.Slot.a, state.target);
    state.setTarget(2);
    try std.testing.expectEqual(device.Slot.a, state.target);
}

test "the USBX parameter block is packed cleanly per target C ABI" {
    const flags_span = 2 * @sizeOf(c_ulong);
    const expected_size = flags_span + 7 * @sizeOf([*]u8) + @alignOf(usbx.DfuParameter);
    try std.testing.expectEqual(expected_size, @sizeOf(usbx.DfuParameter));
    try std.testing.expectEqual(flags_span + 6 * @sizeOf([*]u8), @offsetOf(usbx.DfuParameter, "framework"));
}

test "device diagnostic fields start at zero and latch after blocks and manifest" {
    var state = device.State{};
    try std.testing.expectEqual(@as(u32, 0), state.img_len);
    try std.testing.expectEqual(@as(u32, 0), state.writes);
    try std.testing.expect(!state.manifest);

    var fake = Fake{};
    const block: [device.block_bytes]u8 = @splat(0x5A);
    state.write(&fake, 0, &block);
    state.write(&fake, 1, &block);
    try std.testing.expectEqual(@as(u32, 2), state.writes);
    try std.testing.expectEqual(@as(u32, 2 * device.block_bytes), state.img_len);
    try std.testing.expect(!state.manifest);

    state.write(&fake, 2, &.{});
    try std.testing.expect(state.manifest);
    try std.testing.expectEqual(@as(u32, 2), state.writes);
    try std.testing.expectEqual(@as(u32, 2 * device.block_bytes), state.img_len);
}
