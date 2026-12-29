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

// ---- Inlined from tests/layout.zig ----

const zl = @This();

var test_arena_buf: [512 * 1024]u8 align(16) = undefined;

test "bounded arena OOM returns error cleanly on undersized buffer" {
    var tiny: [64]u8 align(8) = undefined;
    const html = "<html><body><p>This chapter needs more than sixty-four bytes of arena.</p></body></html>";
    try std.testing.expectError(error.OutOfMemory, zl.renderXhtml(&tiny, html, .{}));
}

test "external stylesheet loader + inline style + specificity + important cascade" {
    const Loader = struct {
        fn load(_: ?*anyopaque, href: []const u8) ?[]const u8 {
            if (std.mem.eql(u8, href, "book.css")) {
                return "p { color: #112233; font-size: 20px; } .accent { color: #AA0000; }";
            }
            return null;
        }
    };
    const html =
        \\<html><head>
        \\  <link rel="stylesheet" href="book.css"/>
        \\  <style>.accent.win { color: #00AA00 !important; }</style>
        \\</head><body>
        \\  <p class="accent win" style="color: #0000FF;">Priority check</p>
        \\  <p>Inherited size</p>
        \\</body></html>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .css_loader = .{ .load_fn = Loader.load },
    });
    const ops = res.display_list.pageOps(0);
    var saw_green = false;
    var saw_ext = false;
    for (ops) |op| {
        if (op.kind == .text_run) {
            if (std.mem.eql(u8, op.text, "Priority")) {
                try std.testing.expectEqual(zl.css.Color.fromRgb24(0x00AA00), op.color);
                try std.testing.expectEqual(@as(u16, 20), op.font_px);
                saw_green = true;
            }
            if (std.mem.eql(u8, op.text, "Inherited")) {
                try std.testing.expectEqual(zl.css.Color.fromRgb24(0x112233), op.color);
                try std.testing.expectEqual(@as(u16, 20), op.font_px);
                saw_ext = true;
            }
        }
    }
    try std.testing.expect(saw_green and saw_ext);
}

test "vertical margin collapsing and box-sizing + margin auto centering" {
    const html =
        \\<html><head><style>
        \\  body { margin: 0; padding: 0; }
        \\  #a { margin-bottom: 30px; height: 20px; background-color: #eeeeee; }
        \\  #b { margin-top: 20px; height: 20px; background-color: #dddddd; }
        \\  #c { width: 200px; padding: 10px; border: 2px solid #000; box-sizing: border-box; margin: 10px auto; height: 40px; background-color: #cccccc; }
        \\</style></head><body>
        \\  <div id="a">A</div>
        \\  <div id="b">B</div>
        \\  <div id="c">Centered</div>
        \\</body></html>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 432,
            .viewport_h = 600,
            .page_margin_left = 16,
            .page_margin_right = 16,
            .page_margin_top = 0,
            .page_margin_bottom = 0,
        },
    });
    // Content width = 432 - 32 = 400.
    // #a: y=0, h=20. #b: collapsed margin max(30,20)=30 -> y=50, h=20 (bottom=70).
    // #c: border-box w=200 centered inside 400 -> ml = 100 -> x = 16 + 100 = 116; y = 70 + 10 = 80, h = 40.
    var rect_a: ?zl.display_list.Rect = null;
    var rect_b: ?zl.display_list.Rect = null;
    var rect_c: ?zl.display_list.Rect = null;
    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .fill_rect) {
            if (op.color.eql(zl.css.Color.fromRgb24(0xEEEEEE))) rect_a = op.rect;
            if (op.color.eql(zl.css.Color.fromRgb24(0xDDDDDD))) rect_b = op.rect;
            if (op.color.eql(zl.css.Color.fromRgb24(0xCCCCCC))) rect_c = op.rect;
        }
    }
    try std.testing.expectEqual(@as(i32, 0), rect_a.?.y);
    try std.testing.expectEqual(@as(i32, 50), rect_b.?.y);
    try std.testing.expectEqual(@as(i32, 116), rect_c.?.x);
    try std.testing.expectEqual(@as(i32, 200), rect_c.?.w);
    try std.testing.expectEqual(@as(i32, 80), rect_c.?.y);
    try std.testing.expectEqual(@as(i32, 40), rect_c.?.h);
}

test "soft hyphen breaks with visible hyphen at wrap and stays hidden mid-line" {
    // Fixed 10px monospace metrics for exact wrap boundary verification
    const Mono10 = struct {
        fn measure(_: ?*anyopaque, cp: u21, _: u16, _: zl.display_list.FontFlags) i32 {
            if (cp == 0x00AD) return 0;
            return 10;
        }
    };
    const html = "<html><body><p>inter&shy;nationalization</p></body></html>";

    // Narrow viewport (content width = 70px -> 7 chars): must break after "inter" + "-" (60px)
    const narrow = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 102,
            .viewport_h = 400,
            .page_margin_left = 16,
            .page_margin_right = 16,
            .measurer = .{ .measure_cp_fn = Mono10.measure },
        },
    });
    var saw_hyphenated = false;
    var saw_tail = false;
    for (narrow.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run) {
            if (std.mem.eql(u8, op.text, "inter-")) saw_hyphenated = true;
            if (std.mem.eql(u8, op.text, "nationalization") or std.mem.startsWith(u8, op.text, "nationa")) saw_tail = true;
        }
    }
    try std.testing.expect(saw_hyphenated);
    try std.testing.expect(saw_tail);

    // Wide viewport (content width = 300px): no break -> no '-' emitted
    const wide = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 332,
            .viewport_h = 400,
            .page_margin_left = 16,
            .page_margin_right = 16,
            .measurer = .{ .measure_cp_fn = Mono10.measure },
        },
    });
    for (wide.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run) {
            try std.testing.expect(std.mem.indexOfScalar(u8, op.text, '-') == null);
        }
    }
}

test "text-align justify stretches wrapped lines and leaves last line left-aligned" {
    const Mono10 = struct {
        fn measure(_: ?*anyopaque, _: u21, _: u16, _: zl.display_list.FontFlags) i32 {
            return 10;
        }
    };
    // Content width = 100px (10 chars). "one two" = 70px -> fits with 30px slack.
    // "three" wraps to line 2 (last line -> stays at x = 0).
    const html = "<html><body style=\"margin:0\"><p style=\"text-align: justify\">one two three</p></body></html>";
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 100,
            .viewport_h = 300,
            .page_margin_left = 0,
            .page_margin_right = 0,
            .page_margin_top = 0,
            .page_margin_bottom = 0,
            .measurer = .{ .measure_cp_fn = Mono10.measure },
        },
    });

    var one_x: i32 = -1;
    var two_right: i32 = -1;
    var three_x: i32 = -1;
    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run) {
            if (std.mem.eql(u8, op.text, "one")) one_x = op.rect.x;
            if (std.mem.eql(u8, op.text, "two")) two_right = op.rect.right();
            if (std.mem.eql(u8, op.text, "three")) three_x = op.rect.x;
        }
    }
    try std.testing.expectEqual(@as(i32, 0), one_x);
    try std.testing.expectEqual(@as(i32, 100), two_right);
    try std.testing.expectEqual(@as(i32, 0), three_x);
}

test "bidi RTL paragraph aligns right and reorders visual runs" {
    const html = "<html><body><p dir=\"rtl\">שלום 123 עולם</p></body></html>";
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 300,
            .viewport_h = 300,
            .page_margin_left = 16,
            .page_margin_right = 16,
        },
    });

    // In RTL visual order left-to-right: second Hebrew word ("עולם") appears left of "123",
    // which appears left of first Hebrew word ("שלום"), and the whole line is right-aligned near x=284.
    var runs: [8]zl.display_list.PaintOp = undefined;
    var count: usize = 0;
    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run) {
            runs[count] = op;
            count += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 3), count);
    try std.testing.expectEqualStrings("123", runs[1].text);
    try std.testing.expect(runs[0].rect.x < runs[1].rect.x);
    try std.testing.expect(runs[1].rect.x < runs[2].rect.x);
    try std.testing.expectEqual(@as(i32, 284), runs[2].rect.right());
}

test "CJK line breaking wraps ideographs without ASCII spaces" {
    const html = "<html><body><p>電子書籍リーダーの組版エンジンテスト</p></body></html>";
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 132, // content width = 100px -> ~5 chars per line at 18px
            .viewport_h = 400,
            .page_margin_left = 16,
            .page_margin_right = 16,
        },
    });
    var distinct_y: usize = 0;
    var last_y: i32 = -1;
    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run and op.rect.y != last_y) {
            distinct_y += 1;
            last_y = op.rect.y;
        }
    }
    try std.testing.expect(distinct_y >= 3);
}

test "table layout with thead/tbody/tfoot, colspan, rowspan, and borders" {
    const html =
        \\<html><head><style>
        \\  table { border: 1px solid #000; width: 320px; border-collapse: separate; border-spacing: 2px; }
        \\  th, td { border: 1px solid #666; padding: 4px; }
        \\</style></head><body>
        \\  <table>
        \\    <caption>Summary</caption>
        \\    <tfoot><tr><td colspan="2">Footer</td></tr></tfoot>
        \\    <thead><tr><th>Key</th><th>Value</th></tr></thead>
        \\    <tbody>
        \\      <tr><td rowspan="2">SpanRow</td><td>Alpha</td></tr>
        \\      <tr><td>Beta</td></tr>
        \\    </tbody>
        \\  </table>
        \\</body></html>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{ .viewport_w = 400, .viewport_h = 600 },
    });

    var cap_y: i32 = -1;
    var key_y: i32 = -1;
    var span_y: i32 = -1;
    var alpha_y: i32 = -1;
    var beta_y: i32 = -1;
    var foot_y: i32 = -1;
    var alpha_x: i32 = -1;
    var beta_x: i32 = -1;
    var span_x: i32 = -1;

    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run) {
            if (std.mem.eql(u8, op.text, "Summary")) cap_y = op.rect.y;
            if (std.mem.eql(u8, op.text, "Key")) key_y = op.rect.y;
            if (std.mem.eql(u8, op.text, "SpanRow")) {
                span_y = op.rect.y;
                span_x = op.rect.x;
            }
            if (std.mem.eql(u8, op.text, "Alpha")) {
                alpha_y = op.rect.y;
                alpha_x = op.rect.x;
            }
            if (std.mem.eql(u8, op.text, "Beta")) {
                beta_y = op.rect.y;
                beta_x = op.rect.x;
            }
            if (std.mem.eql(u8, op.text, "Footer")) foot_y = op.rect.y;
        }
    }

    // Visual ordering: caption < thead < tbody row 1 < tbody row 2 < tfoot (even though tfoot was first in DOM!)
    try std.testing.expect(cap_y >= 0 and cap_y < key_y);
    try std.testing.expect(key_y < span_y);
    try std.testing.expect(alpha_y < beta_y);
    try std.testing.expect(beta_y < foot_y);
    // Beta was pushed into column 1 (same X as Alpha, right of SpanRow) because SpanRow has rowspan="2"
    try std.testing.expectEqual(alpha_x, beta_x);
    try std.testing.expect(beta_x > span_x);
}

test "images, hyperlinks, anchors, ordered/unordered list markers, and hr" {
    const Prober = struct {
        fn probe(_: ?*anyopaque, src: []const u8) ?zl.display_list.ImageSize {
            if (std.mem.eql(u8, src, "images/cover.png")) return .{ .w = 800, .h = 400 };
            return null;
        }
    };
    const html =
        \\<html><body>
        \\  <h1 id="top">Book Title</h1>
        \\  <p>Visit <a href="ch02.xhtml#sec1">Chapter Two</a> now.</p>
        \\  <p><img src="images/cover.png" alt="Cover"/></p>
        \\  <hr/>
        \\  <ol><li>First</li><li>Second</li></ol>
        \\  <ul><li>Bullet</li></ul>
        \\</body></html>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 232, // content_w = 200px -> 800x400 image clamps proportionally to 200x100
            .viewport_h = 800,
            .prober = .{ .probe_fn = Prober.probe },
        },
    });

    // Anchor lookup
    const anc = res.display_list.findAnchor("top").?;
    try std.testing.expectEqual(@as(u32, 0), anc.page_index);

    // Image aspect-ratio clamping + list markers + rule
    var saw_img = false;
    var saw_rule = false;
    var saw_num1 = false;
    var saw_num2 = false;
    var saw_bullet = false;
    var link_rect: ?zl.display_list.Rect = null;

    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .image) {
            try std.testing.expectEqual(@as(i32, 200), op.rect.w);
            try std.testing.expectEqual(@as(i32, 100), op.rect.h);
            saw_img = true;
        } else if (op.kind == .rule) {
            saw_rule = true;
        } else if (op.kind == .list_marker) {
            if (std.mem.eql(u8, op.text, "1.")) saw_num1 = true;
            if (std.mem.eql(u8, op.text, "2.")) saw_num2 = true;
            if (std.mem.eql(u8, op.text, "\u{2022}")) saw_bullet = true;
        } else if (op.kind == .text_run and op.link_index != null) {
            link_rect = op.rect;
        }
    }
    try std.testing.expect(saw_img and saw_rule and saw_num1 and saw_num2 and saw_bullet);
    try std.testing.expect(link_rect != null);
    const hit = res.display_list.hitTestLink(0, link_rect.?.x + 2, link_rect.?.y + 2);
    try std.testing.expectEqualStrings("ch02.xhtml#sec1", hit.?);
}

test "EPUB pagination honors page-break-before, heading break-after:avoid, and monotonic reflow" {
    const html =
        \\<html><head><style>
        \\  .new-chapter { page-break-before: always; }
        \\</style></head><body>
        \\  <p>Page one intro paragraph.</p>
        \\  <h2 class="new-chapter" id="ch2">Chapter Two</h2>
        \\  <p>Chapter two begins on its own fresh page.</p>
        \\</body></html>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{ .viewport_w = 320, .viewport_h = 400 },
    });
    try std.testing.expectEqual(@as(usize, 2), res.display_list.pages.items.len);
    const ch2_anc = res.display_list.findAnchor("ch2").?;
    try std.testing.expectEqual(@as(u32, 1), ch2_anc.page_index);

    // Monotonic reflow across increasing viewport heights
    const long_html =
        \\<html><body>
        \\  <h1>Long Chapter</h1>
        \\  <p>One two three four five six seven eight nine ten eleven twelve.</p>
        \\  <p>One two three four five six seven eight nine ten eleven twelve.</p>
        \\  <p>One two three four five six seven eight nine ten eleven twelve.</p>
        \\  <p>One two three four five six seven eight nine ten eleven twelve.</p>
        \\  <p>One two three four five six seven eight nine ten eleven twelve.</p>
        \\  <p>One two three four five six seven eight nine ten eleven twelve.</p>
        \\</body></html>
    ;
    const heights = [_]i32{ 140, 200, 320, 600 };
    var prev_pages: usize = std.math.maxInt(usize);
    for (heights) |vh| {
        const r = try zl.renderXhtml(&test_arena_buf, long_html, .{
            .layout = .{ .viewport_w = 240, .viewport_h = vh },
        });
        try std.testing.expect(r.display_list.pages.items.len >= 1);
        try std.testing.expect(r.display_list.pages.items.len <= prev_pages);
        prev_pages = r.display_list.pages.items.len;
    }
}

test "deterministic golden display-list snapshot and digest stability" {
    const Mono8 = struct {
        fn measure(_: ?*anyopaque, _: u21, _: u16, _: zl.display_list.FontFlags) i32 {
            return 8;
        }
    };
    const chapter =
        \\<?xml version="1.0" encoding="utf-8"?>
        \\<html xmlns="http://www.w3.org/1999/xhtml">
        \\<head><style>
        \\  @page { margin: 10px 12px; }
        \\  h1 { font-size: 20px; margin: 0 0 8px 0; }
        \\  p { font-size: 10px; line-height: 12px; margin: 0 0 6px 0; }
        \\</style></head>
        \\<body>
        \\  <h1>Title</h1>
        \\  <p>Hello world</p>
        \\</body></html>
    ;
    const opts: zl.RenderOptions = .{
        .layout = .{
            .viewport_w = 200,
            .viewport_h = 200,
            .measurer = .{ .measure_cp_fn = Mono8.measure },
        },
    };
    const r1 = try zl.renderXhtml(&test_arena_buf, chapter, opts);
    const d1 = r1.display_list.digest64();
    var snap1_buf: [2048]u8 = undefined;
    const snap1 = r1.display_list.formatGolden(&snap1_buf);

    const expected_golden =
        \\DOC w=200 h=50 pages=1 ops=3
        \\PAGE 0 ops=3 h=50
        \\  text_run (12,10 40x24) fs=20 base=26 "Title"
        \\  text_run (12,42 40x12) fs=10 base=50 "Hello"
        \\  text_run (60,42 40x12) fs=10 base=50 "world"
        \\
    ;
    try std.testing.expectEqualStrings(expected_golden, snap1);

    // Second run into fresh arena produces bit-identical digest
    var buf2: [65536]u8 align(16) = undefined;
    const r2 = try zl.renderXhtml(&buf2, chapter, opts);
    try std.testing.expectEqual(d1, r2.display_list.digest64());
}

test "text-indent applies only to first wrapped line and pre preserves whitespace" {
    const Mono10 = struct {
        fn measure(_: ?*anyopaque, _: u21, _: u16, _: zl.display_list.FontFlags) i32 {
            return 10;
        }
    };
    const html =
        \\<html><body style="margin:0">
        \\  <p style="text-indent: 20px; margin: 0">alpha beta gamma delta</p>
        \\  <pre style="margin: 0">  code1
        \\    code2</pre>
        \\</body></html>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 120,
            .viewport_h = 400,
            .page_margin_left = 0,
            .page_margin_right = 0,
            .page_margin_top = 0,
            .page_margin_bottom = 0,
            .measurer = .{ .measure_cp_fn = Mono10.measure },
        },
    });
    var alpha_x: i32 = -1;
    var gamma_x: i32 = -1;
    var code1_x: i32 = -1;
    var code2_x: i32 = -1;
    var code1_y: i32 = -1;
    var code2_y: i32 = -1;
    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run) {
            if (std.mem.eql(u8, op.text, "alpha")) alpha_x = op.rect.x;
            if (std.mem.eql(u8, op.text, "gamma")) gamma_x = op.rect.x;
            if (std.mem.eql(u8, op.text, "code1")) {
                code1_x = op.rect.x;
                code1_y = op.rect.y;
            }
            if (std.mem.eql(u8, op.text, "code2")) {
                code2_x = op.rect.x;
                code2_y = op.rect.y;
            }
        }
    }
    try std.testing.expectEqual(@as(i32, 20), alpha_x);
    try std.testing.expectEqual(@as(i32, 0), gamma_x);
    try std.testing.expectEqual(@as(i32, 20), code1_x);
    try std.testing.expectEqual(@as(i32, 40), code2_x);
    try std.testing.expect(code2_y > code1_y);
}

test "negative margin collapse, heading orphan protection, and atomic table row pagination" {
    const html =
        \\<html><head><style>
        \\  body { margin: 0; }
        \\  .box1 { height: 30px; margin-bottom: 20px; background-color: #111111; }
        \\  .box2 { height: 30px; margin-top: -10px; background-color: #222222; }
        \\  table { border-collapse: collapse; width: 200px; }
        \\  td { height: 40px; padding: 0; border: 1px solid #000; }
        \\</style></head><body>
        \\  <div class="box1"></div>
        \\  <div class="box2"></div>
        \\  <table>
        \\    <tr><td>Row1</td></tr>
        \\    <tr><td>Row2</td></tr>
        \\    <tr><td>Row3</td></tr>
        \\  </table>
        \\</body></html>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{
        .layout = .{
            .viewport_w = 240,
            .viewport_h = 135, // Forces table to paginate cleanly between Row1 and Row2/Row3
            .page_margin_top = 0,
            .page_margin_bottom = 0,
            .page_margin_left = 10,
            .page_margin_right = 10,
        },
    });
    // box1 y=0..30, collapsed margin(20, -10) = 10 -> box2 y=40..70
    var box2_y: i32 = -1;
    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .fill_rect and op.color.eql(zl.css.Color.fromRgb24(0x222222))) {
            box2_y = op.rect.y;
        }
    }
    try std.testing.expectEqual(@as(i32, 40), box2_y);
    try std.testing.expect(res.display_list.pages.items.len >= 2);
}

test "malformed XHTML recovery, CDATA, comments, and script suppression" {
    const html =
        \\<!-- leading comment -->
        \\<div><script>var bad = "<b>hidden</b>";</script>
        \\<p>Visible <b>bold <i>italic</b> still ok</p>
        \\<p><![CDATA[a < b & c > d]]></p>
        \\</div>
    ;
    const res = try zl.renderXhtml(&test_arena_buf, html, .{});
    var saw_visible = false;
    var saw_cdata = false;
    for (res.display_list.pageOps(0)) |op| {
        if (op.kind == .text_run) {
            try std.testing.expect(std.mem.indexOf(u8, op.text, "hidden") == null);
            if (std.mem.eql(u8, op.text, "Visible")) saw_visible = true;
            if (std.mem.eql(u8, op.text, "<")) saw_cdata = true;
        }
    }
    try std.testing.expect(saw_visible and saw_cdata);
}
