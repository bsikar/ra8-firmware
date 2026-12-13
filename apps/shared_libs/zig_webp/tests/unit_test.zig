const std = @import("std");
const webp = @import("zig_webp");

test "scratch arena basic alloc and rewind" {
    var backing: [256]u8 align(16) = undefined;
    var a = webp.ScratchArena.init(&backing);
    const m = a.mark();
    const s = try a.allocZeroed(u32, 16);
    try std.testing.expectEqual(@as(usize, 16), s.len);
    try std.testing.expectEqual(@as(u32, 0), s[0]);
    a.rewind(m);
    try std.testing.expectEqual(@as(usize, 0), a.offset);
    try std.testing.expect(a.high_water >= 64);
}
