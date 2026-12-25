//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_imgdec_scratch_t`: the bump allocator a backend carves its working set
//! from, over storage the caller owns.
//!
//! Nothing here reaches an arena. `carve` is the one entry that needs one, and
//! it takes the block already carved rather than the arena itself, which is
//! what keeps this file free of the ring below it and testable on the host.

const abi = @import("types.zig");
const vocab = @import("vocab.zig");

const Scratch = abi.Scratch;
const Err = vocab.Err;

pub const Limits = struct {
    /// Alignment every block is rounded up to.
    pub const alignment: u32 = 16;
};

/// `bytes` rounded up to `Limits.alignment`, or null when that would overflow.
fn roundUp(bytes: usize) ?usize {
    const slack: usize = Limits.alignment - 1;
    if (bytes > std_max_usize - slack) return null;
    return (bytes + slack) & ~slack;
}

const std_max_usize: usize = ~@as(usize, 0);

fn usable(scratch: *const Scratch) bool {
    return scratch.base != null and scratch.cap != 0 and scratch.offset <= scratch.cap;
}

/// Take `bytes` off the cursor, or null when the remaining capacity cannot
/// cover the rounded-up request.
fn reserve(scratch: *Scratch, bytes: usize) ?[*]u8 {
    const base = scratch.base orelse return null;
    if (scratch.offset > scratch.cap or scratch.live == std_max_usize) return null;
    const want = roundUp(bytes) orelse return null;
    if (want > scratch.cap - scratch.offset) return null;

    const block = base + scratch.offset;
    scratch.offset += want;
    scratch.live += 1;
    if (scratch.offset > scratch.high_water) scratch.high_water = scratch.offset;
    return block;
}

fn isPow2(value: u32) bool {
    return (value & (value -% 1)) == 0;
}

/// Point `scratch` at `store`.
pub fn init(scratch: *Scratch, store: []u8) u16 {
    if (store.len == 0) return Err.invalid_size;
    scratch.* = .{ .base = store.ptr, .cap = store.len };
    return Err.ok;
}

/// Drop every outstanding block without touching the backing store.
pub fn reset(scratch: *Scratch) void {
    scratch.offset = 0;
    scratch.live = 0;
}

pub fn alloc(scratch: *Scratch, bytes: usize) ?[*]u8 {
    if (!usable(scratch) or bytes == 0) return null;
    return reserve(scratch, bytes);
}

pub fn calloc(scratch: *Scratch, count: usize, size: usize) ?[*]u8 {
    if (!usable(scratch) or count == 0 or size == 0) return null;
    if (count > std_max_usize / size) return null;

    const bytes = count * size;
    const block = reserve(scratch, bytes) orelse return null;
    @memset(block[0..bytes], 0);
    return block;
}

pub fn realloc(scratch: *Scratch, ptr: ?[*]u8, old_bytes: usize, new_bytes: usize) ?[*]u8 {
    if (!usable(scratch) or new_bytes == 0) return null;

    const block = reserve(scratch, new_bytes) orelse return null;
    if (ptr) |old| {
        const carry = @min(old_bytes, new_bytes);
        if (carry != 0) @memcpy(block[0..carry], old[0..carry]);
        free(scratch, old);
    }
    return block;
}

/// Release one block. The cursor only rewinds once the last one is gone, which
/// is what makes this a bump allocator rather than a heap.
pub fn free(scratch: *Scratch, ptr: ?[*]u8) void {
    if (ptr == null or scratch.live == 0) return;
    scratch.live -= 1;
    if (scratch.live == 0) scratch.offset = 0;
}

pub fn highWater(scratch: *const Scratch) usize {
    return scratch.high_water;
}

/// The alignment a carve of `align_req` actually uses, or an error code when
/// the request cannot be honoured.
///
/// The arena call itself sits at the membrane: this answers the part of
/// `fw_imgdec_scratch_carve` that is a decision rather than an allocation.
pub fn carveAlign(bytes: u32, align_req: u32) union(enum) { ok: u32, fault: u16 } {
    if (bytes == 0) return .{ .fault = Err.invalid_size };

    const want = if (align_req == 0) Limits.alignment else align_req;
    if (!isPow2(want)) return .{ .fault = Err.invalid_arg };
    if (want > Limits.alignment) return .{ .fault = Err.not_supported };
    return .{ .ok = want };
}

const std = @import("std");
const test_sut = @This();

fn testStore() [256]u8 {
    return @as([256]u8, @splat(0));
}

test "init points the cursor at the caller's store" {
    var backing = testStore();
    var s: Scratch = .{};
    try std.testing.expectEqual(@as(u16, 0), test_sut.init(@ptrCast(&s), &backing));
    try std.testing.expectEqual(@as(usize, 256), s.cap);
    try std.testing.expectEqual(@as(usize, 0), s.offset);
}

test "init of an empty store is a size fault" {
    var s: Scratch = .{};
    try std.testing.expectEqual(@as(u16, 0x105), test_sut.init(@ptrCast(&s), &[_]u8{}));
}

test "every block is rounded up to the alignment" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    _ = test_sut.alloc(@ptrCast(&s), 1);
    try std.testing.expectEqual(@as(usize, 16), s.offset);
    _ = test_sut.alloc(@ptrCast(&s), 17);
    try std.testing.expectEqual(@as(usize, 48), s.offset);
}

test "a request past the remaining capacity is refused" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    try std.testing.expect(test_sut.alloc(@ptrCast(&s), 256) != null);
    try std.testing.expect(test_sut.alloc(@ptrCast(&s), 1) == null);
}

test "a zero-byte alloc is refused and an unusable scratch allocates nothing" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    try std.testing.expect(test_sut.alloc(@ptrCast(&s), 0) == null);

    var empty: Scratch = .{};
    try std.testing.expect(test_sut.alloc(@ptrCast(&empty), 8) == null);
}

test "calloc zeroes what it hands back" {
    var backing = testStore();
    @memset(&backing, 0xAA);
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    const block = test_sut.calloc(@ptrCast(&s), 4, 8).?;
    for (block[0..32]) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "calloc refuses a count times size that would overflow" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    const half = (~@as(usize, 0) / 2) + 1;
    try std.testing.expect(test_sut.calloc(@ptrCast(&s), half, 4) == null);
}

test "realloc carries the shorter of the two lengths across" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    const first = test_sut.alloc(@ptrCast(&s), 8).?;
    @memcpy(first[0..8], "abcdefgh");
    const grown = test_sut.realloc(@ptrCast(&s), first, 8, 32).?;
    try std.testing.expectEqualStrings("abcdefgh", grown[0..8]);

    const shrunk = test_sut.realloc(@ptrCast(&s), grown, 32, 4).?;
    try std.testing.expectEqualStrings("abcd", shrunk[0..4]);
}

test "realloc of a null pointer is a plain alloc" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    try std.testing.expect(test_sut.realloc(@ptrCast(&s), null, 0, 16) != null);
    try std.testing.expectEqual(@as(usize, 1), s.live);
}

test "the cursor rewinds only once the last block is freed" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    const a = test_sut.alloc(@ptrCast(&s), 16).?;
    const b = test_sut.alloc(@ptrCast(&s), 16).?;
    try std.testing.expectEqual(@as(usize, 32), s.offset);

    test_sut.free(@ptrCast(&s), a);
    try std.testing.expectEqual(@as(usize, 32), s.offset);
    test_sut.free(@ptrCast(&s), b);
    try std.testing.expectEqual(@as(usize, 0), s.offset);
}

test "freeing a null pointer or an empty scratch does nothing" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    test_sut.free(@ptrCast(&s), null);
    test_sut.free(@ptrCast(&s), backing[0..].ptr);
    try std.testing.expectEqual(@as(usize, 0), s.live);
}

test "high water survives a reset" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);
    _ = test_sut.alloc(@ptrCast(&s), 64);
    test_sut.reset(@ptrCast(&s));
    try std.testing.expectEqual(@as(usize, 0), s.offset);
    try std.testing.expectEqual(@as(usize, 64), test_sut.highWater(@ptrCast(&s)));
}

test "a carve of zero bytes is a size fault" {
    try std.testing.expectEqual(@as(u16, 0x105), test_sut.carveAlign(0, 16).fault);
}

test "a zero alignment means the default" {
    try std.testing.expectEqual(@as(u32, 16), test_sut.carveAlign(64, 0).ok);
}

test "a non-power-of-two alignment is an argument fault" {
    try std.testing.expectEqual(@as(u16, 0x103), test_sut.carveAlign(64, 12).fault);
}

test "an alignment stricter than the default is unsupported" {
    try std.testing.expectEqual(@as(u16, 0x107), test_sut.carveAlign(64, 32).fault);
}

test "a looser power-of-two alignment is honoured as asked" {
    try std.testing.expectEqual(@as(u32, 8), test_sut.carveAlign(64, 8).ok);
}

test "a corrupted offset past cap or roundUp overflow is refused cleanly" {
    var backing = testStore();
    var s: Scratch = .{};
    _ = test_sut.init(@ptrCast(&s), &backing);

    // Request near maxInt(usize) overflows roundUp and returns null.
    try std.testing.expect(test_sut.alloc(@ptrCast(&s), std_max_usize) == null);
    try std.testing.expect(test_sut.alloc(@ptrCast(&s), std_max_usize - 7) == null);

    // Corrupted offset > cap refuses without underflowing cap - offset.
    s.offset = s.cap + 16;
    try std.testing.expect(test_sut.alloc(@ptrCast(&s), 16) == null);
    try std.testing.expect(test_sut.calloc(@ptrCast(&s), 1, 16) == null);
    try std.testing.expect(test_sut.realloc(@ptrCast(&s), null, 0, 16) == null);
}
