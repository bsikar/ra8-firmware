//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI bindings for `libs/ra8_box/inc/ra8_box.h`.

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
    if (@sizeOf(Ra8UiRect) != 16) @compileError("ra8_ui_rect_t ABI size mismatch");
    if (@alignOf(Ra8UiRect) < 4) @compileError("ra8_ui_rect_t ABI alignment mismatch");
    if (@sizeOf(Ra8Box) != 48) @compileError("ra8_box_t ABI size mismatch");
    if (@alignOf(Ra8Box) < 4) @compileError("ra8_box_t ABI alignment mismatch");
}

extern fn ra8_box_tree_init(tree: ?*Ra8BoxTree, storage: ?[*]Ra8Box, cap: u16) callconv(.c) u16;
extern fn ra8_box_add(tree: ?*Ra8BoxTree, parent: i16, node: ?*const Ra8Box) callconv(.c) i16;
extern fn ra8_box_layout(tree: ?*Ra8BoxTree, root: i16, frame: ?*const Ra8UiRect) callconv(.c) u16;

pub fn boxTreeInit(tree: ?*Ra8BoxTree, storage: ?[]Ra8Box, cap: u16) u16 {
    const storage_ptr: ?[*]Ra8Box = if (storage) |s| s.ptr else null;
    return ra8_box_tree_init(tree, storage_ptr, cap);
}

pub fn boxAdd(tree: ?*Ra8BoxTree, parent: i16, node: ?*const Ra8Box) i16 {
    return ra8_box_add(tree, parent, node);
}

pub fn boxLayout(tree: ?*Ra8BoxTree, root: i16, frame: ?*const Ra8UiRect) u16 {
    return ra8_box_layout(tree, root, frame);
}
