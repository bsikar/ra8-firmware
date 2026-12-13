//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding vector table and executor matching
//! `tests/zig_abi_pairs/ra8_box_pair/vectors.json`.

const ffi = @import("ffi.zig");
const Ra8Box = ffi.Ra8Box;
const Ra8BoxTree = ffi.Ra8BoxTree;
const Ra8UiRect = ffi.Ra8UiRect;

pub const k_ra8_box_none: i32 = -1;
pub const k_ra8_box_no_colour: u32 = 0;
pub const k_ra8_box_stack_v: u8 = 0;
pub const k_ra8_box_stack_h: u8 = 1;
pub const k_ra8_box_grid: u8 = 2;
pub const k_ra8_box_leaf: u8 = 3;
pub const k_ra8_ok: u16 = 0;
pub const k_ra8_err_invalid_arg: u16 = 259;
pub const k_ra8_err_null_ptr: u16 = 1284;
pub const max_nodes_per_case: usize = 8;

pub const Constants = struct {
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

pub const constants = Constants{
    .k_ra8_box_none = k_ra8_box_none,
    .k_ra8_box_no_colour = 0,
    .k_ra8_box_stack_v = k_ra8_box_stack_v,
    .k_ra8_box_stack_h = k_ra8_box_stack_h,
    .k_ra8_box_grid = k_ra8_box_grid,
    .k_ra8_box_leaf = k_ra8_box_leaf,
    .k_ra8_ok = k_ra8_ok,
    .k_ra8_err_invalid_arg = k_ra8_err_invalid_arg,
    .k_ra8_err_null_ptr = k_ra8_err_null_ptr,
    .sizeof_ra8_ui_rect_t = @sizeOf(Ra8UiRect),
    .sizeof_ra8_box_t = @sizeOf(Ra8Box),
    .max_nodes_per_case = 8,
};

pub const ErrOp = enum {
    tree_init,
    add,
    layout,
};

pub const ErrVec = struct {
    id: []const u8,
    op: ErrOp,
    null_tree: bool,
    null_arg: bool,
    cap: u16,
    seed_count: u16,
    index_arg: i16,
    expected_err: u16,
    expected_idx: i16,
};

pub const NodeVec = struct {
    parent: i16,
    input: Ra8Box,
    expected_index: i16,
    expected_first_child: i32,
    expected_next: i32,
    expected_rect: Ra8UiRect,
};

pub const LayoutVec = struct {
    id: []const u8,
    frame: Ra8UiRect,
    root: i16,
    nodes: []const NodeVec,
};

pub const PairResult = struct {
    total: u16 = 0,
    passed: u16 = 0,
    failed: u16 = 0,
    failed_id: ?[]const u8 = null,
};

fn rect(x: i32, y: i32, w: i32, h: i32) Ra8UiRect {
    return .{ .x = x, .y = y, .w = w, .h = h };
}

pub const err_vectors = [_]ErrVec{
    .{ .id = "tree_init_null_tree", .op = .tree_init, .null_tree = true, .null_arg = false, .cap = 4, .seed_count = 0, .index_arg = 0, .expected_err = k_ra8_err_null_ptr, .expected_idx = -1 },
    .{ .id = "tree_init_null_storage", .op = .tree_init, .null_tree = false, .null_arg = true, .cap = 4, .seed_count = 0, .index_arg = 0, .expected_err = k_ra8_err_null_ptr, .expected_idx = -1 },
    .{ .id = "tree_init_zero_cap", .op = .tree_init, .null_tree = false, .null_arg = false, .cap = 0, .seed_count = 0, .index_arg = 0, .expected_err = k_ra8_err_invalid_arg, .expected_idx = -1 },
    .{ .id = "add_null_tree", .op = .add, .null_tree = true, .null_arg = false, .cap = 4, .seed_count = 0, .index_arg = -1, .expected_err = 0, .expected_idx = -1 },
    .{ .id = "add_null_node", .op = .add, .null_tree = false, .null_arg = true, .cap = 4, .seed_count = 0, .index_arg = -1, .expected_err = 0, .expected_idx = -1 },
    .{ .id = "add_bad_parent_neg", .op = .add, .null_tree = false, .null_arg = false, .cap = 4, .seed_count = 1, .index_arg = -2, .expected_err = 0, .expected_idx = -1 },
    .{ .id = "add_bad_parent_oob", .op = .add, .null_tree = false, .null_arg = false, .cap = 4, .seed_count = 1, .index_arg = 1, .expected_err = 0, .expected_idx = -1 },
    .{ .id = "add_overflow_cap", .op = .add, .null_tree = false, .null_arg = false, .cap = 1, .seed_count = 1, .index_arg = 0, .expected_err = 0, .expected_idx = -1 },
    .{ .id = "layout_null_tree", .op = .layout, .null_tree = true, .null_arg = false, .cap = 4, .seed_count = 1, .index_arg = 0, .expected_err = k_ra8_err_null_ptr, .expected_idx = -1 },
    .{ .id = "layout_null_frame", .op = .layout, .null_tree = false, .null_arg = true, .cap = 4, .seed_count = 1, .index_arg = 0, .expected_err = k_ra8_err_null_ptr, .expected_idx = -1 },
    .{ .id = "layout_empty_tree", .op = .layout, .null_tree = false, .null_arg = false, .cap = 4, .seed_count = 0, .index_arg = 0, .expected_err = k_ra8_err_invalid_arg, .expected_idx = -1 },
    .{ .id = "layout_bad_root_neg", .op = .layout, .null_tree = false, .null_arg = false, .cap = 4, .seed_count = 1, .index_arg = -1, .expected_err = k_ra8_err_invalid_arg, .expected_idx = -1 },
    .{ .id = "layout_bad_root_oob", .op = .layout, .null_tree = false, .null_arg = false, .cap = 4, .seed_count = 1, .index_arg = 1, .expected_err = k_ra8_err_invalid_arg, .expected_idx = -1 },
};

const vec0_nodes = [_]NodeVec{
    .{
        .parent = -1,
        .input = .{ .kind = k_ra8_box_stack_v, .grid_cols = 1, .pad = 10, .gap = 10, .fill = 0xFF11_2233, .border = 0xFF22_3344, .border_w = 1, .tag = 100 },
        .expected_index = 0,
        .expected_first_child = 1,
        .expected_next = -1,
        .expected_rect = rect(0, 0, 100, 200),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .fixed = 30, .fill = 0xFFFF_0000, .tag = 101 },
        .expected_index = 1,
        .expected_first_child = -1,
        .expected_next = 2,
        .expected_rect = rect(10, 10, 80, 30),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .flex = 1, .fill = 0xFF00_FF00, .tag = 102 },
        .expected_index = 2,
        .expected_first_child = -1,
        .expected_next = 3,
        .expected_rect = rect(10, 50, 80, 110),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .fixed = 20, .fill = 0xFF00_00FF, .tag = 103 },
        .expected_index = 3,
        .expected_first_child = -1,
        .expected_next = -1,
        .expected_rect = rect(10, 170, 80, 20),
    },
};

const vec1_nodes = [_]NodeVec{
    .{
        .parent = -1,
        .input = .{ .kind = k_ra8_box_stack_h, .grid_cols = 1, .pad = 10, .gap = 10, .tag = 200 },
        .expected_index = 0,
        .expected_first_child = 1,
        .expected_next = -1,
        .expected_rect = rect(10, 20, 260, 60),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .fixed = 40, .fill = 1, .border = 2, .border_w = 1, .tag = 201 },
        .expected_index = 1,
        .expected_first_child = -1,
        .expected_next = 2,
        .expected_rect = rect(20, 30, 40, 40),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .flex = 1, .fill = 3, .border = 4, .border_w = 2, .tag = 202 },
        .expected_index = 2,
        .expected_first_child = -1,
        .expected_next = 3,
        .expected_rect = rect(70, 30, 60, 40),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .flex = 2, .fill = 5, .border = 6, .border_w = 3, .tag = 203 },
        .expected_index = 3,
        .expected_first_child = -1,
        .expected_next = -1,
        .expected_rect = rect(140, 30, 120, 40),
    },
};

const vec2_nodes = [_]NodeVec{
    .{
        .parent = -1,
        .input = .{ .kind = k_ra8_box_grid, .grid_cols = 2, .gap = 10, .tag = 300 },
        .expected_index = 0,
        .expected_first_child = 1,
        .expected_next = -1,
        .expected_rect = rect(0, 0, 100, 100),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .tag = 301 },
        .expected_index = 1,
        .expected_first_child = -1,
        .expected_next = 2,
        .expected_rect = rect(0, 0, 45, 45),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .fixed = 25, .tag = 302 },
        .expected_index = 2,
        .expected_first_child = -1,
        .expected_next = 3,
        .expected_rect = rect(55, 0, 45, 25),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .tag = 303 },
        .expected_index = 3,
        .expected_first_child = -1,
        .expected_next = -1,
        .expected_rect = rect(0, 55, 45, 45),
    },
};

const vec3_nodes = [_]NodeVec{
    .{
        .parent = -1,
        .input = .{ .kind = k_ra8_box_stack_v, .grid_cols = 1, .pad = 8, .gap = 8, .tag = 400 },
        .expected_index = 0,
        .expected_first_child = 1,
        .expected_next = -1,
        .expected_rect = rect(0, 0, 320, 240),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_stack_h, .grid_cols = 1, .fixed = 40, .gap = 4, .tag = 401 },
        .expected_index = 1,
        .expected_first_child = 3,
        .expected_next = 2,
        .expected_rect = rect(8, 8, 304, 40),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_grid, .grid_cols = 3, .flex = 1, .gap = 10, .tag = 402 },
        .expected_index = 2,
        .expected_first_child = 5,
        .expected_next = -1,
        .expected_rect = rect(8, 56, 304, 176),
    },
    .{
        .parent = 1,
        .input = .{ .kind = k_ra8_box_leaf, .fixed = 60, .tag = 403 },
        .expected_index = 3,
        .expected_first_child = -1,
        .expected_next = 4,
        .expected_rect = rect(8, 8, 60, 40),
    },
    .{
        .parent = 1,
        .input = .{ .kind = k_ra8_box_leaf, .flex = 1, .tag = 404 },
        .expected_index = 4,
        .expected_first_child = -1,
        .expected_next = -1,
        .expected_rect = rect(72, 8, 240, 40),
    },
    .{
        .parent = 2,
        .input = .{ .kind = k_ra8_box_leaf, .tag = 405 },
        .expected_index = 5,
        .expected_first_child = -1,
        .expected_next = 6,
        .expected_rect = rect(8, 56, 94, 176),
    },
    .{
        .parent = 2,
        .input = .{ .kind = k_ra8_box_leaf, .tag = 406 },
        .expected_index = 6,
        .expected_first_child = -1,
        .expected_next = 7,
        .expected_rect = rect(112, 56, 94, 176),
    },
    .{
        .parent = 2,
        .input = .{ .kind = k_ra8_box_leaf, .tag = 407 },
        .expected_index = 7,
        .expected_first_child = -1,
        .expected_next = -1,
        .expected_rect = rect(216, 56, 94, 176),
    },
};

const vec4_nodes = [_]NodeVec{
    .{
        .parent = -1,
        .input = .{ .kind = k_ra8_box_grid, .pad = 15, .gap = 20, .tag = 500 },
        .expected_index = 0,
        .expected_first_child = 1,
        .expected_next = -1,
        .expected_rect = rect(5, 5, 20, 12),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .tag = 501 },
        .expected_index = 1,
        .expected_first_child = -1,
        .expected_next = 2,
        .expected_rect = rect(20, 20, 0, 0),
    },
    .{
        .parent = 0,
        .input = .{ .kind = k_ra8_box_leaf, .fixed = 10, .tag = 502 },
        .expected_index = 2,
        .expected_first_child = -1,
        .expected_next = -1,
        .expected_rect = rect(20, 40, 0, 10),
    },
};

pub const layout_vectors = [_]LayoutVec{
    .{ .id = "stack_v_padded_fixed_flex", .frame = rect(0, 0, 100, 200), .root = 0, .nodes = &vec0_nodes },
    .{ .id = "stack_h_weighted_flex", .frame = rect(10, 20, 260, 60), .root = 0, .nodes = &vec1_nodes },
    .{ .id = "grid_2col_partial_row", .frame = rect(0, 0, 100, 100), .root = 0, .nodes = &vec2_nodes },
    .{ .id = "nested_chrome_tree", .frame = rect(0, 0, 320, 240), .root = 0, .nodes = &vec3_nodes },
    .{ .id = "clamp_underflow_zero_floor", .frame = rect(5, 5, 20, 12), .root = 0, .nodes = &vec4_nodes },
};

fn seedTree(tree: *Ra8BoxTree, seed_count: u16) bool {
    const leaf = Ra8Box{ .kind = k_ra8_box_leaf };
    var i: u16 = 0;
    while (i < seed_count) : (i += 1) {
        if (ffi.boxAdd(tree, -1, &leaf) < 0) return false;
    }
    return true;
}

fn evalErrVector(vec: ErrVec) bool {
    var storage: [max_nodes_per_case]Ra8Box = @splat(Ra8Box.zeroed());
    var tree = Ra8BoxTree.empty();
    const leaf = Ra8Box{ .kind = k_ra8_box_leaf };
    const frame = rect(0, 0, 10, 10);

    if (vec.op != .tree_init) {
        if (ffi.boxTreeInit(&tree, &storage, vec.cap) != k_ra8_ok) return false;
        if (!seedTree(&tree, vec.seed_count)) return false;
    }

    const before = tree.count;
    const tree_arg: ?*Ra8BoxTree = if (vec.null_tree) null else &tree;
    return switch (vec.op) {
        .tree_init => {
            const storage_arg: ?[]Ra8Box = if (vec.null_arg) null else storage[0..];
            return ffi.boxTreeInit(tree_arg, storage_arg, vec.cap) == vec.expected_err;
        },
        .add => {
            const node_arg: ?*const Ra8Box = if (vec.null_arg) null else &leaf;
            const got = ffi.boxAdd(tree_arg, vec.index_arg, node_arg);
            if (got != vec.expected_idx) return false;
            if (!vec.null_tree and tree.count != before) return false;
            return true;
        },
        .layout => {
            const frame_arg: ?*const Ra8UiRect = if (vec.null_arg) null else &frame;
            return ffi.boxLayout(tree_arg, vec.index_arg, frame_arg) == vec.expected_err;
        },
    };
}

fn checkNode(actual: Ra8Box, expected: NodeVec) bool {
    return actual.kind == expected.input.kind and
        actual.grid_cols == expected.input.grid_cols and
        actual.fixed == expected.input.fixed and
        actual.flex == expected.input.flex and
        actual.pad == expected.input.pad and
        actual.gap == expected.input.gap and
        actual.fill == expected.input.fill and
        actual.border == expected.input.border and
        actual.border_w == expected.input.border_w and
        actual.tag == expected.input.tag and
        actual.first_child == expected.expected_first_child and
        actual.next == expected.expected_next and
        actual.rect.x == expected.expected_rect.x and
        actual.rect.y == expected.expected_rect.y and
        actual.rect.w == expected.expected_rect.w and
        actual.rect.h == expected.expected_rect.h;
}

fn evalLayoutVector(vec: LayoutVec) bool {
    if (vec.nodes.len == 0 or vec.nodes.len > max_nodes_per_case) return false;

    var storage: [max_nodes_per_case]Ra8Box = @splat(Ra8Box.zeroed());
    var tree = Ra8BoxTree.empty();
    if (ffi.boxTreeInit(&tree, &storage, max_nodes_per_case) != k_ra8_ok) return false;

    for (vec.nodes) |node| {
        const idx = ffi.boxAdd(&tree, node.parent, &node.input);
        if (idx != node.expected_index) return false;
    }
    if (tree.count != vec.nodes.len) return false;
    if (ffi.boxLayout(&tree, vec.root, &vec.frame) != k_ra8_ok) return false;

    for (vec.nodes, 0..) |expected, idx| {
        if (!checkNode(storage[idx], expected)) return false;
    }
    return true;
}

fn record(out: *PairResult, id: []const u8, ok: bool) void {
    out.total += 1;
    if (ok) {
        out.passed += 1;
    } else {
        out.failed += 1;
        if (out.failed_id == null) {
            out.failed_id = id;
        }
    }
}

/// Evaluate all shared `ra8_box` error and layout vectors through the Zig C ABI.
pub fn runAll() PairResult {
    var result = PairResult{};
    for (err_vectors) |vec| {
        record(&result, vec.id, evalErrVector(vec));
    }
    for (layout_vectors) |vec| {
        record(&result, vec.id, evalLayoutVector(vec));
    }
    return result;
}
