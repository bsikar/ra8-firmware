//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root module for `fw_layout`: standalone freestanding Zig 0.17.0 EPUB
//! XHTML/CSS cascade, box model, table, and inline layout engine (RA8FW-1623).

const std = @import("std");

pub const arena = @import("arena.zig");
pub const xhtml = @import("xhtml.zig");
pub const css = @import("css.zig");
pub const selector = @import("selector.zig");
pub const style = @import("style.zig");
pub const bidi = @import("bidi.zig");
pub const display_list = @import("display_list.zig");
pub const inline_layout = @import("inline.zig");
pub const table = @import("table.zig");
pub const layout = @import("layout.zig");

pub const FixedArena = arena.FixedArena;
pub const Document = xhtml.Document;
pub const Stylesheet = css.Stylesheet;
pub const ComputedStyle = style.ComputedStyle;
pub const DisplayList = display_list.DisplayList;
pub const LayoutConfig = layout.LayoutConfig;

/// External stylesheet loader callback for `<link rel="stylesheet" href="...">`.
pub const StylesheetLoader = struct {
    ctx: ?*anyopaque = null,
    load_fn: ?*const fn (ctx: ?*anyopaque, href: []const u8) ?[]const u8 = null,

    pub fn load(self: StylesheetLoader, href: []const u8) ?[]const u8 {
        if (self.load_fn) |f| return f(self.ctx, href);
        return null;
    }
};

pub const RenderOptions = struct {
    layout: LayoutConfig = .{},
    extra_css: []const u8 = "",
    css_loader: StylesheetLoader = .{},
};

pub const RenderResult = struct {
    document: Document,
    stylesheet: Stylesheet,
    display_list: DisplayList,
    arena_used_bytes: usize,
    arena_high_water_bytes: usize,
};

/// One-shot freestanding EPUB XHTML + CSS parse, cascade, layout, and pagination
/// entirely inside caller-owned `arena_buf` (zero heap allocation).
pub fn renderXhtml(
    arena_buf: []u8,
    xhtml_source: []const u8,
    options: RenderOptions,
) arena.Error!RenderResult {
    var a = FixedArena.init(arena_buf);
    const doc = try xhtml.parse(&a, xhtml_source);

    var sheet: Stylesheet = .{};
    if (options.extra_css.len > 0) {
        try sheet.parseAppend(&a, options.extra_css);
    }
    for (doc.stylesheet_hrefs) |href| {
        if (options.css_loader.load(href)) |ext_css| {
            try sheet.parseAppend(&a, ext_css);
        }
    }
    for (doc.style_blocks) |blk| {
        try sheet.parseAppend(&a, blk);
    }

    const dl = try layout.layoutDocument(&a, &doc, &sheet, options.layout);
    return .{
        .document = doc,
        .stylesheet = sheet,
        .display_list = dl,
        .arena_used_bytes = a.used(),
        .arena_high_water_bytes = a.highWater(),
    };
}

test {
    _ = arena;
    _ = xhtml;
    _ = css;
    _ = selector;
    _ = style;
    _ = @import("style_tables.zig");
    _ = bidi;
    _ = display_list;
    _ = inline_layout;
    _ = table;
    _ = layout;
}
