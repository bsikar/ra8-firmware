//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "ipc_transport.SpscByteRing validates capacity/header and handles multi-wrap framing" {
    var bad_hdr = os.SharedRingHeader{};
    var bad_buf: [48]u8 = @splat(0);
    try testing.expectError(os.IpcError.InvalidCapacity, os.SpscByteRing.format(&bad_hdr, &bad_buf, null));

    var hdr align(32) = os.SharedRingHeader{};
    var buf: [128]u8 align(32) = @splat(0);
    // Attaching before formatting fails with BadHeader.
    try testing.expectError(os.IpcError.BadHeader, os.SpscByteRing.attach(&hdr, &buf, null));

    const BellProbe = struct {
        rings: u32 = 0,
        fn notify(raw: *anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.rings += 1;
        }
    };
    var bell = BellProbe{};

    var producer = try os.SpscByteRing.format(&hdr, &buf, .{ .ptr = @ptrCast(&bell), .notify = BellProbe.notify });
    var consumer = try os.SpscByteRing.attach(&hdr, &buf, null);

    // Push & pop 200 variable-sized frames across many 128-byte ring wraps.
    var rx_buf: [64]u8 = undefined;
    var seq: u32 = 0;
    while (seq < 200) : (seq += 1) {
        const plen: usize = (seq % 27) + 1;
        var tx_buf: [32]u8 = undefined;
        for (tx_buf[0..plen], 0..) |*b, idx| {
            b.* = @truncate((seq *% 7) +% @as(u32, @intCast(idx)));
        }
        try producer.pushFrame(@intCast(seq & 0xFF), 1, tx_buf[0..plen]);
        const meta = (try consumer.popFrame(&rx_buf)).?;
        try testing.expectEqual(@as(u16, @intCast(seq & 0xFF)), meta.msg_type);
        try testing.expectEqual(@as(u16, @intCast(plen)), meta.payload_len);
        try testing.expectEqualSlices(u8, tx_buf[0..plen], rx_buf[0..plen]);
    }
    try testing.expectEqual(@as(u32, 200), bell.rings);
    try testing.expectEqual(@as(usize, 0), consumer.usedBytes());
    try testing.expect((try consumer.popFrame(&rx_buf)) == null);
}

test "ipc_transport.SpscByteRing enforces RingFull backpressure and detects CRC-32 corruption" {
    var hdr align(32) = os.SharedRingHeader{};
    var buf: [64]u8 align(32) = @splat(0);
    var prod = try os.SpscByteRing.format(&hdr, &buf, null);
    var cons = try os.SpscByteRing.attach(&hdr, &buf, null);

    // Each 20B payload consumes 32B (8B hdr + 20B + 4B CRC) -> 2 frames fill 64B ring exactly.
    const msg: [20]u8 = @splat(0x42);
    try prod.pushFrame(1, 0, &msg);
    try prod.pushFrame(2, 0, &msg);
    try testing.expectError(os.IpcError.RingFull, prod.pushFrame(3, 0, &msg));
    try testing.expectEqual(@as(u32, 1), hdr.dropped_frames);

    // Flip a payload byte in frame 1 -> consumer catches CrcMismatch and recovers frame 2!
    buf[10] ^= 0xFF;
    var out: [32]u8 = undefined;
    try testing.expectError(os.IpcError.CrcMismatch, cons.popFrame(&out));
    try testing.expectEqual(@as(u32, 1), hdr.rx_crc_errors);

    const meta2 = (try cons.popFrame(&out)).?;
    try testing.expectEqual(@as(u16, 2), meta2.msg_type);
    try testing.expectEqualSlices(u8, &msg, out[0..meta2.payload_len]);
}

test "ipc_transport.TypedChannel bidirectional M85 <-> M33 communication" {
    const M85Cmd = extern struct {
        seq: u32,
        volume_half_db: i16,
        route: u8,
        amp_mode: u8,
    };
    const M33Reply = extern struct {
        ack_seq: u32,
        position_ms: u32,
        underruns: u32,
        state: u8,
        _pad: [3]u8 = .{ 0, 0, 0 },
    };

    var shm = os.DualCoreChannelStorage(256){};
    const m85_rings = try shm.formatM85(null);
    const m33_rings = try shm.attachM33(null);

    const M85Chan = os.TypedChannel(M85Cmd, M33Reply, 0x10, 0x20);
    const M33Chan = os.TypedChannel(M33Reply, M85Cmd, 0x20, 0x10);

    var m85 = M85Chan.init(m85_rings.tx, m85_rings.rx);
    var m33 = M33Chan.init(m33_rings.tx, m33_rings.rx);

    try m85.send(.{ .seq = 7, .volume_half_db = -18, .route = 1, .amp_mode = 1 });
    try testing.expect(m33.rxPendingBytes() > 0);

    const cmd = (try m33.tryRecv()).?;
    try testing.expectEqual(@as(u32, 7), cmd.seq);
    try testing.expectEqual(@as(i16, -18), cmd.volume_half_db);
    try testing.expectEqual(@as(u8, 1), cmd.route);

    try m33.send(.{ .ack_seq = cmd.seq, .position_ms = 12_345, .underruns = 0, .state = 1 });
    const rep = (try m85.tryRecv()).?;
    try testing.expectEqual(@as(u32, 7), rep.ack_seq);
    try testing.expectEqual(@as(u32, 12_345), rep.position_ms);
    try testing.expect((try m85.tryRecv()) == null);
}
