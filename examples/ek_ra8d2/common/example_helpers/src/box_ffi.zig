//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig adapter between the shared `vectors.json` box schema and the
//! pure-Zig `fw_box` layout module (zero C-ABI `extern fn` calls).

const fw_box = @import("fw_box");

const err_ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;
const err_null_ptr: u16 = 0x504;
const max_adapter_nodes: usize = 64;

pub const Ra8UiRect = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

pub const Ra8Box = extern struct {
    kind: u8 = 0,
    grid_cols: u8 = 0,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = 0,
    first_child: i32 = 0,
    next: i32 = 0,
    rect: Ra8UiRect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },

    pub fn zeroed() Ra8Box {
        return .{};
    }
};

pub const Ra8BoxTree = extern struct {
    nodes: ?[*]Ra8Box = null,
    cap: u16 = 0,
    count: u16 = 0,

    pub fn empty() Ra8BoxTree {
        return .{};
    }
};

comptime {
    if (@sizeOf(Ra8UiRect) != 16) @compileError("Ra8UiRect vector schema size mismatch");
    if (@alignOf(Ra8UiRect) < 4) @compileError("Ra8UiRect vector schema alignment mismatch");
    if (@sizeOf(Ra8Box) != 48) @compileError("Ra8Box vector schema size mismatch");
    if (@alignOf(Ra8Box) < 4) @compileError("Ra8Box vector schema alignment mismatch");
}

fn toBoxRect(r: Ra8UiRect) fw_box.Rect {
    return .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
}

fn fromBoxRect(r: fw_box.Rect) Ra8UiRect {
    return .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
}

fn toOptIndex(link: i32) ?usize {
    return if (link >= 0) @intCast(link) else null;
}

fn fromOptIndex(link: ?usize) i32 {
    return if (link) |idx| @intCast(idx) else -1;
}

fn toBoxNode(src: Ra8Box) fw_box.Node {
    return .{
        .kind = @fromBackingInt(@intCast(src.kind)),
        .grid_cols = src.grid_cols,
        .fixed = src.fixed,
        .flex = src.flex,
        .pad = src.pad,
        .gap = src.gap,
        .fill = src.fill,
        .border = src.border,
        .border_w = src.border_w,
        .tag = src.tag,
        .first_child = toOptIndex(src.first_child),
        .next = toOptIndex(src.next),
        .rect = toBoxRect(src.rect),
    };
}

fn syncBack(dst: *Ra8Box, src: fw_box.Node) void {
    dst.kind = @backingInt(src.kind);
    dst.grid_cols = src.grid_cols;
    dst.fixed = src.fixed;
    dst.flex = src.flex;
    dst.pad = src.pad;
    dst.gap = src.gap;
    dst.fill = src.fill;
    dst.border = src.border;
    dst.border_w = src.border_w;
    dst.tag = src.tag;
    dst.first_child = fromOptIndex(src.first_child);
    dst.next = fromOptIndex(src.next);
    dst.rect = fromBoxRect(src.rect);
}

pub fn boxTreeInit(tree: ?*Ra8BoxTree, storage: ?[]Ra8Box, cap: u16) u16 {
    const t = tree orelse return err_null_ptr;
    const s = storage orelse return err_null_ptr;
    if (cap == 0 or cap > max_adapter_nodes) return err_invalid_arg;
    t.nodes = s.ptr;
    t.cap = cap;
    t.count = 0;
    return err_ok;
}

pub fn boxAdd(tree: ?*Ra8BoxTree, parent: i16, node: ?*const Ra8Box) i16 {
    const t = tree orelse return -1;
    const n = node orelse return -1;
    const raw_nodes = t.nodes orelse return -1;
    if (t.cap == 0 or t.cap > max_adapter_nodes or t.count >= t.cap) return -1;
    const parent_opt: ?usize = if (parent == -1) null else if (parent < 0) return -1 else @intCast(parent);

    var scratch: [max_adapter_nodes]fw_box.Node = @splat(.{});
    var i: usize = 0;
    while (i < t.count) : (i += 1) {
        scratch[i] = toBoxNode(raw_nodes[i]);
    }
    var zig_tree = fw_box.Tree{ .nodes = scratch[0..t.cap], .count = t.count };
    const idx = zig_tree.add(parent_opt, toBoxNode(n.*)) catch return -1;
    t.count = @intCast(zig_tree.count);
    i = 0;
    while (i < t.count) : (i += 1) {
        syncBack(&raw_nodes[i], scratch[i]);
    }
    return @intCast(idx);
}

pub fn boxLayout(tree: ?*Ra8BoxTree, root: i16, frame: ?*const Ra8UiRect) u16 {
    const t = tree orelse return err_null_ptr;
    const f = frame orelse return err_null_ptr;
    const raw_nodes = t.nodes orelse return err_invalid_arg;
    if (t.count == 0 or t.count > max_adapter_nodes or root < 0) return err_invalid_arg;

    var scratch: [max_adapter_nodes]fw_box.Node = @splat(.{});
    var i: usize = 0;
    while (i < t.count) : (i += 1) {
        scratch[i] = toBoxNode(raw_nodes[i]);
    }
    var zig_tree = fw_box.Tree{ .nodes = scratch[0..t.count], .count = t.count };
    zig_tree.layout(@intCast(root), toBoxRect(f.*)) catch return err_invalid_arg;
    i = 0;
    while (i < t.count) : (i += 1) {
        syncBack(&raw_nodes[i], scratch[i]);
    }
    return err_ok;
}
