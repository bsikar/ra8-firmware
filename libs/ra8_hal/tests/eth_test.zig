const std = @import("std");
const eth = @import("eth");

test "channelToPort and statInc" {
    try std.testing.expectEqual(@as(u8, 0), eth.channelToPort(0));
    try std.testing.expectEqual(@as(u8, 1), eth.channelToPort(1));

    var c: u32 = 41;
    eth.statInc(&c);
    try std.testing.expectEqual(@as(u32, 42), c);
    c = 0xFFFF_FFFF;
    eth.statInc(&c);
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), c);
}

test "resolveSizes defaults and validation" {
    const def = eth.resolveSizes(&.{}) orelse return error.ExpectedValid;
    try std.testing.expectEqual(eth.num_tx_desc, def.tx);
    try std.testing.expectEqual(eth.num_rx_desc, def.rx);
    try std.testing.expectEqual(eth.buf_size, def.bs);

    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .num_tx_descriptors = 9 }));
    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .num_rx_descriptors = 9 }));
    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .buffer_size = 32 }));
    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .buffer_size = 2000 }));
}

test "rx slot and basic descriptor stamp" {
    try std.testing.expectEqual(@as(u32, 3), eth.testRxSlot(11, 9));
    var d: eth.BasicDesc = .{ .ds_h_info0 = 0xA0, .err_die_dt = 0x05 };
    eth.stampBasicDescFsingle(&d, 0x5AA);
    try std.testing.expectEqual(@as(u8, 0xAA), d.ds_l);
    try std.testing.expectEqual(@as(u8, 0xA5), d.ds_h_info0);
    try std.testing.expectEqual(@as(u8, 0x85), d.err_die_dt);
}
