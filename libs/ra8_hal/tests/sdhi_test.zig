const std = @import("std");
const sdhi = @import("sdhi");

test "mstp ids and clock divider word" {
    try std.testing.expectEqual(@as(?u16, sdhi.mstp_sdhi0), sdhi.mstpId(0));
    try std.testing.expectEqual(@as(?u16, sdhi.mstp_sdhi1), sdhi.mstpId(1));
    try std.testing.expectEqual(@as(?u16, null), sdhi.mstpId(2));

    const cur: u32 = sdhi.clk_ctrl_clken_mask | sdhi.clk_ctrl_clkctrlen_mask | 0x40;
    try std.testing.expectEqual(@as(u32, sdhi.clk_ctrl_clken_mask | sdhi.clk_ctrl_clkctrlen_mask | 0x04), sdhi.clockControlWord(cur, 0x304));
}

test "bus width option and acmd6 acceptance" {
    try std.testing.expectEqual(@as(?u32, 0x0000_C0E0), sdhi.busWidthOption(0x0000_40E0, sdhi.bus_width_1bit));
    try std.testing.expectEqual(@as(?u32, 0x0000_40E0), sdhi.busWidthOption(0x0000_C0E0, sdhi.bus_width_4bit));
    try std.testing.expectEqual(@as(?u32, 0x0000_60E0), sdhi.busWidthOption(0x0000_C0E0, sdhi.bus_width_8bit));
    try std.testing.expectEqual(@as(?u32, null), sdhi.busWidthOption(0x0000_C0E0, 2));

    try std.testing.expect(sdhi.acmd6Accepted(sdhi.r1_app_cmd_mask, 0));
    try std.testing.expect(!sdhi.acmd6Accepted(0, 0));
    try std.testing.expect(!sdhi.acmd6Accepted(sdhi.r1_app_cmd_mask, 0x0040_0000));
}

test "fifo little-endian word pack and unpack" {
    const src = [4]u8{ 0x78, 0x56, 0x34, 0x12 };
    const w = sdhi.packFifoWord(&src);
    try std.testing.expectEqual(@as(u32, 0x1234_5678), w);
    var dst: [4]u8 = undefined;
    sdhi.unpackFifoWord(w, &dst);
    try std.testing.expectEqualSlices(u8, &src, &dst);
}
