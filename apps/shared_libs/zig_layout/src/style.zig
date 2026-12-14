//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CSS selector matching, cascade specificity + `!important` + origin/order
//! resolution, CSS inheritance, and EPUB User-Agent default stylesheet matching
//! `apps/shared_libs/reflow` typography conventions.

const std = @import("std");
const arena_mod = @import("arena.zig");
const xhtml = @import("xhtml.zig");
const css = @import("css.zig");
const bidi = @import("bidi.zig");
const selector = @import("selector.zig");

const FixedArena = arena_mod.FixedArena;
pub const matchesSelector = selector.matchesSelector;

pub const Display = enum(u8) {
    block,
    inline_flow,
    inline_block,
    list_item,
    table,
    table_row_group,
    table_header_group,
    table_footer_group,
    table_row,
    table_cell,
    table_caption,
    none,

    pub fn isBlockLike(self: Display) bool {
        return switch (self) {
            .block, .list_item, .table, .table_caption => true,
            else => false,
        };
    }
};

pub const TextAlign = enum(u8) {
    left,
    right,
    center,
    justify,
    start,
    end,

    pub fn resolve(self: TextAlign, dir: bidi.Direction) TextAlign {
        return switch (self) {
            .start => if (dir == .rtl) .right else .left,
            .end => if (dir == .rtl) .left else .right,
            else => self,
        };
    }
};

pub const TextDecoration = enum(u8) {
    none,
    underline,
    line_through,
};

pub const WhiteSpace = enum(u8) {
    normal,
    nowrap,
    pre,
    pre_wrap,
};

pub const BoxSizing = enum(u8) {
    content_box,
    border_box,
};

pub const BorderStyle = enum(u8) {
    none,
    solid,
    dashed,
    dotted,
};

pub const ListStyleType = enum(u8) {
    disc,
    circle,
    square,
    decimal,
    none,
};

pub const VerticalAlign = enum(u8) {
    top,
    middle,
    bottom,
    baseline,
};

pub const BreakValue = enum(u8) {
    auto,
    always,
    avoid,
};

pub const BorderCollapse = enum(u8) {
    separate,
    collapse,
};

pub const EdgeLengths = struct {
    top: css.Length = .zero,
    right: css.Length = .zero,
    bottom: css.Length = .zero,
    left: css.Length = .zero,
};

pub const EdgePx = struct {
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,
    left: i32 = 0,

    pub fn horizontal(self: EdgePx) i32 {
        return self.left + self.right;
    }

    pub fn vertical(self: EdgePx) i32 {
        return self.top + self.bottom;
    }
};

pub const ComputedStyle = struct {
    display: Display = .inline_flow,
    box_sizing: BoxSizing = .content_box,
    margin: EdgeLengths = .{},
    padding: EdgeLengths = .{},
    border_width: EdgeLengths = .{},
    border_style: BorderStyle = .none,
    border_color: css.Color = css.Color.black,
    border_color_explicit: bool = false,
    width: css.Length = .auto_val,
    height: css.Length = .auto_val,
    min_width: css.Length = .unset,
    max_width: css.Length = .unset,
    min_height: css.Length = .unset,
    max_height: css.Length = .unset,
    background_color: css.Color = css.Color.transparent,
    text_decoration: TextDecoration = .none,
    vertical_align: VerticalAlign = .baseline,
    break_before: BreakValue = .auto,
    break_after: BreakValue = .auto,
    break_inside: BreakValue = .auto,

    color: css.Color = css.Color.black,
    font_size_px: u16 = 18,
    font_bold: bool = false,
    font_italic: bool = false,
    font_monospace: bool = false,
    font_family: []const u8 = "",
    line_height_pct: u16 = 120,
    line_height_px: u16 = 0,
    text_align: TextAlign = .start,
    text_indent: css.Length = .zero,
    white_space: WhiteSpace = .normal,
    direction: bidi.Direction = .ltr,
    direction_explicit: bool = false,
    list_style_type: ListStyleType = .disc,
    border_collapse: BorderCollapse = .separate,
    border_spacing_px: u16 = 2,
    orphans: u8 = 2,
    widows: u8 = 2,

    pub fn resolvedLineHeight(self: *const ComputedStyle) i32 {
        if (self.line_height_px > 0) return @intCast(self.line_height_px);
        const fs: i32 = @intCast(self.font_size_px);
        const lh = @divTrunc(fs * @as(i32, self.line_height_pct) + 50, 100);
        return @max(lh, fs);
    }

    pub fn resolvedBorderColor(self: *const ComputedStyle) css.Color {
        return if (self.border_color_explicit) self.border_color else self.color;
    }

    pub fn inheritFrom(parent: *const ComputedStyle) ComputedStyle {
        var child: ComputedStyle = undefined;
        inheritInto(&child, parent);
        return child;
    }

    pub noinline fn inheritInto(child: *ComputedStyle, parent: *const ComputedStyle) void {
        child.* = .{};
        child.color = parent.color;
        child.font_size_px = parent.font_size_px;
        child.font_bold = parent.font_bold;
        child.font_italic = parent.font_italic;
        child.font_monospace = parent.font_monospace;
        child.font_family = parent.font_family;
        child.line_height_pct = parent.line_height_pct;
        child.line_height_px = parent.line_height_px;
        child.text_align = parent.text_align;
        child.text_indent = parent.text_indent;
        child.white_space = parent.white_space;
        child.direction = parent.direction;
        child.direction_explicit = parent.direction_explicit;
        child.list_style_type = parent.list_style_type;
        child.border_collapse = parent.border_collapse;
        child.border_spacing_px = parent.border_spacing_px;
        child.orphans = parent.orphans;
        child.widows = parent.widows;
        child.text_decoration = parent.text_decoration;
    }

    pub fn resolvePadding(self: *const ComputedStyle, root_font_px: i32, containing_w: i32) EdgePx {
        const fs: i32 = @intCast(self.font_size_px);
        return .{
            .top = @max(0, self.padding.top.resolve(fs, root_font_px, containing_w)),
            .right = @max(0, self.padding.right.resolve(fs, root_font_px, containing_w)),
            .bottom = @max(0, self.padding.bottom.resolve(fs, root_font_px, containing_w)),
            .left = @max(0, self.padding.left.resolve(fs, root_font_px, containing_w)),
        };
    }

    pub fn resolveBorder(self: *const ComputedStyle, root_font_px: i32, containing_w: i32) EdgePx {
        if (self.border_style == .none) return .{};
        const fs: i32 = @intCast(self.font_size_px);
        return .{
            .top = @max(0, self.border_width.top.resolve(fs, root_font_px, containing_w)),
            .right = @max(0, self.border_width.right.resolve(fs, root_font_px, containing_w)),
            .bottom = @max(0, self.border_width.bottom.resolve(fs, root_font_px, containing_w)),
            .left = @max(0, self.border_width.left.resolve(fs, root_font_px, containing_w)),
        };
    }
};

pub const RootDefaults = struct {
    font_px: u16 = 18,
    body_color: css.Color = css.Color.black,
    link_color: css.Color = css.Color.link_blue,
};

const MatchedDecl = struct {
    decl: css.Declaration,
    spec: css.Specificity,
    order: u32,
    is_inline: bool,
};

fn compareMatchedDecl(_: void, a: MatchedDecl, b: MatchedDecl) bool {
    if (a.decl.important != b.decl.important) return !a.decl.important;
    if (a.is_inline != b.is_inline) return !a.is_inline;
    const ord = css.Specificity.cmp(a.spec, b.spec);
    if (ord != .eq) return ord == .lt;
    return a.order < b.order;
}

pub fn resolveTree(
    arena: *FixedArena,
    doc: *const xhtml.Document,
    sheet: *const css.Stylesheet,
    defaults: RootDefaults,
) arena_mod.Error![]ComputedStyle {
    const styles = try arena.alloc(ComputedStyle, doc.nodes.len);
    var root_style: ComputedStyle = .{
        .display = .block,
        .color = defaults.body_color,
        .font_size_px = clampFontPx(defaults.font_px),
    };
    styles[0] = root_style;
    try resolveSubtree(arena, doc, sheet, defaults, &root_style, 0, styles);
    return styles;
}

fn resolveSubtree(
    arena: *FixedArena,
    doc: *const xhtml.Document,
    sheet: *const css.Stylesheet,
    defaults: RootDefaults,
    parent_style: *const ComputedStyle,
    node_idx: xhtml.NodeIndex,
    styles: []ComputedStyle,
) arena_mod.Error!void {
    var child = doc.node(node_idx).first_child;
    while (child != xhtml.none) {
        const n = doc.node(child);
        if (n.kind == .text) {
            styles[child] = parent_style.*;
            if (parent_style.display.isBlockLike()) {
                styles[child].background_color = css.Color.transparent;
            }
        } else {
            try computeElementStyleInto(arena, doc, child, sheet, defaults, parent_style, &styles[child]);
            try resolveSubtree(arena, doc, sheet, defaults, &styles[child], child, styles);
        }
        child = n.next_sibling;
    }
}

fn sortMatchedDecls(items: []MatchedDecl) void {
    var i: usize = 1;
    while (i < items.len) : (i += 1) {
        const key = items[i];
        var j = i;
        while (j > 0 and compareMatchedDecl({}, key, items[j - 1])) : (j -= 1) {
            items[j] = items[j - 1];
        }
        items[j] = key;
    }
}

pub fn computeElementStyle(
    arena: *FixedArena,
    doc: *const xhtml.Document,
    node_idx: xhtml.NodeIndex,
    sheet: *const css.Stylesheet,
    defaults: RootDefaults,
    parent: *const ComputedStyle,
) arena_mod.Error!ComputedStyle {
    var st: ComputedStyle = undefined;
    try computeElementStyleInto(arena, doc, node_idx, sheet, defaults, parent, &st);
    return st;
}

fn computeElementStyleInto(
    arena: *FixedArena,
    doc: *const xhtml.Document,
    node_idx: xhtml.NodeIndex,
    sheet: *const css.Stylesheet,
    defaults: RootDefaults,
    parent: *const ComputedStyle,
    st_ptr: *ComputedStyle,
) arena_mod.Error!void {
    ComputedStyle.inheritInto(st_ptr, parent);
    const st = st_ptr;
    const node = doc.node(node_idx);

    applyUaDefaults(st, node, defaults, parent);

    if (node.getAttr("dir")) |dir_str| {
        if (eqlCI(dir_str, "rtl")) {
            st.direction = .rtl;
            st.direction_explicit = true;
        } else if (eqlCI(dir_str, "ltr")) {
            st.direction = .ltr;
            st.direction_explicit = true;
        }
    }
    if (node.getAttr("align")) |al| {
        if (parseTextAlign(al)) |ta| st.text_align = ta;
    }
    if (node.tag == .img or node.tag == .table or node.tag == .td or node.tag == .th) {
        if (node.getAttr("width")) |w| {
            const l = parseAttrDimension(w);
            if (l.unit != .none) st.width = l;
        }
        if (node.getAttr("height")) |h| {
            const l = parseAttrDimension(h);
            if (l.unit != .none) st.height = l;
        }
    }

    const cp = arena.checkpoint();
    defer arena.rewind(cp);

    var matched: FixedArena.List(MatchedDecl) = .{};
    for (sheet.rules.items) |rule| {
        var best_spec: ?css.Specificity = null;
        for (rule.selectors) |*sel| {
            if (matchesSelector(doc, node_idx, sel)) {
                if (best_spec == null or css.Specificity.cmp(sel.specificity, best_spec.?) == .gt) {
                    best_spec = sel.specificity;
                }
            }
        }
        if (best_spec) |spec| {
            for (rule.declarations) |decl| {
                try matched.append(arena, .{
                    .decl = decl,
                    .spec = spec,
                    .order = rule.order,
                    .is_inline = false,
                });
            }
        }
    }

    if (node.getAttr("style")) |inline_css| {
        const inline_decls = try css.parseDeclarationBlock(arena, inline_css);
        for (inline_decls, 0..) |decl, idx| {
            try matched.append(arena, .{
                .decl = decl,
                .spec = .{},
                .order = @intCast(idx),
                .is_inline = true,
            });
        }
    }

    sortMatchedDecls(matched.items);

    for (matched.items) |m| {
        if (eqlCI(m.decl.name, "font-size")) {
            applyFontSize(st, m.decl.value, parent.font_size_px, defaults.font_px);
        }
    }
    for (matched.items) |m| {
        if (eqlCI(m.decl.name, "font-size")) continue;
        applyDeclaration(st, m.decl, parent, defaults.font_px);
    }
}

fn setVertMarginPx(st: *ComputedStyle, px: i32) void {
    const l = css.Length.px(px);
    st.margin.top = l;
    st.margin.bottom = l;
}

fn applyUaDefaults(st: *ComputedStyle, node: *const xhtml.Node, defaults: RootDefaults, parent: *const ComputedStyle) void {
    const body_px: i32 = @intCast(defaults.font_px);
    switch (node.tag) {
        .head, .title, .meta, .link, .style, .script => st.display = .none,
        .html, .body, .div, .section, .article, .header, .footer, .nav, .aside, .main, .figure, .figcaption, .dl, .dt => {
            st.display = .block;
        },
        .p => {
            st.display = .block;
            st.margin.bottom = css.Length.px(8);
        },
        .h1, .h2, .h3, .h4, .h5, .h6 => {
            st.display = .block;
            st.font_bold = true;
            st.break_after = .avoid;
            const scale: i32 = switch (node.tag) {
                .h1 => 200,
                .h2 => 175,
                .h3 => 150,
                .h4 => 125,
                .h5 => 110,
                else => 100,
            };
            st.font_size_px = clampFontPx(@divTrunc(body_px * scale + 50, 100));
            setVertMarginPx(st, 8);
        },
        .blockquote => {
            st.display = .block;
            setVertMarginPx(st, 8);
            st.margin.left = css.Length.px(24);
            st.margin.right = css.Length.px(24);
        },
        .pre => {
            st.display = .block;
            st.font_monospace = true;
            st.white_space = .pre;
            setVertMarginPx(st, 8);
        },
        .ul, .ol => {
            st.display = .block;
            setVertMarginPx(st, 8);
            st.padding.left = css.Length.px(24);
            st.list_style_type = if (node.tag == .ul) .disc else .decimal;
        },
        .li => {
            st.display = .list_item;
            st.margin.bottom = css.Length.px(4);
        },
        .dd => {
            st.display = .block;
            st.margin.left = css.Length.px(24);
        },
        .hr => {
            st.display = .block;
            setVertMarginPx(st, 8);
            st.border_style = .solid;
            st.border_width.top = css.Length.px(1);
            st.border_color = css.Color.rule_gray;
            st.border_color_explicit = true;
        },
        .b, .strong => {
            st.display = .inline_flow;
            st.font_bold = true;
        },
        .i, .em => {
            st.display = .inline_flow;
            st.font_italic = true;
        },
        .u => {
            st.display = .inline_flow;
            st.text_decoration = .underline;
        },
        .s, .del => {
            st.display = .inline_flow;
            st.text_decoration = .line_through;
        },
        .code => {
            st.display = .inline_flow;
            st.font_monospace = true;
        },
        .small, .sup, .sub => {
            st.display = .inline_flow;
            const pct: i32 = if (node.tag == .small) 85 else 75;
            st.font_size_px = clampFontPx(@divTrunc(@as(i32, parent.font_size_px) * pct, 100));
        },
        .a => {
            st.display = .inline_flow;
            if (node.getAttr("href") != null) {
                st.color = defaults.link_color;
                st.text_decoration = .underline;
            }
        },
        .img, .svg => {
            st.display = .inline_block;
        },
        .table => {
            st.display = .table;
            setVertMarginPx(st, 8);
            st.border_spacing_px = 2;
        },
        .thead => st.display = .table_header_group,
        .tbody => st.display = .table_row_group,
        .tfoot => st.display = .table_footer_group,
        .tr => {
            st.display = .table_row;
            st.break_inside = .avoid;
        },
        .td, .th => {
            st.display = .table_cell;
            st.font_bold = (node.tag == .th);
            st.padding = .{
                .top = css.Length.px(4),
                .right = css.Length.px(6),
                .bottom = css.Length.px(4),
                .left = css.Length.px(6),
            };
            st.vertical_align = if (node.tag == .th) .middle else .top;
        },
        .caption => {
            st.display = .table_caption;
            st.text_align = .center;
            st.margin.bottom = css.Length.px(4);
        },
        else => {
            st.display = .inline_flow;
        },
    }
}

const eqlCI = css.eqlCI;

const EntryU8 = struct {
    k: []const u8,
    v: u8,
};

noinline fn lookupU8(entries: []const EntryU8, raw: []const u8) ?u8 {
    for (entries) |e| {
        if (eqlCI(e.k, raw)) return e.v;
    }
    return null;
}

const font_size_kw_table = [_]EntryU8{
    .{ .k = "xx-small", .v = 60 },
    .{ .k = "x-small", .v = 75 },
    .{ .k = "small", .v = 89 },
    .{ .k = "medium", .v = 100 },
    .{ .k = "large", .v = 120 },
    .{ .k = "x-large", .v = 150 },
    .{ .k = "xx-large", .v = 200 },
};

const Prop = enum(u8) {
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

const prop_table = [_]EntryU8{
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

const display_table = [_]EntryU8{
    .{ .k = "block", .v = @intFromEnum(Display.block) },
    .{ .k = "inline", .v = @intFromEnum(Display.inline_flow) },
    .{ .k = "inline-block", .v = @intFromEnum(Display.inline_block) },
    .{ .k = "list-item", .v = @intFromEnum(Display.list_item) },
    .{ .k = "none", .v = @intFromEnum(Display.none) },
    .{ .k = "table", .v = @intFromEnum(Display.table) },
    .{ .k = "table-caption", .v = @intFromEnum(Display.table_caption) },
    .{ .k = "table-cell", .v = @intFromEnum(Display.table_cell) },
    .{ .k = "table-footer-group", .v = @intFromEnum(Display.table_footer_group) },
    .{ .k = "table-header-group", .v = @intFromEnum(Display.table_header_group) },
    .{ .k = "table-row", .v = @intFromEnum(Display.table_row) },
    .{ .k = "table-row-group", .v = @intFromEnum(Display.table_row_group) },
};

const text_align_table = [_]EntryU8{
    .{ .k = "center", .v = @intFromEnum(TextAlign.center) },
    .{ .k = "end", .v = @intFromEnum(TextAlign.end) },
    .{ .k = "justify", .v = @intFromEnum(TextAlign.justify) },
    .{ .k = "left", .v = @intFromEnum(TextAlign.left) },
    .{ .k = "right", .v = @intFromEnum(TextAlign.right) },
    .{ .k = "start", .v = @intFromEnum(TextAlign.start) },
};

const white_space_table = [_]EntryU8{
    .{ .k = "normal", .v = @intFromEnum(WhiteSpace.normal) },
    .{ .k = "nowrap", .v = @intFromEnum(WhiteSpace.nowrap) },
    .{ .k = "pre", .v = @intFromEnum(WhiteSpace.pre) },
    .{ .k = "pre-line", .v = @intFromEnum(WhiteSpace.pre_wrap) },
    .{ .k = "pre-wrap", .v = @intFromEnum(WhiteSpace.pre_wrap) },
};

const border_style_table = [_]EntryU8{
    .{ .k = "dashed", .v = @intFromEnum(BorderStyle.dashed) },
    .{ .k = "dotted", .v = @intFromEnum(BorderStyle.dotted) },
    .{ .k = "double", .v = @intFromEnum(BorderStyle.solid) },
    .{ .k = "groove", .v = @intFromEnum(BorderStyle.solid) },
    .{ .k = "hidden", .v = @intFromEnum(BorderStyle.none) },
    .{ .k = "inset", .v = @intFromEnum(BorderStyle.solid) },
    .{ .k = "none", .v = @intFromEnum(BorderStyle.none) },
    .{ .k = "outset", .v = @intFromEnum(BorderStyle.solid) },
    .{ .k = "ridge", .v = @intFromEnum(BorderStyle.solid) },
    .{ .k = "solid", .v = @intFromEnum(BorderStyle.solid) },
};

const vertical_align_table = [_]EntryU8{
    .{ .k = "baseline", .v = @intFromEnum(VerticalAlign.baseline) },
    .{ .k = "bottom", .v = @intFromEnum(VerticalAlign.bottom) },
    .{ .k = "middle", .v = @intFromEnum(VerticalAlign.middle) },
    .{ .k = "top", .v = @intFromEnum(VerticalAlign.top) },
};

const break_value_table = [_]EntryU8{
    .{ .k = "always", .v = @intFromEnum(BreakValue.always) },
    .{ .k = "avoid", .v = @intFromEnum(BreakValue.avoid) },
    .{ .k = "avoid-page", .v = @intFromEnum(BreakValue.avoid) },
    .{ .k = "left", .v = @intFromEnum(BreakValue.always) },
    .{ .k = "page", .v = @intFromEnum(BreakValue.always) },
    .{ .k = "right", .v = @intFromEnum(BreakValue.always) },
};

fn setLengthIfValid(dst: *css.Length, val: []const u8) void {
    const l = css.parseLength(val);
    if (l.unit != .none) dst.* = l;
}

fn setBoxIfValid(dst: *EdgeLengths, val: []const u8) void {
    const e = css.parseBoxShorthand(val);
    if (e[0].unit != .none) dst.* = .{ .top = e[0], .right = e[1], .bottom = e[2], .left = e[3] };
}

fn applyFontSize(st: *ComputedStyle, val: []const u8, parent_px: u16, root_px: u16) void {
    const s = std.mem.trim(u8, val, " \t");
    if (eqlCI(s, "inherit")) {
        st.font_size_px = parent_px;
        return;
    }
    if (eqlCI(s, "smaller")) {
        st.font_size_px = clampFontPx(@divTrunc(@as(i32, parent_px) * 85, 100));
        return;
    }
    if (eqlCI(s, "larger")) {
        st.font_size_px = clampFontPx(@divTrunc(@as(i32, parent_px) * 120, 100));
        return;
    }
    if (lookupU8(&font_size_kw_table, s)) |pct| {
        st.font_size_px = clampFontPx(@divTrunc(@as(i32, root_px) * @as(i32, pct) + 50, 100));
        return;
    }
    const len = css.parseLength(s);
    if (len.unit != .none and len.unit != .auto) {
        const px = len.resolve(@intCast(parent_px), @intCast(root_px), @intCast(parent_px));
        if (px > 0) st.font_size_px = clampFontPx(px);
    }
}

noinline fn applyDeclaration(st: *ComputedStyle, decl: css.Declaration, parent: *const ComputedStyle, root_px: u16) void {
    const prop: Prop = @enumFromInt(lookupU8(&prop_table, decl.name) orelse return);
    const val = decl.value;

    switch (prop) {
        .display => if (lookupU8(&display_table, val)) |d| {
            st.display = @enumFromInt(d);
        },
        .color => {
            if (eqlCI(val, "inherit")) {
                st.color = parent.color;
            } else if (css.parseColor(val)) |c| {
                st.color = c;
            }
        },
        .background_color, .background => {
            var it = std.mem.tokenizeAny(u8, val, " \t");
            while (it.next()) |tok| {
                if (css.parseColor(tok)) |c| {
                    st.background_color = c;
                    break;
                }
            }
        },
        .font_weight => {
            if (eqlCI(val, "inherit")) {
                st.font_bold = parent.font_bold;
            } else if (eqlCI(val, "normal") or eqlCI(val, "lighter")) {
                st.font_bold = false;
            } else {
                st.font_bold = css.isBoldWeight(val);
            }
        },
        .font_style => {
            if (eqlCI(val, "inherit")) {
                st.font_italic = parent.font_italic;
            } else if (eqlCI(val, "italic") or eqlCI(val, "oblique")) {
                st.font_italic = true;
            } else if (eqlCI(val, "normal")) {
                st.font_italic = false;
            }
        },
        .font_family => {
            st.font_family = css.stripQuotes(val);
            st.font_monospace = css.indexOfIgnoreCase(val, "mono") != null or
                css.indexOfIgnoreCase(val, "courier") != null;
        },
        .line_height => {
            if (eqlCI(val, "normal")) {
                st.line_height_pct = 120;
                st.line_height_px = 0;
            } else if (eqlCI(val, "inherit")) {
                st.line_height_pct = parent.line_height_pct;
                st.line_height_px = parent.line_height_px;
            } else {
                const len = css.parseLength(val);
                if (len.unit == .none and len.val_100 > 0) {
                    st.line_height_pct = @intCast(std.math.clamp(len.val_100, 80, 400));
                    st.line_height_px = 0;
                } else if (len.unit == .pct or len.unit == .em) {
                    const pct = if (len.unit == .pct) @divTrunc(len.val_100, 100) else len.val_100;
                    st.line_height_pct = @intCast(std.math.clamp(pct, 80, 400));
                    st.line_height_px = 0;
                } else if (len.unit == .px or len.unit == .pt or len.unit == .rem) {
                    const px = len.resolve(@intCast(st.font_size_px), @intCast(root_px), @intCast(st.font_size_px));
                    if (px > 0) st.line_height_px = @intCast(std.math.clamp(px, 8, 256));
                }
            }
        },
        .text_align => {
            if (eqlCI(val, "inherit")) {
                st.text_align = parent.text_align;
            } else if (parseTextAlign(val)) |ta| {
                st.text_align = ta;
            }
        },
        .text_indent => {
            const len = css.parseLength(val);
            if (len.unit == .inherit) {
                st.text_indent = parent.text_indent;
            } else if (len.unit != .none and len.unit != .auto) {
                st.text_indent = len;
            }
        },
        .text_decoration, .text_decoration_line => {
            if (css.indexOfIgnoreCase(val, "underline") != null) {
                st.text_decoration = .underline;
            } else if (css.indexOfIgnoreCase(val, "line-through") != null) {
                st.text_decoration = .line_through;
            } else if (eqlCI(val, "none")) {
                st.text_decoration = .none;
            }
        },
        .white_space => if (lookupU8(&white_space_table, val)) |ws| {
            st.white_space = @enumFromInt(ws);
        },
        .direction => {
            if (eqlCI(val, "rtl")) {
                st.direction = .rtl;
                st.direction_explicit = true;
            } else if (eqlCI(val, "ltr")) {
                st.direction = .ltr;
                st.direction_explicit = true;
            }
        },
        .box_sizing => {
            if (eqlCI(val, "border-box")) {
                st.box_sizing = .border_box;
            } else if (eqlCI(val, "content-box")) {
                st.box_sizing = .content_box;
            }
        },
        .margin => setBoxIfValid(&st.margin, val),
        .margin_top => setLengthIfValid(&st.margin.top, val),
        .margin_right => setLengthIfValid(&st.margin.right, val),
        .margin_bottom => setLengthIfValid(&st.margin.bottom, val),
        .margin_left => setLengthIfValid(&st.margin.left, val),
        .padding => setBoxIfValid(&st.padding, val),
        .padding_top => setLengthIfValid(&st.padding.top, val),
        .padding_right => setLengthIfValid(&st.padding.right, val),
        .padding_bottom => setLengthIfValid(&st.padding.bottom, val),
        .padding_left => setLengthIfValid(&st.padding.left, val),
        .border => applyBorderShorthand(st, val, .all),
        .border_top => applyBorderShorthand(st, val, .top),
        .border_right => applyBorderShorthand(st, val, .right),
        .border_bottom => applyBorderShorthand(st, val, .bottom),
        .border_left => applyBorderShorthand(st, val, .left),
        .border_width => setBoxIfValid(&st.border_width, val),
        .border_style => if (parseBorderStyle(val)) |bs| {
            st.border_style = bs;
        },
        .border_color => if (css.parseColor(val)) |c| {
            st.border_color = c;
            st.border_color_explicit = true;
        },
        .width => setLengthIfValid(&st.width, val),
        .height => setLengthIfValid(&st.height, val),
        .min_width => setLengthIfValid(&st.min_width, val),
        .max_width => setLengthIfValid(&st.max_width, val),
        .min_height => setLengthIfValid(&st.min_height, val),
        .max_height => setLengthIfValid(&st.max_height, val),
        .list_style_type, .list_style => {
            const list_kws = [_]EntryU8{
                .{ .k = "none", .v = @intFromEnum(ListStyleType.none) },
                .{ .k = "decimal", .v = @intFromEnum(ListStyleType.decimal) },
                .{ .k = "circle", .v = @intFromEnum(ListStyleType.circle) },
                .{ .k = "square", .v = @intFromEnum(ListStyleType.square) },
                .{ .k = "disc", .v = @intFromEnum(ListStyleType.disc) },
            };
            for (list_kws) |lk| {
                if (css.indexOfIgnoreCase(val, lk.k) != null) {
                    st.list_style_type = @enumFromInt(lk.v);
                    break;
                }
            }
        },
        .vertical_align => if (lookupU8(&vertical_align_table, val)) |va| {
            st.vertical_align = @enumFromInt(va);
        },
        .border_collapse => {
            if (eqlCI(val, "collapse")) {
                st.border_collapse = .collapse;
            } else if (eqlCI(val, "separate")) {
                st.border_collapse = .separate;
            }
        },
        .border_spacing => {
            const l = css.parseLength(val);
            if (l.unit != .none and l.unit != .auto) {
                const px = l.resolve(@intCast(st.font_size_px), @intCast(root_px), 0);
                st.border_spacing_px = @intCast(std.math.clamp(px, 0, 64));
            }
        },
        .page_break_before, .break_before => st.break_before = parseBreakValue(val),
        .page_break_after, .break_after => st.break_after = parseBreakValue(val),
        .page_break_inside, .break_inside => st.break_inside = parseBreakValue(val),
        .orphans => if (css.parseSignedDec(val)) |n| {
            st.orphans = @intCast(std.math.clamp(n, 1, 255));
        },
        .widows => if (css.parseSignedDec(val)) |n| {
            st.widows = @intCast(std.math.clamp(n, 1, 255));
        },
    }
}

const BorderSide = enum { all, top, right, bottom, left };

fn applyBorderShorthand(st: *ComputedStyle, val: []const u8, side: BorderSide) void {
    var width: css.Length = .unset;
    var bstyle: ?BorderStyle = null;
    var it = std.mem.tokenizeAny(u8, val, " \t");
    while (it.next()) |tok| {
        if (parseBorderStyle(tok)) |bs| {
            bstyle = bs;
        } else if (css.parseColor(tok)) |c| {
            st.border_color = c;
            st.border_color_explicit = true;
        } else {
            const l = css.parseLength(tok);
            if (l.unit != .none and l.unit != .auto) width = l;
        }
    }
    if (bstyle) |bs| {
        st.border_style = bs;
        if (bs == .none) width = .zero;
    }
    if (width.unit == .none and bstyle != null and bstyle.? != .none) {
        width = css.Length.px(1);
    }
    if (width.unit != .none) {
        switch (side) {
            .all => st.border_width = .{ .top = width, .right = width, .bottom = width, .left = width },
            .top => st.border_width.top = width,
            .right => st.border_width.right = width,
            .bottom => st.border_width.bottom = width,
            .left => st.border_width.left = width,
        }
    }
}

fn parseBorderStyle(val: []const u8) ?BorderStyle {
    return if (lookupU8(&border_style_table, val)) |v| @enumFromInt(v) else null;
}

fn parseTextAlign(val: []const u8) ?TextAlign {
    return if (lookupU8(&text_align_table, val)) |v| @enumFromInt(v) else null;
}

fn parseBreakValue(val: []const u8) BreakValue {
    return if (lookupU8(&break_value_table, val)) |v| @enumFromInt(v) else .auto;
}

fn parseAttrDimension(raw: []const u8) css.Length {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return .unset;
    if (css.parseSignedDec(s)) |n| {
        return css.Length.px(n);
    } else {
        return css.parseLength(s);
    }
}

fn clampFontPx(px: i32) u16 {
    return @intCast(std.math.clamp(px, 8, 96));
}

test "CSS cascade specificity, important, combinators, and inheritance" {
    var buf: [32768]u8 align(8) = undefined;
    var a = FixedArena.init(&buf);
    const html =
        \\<html><head><style>
        \\  p { color: #111111; font-size: 16px; }
        \\  .chapter > p.note { color: #222222; font-weight: bold; }
        \\  #hero { color: #333333; }
        \\  p.forced { color: #444444 !important; }
        \\  p + p { text-indent: 20px; }
        \\</style></head>
        \\<body><div class="chapter">
        \\  <p id="hero" class="note">First <span>child</span></p>
        \\  <p class="forced" style="color: #555555;">Second</p>
        \\</div></body></html>
    ;
    const doc = try xhtml.parse(&a, html);
    var sheet: css.Stylesheet = .{};
    for (doc.style_blocks) |blk| try sheet.parseAppend(&a, blk);
    const styles = try resolveTree(&a, &doc, &sheet, .{});

    var p1_idx: xhtml.NodeIndex = xhtml.none;
    var span_idx: xhtml.NodeIndex = xhtml.none;
    var p2_idx: xhtml.NodeIndex = xhtml.none;
    for (doc.nodes, 0..) |n, idx| {
        if (n.kind == .element and n.tag == .p) {
            if (p1_idx == xhtml.none) p1_idx = @intCast(idx) else p2_idx = @intCast(idx);
        } else if (n.kind == .element and n.tag == .span) {
            span_idx = @intCast(idx);
        }
    }

    try std.testing.expectEqual(css.Color.fromRgb24(0x333333), styles[p1_idx].color);
    try std.testing.expect(styles[p1_idx].font_bold);
    try std.testing.expectEqual(css.Color.fromRgb24(0x333333), styles[span_idx].color);
    try std.testing.expect(styles[span_idx].font_bold);
    try std.testing.expectEqual(css.Color.fromRgb24(0x444444), styles[p2_idx].color);
    try std.testing.expectEqual(@as(i32, 20), styles[p2_idx].text_indent.resolve(16, 18, 400));
}
