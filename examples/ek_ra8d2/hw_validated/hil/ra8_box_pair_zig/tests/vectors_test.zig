//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host parity and execution tests proving `ra8_box_pair_zig` matches
//! `vectors.json` field-for-field and executes
//! every vector cleanly against `libra8_box.a`.

const std = @import("std");
const pair = @import("ra8_box_pair_zig");
const vectors = pair.vectors;
const firmware = pair.firmware;
const ffi = pair.ffi;

const canonical_json = @embedFile("vectors_json");

export fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void {
    _ = tag;
    _ = message;
}

const JsonConstants = struct {
    k_ra8_box_none: i32,
    k_ra8_box_no_colour: i32,
    k_ra8_box_stack_v: u8,
    k_ra8_box_stack_h: u8,
    k_ra8_box_grid: u8,
    k_ra8_box_leaf: u8,
    k_ra8_ok: u16,
    k_ra8_err_invalid_arg: u16,
    k_ra8_err_null_ptr: u16,
    sizeof_ra8_ui_rect_t: usize,
    sizeof_ra8_box_t: usize,
    max_nodes_per_case: u16,
};

const JsonErrorVector = struct {
    id: []const u8,
    op: []const u8,
    null_tree: bool,
    null_arg: bool,
    cap: u16,
    seed_count: u16,
    index_arg: i16,
    expected_err: u16,
    expected_idx: i16,
};

const JsonRect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

const JsonNodeVector = struct {
    parent: i16,
    kind: u8,
    grid_cols: u8,
    fixed: i16,
    flex: u16,
    pad: i16,
    gap: i16,
    fill: u32,
    border: u32,
    border_w: i16,
    tag: i16,
    expected_index: i16,
    expected_first_child: i32,
    expected_next: i32,
    expected_rect: JsonRect,
};

const JsonLayoutVector = struct {
    id: []const u8,
    frame: JsonRect,
    root: i16,
    nodes: []const JsonNodeVector,
};

const VectorSpec = struct {
    schema: u32,
    library: []const u8,
    header: []const u8,
    constants: JsonConstants,
    error_vectors: []const JsonErrorVector,
    layout_vectors: []const JsonLayoutVector,
};

fn parseSpec() !std.json.Parsed(VectorSpec) {
    return std.json.parseFromSlice(VectorSpec, std.testing.allocator, canonical_json, .{});
}

test "Zig constants match canonical vectors.json" {
    const parsed = try parseSpec();
    defer parsed.deinit();
    const jc = parsed.value.constants;
    const zc = vectors.constants;

    try std.testing.expectEqual(@as(u32, 1), parsed.value.schema);
    try std.testing.expectEqualStrings("ra8_box", parsed.value.library);
    try std.testing.expectEqual(jc.k_ra8_box_none, zc.k_ra8_box_none);
    try std.testing.expectEqual(jc.k_ra8_box_no_colour, zc.k_ra8_box_no_colour);
    try std.testing.expectEqual(jc.k_ra8_box_stack_v, zc.k_ra8_box_stack_v);
    try std.testing.expectEqual(jc.k_ra8_box_stack_h, zc.k_ra8_box_stack_h);
    try std.testing.expectEqual(jc.k_ra8_box_grid, zc.k_ra8_box_grid);
    try std.testing.expectEqual(jc.k_ra8_box_leaf, zc.k_ra8_box_leaf);
    try std.testing.expectEqual(jc.k_ra8_ok, zc.k_ra8_ok);
    try std.testing.expectEqual(jc.k_ra8_err_invalid_arg, zc.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(jc.k_ra8_err_null_ptr, zc.k_ra8_err_null_ptr);
    try std.testing.expectEqual(jc.sizeof_ra8_ui_rect_t, zc.sizeof_ra8_ui_rect_t);
    try std.testing.expectEqual(jc.sizeof_ra8_box_t, zc.sizeof_ra8_box_t);
    try std.testing.expectEqual(jc.max_nodes_per_case, zc.max_nodes_per_case);
}

test "Zig error vectors match canonical vectors.json" {
    const parsed = try parseSpec();
    defer parsed.deinit();
    try std.testing.expectEqual(parsed.value.error_vectors.len, vectors.err_vectors.len);

    for (parsed.value.error_vectors, vectors.err_vectors) |jv, zv| {
        try std.testing.expectEqualStrings(jv.id, zv.id);
        const expected_op: vectors.ErrOp = if (std.mem.eql(u8, jv.op, "tree_init"))
            .tree_init
        else if (std.mem.eql(u8, jv.op, "add"))
            .add
        else if (std.mem.eql(u8, jv.op, "layout"))
            .layout
        else
            return error.UnexpectedOp;
        try std.testing.expectEqual(expected_op, zv.op);
        try std.testing.expectEqual(jv.null_tree, zv.null_tree);
        try std.testing.expectEqual(jv.null_arg, zv.null_arg);
        try std.testing.expectEqual(jv.cap, zv.cap);
        try std.testing.expectEqual(jv.seed_count, zv.seed_count);
        try std.testing.expectEqual(jv.index_arg, zv.index_arg);
        try std.testing.expectEqual(jv.expected_err, zv.expected_err);
        try std.testing.expectEqual(jv.expected_idx, zv.expected_idx);
    }
}

test "Zig layout vectors match canonical vectors.json" {
    const parsed = try parseSpec();
    defer parsed.deinit();
    try std.testing.expectEqual(parsed.value.layout_vectors.len, vectors.layout_vectors.len);

    for (parsed.value.layout_vectors, vectors.layout_vectors) |jv, zv| {
        try std.testing.expectEqualStrings(jv.id, zv.id);
        try std.testing.expectEqual(ffi.Ra8UiRect{ .x = jv.frame.x, .y = jv.frame.y, .w = jv.frame.w, .h = jv.frame.h }, zv.frame);
        try std.testing.expectEqual(jv.root, zv.root);
        try std.testing.expectEqual(jv.nodes.len, zv.nodes.len);

        for (jv.nodes, zv.nodes) |jn, zn| {
            try std.testing.expectEqual(jn.parent, zn.parent);
            try std.testing.expectEqual(jn.kind, zn.input.kind);
            try std.testing.expectEqual(jn.grid_cols, zn.input.grid_cols);
            try std.testing.expectEqual(jn.fixed, zn.input.fixed);
            try std.testing.expectEqual(jn.flex, zn.input.flex);
            try std.testing.expectEqual(jn.pad, zn.input.pad);
            try std.testing.expectEqual(jn.gap, zn.input.gap);
            try std.testing.expectEqual(jn.fill, zn.input.fill);
            try std.testing.expectEqual(jn.border, zn.input.border);
            try std.testing.expectEqual(jn.border_w, zn.input.border_w);
            try std.testing.expectEqual(jn.tag, zn.input.tag);
            try std.testing.expectEqual(jn.expected_index, zn.expected_index);
            try std.testing.expectEqual(jn.expected_first_child, zn.expected_first_child);
            try std.testing.expectEqual(jn.expected_next, zn.expected_next);
            try std.testing.expectEqual(
                ffi.Ra8UiRect{
                    .x = jn.expected_rect.x,
                    .y = jn.expected_rect.y,
                    .w = jn.expected_rect.w,
                    .h = jn.expected_rect.h,
                },
                zn.expected_rect,
            );
        }
    }
}

test "Zig executes all shared vectors against libra8_box" {
    const result = vectors.runAll();
    try std.testing.expectEqual(@as(u16, 0), result.failed);
    try std.testing.expectEqual(@as(u16, 18), result.total);
    try std.testing.expectEqual(@as(u16, 18), result.passed);
    try std.testing.expectEqual(@as(?[]const u8, null), result.failed_id);
}

test "firmware verdict banner matches HIL contract" {
    var buf: [96]u8 = undefined;
    const pass = firmware.formatBanner(&buf, .{
        .total = 18,
        .passed = 18,
        .failed = 0,
        .failed_id = null,
    });
    try std.testing.expectEqualStrings("RA8_BOX_PAIR_ZIG PASS 18/18\r\n", pass);

    const fail = firmware.formatBanner(&buf, .{
        .total = 18,
        .passed = 17,
        .failed = 1,
        .failed_id = "grid_2col_partial_row",
    });
    try std.testing.expectEqualStrings("RA8_BOX_PAIR_ZIG FAIL 1/18 grid_2col_partial_row\r\n", fail);
}
