//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Where the A/B application slots sit in MRAM, and the erase-then-program
//! page loop that fills one of them.
//!
//! The loop is generic over its flash backend for the same reason the DFU
//! session steps are generic over their HAL: the page sequencing is the part
//! worth testing, and it should not need an MRAM controller to run.
//! `program_abi` binds the real one.

const std = @import("std");
const image = @import("image");
const slot = @import("slot");

/// MRAM slot geometry. Mirrors `ra8_dfu_layout_t` in `ra8_dfu`.
pub const slots = struct {
    /// Slot A base; the application vector table sits here.
    pub const a_base: u32 = 0x0202_0000;
    /// Slot B base.
    pub const b_base: u32 = 0x0208_F000;
    /// Bytes per slot (444 KiB), body plus the trailing header page.
    pub const size: u32 = 0x0006_F000;
    /// Header offset inside a slot: its last program page.
    pub const hdr_offset: u32 = 0x0006_EFE0;
};

/// The byte every MRAM page holds once erased.
pub const erased_byte: u8 = 0xFF;

comptime {
    std.debug.assert(slots.a_base + slots.size == slots.b_base);
    std.debug.assert(slots.hdr_offset == image.layout.img_max);
    std.debug.assert(slots.hdr_offset + image.layout.page_size == slots.size);
}

/// MRAM base of `which`, or 0 for `.none`. Zero is the C sentinel for "no
/// such slot" and every entry point rejects it.
pub fn base(which: slot.Slot) u32 {
    return switch (which) {
        .a => slots.a_base,
        .b => slots.b_base,
        .none => 0,
    };
}

/// The slot that is not `which`. Anything that is not A answers A, which is
/// what the C did and what the bootloader wants: `.none` names no live image,
/// so the other slot is the one to program.
pub fn other(which: slot.Slot) slot.Slot {
    return if (which == .a) .b else .a;
}

/// Whether a body write of `len` bytes at `offset` lands wholly inside the
/// image area, on page boundaries at both ends.
pub fn bodyWriteValid(offset: u32, len: u32) bool {
    if (len == 0 or len % image.layout.page_size != 0) return false;
    if (offset % image.layout.page_size != 0) return false;
    return @as(u64, offset) + @as(u64, len) <= image.layout.img_max;
}

/// Erase each page to the all-ones baseline and program the body over it, one
/// page at a time, lowest address first.
///
/// `flash` supplies `programPage(addr, erased, body)`, which masks interrupts
/// across the pair so no ISR fetches code-MRAM while the array is busy.
///
/// The all-ones operand is this frame's buffer rather than a constant: a
/// constant would be read out of code-MRAM while the array is busy, which
/// faults the bus (the SRAM-resident warning in `ra8_hal` flash). Keeping it on
/// the stack keeps every operand in SRAM.
pub fn writePages(flash: anytype, addr: u32, src: []const u8) !void {
    const len: u32 = std.math.cast(u32, src.len) orelse return error.Overflow;
    if (len > 0 and @as(u64, addr) + @as(u64, len - 1) > std.math.maxInt(u32)) return error.Overflow;
    var erased: [image.layout.page_size]u8 = @splat(erased_byte);
    var off: u32 = 0;
    while (off < len) {
        const chunk = @min(len - off, image.layout.page_size);
        try flash.programPage(addr + off, erased[0..chunk], src[off..][0..chunk]);
        off += chunk;
    }
}

test "slot bases are the documented MRAM addresses" {
    try std.testing.expectEqual(@as(u32, 0x0202_0000), program.base(.a));
    try std.testing.expectEqual(@as(u32, 0x0208_F000), program.base(.b));
    try std.testing.expectEqual(@as(u32, 0), program.base(.none));
}

test "the other slot of anything that is not A is A" {
    try std.testing.expectEqual(slot.Slot.b, program.other(.a));
    try std.testing.expectEqual(slot.Slot.a, program.other(.b));
    try std.testing.expectEqual(slot.Slot.a, program.other(.none));
}

test "a body write must be page aligned at both ends" {
    const page = image.layout.page_size;
    try std.testing.expect(program.bodyWriteValid(0, page));
    try std.testing.expect(program.bodyWriteValid(page, page * 4));
    try std.testing.expect(!program.bodyWriteValid(0, 0));
    try std.testing.expect(!program.bodyWriteValid(0, page - 1));
    try std.testing.expect(!program.bodyWriteValid(1, page));
}

test "a body write may not run past the image area" {
    const page = image.layout.page_size;
    try std.testing.expect(program.bodyWriteValid(image.layout.img_max - page, page));
    try std.testing.expect(!program.bodyWriteValid(image.layout.img_max, page));
    try std.testing.expect(!program.bodyWriteValid(image.layout.img_max - page, page * 2));
}

test "every page is erased to all ones before its body goes down" {
    var writes: std.ArrayList(Recorder.Write) = .empty;
    defer writes.deinit(std.testing.allocator);
    var seen: usize = 0;

    const page = image.layout.page_size;
    const body: [page * 3]u8 = @splat(0xA5);
    try program.writePages(recorder(&writes, &seen, null), 0x0202_0000, &body);

    try std.testing.expectEqual(@as(usize, 6), writes.items.len);
    var i: usize = 0;
    while (i < 3) : (i += 1) {
        const addr = 0x0202_0000 + @as(u32, @intCast(i)) * page;
        const erase = writes.items[i * 2];
        const write = writes.items[i * 2 + 1];
        try std.testing.expect(erase.erased);
        try std.testing.expectEqual(addr, erase.addr);
        try std.testing.expectEqual(program.erased_byte, erase.byte);
        try std.testing.expectEqual(@as(usize, page), erase.len);
        try std.testing.expect(!write.erased);
        try std.testing.expectEqual(addr, write.addr);
        try std.testing.expectEqual(@as(u8, 0xA5), write.byte);
    }
}

test "a short tail is written as one partial page" {
    var writes: std.ArrayList(Recorder.Write) = .empty;
    defer writes.deinit(std.testing.allocator);
    var seen: usize = 0;

    const page = image.layout.page_size;
    const body: [page + 8]u8 = @splat(0x11);
    try program.writePages(recorder(&writes, &seen, null), 0, &body);

    try std.testing.expectEqual(@as(usize, 4), writes.items.len);
    try std.testing.expectEqual(@as(usize, page), writes.items[1].len);
    try std.testing.expectEqual(@as(u32, page), writes.items[2].addr);
    try std.testing.expectEqual(@as(usize, 8), writes.items[3].len);
}

test "the loop stops at the first failing page" {
    var writes: std.ArrayList(Recorder.Write) = .empty;
    defer writes.deinit(std.testing.allocator);
    var seen: usize = 0;

    const page = image.layout.page_size;
    const body: [page * 4]u8 = @splat(0x22);
    try std.testing.expectError(
        error.Flash,
        program.writePages(recorder(&writes, &seen, 2), 0, &body),
    );
    // Two pages committed, the third refused, the fourth never attempted.
    try std.testing.expectEqual(@as(usize, 4), writes.items.len);
    try std.testing.expectEqual(@as(usize, 3), seen);
}

const program = @This();

const upd_sess = @import("upd_session");

/// Records every page the loop drives, in order.
const Recorder = struct {
    const Write = struct { addr: u32, erased: bool, byte: u8, len: usize };

    writes: *std.ArrayList(Write),
    fail_on: ?usize = null,
    seen: *usize,

    pub fn programPage(self: Recorder, addr: u32, erased: []const u8, body: []const u8) error{Flash}!void {
        if (self.fail_on) |at| {
            if (self.seen.* == at) {
                self.seen.* += 1;
                return error.Flash;
            }
        }
        self.seen.* += 1;
        self.writes.append(std.testing.allocator, .{
            .addr = addr,
            .erased = true,
            .byte = erased[0],
            .len = erased.len,
        }) catch unreachable;
        self.writes.append(std.testing.allocator, .{
            .addr = addr,
            .erased = false,
            .byte = body[0],
            .len = body.len,
        }) catch unreachable;
    }
};

fn recorder(writes: *std.ArrayList(Recorder.Write), seen: *usize, fail_on: ?usize) Recorder {
    return .{ .writes = writes, .seen = seen, .fail_on = fail_on };
}
