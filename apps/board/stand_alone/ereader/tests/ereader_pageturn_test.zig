// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_ereader_pageturn.c`.

const std = @import("std");
const pt = @import("er_pageturn");

const k_pageturn_poison_out: u32 = 9;

test "tap thirds: left=prev, middle=none, right=next" {
    const w: i32 = 900; // thirds at 300 / 600
    try std.testing.expectEqual(pt.ErDir.prev, pt.tapToDir(0, w));
    try std.testing.expectEqual(pt.ErDir.prev, pt.tapToDir(299, w));
    try std.testing.expectEqual(pt.ErDir.none, pt.tapToDir(300, w));
    try std.testing.expectEqual(pt.ErDir.none, pt.tapToDir(599, w));
    try std.testing.expectEqual(pt.ErDir.next, pt.tapToDir(600, w));
    try std.testing.expectEqual(pt.ErDir.next, pt.tapToDir(899, w));
    try std.testing.expectEqual(pt.ErDir.none, pt.tapToDir(100, 0)); // zero width -> none
}

test "buttons: sw1=prev, sw2=next, both=prev, none=none" {
    try std.testing.expectEqual(pt.ErDir.prev, pt.buttonsToDir(true, false));
    try std.testing.expectEqual(pt.ErDir.next, pt.buttonsToDir(false, true));
    try std.testing.expectEqual(pt.ErDir.prev, pt.buttonsToDir(true, true)); // prev wins
    try std.testing.expectEqual(pt.ErDir.none, pt.buttonsToDir(false, false));
}

test "step: within-chapter next/prev + none" {
    var ch: u32 = k_pageturn_poison_out;
    var p: u32 = k_pageturn_poison_out;
    var x: bool = true;
    // next within a 3-chapter spine, chapter 1 page 1 of 5 -> page 2
    try std.testing.expect(pt.step(1, 1, 5, 3, pt.ErDir.next, &ch, &p, &x));
    try std.testing.expectEqual(@as(u32, 1), ch);
    try std.testing.expectEqual(@as(u32, 2), p);
    try std.testing.expectEqual(false, x);
    // prev within -> page 0
    try std.testing.expect(pt.step(1, 1, 5, 3, pt.ErDir.prev, &ch, &p, &x));
    try std.testing.expectEqual(@as(u32, 0), p);
    try std.testing.expectEqual(false, x);
    // none -> no change
    try std.testing.expectEqual(false, pt.step(1, 1, 5, 3, pt.ErDir.none, &ch, &p, &x));
}

test "step: chapter crossing + book-end clamp" {
    var ch: u32 = 0;
    var p: u32 = 0;
    var x: bool = false;
    // NEXT at the last page of chapter 0 (3 pages) -> chapter 1 page 0, crossed
    try std.testing.expect(pt.step(0, 2, 3, 3, pt.ErDir.next, &ch, &p, &x));
    try std.testing.expectEqual(@as(u32, 1), ch);
    try std.testing.expectEqual(@as(u32, 0), p);
    try std.testing.expectEqual(true, x);
    // PREV at page 0 of chapter 1 -> chapter 0, last-page sentinel, crossed
    try std.testing.expect(pt.step(1, 0, 4, 3, pt.ErDir.prev, &ch, &p, &x));
    try std.testing.expectEqual(@as(u32, 0), ch);
    try std.testing.expectEqual(@as(u32, pt.k_er_page_last), p);
    try std.testing.expectEqual(true, x);
    // NEXT at the last page of the last chapter -> book end, no change
    try std.testing.expectEqual(false, pt.step(2, 2, 3, 3, pt.ErDir.next, &ch, &p, &x));
    // PREV at page 0 of chapter 0 -> book start, no change
    try std.testing.expectEqual(false, pt.step(0, 0, 3, 3, pt.ErDir.prev, &ch, &p, &x));
}

test "step MC/DC: next/prev boundary conditions" {
    var ch: u32 = 0;
    var p: u32 = 0;
    var x: bool = false;
    // NEXT: A=T -> advance (V1)
    try std.testing.expect(pt.step(0, 0, 2, 2, pt.ErDir.next, &ch, &p, &x));
    try std.testing.expectEqual(@as(u32, 1), p);
    // NEXT: A=F, B=T -> cross (V2)
    try std.testing.expect(pt.step(0, 1, 2, 2, pt.ErDir.next, &ch, &p, &x));
    try std.testing.expect(ch == 1 and p == 0 and x);
    // NEXT: A=F, B=F -> clamp (V3)
    try std.testing.expectEqual(false, pt.step(1, 1, 2, 2, pt.ErDir.next, &ch, &p, &x));
    // PREV: C=T -> retreat (V4)
    try std.testing.expect(pt.step(1, 1, 2, 2, pt.ErDir.prev, &ch, &p, &x));
    try std.testing.expectEqual(@as(u32, 0), p);
    // PREV: C=F, D=T -> cross back (V5)
    try std.testing.expect(pt.step(1, 0, 2, 2, pt.ErDir.prev, &ch, &p, &x));
    try std.testing.expect(ch == 0 and p == @as(u32, pt.k_er_page_last) and x);
    // PREV: C=F, D=F -> clamp (V6)
    try std.testing.expectEqual(false, pt.step(0, 0, 2, 2, pt.ErDir.prev, &ch, &p, &x));
}
