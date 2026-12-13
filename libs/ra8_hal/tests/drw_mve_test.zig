//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for internal/drw_mve.zig (RA8FW-1525).

const std = @import("std");
const mve = @import("drw_mve");

const Ops = struct {
    errs: usize = 0,
    pub fn logError(self: *Ops, _: [*:0]const u8) void {
        self.errs += 1;
    }
};

test "pixel conversions match scalar packing" {
    var ops = Ops{};
    const rgb888 = [_]u8{ 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF };
    var out: [3]u16 = undefined;
    try std.testing.expectEqual(mve.ok, mve.rgb888ToRgb565(&ops, &rgb888, &out, 3));
    try std.testing.expectEqual(@as(u16, 0xF800), out[0]);
    try std.testing.expectEqual(@as(u16, 0x07E0), out[1]);
    try std.testing.expectEqual(@as(u16, 0x001F), out[2]);

    const gray = [_]u8{ 0x00, 0xFF };
    var gout: [2]u16 = undefined;
    try std.testing.expectEqual(mve.ok, mve.gray8ToRgb565(&ops, &gray, &gout, 2));
    try std.testing.expectEqual(@as(u16, 0x0000), gout[0]);
    try std.testing.expectEqual(@as(u16, 0xFFFF), gout[1]);
}
