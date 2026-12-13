//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic malformed-frame and malformed-protobuf fuzz test suite for
//! `ra8_zig_c6proto`. Verifies zero panics, zero OOB accesses, clean error
//! paths, and re-encode stability across tens of thousands of adversarial
//! inputs.

const std = @import("std");
const testing = std.testing;
const c6 = @import("ra8_zig_c6proto");
const spi = c6.spi_frame;
const wire = c6.wire;
const schema = c6.schema;

test "fuzz: 10,000 random & bit-mutated SPI frames through classify and Transport" {
    var prng = std.Random.DefaultPrng.init(0x5A17_C601_1613_0001);
    const rng = prng.random();

    var transport = c6.Transport.init();
    var buf: [spi.Frame.bytes]u8 = undefined;

    for (0..10_000) |iter| {
        const len: usize = switch (iter % 5) {
            0 => rng.intRangeAtMost(usize, 0, 24),
            1 => spi.Frame.bytes,
            2 => rng.intRangeAtMost(usize, 12, 128),
            else => rng.intRangeAtMost(usize, 0, spi.Frame.bytes),
        };
        rng.bytes(buf[0..len]);

        // Every 4th iteration, forge a valid SPI header + checksum wrapping
        // random payload bytes so fuzzing penetrates past checksum into TLV & protobuf.
        if ((iter & 3) == 0 and len >= spi.Frame.header_bytes) {
            const avail = @min(len - spi.Frame.header_bytes, spi.Frame.max_payload);
            const plen: u16 = @intCast(rng.intRangeAtMost(usize, 0, avail));
            const if_raw: u4 = @truncate(rng.int(u8));
            _ = spi.sealStaged(buf[0..len], .{
                .if_type = @fromBackingInt(@intCast(if_raw)),
                .if_num = @truncate(rng.int(u8)),
                .flags = rng.int(u8),
                .seq_num = rng.int(u16),
                .throttle_cmd = @fromBackingInt(@intCast(@as(u2, @truncate(rng.int(u8))))),
                .pkt_type = rng.int(u8),
            }, plen);
        }

        _ = spi.classify(buf[0..len]);
        _ = transport.processRxFrame(buf[0..len]);
    }
}

test "fuzz: 10,000 random TLV envelopes and PrivInit capability payloads" {
    var prng = std.Random.DefaultPrng.init(0x5A17_C602_1613_0002);
    const rng = prng.random();

    var buf: [256]u8 = undefined;
    for (0..10_000) |iter| {
        const len = rng.intRangeAtMost(usize, 0, buf.len);
        rng.bytes(buf[0..len]);

        if ((iter & 3) == 0 and len >= 12) {
            buf[0] = spi.SerialTlv.tag_epname;
            std.mem.writeInt(u16, buf[1..3], spi.SerialTlv.ep_len, .little);
            @memcpy(buf[3..9], if ((iter & 4) == 0) spi.SerialTlv.ep_rsp else spi.SerialTlv.ep_evt);
            buf[9] = spi.SerialTlv.tag_data;
        }
        if (spi.SerialTlv.decode(buf[0..len])) |decoded| {
            _ = c6.decodeRpc(decoded.body) catch {};
        }

        if ((iter & 3) == 1 and len >= 2) {
            buf[0] = spi.PrivInit.event_init;
        }
        _ = spi.PrivInit.decodeCapabilities(buf[0..len]);
    }
}

test "fuzz: 15,000 random and structure-mutated protobuf wire streams" {
    var prng = std.Random.DefaultPrng.init(0x5A17_C603_1613_0003);
    const rng = prng.random();

    // Seed corpus of valid encoded RPC messages to mutate
    var seed_bufs: [4][256]u8 = undefined;
    var seed_lens: [4]usize = undefined;
    const seeds = [_]schema.RpcMessage{
        schema.RpcMessage.initCmd(1, .{ .set_wifi_mode = .{ .mode = 1 } }),
        schema.RpcMessage.initCmd(2, .{ .feature_control = .{ .feature = .bluetooth, .command = .bt_enable } }),
        schema.RpcMessage.initResp(3, .{ .wifi_sta_get_rssi = .{ .resp = 0, .rssi = -55 } }),
        schema.RpcMessage.initEvent(4, .{ .sta_scan_done = .{ .resp = 0, .scan_done = .{ .status = 0, .number = 3, .scan_id = 1 } } }),
    };
    for (seeds, 0..) |s, i| {
        const encoded = try c6.encodeRpc(&s, &seed_bufs[i]);
        seed_lens[i] = encoded.len;
    }

    var work: [300]u8 = undefined;
    var reencode_buf: [2048]u8 = undefined;

    for (0..15_000) |iter| {
        var len: usize = 0;
        if ((iter % 3) == 0) {
            // Mutate a valid seed message
            const idx = iter % seeds.len;
            len = seed_lens[idx];
            @memcpy(work[0..len], seed_bufs[idx][0..len]);
            const mutations = rng.intRangeAtMost(usize, 1, 4);
            for (0..mutations) |_| {
                switch (rng.intRangeAtMost(u8, 0, 3)) {
                    0 => {
                        // Bit flip
                        if (len > 0) work[rng.intRangeLessThan(usize, 0, len)] ^= @as(u8, 1) << @as(u3, @truncate(rng.int(u8)));
                    },
                    1 => {
                        // Byte replace
                        if (len > 0) work[rng.intRangeLessThan(usize, 0, len)] = rng.int(u8);
                    },
                    2 => {
                        // Truncate
                        if (len > 0) len = rng.intRangeLessThan(usize, 0, len);
                    },
                    else => {
                        // Append random bytes
                        const extra = rng.intRangeAtMost(usize, 1, 16);
                        if (len + extra <= work.len) {
                            rng.bytes(work[len .. len + extra]);
                            len += extra;
                        }
                    },
                }
            }
        } else {
            // Pure random bytes
            len = rng.intRangeAtMost(usize, 0, 128);
            rng.bytes(work[0..len]);
        }

        // 1) Wire decoder + skipField must never panic
        var dec = wire.Decoder.init(work[0..len]);
        while (true) {
            const tag = (dec.nextTag() catch break) orelse break;
            dec.skipField(tag) catch break;
        }

        // 2) Full Rpc decoder must never panic; any successfully decoded
        //    message must re-encode with exact predicted size and re-decode.
        if (c6.decodeRpc(work[0..len])) |decoded| {
            const sz = try c6.encodedRpcSize(&decoded);
            if (sz <= reencode_buf.len) {
                const reencoded = try c6.encodeRpc(&decoded, &reencode_buf);
                try testing.expectEqual(sz, reencoded.len);
                const decoded2 = try c6.decodeRpc(reencoded);
                try testing.expectEqual(decoded.msg_type, decoded2.msg_type);
                try testing.expectEqual(decoded.msg_id, decoded2.msg_id);
                try testing.expectEqual(decoded.uid, decoded2.uid);
            }
        } else |_| {}
    }
}

test "adversarial malformed inputs: oversized bounded fields, truncated submessages, max depth" {
    var buf: [256]u8 = undefined;

    // 1) Oversized SSID (60 bytes > 33 capacity) inside Req_WifiSetConfig -> FieldCapacityExceeded
    const big_ssid: [60]u8 = @splat('A');
    {
        var enc = wire.Encoder.init(&buf);
        try enc.writeUint32(1, @backingInt(schema.RpcType.req));
        try enc.writeUint32(2, @backingInt(schema.RpcId.req_wifi_set_config));
        // Build nested: Rpc(284) -> WifiSetConfig(2) -> WifiConfig(2) -> WifiStaConfig(1 = big_ssid)
        var sta_buf: [80]u8 = undefined;
        var sta_enc = wire.Encoder.init(&sta_buf);
        try sta_enc.writeBytes(1, &big_ssid);

        var cfg_buf: [96]u8 = undefined;
        var cfg_enc = wire.Encoder.init(&cfg_buf);
        try cfg_enc.writeBytesAlways(2, sta_enc.written());

        var req_buf: [112]u8 = undefined;
        var req_enc = wire.Encoder.init(&req_buf);
        try req_enc.writeBytesAlways(2, cfg_enc.written());

        try enc.writeBytesAlways(284, req_enc.written());
        try testing.expectError(error.FieldCapacityExceeded, c6.decodeRpc(enc.written()));
    }

    // 2) Wire type mismatch on msg_type (field 1 encoded as fixed32 instead of varint)
    {
        var enc = wire.Encoder.init(&buf);
        try enc.writeFixed32(1, 1);
        try testing.expectError(error.WireTypeMismatch, c6.decodeRpc(enc.written()));
    }

    // 3) Length-delimited field claiming 0x7FFF_FFFF bytes in 4-byte buffer -> UnexpectedEof
    const giant_len = [_]u8{ 0x8A, 0x10, 0xFF, 0xFF, 0xFF, 0xFF, 0x07 };
    try testing.expectError(error.UnexpectedEof, c6.decodeRpc(&giant_len));

    // 4) Truncated nested submessage -> UnexpectedEof
    const trunc_sub = [_]u8{ 0x08, 0x01, 0x10, 0x84, 0x02, 0xA2, 0x10, 0x05, 0x08, 0x01 };
    try testing.expectError(error.UnexpectedEof, c6.decodeRpc(&trunc_sub));
}
