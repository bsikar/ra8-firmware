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
    .{ .k = "background", .v = @backingInt(Prop.background) },
    .{ .k = "background-color", .v = @backingInt(Prop.background_color) },
    .{ .k = "border", .v = @backingInt(Prop.border) },
    .{ .k = "border-bottom", .v = @backingInt(Prop.border_bottom) },
    .{ .k = "border-collapse", .v = @backingInt(Prop.border_collapse) },
    .{ .k = "border-color", .v = @backingInt(Prop.border_color) },
    .{ .k = "border-left", .v = @backingInt(Prop.border_left) },
    .{ .k = "border-right", .v = @backingInt(Prop.border_right) },
    .{ .k = "border-spacing", .v = @backingInt(Prop.border_spacing) },
    .{ .k = "border-style", .v = @backingInt(Prop.border_style) },
    .{ .k = "border-top", .v = @backingInt(Prop.border_top) },
    .{ .k = "border-width", .v = @backingInt(Prop.border_width) },
    .{ .k = "box-sizing", .v = @backingInt(Prop.box_sizing) },
    .{ .k = "break-after", .v = @backingInt(Prop.break_after) },
    .{ .k = "break-before", .v = @backingInt(Prop.break_before) },
    .{ .k = "break-inside", .v = @backingInt(Prop.break_inside) },
    .{ .k = "color", .v = @backingInt(Prop.color) },
    .{ .k = "direction", .v = @backingInt(Prop.direction) },
    .{ .k = "display", .v = @backingInt(Prop.display) },
    .{ .k = "font-family", .v = @backingInt(Prop.font_family) },
    .{ .k = "font-style", .v = @backingInt(Prop.font_style) },
    .{ .k = "font-weight", .v = @backingInt(Prop.font_weight) },
    .{ .k = "height", .v = @backingInt(Prop.height) },
    .{ .k = "line-height", .v = @backingInt(Prop.line_height) },
    .{ .k = "list-style", .v = @backingInt(Prop.list_style) },
    .{ .k = "list-style-type", .v = @backingInt(Prop.list_style_type) },
    .{ .k = "margin", .v = @backingInt(Prop.margin) },
    .{ .k = "margin-bottom", .v = @backingInt(Prop.margin_bottom) },
    .{ .k = "margin-left", .v = @backingInt(Prop.margin_left) },
    .{ .k = "margin-right", .v = @backingInt(Prop.margin_right) },
    .{ .k = "margin-top", .v = @backingInt(Prop.margin_top) },
    .{ .k = "max-height", .v = @backingInt(Prop.max_height) },
    .{ .k = "max-width", .v = @backingInt(Prop.max_width) },
    .{ .k = "min-height", .v = @backingInt(Prop.min_height) },
    .{ .k = "min-width", .v = @backingInt(Prop.min_width) },
    .{ .k = "orphans", .v = @backingInt(Prop.orphans) },
    .{ .k = "padding", .v = @backingInt(Prop.padding) },
    .{ .k = "padding-bottom", .v = @backingInt(Prop.padding_bottom) },
    .{ .k = "padding-left", .v = @backingInt(Prop.padding_left) },
    .{ .k = "padding-right", .v = @backingInt(Prop.padding_right) },
    .{ .k = "padding-top", .v = @backingInt(Prop.padding_top) },
    .{ .k = "page-break-after", .v = @backingInt(Prop.page_break_after) },
    .{ .k = "page-break-before", .v = @backingInt(Prop.page_break_before) },
    .{ .k = "page-break-inside", .v = @backingInt(Prop.page_break_inside) },
    .{ .k = "text-align", .v = @backingInt(Prop.text_align) },
    .{ .k = "text-decoration", .v = @backingInt(Prop.text_decoration) },
    .{ .k = "text-decoration-line", .v = @backingInt(Prop.text_decoration_line) },
    .{ .k = "text-indent", .v = @backingInt(Prop.text_indent) },
    .{ .k = "vertical-align", .v = @backingInt(Prop.vertical_align) },
    .{ .k = "white-space", .v = @backingInt(Prop.white_space) },
    .{ .k = "widows", .v = @backingInt(Prop.widows) },
    .{ .k = "width", .v = @backingInt(Prop.width) },
};

pub const display_table = [_]EntryU8{
    .{ .k = "block", .v = @backingInt(style.Display.block) },
    .{ .k = "inline", .v = @backingInt(style.Display.inline_flow) },
    .{ .k = "inline-block", .v = @backingInt(style.Display.inline_block) },
    .{ .k = "list-item", .v = @backingInt(style.Display.list_item) },
    .{ .k = "none", .v = @backingInt(style.Display.none) },
    .{ .k = "table", .v = @backingInt(style.Display.table) },
    .{ .k = "table-caption", .v = @backingInt(style.Display.table_caption) },
    .{ .k = "table-cell", .v = @backingInt(style.Display.table_cell) },
    .{ .k = "table-footer-group", .v = @backingInt(style.Display.table_footer_group) },
    .{ .k = "table-header-group", .v = @backingInt(style.Display.table_header_group) },
    .{ .k = "table-row", .v = @backingInt(style.Display.table_row) },
    .{ .k = "table-row-group", .v = @backingInt(style.Display.table_row_group) },
};

pub const text_align_table = [_]EntryU8{
    .{ .k = "center", .v = @backingInt(style.TextAlign.center) },
    .{ .k = "end", .v = @backingInt(style.TextAlign.end) },
    .{ .k = "justify", .v = @backingInt(style.TextAlign.justify) },
    .{ .k = "left", .v = @backingInt(style.TextAlign.left) },
    .{ .k = "right", .v = @backingInt(style.TextAlign.right) },
    .{ .k = "start", .v = @backingInt(style.TextAlign.start) },
};

pub const white_space_table = [_]EntryU8{
    .{ .k = "normal", .v = @backingInt(style.WhiteSpace.normal) },
    .{ .k = "nowrap", .v = @backingInt(style.WhiteSpace.nowrap) },
    .{ .k = "pre", .v = @backingInt(style.WhiteSpace.pre) },
    .{ .k = "pre-line", .v = @backingInt(style.WhiteSpace.pre_wrap) },
    .{ .k = "pre-wrap", .v = @backingInt(style.WhiteSpace.pre_wrap) },
};

pub const border_style_table = [_]EntryU8{
    .{ .k = "dashed", .v = @backingInt(style.BorderStyle.dashed) },
    .{ .k = "dotted", .v = @backingInt(style.BorderStyle.dotted) },
    .{ .k = "double", .v = @backingInt(style.BorderStyle.solid) },
    .{ .k = "groove", .v = @backingInt(style.BorderStyle.solid) },
    .{ .k = "hidden", .v = @backingInt(style.BorderStyle.none) },
    .{ .k = "inset", .v = @backingInt(style.BorderStyle.solid) },
    .{ .k = "none", .v = @backingInt(style.BorderStyle.none) },
    .{ .k = "outset", .v = @backingInt(style.BorderStyle.solid) },
    .{ .k = "ridge", .v = @backingInt(style.BorderStyle.solid) },
    .{ .k = "solid", .v = @backingInt(style.BorderStyle.solid) },
};

pub const vertical_align_table = [_]EntryU8{
    .{ .k = "baseline", .v = @backingInt(style.VerticalAlign.baseline) },
    .{ .k = "bottom", .v = @backingInt(style.VerticalAlign.bottom) },
    .{ .k = "middle", .v = @backingInt(style.VerticalAlign.middle) },
    .{ .k = "top", .v = @backingInt(style.VerticalAlign.top) },
};

pub const break_value_table = [_]EntryU8{
    .{ .k = "always", .v = @backingInt(style.BreakValue.always) },
    .{ .k = "avoid", .v = @backingInt(style.BreakValue.avoid) },
    .{ .k = "avoid-page", .v = @backingInt(style.BreakValue.avoid) },
    .{ .k = "left", .v = @backingInt(style.BreakValue.always) },
    .{ .k = "page", .v = @backingInt(style.BreakValue.always) },
    .{ .k = "right", .v = @backingInt(style.BreakValue.always) },
};

test "style_tables: lookupU8 resolves CSS properties and display keywords case-insensitively" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(?u8, @backingInt(Prop.background_color)), lookupU8(&prop_table, "Background-Color"));
    try testing.expectEqual(@as(?u8, @backingInt(Prop.page_break_inside)), lookupU8(&prop_table, "PAGE-BREAK-INSIDE"));
    try testing.expectEqual(@as(?u8, null), lookupU8(&prop_table, "not-a-css-prop"));

    try testing.expectEqual(@as(?u8, @backingInt(style.Display.table_cell)), lookupU8(&display_table, "TABLE-CELL"));
    try testing.expectEqual(@as(?u8, @backingInt(style.Display.inline_flow)), lookupU8(&display_table, "inline"));
    try testing.expectEqual(@as(?u8, null), lookupU8(&display_table, "grid"));
}

test "style_tables: font size, border style, white-space, and break aliases map accurately" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(?u8, 60), lookupU8(&font_size_kw_table, "xx-small"));
    try testing.expectEqual(@as(?u8, 200), lookupU8(&font_size_kw_table, "XX-LARGE"));
    try testing.expectEqual(@as(?u8, @backingInt(style.BorderStyle.none)), lookupU8(&border_style_table, "hidden"));
    try testing.expectEqual(@as(?u8, @backingInt(style.BorderStyle.solid)), lookupU8(&border_style_table, "double"));
    try testing.expectEqual(@as(?u8, @backingInt(style.WhiteSpace.pre_wrap)), lookupU8(&white_space_table, "pre-line"));
    try testing.expectEqual(@as(?u8, @backingInt(style.BreakValue.avoid)), lookupU8(&break_value_table, "avoid-page"));
    try testing.expectEqual(@as(?u8, @backingInt(style.BreakValue.always)), lookupU8(&break_value_table, "page"));
}
