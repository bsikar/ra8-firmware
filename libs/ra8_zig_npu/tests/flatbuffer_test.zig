//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and malformed-input bounds tests for `flatbuffer.zig` and `tflite.zig`.

const std = @import("std");
const npu = @import("ra8_zig_npu");
const fb_builder = @import("fb_builder.zig");

const fb = npu.flatbuffer;
const tflite = npu.tflite;

fn buildMinimalModel(backing: []u8) []const u8 {
    var b = fb_builder.Builder.init(backing);
    const b0 = b.createBuffer(&.{});
    const b1 = b.createBuffer(&.{ 1, 2, 3, 4 });
    const q = b.createQuant(&.{0.5}, &.{0}, 0);
    const t0 = b.createTensor(&.{ 1, 2, 2, 1 }, .int8, 0, "in", q);
    const t1 = b.createTensor(&.{ 1, 2, 2, 1 }, .int8, 1, "const_w", q);
    const oc0 = b.createOperatorCode(.conv_2d, null);
    const oc1 = b.createOperatorCode(.custom, "ethos-u");
    const opt = b.createConv2DOptions(.valid, 1, 1, .relu);
    const op0 = b.createOperator(0, &.{ 0, 1 }, &.{0}, .conv_2d, opt);
    const sg = b.createSubGraph(&.{ t0, t1 }, &.{0}, &.{0}, &.{op0}, "main");
    const m = b.createModel(&.{ oc0, oc1 }, &.{sg}, &.{ b0, b1 }, &.{}, "unit-model");
    return b.finish(m, tflite.file_identifier);
}

test "tflite parses valid model metadata, tensors, opcodes, and buffers" {
    var backing: [2048]u8 = undefined;
    const raw = buildMinimalModel(&backing);

    const model = try tflite.Model.parse(raw);
    try std.testing.expectEqual(@as(u32, 3), try model.version());
    try std.testing.expectEqualStrings("unit-model", try model.description());
    try std.testing.expectEqual(@as(usize, 2), try model.operatorCodeCount());
    try std.testing.expectEqual(@as(usize, 1), try model.subgraphCount());
    try std.testing.expectEqual(@as(usize, 2), try model.bufferCount());

    const oc0 = try model.operatorCode(0);
    try std.testing.expectEqual(tflite.BuiltinOperator.conv_2d, try oc0.builtinCode());
    try std.testing.expect(!(try oc0.isEthosU()));

    const oc1 = try model.operatorCode(1);
    try std.testing.expectEqual(tflite.BuiltinOperator.custom, try oc1.builtinCode());
    try std.testing.expect(try oc1.isEthosU());

    const sg = try model.subgraph(0);
    try std.testing.expectEqualStrings("main", try sg.name());
    try std.testing.expectEqual(@as(usize, 2), try sg.tensorCount());

    const t0 = try sg.tensor(0);
    try std.testing.expectEqualStrings("in", try t0.name());
    try std.testing.expectEqual(tflite.TensorType.int8, try t0.tensorType());
    try std.testing.expectEqual(@as(usize, 4), try t0.byteSize());
    try std.testing.expectEqual([4]usize{ 1, 2, 2, 1 }, try t0.shape4D());

    const b1 = try model.bufferData(1);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, b1);

    const op0 = try sg.operator(0);
    const copt = try op0.conv2dOptions();
    try std.testing.expectEqual(tflite.Padding.valid, copt.padding);
    try std.testing.expectEqual(tflite.Activation.relu, copt.activation);
}

test "flatbuffer rejects every truncated prefix without panicking" {
    var backing: [2048]u8 = undefined;
    const raw = buildMinimalModel(&backing);

    var cut: usize = 0;
    while (cut < raw.len) : (cut += 1) {
        const res = tflite.Model.parse(raw[0..cut]);
        if (res) |model| {
            // Even if root parses, traversing all tables/vectors must never panic.
            const sg_count = model.subgraphCount() catch continue;
            for (0..sg_count) |si| {
                const sg = model.subgraph(si) catch break;
                const tc = sg.tensorCount() catch break;
                for (0..tc) |ti| {
                    const t = sg.tensor(ti) catch break;
                    _ = t.byteSize() catch {};
                    _ = t.name() catch {};
                }
            }
        } else |_| {}
    }
}

test "flatbuffer rejects bad identifier, bad root uoffset, and corrupted vtable" {
    // Too small
    try std.testing.expectError(error.BufferTooSmall, fb.Reader.init(&.{ 1, 2, 3 }));

    // Bad identifier
    var bad_ident = [_]u8{ 0x0C, 0, 0, 0, 'B', 'A', 'D', '!', 0, 0, 0, 0 };
    try std.testing.expectError(error.InvalidIdentifier, tflite.Model.parse(&bad_ident));

    // Root uoffset < 4
    var zero_root = [_]u8{ 0, 0, 0, 0, 'T', 'F', 'L', '3', 0, 0, 0, 0 };
    try std.testing.expectError(error.InvalidOffset, tflite.Model.parse(&zero_root));

    // Root uoffset past end
    var oob_root = [_]u8{ 0xFF, 0x00, 0, 0, 'T', 'F', 'L', '3', 0, 0, 0, 0 };
    try std.testing.expectError(error.OutOfBounds, tflite.Model.parse(&oob_root));

    // Corrupted vtable length (odd)
    var odd_vt = [_]u8{
        0x0C, 0,   0,   0, // root at 12
        'T',  'F', 'L', '3',
        5, 0, 4, 0, // vtable at 8: vt_len=5 (odd -> invalid), tbl_len=4
        4, 0, 0, 0, // table at 12: soffset=4 -> vtable at 8
    };
    try std.testing.expectError(error.InvalidVTable, tflite.Model.parse(&odd_vt));

    // Corrupted soffset pointing before buffer start
    var neg_vt = [_]u8{
        0x08, 0,   0,   0, // root at 8
        'T',  'F', 'L', '3',
        0x40, 0, 0, 0, // soffset=64 -> 8 - 64 underflows
    };
    try std.testing.expectError(error.InvalidVTable, tflite.Model.parse(&neg_vt));

    // Vector length overflow (0x7FFF_FFFF elements of u32)
    var backing: [2048]u8 = undefined;
    const raw = buildMinimalModel(&backing);
    var mutated: [2048]u8 = undefined;
    @memcpy(mutated[0..raw.len], raw);
    // Corrupt model version field to 99 -> UnsupportedSchemaVersion
    const reader = try fb.Reader.init(mutated[0..raw.len]);
    const root = try reader.rootTable();
    const ver_pos = (try root.fieldPos(4)).?;
    std.mem.writeInt(u32, mutated[ver_pos..][0..4], 99, .little);
    try std.testing.expectError(error.UnsupportedSchemaVersion, tflite.Model.parse(mutated[0..raw.len]));
}

test "flatbuffer rejects overflowing vector count" {
    // Hand-craft a table at byte 16 with vtable at byte 8 (soffset = 8) and
    // a single vector field at byte 20 whose count is 0x4000_0001.
    var buf = [_]u8{
        0x10, 0, 0, 0, // [0..4]  root at 16
        0, 0, 0, 0, // [4..8]  pad
        6, 0, 8, 0, 4, 0, // [8..14] vtable: vt_len=6, tbl_len=8, field0 at +4
        0, 0, // [14..16] pad
        8, 0, 0, 0, // [16..20] table: soffset=8 -> vtable at 8
        4, 0, 0, 0, // [20..24] field0: uoffset=4 -> vector at 24
        0x01, 0x00, 0x00, 0x40, // [24..28] vector count = 0x4000_0001 (way past end)
    };
    const r = try fb.Reader.init(&buf);
    const t = try r.rootTable();
    try std.testing.expectError(error.OutOfBounds, t.readScalarVector(u32, 4));
}
