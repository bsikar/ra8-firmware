//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static CSS property and keyword lookup tables for `style.zig`.

const css = @import("css.zig");
const style = @import("style.zig");

pub const EntryU8 = struct {
    k: []const u8,
    v: u8,
};

pub noinline fn lookupU8(entries: []const EntryU8, raw: []const u8) ?u8 {
    for (entries) |e| {
        if (css.eqlCI(e.k, raw)) return e.v;
    }
    return null;
}

pub const font_size_kw_table = [_]EntryU8{
    .{ .k = "xx-small", .v = 60 },
    .{ .k = "x-small", .v = 75 },
    .{ .k = "small", .v = 89 },
    .{ .k = "medium", .v = 100 },
    .{ .k = "large", .v = 120 },
    .{ .k = "x-large", .v = 150 },
    .{ .k = "xx-large", .v = 200 },
};

pub const Prop = enum(u8) {
    background,
    background_color,
    border,
    border_bottom,
    border_collapse,
    border_color,
    border_left,
    border_right,
    border_spacing,
    border_style,
    border_top,
    border_width,
    box_sizing,
    break_after,
    break_before,
    break_inside,
    color,
    direction,
    display,
    font_family,
    font_style,
    font_weight,
    height,
    line_height,
    list_style,
    list_style_type,
    margin,
    margin_bottom,
    margin_left,
    margin_right,
    margin_top,
    max_height,
    max_width,
    min_height,
    min_width,
    orphans,
    padding,
    padding_bottom,
    padding_left,
    padding_right,
    padding_top,
    page_break_after,
    page_break_before,
    page_break_inside,
    text_align,
    text_decoration,
    text_decoration_line,
    text_indent,
    vertical_align,
    white_space,
    widows,
    width,
};

pub const prop_table = [_]EntryU8{
    .{ .k = "background", .v = @intFromEnum(Prop.background) },
    .{ .k = "background-color", .v = @intFromEnum(Prop.background_color) },
    .{ .k = "border", .v = @intFromEnum(Prop.border) },
    .{ .k = "border-bottom", .v = @intFromEnum(Prop.border_bottom) },
    .{ .k = "border-collapse", .v = @intFromEnum(Prop.border_collapse) },
    .{ .k = "border-color", .v = @intFromEnum(Prop.border_color) },
    .{ .k = "border-left", .v = @intFromEnum(Prop.border_left) },
    .{ .k = "border-right", .v = @intFromEnum(Prop.border_right) },
    .{ .k = "border-spacing", .v = @intFromEnum(Prop.border_spacing) },
    .{ .k = "border-style", .v = @intFromEnum(Prop.border_style) },
    .{ .k = "border-top", .v = @intFromEnum(Prop.border_top) },
    .{ .k = "border-width", .v = @intFromEnum(Prop.border_width) },
    .{ .k = "box-sizing", .v = @intFromEnum(Prop.box_sizing) },
    .{ .k = "break-after", .v = @intFromEnum(Prop.break_after) },
    .{ .k = "break-before", .v = @intFromEnum(Prop.break_before) },
    .{ .k = "break-inside", .v = @intFromEnum(Prop.break_inside) },
    .{ .k = "color", .v = @intFromEnum(Prop.color) },
    .{ .k = "direction", .v = @intFromEnum(Prop.direction) },
    .{ .k = "display", .v = @intFromEnum(Prop.display) },
    .{ .k = "font-family", .v = @intFromEnum(Prop.font_family) },
    .{ .k = "font-style", .v = @intFromEnum(Prop.font_style) },
    .{ .k = "font-weight", .v = @intFromEnum(Prop.font_weight) },
    .{ .k = "height", .v = @intFromEnum(Prop.height) },
    .{ .k = "line-height", .v = @intFromEnum(Prop.line_height) },
    .{ .k = "list-style", .v = @intFromEnum(Prop.list_style) },
    .{ .k = "list-style-type", .v = @intFromEnum(Prop.list_style_type) },
    .{ .k = "margin", .v = @intFromEnum(Prop.margin) },
    .{ .k = "margin-bottom", .v = @intFromEnum(Prop.margin_bottom) },
    .{ .k = "margin-left", .v = @intFromEnum(Prop.margin_left) },
    .{ .k = "margin-right", .v = @intFromEnum(Prop.margin_right) },
    .{ .k = "margin-top", .v = @intFromEnum(Prop.margin_top) },
    .{ .k = "max-height", .v = @intFromEnum(Prop.max_height) },
    .{ .k = "max-width", .v = @intFromEnum(Prop.max_width) },
    .{ .k = "min-height", .v = @intFromEnum(Prop.min_height) },
    .{ .k = "min-width", .v = @intFromEnum(Prop.min_width) },
    .{ .k = "orphans", .v = @intFromEnum(Prop.orphans) },
    .{ .k = "padding", .v = @intFromEnum(Prop.padding) },
    .{ .k = "padding-bottom", .v = @intFromEnum(Prop.padding_bottom) },
    .{ .k = "padding-left", .v = @intFromEnum(Prop.padding_left) },
    .{ .k = "padding-right", .v = @intFromEnum(Prop.padding_right) },
    .{ .k = "padding-top", .v = @intFromEnum(Prop.padding_top) },
    .{ .k = "page-break-after", .v = @intFromEnum(Prop.page_break_after) },
    .{ .k = "page-break-before", .v = @intFromEnum(Prop.page_break_before) },
    .{ .k = "page-break-inside", .v = @intFromEnum(Prop.page_break_inside) },
    .{ .k = "text-align", .v = @intFromEnum(Prop.text_align) },
    .{ .k = "text-decoration", .v = @intFromEnum(Prop.text_decoration) },
    .{ .k = "text-decoration-line", .v = @intFromEnum(Prop.text_decoration_line) },
    .{ .k = "text-indent", .v = @intFromEnum(Prop.text_indent) },
    .{ .k = "vertical-align", .v = @intFromEnum(Prop.vertical_align) },
    .{ .k = "white-space", .v = @intFromEnum(Prop.white_space) },
    .{ .k = "widows", .v = @intFromEnum(Prop.widows) },
    .{ .k = "width", .v = @intFromEnum(Prop.width) },
};

pub const display_table = [_]EntryU8{
    .{ .k = "block", .v = @intFromEnum(style.Display.block) },
    .{ .k = "inline", .v = @intFromEnum(style.Display.inline_flow) },
    .{ .k = "inline-block", .v = @intFromEnum(style.Display.inline_block) },
    .{ .k = "list-item", .v = @intFromEnum(style.Display.list_item) },
    .{ .k = "none", .v = @intFromEnum(style.Display.none) },
    .{ .k = "table", .v = @intFromEnum(style.Display.table) },
    .{ .k = "table-caption", .v = @intFromEnum(style.Display.table_caption) },
    .{ .k = "table-cell", .v = @intFromEnum(style.Display.table_cell) },
    .{ .k = "table-footer-group", .v = @intFromEnum(style.Display.table_footer_group) },
    .{ .k = "table-header-group", .v = @intFromEnum(style.Display.table_header_group) },
    .{ .k = "table-row", .v = @intFromEnum(style.Display.table_row) },
    .{ .k = "table-row-group", .v = @intFromEnum(style.Display.table_row_group) },
};

pub const text_align_table = [_]EntryU8{
    .{ .k = "center", .v = @intFromEnum(style.TextAlign.center) },
    .{ .k = "end", .v = @intFromEnum(style.TextAlign.end) },
    .{ .k = "justify", .v = @intFromEnum(style.TextAlign.justify) },
    .{ .k = "left", .v = @intFromEnum(style.TextAlign.left) },
    .{ .k = "right", .v = @intFromEnum(style.TextAlign.right) },
    .{ .k = "start", .v = @intFromEnum(style.TextAlign.start) },
};

pub const white_space_table = [_]EntryU8{
    .{ .k = "normal", .v = @intFromEnum(style.WhiteSpace.normal) },
    .{ .k = "nowrap", .v = @intFromEnum(style.WhiteSpace.nowrap) },
    .{ .k = "pre", .v = @intFromEnum(style.WhiteSpace.pre) },
    .{ .k = "pre-line", .v = @intFromEnum(style.WhiteSpace.pre_wrap) },
    .{ .k = "pre-wrap", .v = @intFromEnum(style.WhiteSpace.pre_wrap) },
};

pub const border_style_table = [_]EntryU8{
    .{ .k = "dashed", .v = @intFromEnum(style.BorderStyle.dashed) },
    .{ .k = "dotted", .v = @intFromEnum(style.BorderStyle.dotted) },
    .{ .k = "double", .v = @intFromEnum(style.BorderStyle.solid) },
    .{ .k = "groove", .v = @intFromEnum(style.BorderStyle.solid) },
    .{ .k = "hidden", .v = @intFromEnum(style.BorderStyle.none) },
    .{ .k = "inset", .v = @intFromEnum(style.BorderStyle.solid) },
    .{ .k = "none", .v = @intFromEnum(style.BorderStyle.none) },
    .{ .k = "outset", .v = @intFromEnum(style.BorderStyle.solid) },
    .{ .k = "ridge", .v = @intFromEnum(style.BorderStyle.solid) },
    .{ .k = "solid", .v = @intFromEnum(style.BorderStyle.solid) },
};

pub const vertical_align_table = [_]EntryU8{
    .{ .k = "baseline", .v = @intFromEnum(style.VerticalAlign.baseline) },
    .{ .k = "bottom", .v = @intFromEnum(style.VerticalAlign.bottom) },
    .{ .k = "middle", .v = @intFromEnum(style.VerticalAlign.middle) },
    .{ .k = "top", .v = @intFromEnum(style.VerticalAlign.top) },
};

pub const break_value_table = [_]EntryU8{
    .{ .k = "always", .v = @intFromEnum(style.BreakValue.always) },
    .{ .k = "avoid", .v = @intFromEnum(style.BreakValue.avoid) },
    .{ .k = "avoid-page", .v = @intFromEnum(style.BreakValue.avoid) },
    .{ .k = "left", .v = @intFromEnum(style.BreakValue.always) },
    .{ .k = "page", .v = @intFromEnum(style.BreakValue.always) },
    .{ .k = "right", .v = @intFromEnum(style.BreakValue.always) },
};

