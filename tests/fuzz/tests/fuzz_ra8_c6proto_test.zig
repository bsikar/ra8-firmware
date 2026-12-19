// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `ra8_c6proto` (RA8FW-1716):
//! exercises ESP-Hosted SPI frame classification, SerialTlv, PrivInit,
//! fragment Reassembler, protobuf3 `wire.Decoder`, `decodeRpc`,
//! `decodeRpcSpiFrame`, and full `Transport.processRxFrame`.

const std = @import("std");
const c6 = @import("ra8_c6proto");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = c6.spi_frame.Frame.bytes;
var s_in_buf: [max_input]u8 = undefined;
var s_reenc_buf: [1024]u8 = undefined;

fn fuzzWireWalk(data: []const u8) void {
    var dec = c6.wire.Decoder.init(data);
    var fields: usize = 0;
    while (fields < 64) : (fields += 1) {
        const tag = (dec.nextTag() catch break) orelse break;
        dec.skipField(tag) catch break;
    }
}

fn fuzzRpcAndFrames(data: []const u8) void {
    _ = c6.spi_frame.classify(data);
    _ = c6.spi_frame.SerialTlv.decode(data);
    _ = c6.spi_frame.PrivInit.decodeCapabilities(data);

    if (c6.decodeRpc(data)) |msg| {
        _ = c6.encodeRpc(&msg, &s_reenc_buf) catch {};
    } else |_| {}

    _ = c6.decodeRpcSpiFrame(data) catch {};

    var transport = c6.Transport.init();
    _ = transport.processRxFrame(data);
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    fuzzWireWalk(data);
    fuzzRpcAndFrames(data);
}

// --- tests ---

test "ra8_c6proto corpus seeds replay safely across SPI framing, TLV, and protobuf3 RPC" {
    for (fuzz_corpus.ra8_c6proto) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x4336_5052_0000_1716);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.ra8_c6proto) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: ra8_c6proto spi frame, tlv, protobuf3 wire, and rpc codec" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.ra8_c6proto);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
