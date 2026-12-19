// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_npu` (RA8FW-1716):
//! exercises FlatBuffer `Reader`, `.tflite` `Model.parse` + subgraph/tensor/
//! operator/quantization/metadata traversal, Vela `COP1` payload unwrapping,
//! Ethos-U55 command-stream validation, `OfflineAlloc`, and `NPUB` parsing.

const std = @import("std");
const npu = @import("fw_npu");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 16384;
var s_in_buf: [max_input]u8 = undefined;

fn walkSubgraph(sg: npu.tflite.SubGraph) void {
    _ = sg.name() catch {};
    _ = sg.inputs() catch {};
    _ = sg.outputs() catch {};

    const t_count = @min(sg.tensorCount() catch 0, 32);
    for (0..t_count) |ti| {
        const t = sg.tensor(ti) catch break;
        _ = t.tensorType() catch {};
        _ = t.bufferIndex() catch {};
        _ = t.name() catch {};
        _ = t.elementCount() catch {};
        _ = t.byteSize() catch {};
        _ = t.shape4D() catch {};
        if (t.quantization() catch null) |q| {
            _ = q.scales() catch {};
            _ = q.zeroPoints() catch {};
        }
    }

    const op_count = @min(sg.operatorCount() catch 0, 32);
    for (0..op_count) |oi| {
        const op = sg.operator(oi) catch break;
        _ = op.opcodeIndex() catch {};
        _ = op.builtinOptionsType() catch {};
        _ = op.conv2dOptions() catch {};
        _ = op.pool2dOptions() catch {};
        if (op.customOptions() catch null) |cop| {
            if (npu.vela.unwrapCop1(cop)) |view| {
                _ = npu.vela.validateCommandStream(view.command_stream) catch {};
            } else |_| {}
        }
    }
}

fn fuzzTfliteAndFlatbuffer(data: []const u8) void {
    if (npu.flatbuffer.Reader.init(data)) |reader| {
        _ = reader.rootTable() catch {};
    } else |_| {}

    const model = npu.tflite.Model.parse(data) catch return;
    _ = model.version() catch {};
    _ = model.description() catch {};

    const oc_count = @min(model.operatorCodeCount() catch 0, 32);
    for (0..oc_count) |i| {
        const oc = model.operatorCode(i) catch break;
        _ = oc.builtinCode() catch {};
        _ = oc.customCode() catch {};
        _ = oc.isEthosU() catch {};
    }

    const sg_count = @min(model.subgraphCount() catch 0, 8);
    for (0..sg_count) |i| {
        const sg = model.subgraph(i) catch break;
        walkSubgraph(sg);
    }
}

fn fuzzVela(data: []const u8) void {
    if (npu.vela.unwrapCop1(data)) |view| {
        _ = npu.vela.validateCommandStream(view.command_stream) catch {};
    } else |_| {}
    _ = npu.vela.validateCommandStream(data) catch {};
    if (npu.vela.OfflineAlloc.parse(data)) |oa| {
        _ = oa.offsetOf(0) catch {};
    } else |_| {}
    if (npu.vela.parseNpub(data)) |nv| {
        _ = npu.vela.validateCommandStream(nv.cmd_stream) catch {};
    } else |_| {}
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    fuzzTfliteAndFlatbuffer(data);
    fuzzVela(data);
}

// --- tests ---

test "fw_npu corpus seeds replay safely across FlatBuffer, TFLite, and Vela parsers" {
    for (fuzz_corpus.fw_npu) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x4E50_5535_0000_1716);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_npu) |seed| {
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

test "fuzz: fw_npu flatbuffer, tflite model, and vela command-stream parsers" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_npu);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
