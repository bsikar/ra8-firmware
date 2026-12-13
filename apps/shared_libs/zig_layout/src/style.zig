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
        var child: ComputedStyle = .{};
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
        return child;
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
            var tst = parent_style.*;
            if (parent_style.display.isBlockLike()) {
                tst.background_color = css.Color.transparent;
            }
            styles[child] = tst;
        } else {
            styles[child] = try computeElementStyle(arena, doc, child, sheet, defaults, parent_style);
            try resolveSubtree(arena, doc, sheet, defaults, &styles[child], child, styles);
        }
        child = n.next_sibling;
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
    var st = ComputedStyle.inheritFrom(parent);
    const node = doc.node(node_idx);

    applyUaDefaults(&st, node, defaults, parent);

    if (node.getAttr("dir")) |dir_str| {
        if (std.ascii.eqlIgnoreCase(dir_str, "rtl")) {
            st.direction = .rtl;
            st.direction_explicit = true;
        } else if (std.ascii.eqlIgnoreCase(dir_str, "ltr")) {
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

    std.mem.sort(MatchedDecl, matched.items, {}, compareMatchedDecl);

    for (matched.items) |m| {
        if (std.ascii.eqlIgnoreCase(m.decl.name, "font-size")) {
            applyFontSize(&st, m.decl.value, parent.font_size_px, defaults.font_px);
        }
    }
    for (matched.items) |m| {
        if (std.ascii.eqlIgnoreCase(m.decl.name, "font-size")) continue;
        applyDeclaration(&st, m.decl, parent, defaults.font_px);
    }

    return st;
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
            st.margin.top = css.Length.px(8);
            st.margin.bottom = css.Length.px(8);
        },
        .blockquote => {
            st.display = .block;
            st.margin.top = css.Length.px(8);
            st.margin.bottom = css.Length.px(8);
            st.margin.left = css.Length.px(24);
            st.margin.right = css.Length.px(24);
        },
        .pre => {
            st.display = .block;
            st.font_monospace = true;
            st.white_space = .pre;
            st.margin.top = css.Length.px(8);
            st.margin.bottom = css.Length.px(8);
        },
        .ul => {
            st.display = .block;
            st.margin.top = css.Length.px(8);
            st.margin.bottom = css.Length.px(8);
            st.padding.left = css.Length.px(24);
            st.list_style_type = .disc;
        },
        .ol => {
            st.display = .block;
            st.margin.top = css.Length.px(8);
            st.margin.bottom = css.Length.px(8);
            st.padding.left = css.Length.px(24);
            st.list_style_type = .decimal;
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
            st.margin.top = css.Length.px(8);
            st.margin.bottom = css.Length.px(8);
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
        .small => {
            st.display = .inline_flow;
            st.font_size_px = clampFontPx(@divTrunc(@as(i32, parent.font_size_px) * 85, 100));
        },
        .sup, .sub => {
            st.display = .inline_flow;
            st.font_size_px = clampFontPx(@divTrunc(@as(i32, parent.font_size_px) * 75, 100));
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
            st.margin.top = css.Length.px(8);
            st.margin.bottom = css.Length.px(8);
            st.border_spacing_px = 2;
        },
        .thead => st.display = .table_header_group,
        .tbody => st.display = .table_row_group,
        .tfoot => st.display = .table_footer_group,
        .tr => {
            st.display = .table_row;
            st.break_inside = .avoid;
        },
        .td => {
            st.display = .table_cell;
            st.padding = .{
                .top = css.Length.px(4),
                .right = css.Length.px(6),
                .bottom = css.Length.px(4),
                .left = css.Length.px(6),
            };
            st.vertical_align = .top;
        },
        .th => {
            st.display = .table_cell;
            st.font_bold = true;
            st.padding = .{
                .top = css.Length.px(4),
                .right = css.Length.px(6),
                .bottom = css.Length.px(4),
                .left = css.Length.px(6),
            };
            st.vertical_align = .middle;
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

fn applyFontSize(st: *ComputedStyle, val: []const u8, parent_px: u16, root_px: u16) void {
    const s = std.mem.trim(u8, val, " \t");
    if (std.ascii.eqlIgnoreCase(s, "inherit")) {
        st.font_size_px = parent_px;
        return;
    }
    if (std.ascii.eqlIgnoreCase(s, "smaller")) {
        st.font_size_px = clampFontPx(@divTrunc(@as(i32, parent_px) * 85, 100));
        return;
    }
    if (std.ascii.eqlIgnoreCase(s, "larger")) {
        st.font_size_px = clampFontPx(@divTrunc(@as(i32, parent_px) * 120, 100));
        return;
    }
    const kw_pct: ?i32 = if (std.ascii.eqlIgnoreCase(s, "xx-small"))
        60
    else if (std.ascii.eqlIgnoreCase(s, "x-small"))
        75
    else if (std.ascii.eqlIgnoreCase(s, "small"))
        89
    else if (std.ascii.eqlIgnoreCase(s, "medium"))
        100
    else if (std.ascii.eqlIgnoreCase(s, "large"))
        120
    else if (std.ascii.eqlIgnoreCase(s, "x-large"))
        150
    else if (std.ascii.eqlIgnoreCase(s, "xx-large"))
        200
    else
        null;

    if (kw_pct) |pct| {
        st.font_size_px = clampFontPx(@divTrunc(@as(i32, root_px) * pct + 50, 100));
        return;
    }
    const len = css.parseLength(s);
    if (len.unit != .none and len.unit != .auto) {
        const px = len.resolve(@intCast(parent_px), @intCast(root_px), @intCast(parent_px));
        if (px > 0) st.font_size_px = clampFontPx(px);
    }
}

fn applyDeclaration(st: *ComputedStyle, decl: css.Declaration, parent: *const ComputedStyle, root_px: u16) void {
    const name = decl.name;
    const val = decl.value;

    if (std.ascii.eqlIgnoreCase(name, "display")) {
        if (std.ascii.eqlIgnoreCase(val, "none")) {
            st.display = .none;
        } else if (std.ascii.eqlIgnoreCase(val, "block")) {
            st.display = .block;
        } else if (std.ascii.eqlIgnoreCase(val, "inline")) {
            st.display = .inline_flow;
        } else if (std.ascii.eqlIgnoreCase(val, "inline-block")) {
            st.display = .inline_block;
        } else if (std.ascii.eqlIgnoreCase(val, "list-item")) {
            st.display = .list_item;
        } else if (std.ascii.eqlIgnoreCase(val, "table")) {
            st.display = .table;
        } else if (std.ascii.eqlIgnoreCase(val, "table-row")) {
            st.display = .table_row;
        } else if (std.ascii.eqlIgnoreCase(val, "table-cell")) {
            st.display = .table_cell;
        } else if (std.ascii.eqlIgnoreCase(val, "table-row-group")) {
            st.display = .table_row_group;
        } else if (std.ascii.eqlIgnoreCase(val, "table-header-group")) {
            st.display = .table_header_group;
        } else if (std.ascii.eqlIgnoreCase(val, "table-footer-group")) {
            st.display = .table_footer_group;
        } else if (std.ascii.eqlIgnoreCase(val, "table-caption")) {
            st.display = .table_caption;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "color")) {
        if (std.ascii.eqlIgnoreCase(val, "inherit")) {
            st.color = parent.color;
        } else if (css.parseColor(val)) |c| {
            st.color = c;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "background-color") or std.ascii.eqlIgnoreCase(name, "background")) {
        var it = std.mem.tokenizeAny(u8, val, " \t");
        while (it.next()) |tok| {
            if (css.parseColor(tok)) |c| {
                st.background_color = c;
                break;
            }
        }
    } else if (std.ascii.eqlIgnoreCase(name, "font-weight")) {
        if (std.ascii.eqlIgnoreCase(val, "inherit")) {
            st.font_bold = parent.font_bold;
        } else if (std.ascii.eqlIgnoreCase(val, "normal") or std.ascii.eqlIgnoreCase(val, "lighter")) {
            st.font_bold = false;
        } else {
            st.font_bold = css.isBoldWeight(val);
        }
    } else if (std.ascii.eqlIgnoreCase(name, "font-style")) {
        if (std.ascii.eqlIgnoreCase(val, "inherit")) {
            st.font_italic = parent.font_italic;
        } else if (std.ascii.eqlIgnoreCase(val, "italic") or std.ascii.eqlIgnoreCase(val, "oblique")) {
            st.font_italic = true;
        } else if (std.ascii.eqlIgnoreCase(val, "normal")) {
            st.font_italic = false;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "font-family")) {
        st.font_family = css.stripQuotes(val);
        st.font_monospace = css.indexOfIgnoreCase(val, "mono") != null or
            css.indexOfIgnoreCase(val, "courier") != null;
    } else if (std.ascii.eqlIgnoreCase(name, "line-height")) {
        if (std.ascii.eqlIgnoreCase(val, "normal")) {
            st.line_height_pct = 120;
            st.line_height_px = 0;
        } else if (std.ascii.eqlIgnoreCase(val, "inherit")) {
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
    } else if (std.ascii.eqlIgnoreCase(name, "text-align")) {
        if (std.ascii.eqlIgnoreCase(val, "inherit")) {
            st.text_align = parent.text_align;
        } else if (parseTextAlign(val)) |ta| {
            st.text_align = ta;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "text-indent")) {
        const len = css.parseLength(val);
        if (len.unit == .inherit) {
            st.text_indent = parent.text_indent;
        } else if (len.unit != .none and len.unit != .auto) {
            st.text_indent = len;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "text-decoration") or std.ascii.eqlIgnoreCase(name, "text-decoration-line")) {
        if (css.indexOfIgnoreCase(val, "underline") != null) {
            st.text_decoration = .underline;
        } else if (css.indexOfIgnoreCase(val, "line-through") != null) {
            st.text_decoration = .line_through;
        } else if (std.ascii.eqlIgnoreCase(val, "none")) {
            st.text_decoration = .none;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "white-space")) {
        if (std.ascii.eqlIgnoreCase(val, "normal")) {
            st.white_space = .normal;
        } else if (std.ascii.eqlIgnoreCase(val, "nowrap")) {
            st.white_space = .nowrap;
        } else if (std.ascii.eqlIgnoreCase(val, "pre")) {
            st.white_space = .pre;
        } else if (std.ascii.eqlIgnoreCase(val, "pre-wrap") or std.ascii.eqlIgnoreCase(val, "pre-line")) {
            st.white_space = .pre_wrap;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "direction")) {
        if (std.ascii.eqlIgnoreCase(val, "rtl")) {
            st.direction = .rtl;
            st.direction_explicit = true;
        } else if (std.ascii.eqlIgnoreCase(val, "ltr")) {
            st.direction = .ltr;
            st.direction_explicit = true;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "box-sizing")) {
        if (std.ascii.eqlIgnoreCase(val, "border-box")) {
            st.box_sizing = .border_box;
        } else if (std.ascii.eqlIgnoreCase(val, "content-box")) {
            st.box_sizing = .content_box;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "margin")) {
        const e = css.parseBoxShorthand(val);
        if (e[0].unit != .none) st.margin = .{ .top = e[0], .right = e[1], .bottom = e[2], .left = e[3] };
    } else if (std.ascii.eqlIgnoreCase(name, "margin-top")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.margin.top = l;
    } else if (std.ascii.eqlIgnoreCase(name, "margin-right")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.margin.right = l;
    } else if (std.ascii.eqlIgnoreCase(name, "margin-bottom")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.margin.bottom = l;
    } else if (std.ascii.eqlIgnoreCase(name, "margin-left")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.margin.left = l;
    } else if (std.ascii.eqlIgnoreCase(name, "padding")) {
        const e = css.parseBoxShorthand(val);
        if (e[0].unit != .none) st.padding = .{ .top = e[0], .right = e[1], .bottom = e[2], .left = e[3] };
    } else if (std.ascii.eqlIgnoreCase(name, "padding-top")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.padding.top = l;
    } else if (std.ascii.eqlIgnoreCase(name, "padding-right")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.padding.right = l;
    } else if (std.ascii.eqlIgnoreCase(name, "padding-bottom")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.padding.bottom = l;
    } else if (std.ascii.eqlIgnoreCase(name, "padding-left")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.padding.left = l;
    } else if (std.ascii.eqlIgnoreCase(name, "border")) {
        applyBorderShorthand(st, val, .all);
    } else if (std.ascii.eqlIgnoreCase(name, "border-top")) {
        applyBorderShorthand(st, val, .top);
    } else if (std.ascii.eqlIgnoreCase(name, "border-right")) {
        applyBorderShorthand(st, val, .right);
    } else if (std.ascii.eqlIgnoreCase(name, "border-bottom")) {
        applyBorderShorthand(st, val, .bottom);
    } else if (std.ascii.eqlIgnoreCase(name, "border-left")) {
        applyBorderShorthand(st, val, .left);
    } else if (std.ascii.eqlIgnoreCase(name, "border-width")) {
        const e = css.parseBoxShorthand(val);
        if (e[0].unit != .none) st.border_width = .{ .top = e[0], .right = e[1], .bottom = e[2], .left = e[3] };
    } else if (std.ascii.eqlIgnoreCase(name, "border-style")) {
        if (parseBorderStyle(val)) |bs| st.border_style = bs;
    } else if (std.ascii.eqlIgnoreCase(name, "border-color")) {
        if (css.parseColor(val)) |c| {
            st.border_color = c;
            st.border_color_explicit = true;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "width")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.width = l;
    } else if (std.ascii.eqlIgnoreCase(name, "height")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.height = l;
    } else if (std.ascii.eqlIgnoreCase(name, "min-width")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.min_width = l;
    } else if (std.ascii.eqlIgnoreCase(name, "max-width")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.max_width = l;
    } else if (std.ascii.eqlIgnoreCase(name, "min-height")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.min_height = l;
    } else if (std.ascii.eqlIgnoreCase(name, "max-height")) {
        const l = css.parseLength(val);
        if (l.unit != .none) st.max_height = l;
    } else if (std.ascii.eqlIgnoreCase(name, "list-style-type") or std.ascii.eqlIgnoreCase(name, "list-style")) {
        if (css.indexOfIgnoreCase(val, "none") != null) {
            st.list_style_type = .none;
        } else if (css.indexOfIgnoreCase(val, "decimal") != null) {
            st.list_style_type = .decimal;
        } else if (css.indexOfIgnoreCase(val, "circle") != null) {
            st.list_style_type = .circle;
        } else if (css.indexOfIgnoreCase(val, "square") != null) {
            st.list_style_type = .square;
        } else if (css.indexOfIgnoreCase(val, "disc") != null) {
            st.list_style_type = .disc;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "vertical-align")) {
        if (std.ascii.eqlIgnoreCase(val, "top")) {
            st.vertical_align = .top;
        } else if (std.ascii.eqlIgnoreCase(val, "middle")) {
            st.vertical_align = .middle;
        } else if (std.ascii.eqlIgnoreCase(val, "bottom")) {
            st.vertical_align = .bottom;
        } else if (std.ascii.eqlIgnoreCase(val, "baseline")) {
            st.vertical_align = .baseline;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "border-collapse")) {
        if (std.ascii.eqlIgnoreCase(val, "collapse")) {
            st.border_collapse = .collapse;
        } else if (std.ascii.eqlIgnoreCase(val, "separate")) {
            st.border_collapse = .separate;
        }
    } else if (std.ascii.eqlIgnoreCase(name, "border-spacing")) {
        const l = css.parseLength(val);
        if (l.unit != .none and l.unit != .auto) {
            const px = l.resolve(@intCast(st.font_size_px), @intCast(root_px), 0);
            st.border_spacing_px = @intCast(std.math.clamp(px, 0, 64));
        }
    } else if (std.ascii.eqlIgnoreCase(name, "page-break-before") or std.ascii.eqlIgnoreCase(name, "break-before")) {
        st.break_before = parseBreakValue(val);
    } else if (std.ascii.eqlIgnoreCase(name, "page-break-after") or std.ascii.eqlIgnoreCase(name, "break-after")) {
        st.break_after = parseBreakValue(val);
    } else if (std.ascii.eqlIgnoreCase(name, "page-break-inside") or std.ascii.eqlIgnoreCase(name, "break-inside")) {
        st.break_inside = parseBreakValue(val);
    } else if (std.ascii.eqlIgnoreCase(name, "orphans")) {
        if (std.fmt.parseInt(u8, val, 10)) |n| st.orphans = @max(1, n) else |_| {}
    } else if (std.ascii.eqlIgnoreCase(name, "widows")) {
        if (std.fmt.parseInt(u8, val, 10)) |n| st.widows = @max(1, n) else |_| {}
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
    if (std.ascii.eqlIgnoreCase(val, "none") or std.ascii.eqlIgnoreCase(val, "hidden")) return .none;
    if (std.ascii.eqlIgnoreCase(val, "solid") or std.ascii.eqlIgnoreCase(val, "double") or
        std.ascii.eqlIgnoreCase(val, "groove") or std.ascii.eqlIgnoreCase(val, "ridge") or
        std.ascii.eqlIgnoreCase(val, "inset") or std.ascii.eqlIgnoreCase(val, "outset")) return .solid;
    if (std.ascii.eqlIgnoreCase(val, "dashed")) return .dashed;
    if (std.ascii.eqlIgnoreCase(val, "dotted")) return .dotted;
    return null;
}

fn parseTextAlign(val: []const u8) ?TextAlign {
    if (std.ascii.eqlIgnoreCase(val, "left")) return .left;
    if (std.ascii.eqlIgnoreCase(val, "right")) return .right;
    if (std.ascii.eqlIgnoreCase(val, "center")) return .center;
    if (std.ascii.eqlIgnoreCase(val, "justify")) return .justify;
    if (std.ascii.eqlIgnoreCase(val, "start")) return .start;
    if (std.ascii.eqlIgnoreCase(val, "end")) return .end;
    return null;
}

fn parseBreakValue(val: []const u8) BreakValue {
    if (std.ascii.eqlIgnoreCase(val, "always") or std.ascii.eqlIgnoreCase(val, "page") or
        std.ascii.eqlIgnoreCase(val, "left") or std.ascii.eqlIgnoreCase(val, "right")) return .always;
    if (std.ascii.eqlIgnoreCase(val, "avoid") or std.ascii.eqlIgnoreCase(val, "avoid-page")) return .avoid;
    return .auto;
}

fn parseAttrDimension(raw: []const u8) css.Length {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return .unset;
    if (std.fmt.parseInt(i32, s, 10)) |n| {
        return css.Length.px(n);
    } else |_| {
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
