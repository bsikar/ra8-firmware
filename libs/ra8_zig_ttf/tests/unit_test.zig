//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ttf = @import("ra8_zig_ttf");

test "scratch double-ended allocation and high-water tracking" {
    var backing: [256]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&backing);

    var list = try ttf.Scratch.FrontList(u32).init(&s);
    try list.append(10);
    try list.append(20);
    const mark = s.saveBack();
    const tmp = try s.allocBackZeroed(u16, 8);
    try std.testing.expectEqual(@as(u16, 0), tmp[0]);
    s.restoreBack(mark);
    try list.append(30);

    try std.testing.expectEqualSlices(u32, &.{ 10, 20, 30 }, list.constItems());
    try std.testing.expect(s.highWaterBytes() >= 24);
}
