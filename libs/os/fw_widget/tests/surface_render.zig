//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The widget tree rendered through fw_gfx's host argb8888 surface (RA8FW-950):
//! a colour label and buttons, a blended overlay, a line and a clip, checked against a golden.

const std = @import("std");
const abi = @import("abi");
const surface_paint = @import("surface_paint");
const gfx = @import("fw_gfx");
const host = @import("host");
const debug = @import("debug");
const fw_deflate = @import("fw_deflate");

const golden = @embedFile("golden/surface_widgets.ppm.gz");
const golden_path = "tests/golden/surface_widgets.ppm.gz";
const field_empty_expected = @embedFile("golden/text_field_empty.ppm.gz");
const field_mid_expected = @embedFile("golden/text_field_mid.ppm.gz");
const field_full_expected = @embedFile("golden/text_field_full.ppm.gz");

fn expectGoldenPpm(allocator: std.mem.Allocator, sub_path: ?[]const u8, compressed: []const u8, rendered: []const u8) !void {
    if (sub_path) |path| {
        if (std.testing.environ.getAlloc(allocator, "RA8_WIDGET_UPDATE_GOLDENS")) |update| {
            defer allocator.free(update);
            const deflater = try allocator.create(fw_deflate.Deflater);
            defer allocator.destroy(deflater);
            deflater.* = .{};
            const out_cap = fw_deflate.maxCompressedSize(rendered.len) + 32;
            const out_buf = try allocator.alloc(u8, out_cap);
            defer allocator.free(out_buf);
            const n = try fw_deflate.gzipCompressWith(deflater, rendered, out_buf, .{ .level = .best });
            try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = path, .data = out_buf[0..n] });
            return;
        } else |_| {}
    }
    if (compressed.len < 18) return error.InvalidGoldenGzip;
    const isize_len: usize = std.mem.readInt(u32, compressed[compressed.len - 4 ..][0..4], .little);
    const decoded = try allocator.alloc(u8, isize_len);
    defer allocator.free(decoded);
    const inflater = try allocator.create(fw_deflate.Inflater);
    defer allocator.destroy(inflater);
    inflater.* = .{};
    const res = try fw_deflate.gzipDecompressWith(inflater, compressed, decoded);
    try std.testing.expectEqualSlices(u8, decoded[0..res.written], rendered);
}

fn widget(rect: abi.label.Rect) abi.label.Widget {
    return .{ .vt = null, .ctx = null, .rect = rect, .fixed = 0, .flex = 0, .action_id = 0, .refresh = 0, .visible = false, .dirty = false };
}

fn render(surface: *gfx.Surface) !void {
    const paint = surface_paint.table(abi.types.Paint, surface);
    var title = abi.label.Label{ .paint = &paint, .text = "Desktop colour", .fg = 0xE2E8F0, .bg = 0x0F172A, .pad = 12, .alignment = .left, .face = .serif };
    var title_widget = widget(.{ .x = 16, .y = 16, .w = 448, .h = 64 });
    try std.testing.expectEqual(abi.label.err.ok, abi.label.fw_widget_label_init(&title_widget, &title));
    title_widget.vt.?.render.?(&title_widget);
    var run = abi.button.Button{ .paint = &paint, .text = "Run", .on_press = null, .fg = 0xF8FAFC, .face = 0x0284C7, .face_pressed = 0x0369A1, .border = 0x38BDF8, .presses = 0, .pad = 8, .border_w = 2, .alignment = .center, .pressed = false, .reserved = 0, .text_size = .ui_26 };
    var run_widget = widget(.{ .x = 16, .y = 96, .w = 200, .h = 72 });
    try std.testing.expectEqual(abi.button.err.ok, abi.button.fw_widget_button_init(&run_widget, &run));
    run_widget.vt.?.render.?(&run_widget);
    var stop = run;
    stop.text = "Stop";
    stop.face = 0xDC2626;
    stop.border = 0xF87171;
    var stop_widget = widget(.{ .x = 264, .y = 96, .w = 200, .h = 72 });
    try std.testing.expectEqual(abi.button.err.ok, abi.button.fw_widget_button_init(&stop_widget, &stop));
    stop_widget.vt.?.render.?(&stop_widget);
    // A translucent highlight over the second button, a rule clipped to the
    // left half, and a blit of a two-tone argb strip with a clear pixel.
    paint.fill_rect_alpha.?(paint.user, 240, 88, 232, 88, 0xFACC15, 96);
    paint.push_clip.?(paint.user, 0, 0, 240, 200);
    paint.draw_line.?(paint.user, 16, 184, 464, 184, 0x22C55E);
    paint.pop_clip.?(paint.user);
    const strip = [_]u8{ 0x00, 0x00, 0xFF, 0xFF, 0x00, 0xFF, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 };
    var x: i32 = 400;
    while (x < 460) : (x += 3) paint.blit.?(paint.user, x, 188, 3, 1, &strip, 12, 4);
}

test "a widget tree renders in colour through the host surface into its golden" {
    const allocator = std.testing.allocator;
    var surface = try gfx.Surface.init(allocator, 480, 200, 0x0F172A);
    defer surface.deinit(allocator);
    try render(&surface);
    const rendered = try surface.ppm(allocator);
    defer allocator.free(rendered);
    try expectGoldenPpm(allocator, golden_path, golden, rendered);
}

test "the surface table binds every Paint member and desktop capabilities" {
    var surface = try gfx.Surface.init(std.testing.allocator, 4, 4, 0);
    defer surface.deinit(std.testing.allocator);
    const paint = surface_paint.table(abi.types.Paint, &surface);
    inline for (comptime std.meta.fieldNames(abi.types.Paint)) |name| {
        try std.testing.expect(@field(paint, name) != null);
    }
    const caps = paint.caps.?;
    try std.testing.expectEqual(abi.types.PixelFormat.argb8888, caps.pixel_format);
    try std.testing.expectEqual(@as(u8, 1), caps.color);
    try std.testing.expectEqual(@as(u8, 1), caps.alpha);
    try std.testing.expectEqual(@as(u8, 0), caps.gray4);
    try std.testing.expectEqual(@as(u8, 0), caps.dither);
    try std.testing.expectEqual(@as(u8, 1), caps.line);
    try std.testing.expectEqual(@as(u8, 1), caps.blit);
    try std.testing.expectEqual(@as(u8, 1), caps.clip);
    var w: i32 = 0;
    var h: i32 = 0;
    paint.text_size.?(paint.user, "Run", &w, &h);
    try std.testing.expect(w > 0 and h > 0);
    paint.blit.?(paint.user, 0, 0, 1, 1, &[_]u8{0}, 1, 9);
    try std.testing.expectEqual(@as(u32, 0xFF00_0000), surface.at(0, 0));
}

fn renderPageFill(user: ?*anyopaque, _: u16, body: *const abi.types.Rect) void {
    const paint: *const abi.types.Paint = @ptrCast(@alignCast(user orelse return));
    // Intentionally overshoot the body rect; clip capability must contain it.
    paint.fill_rect.?(paint.user, body.x - 10, body.y - 10, body.w + 20, body.h + 20, 0x38BDF8);
}

test "generic widgets paint through shared Paint ops on host surface" {
    const allocator = std.testing.allocator;
    var surface = try gfx.Surface.init(allocator, 320, 260, 0x112233);
    defer surface.deinit(allocator);
    const paint = surface_paint.table(abi.types.Paint, &surface);

    var sbar = abi.status_bar.StatusBar{
        .paint = &paint,
        .left = "Home",
        .right = "12:00",
        .bg = 0x1E293B,
        .fg = 0xF8FAFC,
        .fg_right = 0x94A3B8,
        .rule = 0x38BDF8,
        .pad = 8,
        .rule_h = 1,
    };
    var sbar_w = widget(.{ .x = 0, .y = 0, .w = 320, .h = 28 });
    try std.testing.expectEqual(abi.types.err.ok, abi.status_bar.fw_widget_status_bar_init(&sbar_w, &sbar));
    sbar_w.vt.?.render.?(&sbar_w);
    try std.testing.expectEqual(@as(u32, 0xFF38_BDF8), surface.at(160, 27));

    var tog = abi.toggle.Toggle{
        .paint = &paint,
        .label = "Sync",
        .fg = 0xF8FAFC,
        .bg = 0x112233,
        .border = 0x64748B,
        .mark = 0x22C55E,
        .box_size = 18,
        .gap = 8,
        .checked = true,
        .reserved = .{ 0, 0, 0 },
    };
    var tog_w = widget(.{ .x = 12, .y = 36, .w = 120, .h = 24 });
    try std.testing.expectEqual(abi.types.err.ok, abi.toggle.fw_widget_toggle_init(&tog_w, &tog));
    tog_w.vt.?.render.?(&tog_w);
    try std.testing.expectEqual(@as(u32, 0xFF22_C55E), surface.at(21, 48));

    const seg_labels = [_][*:0]const u8{ "A", "B" };
    var seg = abi.segmented.Segmented{
        .paint = &paint,
        .labels = &seg_labels,
        .fg = 0x94A3B8,
        .selected_fg = 0xFFFFFF,
        .bg = 0x1E293B,
        .selected_bg = 0x0284C7,
        .border = 0x475569,
        .count = 2,
        .selected = 1,
        .pad = 4,
    };
    var seg_w = widget(.{ .x = 150, .y = 36, .w = 150, .h = 24 });
    try std.testing.expectEqual(abi.types.err.ok, abi.segmented.fw_widget_segmented_init(&seg_w, &seg));
    seg_w.vt.?.render.?(&seg_w);
    try std.testing.expectEqual(@as(u32, 0xFF02_84C7), surface.at(290, 48));

    var pbar = abi.progress_bar.ProgressBar{
        .paint = &paint,
        .track = 0x334155,
        .fill = 0xF59E0B,
        .value = 1,
        .total = 2,
    };
    var pbar_w = widget(.{ .x = 12, .y = 70, .w = 200, .h = 10 });
    try std.testing.expectEqual(abi.types.err.ok, abi.progress_bar.fw_widget_progress_bar_init(&pbar_w, &pbar));
    pbar_w.vt.?.render.?(&pbar_w);
    try std.testing.expectEqual(@as(u32, 0xFFF5_9E0B), surface.at(50, 75));
    try std.testing.expectEqual(@as(u32, 0xFF33_4155), surface.at(180, 75));

    const rows = [_]abi.list.Row{
        .{ .title = "Brightness", .subtitle = "Warm", .trailing_text = "80%", .action_id = 1, .trailing = .value },
    };
    var list = abi.list.List{
        .paint = &paint,
        .rows = &rows,
        .count = 1,
        .on_select = null,
        .bg = 0x0F172A,
        .title_fg = 0xF8FAFC,
        .subtitle_fg = 0x94A3B8,
        .trailing_fg = 0x38BDF8,
        .divider = 0x475569,
        .row_height = 56,
        .pad = 4,
        .selected = 0,
        .has_selection = false,
        .damage = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    };
    var list_w = widget(.{ .x = 12, .y = 90, .w = 296, .h = 56 });
    try std.testing.expectEqual(abi.types.err.ok, abi.list.fw_widget_list_init(&list_w, &list));
    list_w.vt.?.render.?(&list_w);
    try std.testing.expectEqual(@as(u32, 0xFF47_5569), surface.at(13, 145));
    try std.testing.expectEqual(@as(u32, 0xFF47_5569), surface.at(200, 145));

    const nav_items = [_]?[*:0]const u8{"Home"};
    const nav_icons = [_]abi.nav_bar.Icon{.home};
    var nav = abi.nav_bar.NavBar{
        .paint = &paint,
        .items = &nav_items,
        .on_select = null,
        .bg = 0x1E293B,
        .fg_active = 0xF8FAFC,
        .fg_muted = 0x64748B,
        .count = 1,
        .active = 0,
        .selected = 0,
        .icons = &nav_icons,
    };
    var nav_w = widget(.{ .x = 12, .y = 156, .w = 120, .h = 40 });
    try std.testing.expectEqual(abi.types.err.ok, abi.nav_bar.fw_widget_nav_bar_init(&nav_w, &nav));
    nav_w.vt.?.render.?(&nav_w);

    const img_px = [_]u8{ 0x80, 0x80, 0x80, 0x80 };
    var img = abi.image_widget.ImageWidget{
        .paint = &paint,
        .pixels = &img_px,
        .width = 2,
        .height = 2,
        .scale = .fill,
        .placeholder_fill = 0xFF,
        .placeholder_border = 0x20,
        .reserved = 0,
        .placeholder_border_width = 1,
    };
    var img_w = widget(.{ .x = 150, .y = 156, .w = 2, .h = 2 });
    try std.testing.expectEqual(abi.types.err.ok, abi.image_widget.fw_widget_image_init(&img_w, &img));
    img_w.vt.?.render.?(&img_w);
    try std.testing.expectEqual(@as(u32, 0xFF80_8080), surface.at(150, 156));

    var r_ops = abi.reflow_view.Ops{
        .user = @constCast(&paint),
        .render_page = renderPageFill,
        .follow_link = null,
    };
    var view = abi.reflow_view.ReflowView{
        .paint = &paint,
        .ops = &r_ops,
        .bg = 0x1E293B,
        .page = 0,
        .page_count = 1,
        .margin_x = 10,
        .margin_y = 6,
    };
    var view_w = widget(.{ .x = 180, .y = 156, .w = 60, .h = 40 });
    try std.testing.expectEqual(abi.types.err.ok, abi.reflow_view.fw_widget_reflow_view_init(&view_w, &view));
    view_w.vt.?.render.?(&view_w);
    try std.testing.expectEqual(@as(u32, 0xFF1E_293B), surface.at(182, 158));
    try std.testing.expectEqual(@as(u32, 0xFF38_BDF8), surface.at(200, 170));
}

fn countBlit(_: ?*anyopaque, _: i32, _: i32, _: i32, _: i32, _: [*]const u8, _: i32, _: u8) void {
    @panic("image renderer must skip blit when capabilities advertise blit=0");
}

fn noopFill(_: ?*anyopaque, _: i32, _: i32, _: i32, _: i32, _: u32) void {}

test "widgets respect explicit capabilities on fallback backends" {
    const no_blit_caps = abi.types.CanvasCaps{ .pixel_format = .gray8, .blit = 0 };
    const panel_paint = abi.types.Paint{
        .user = null,
        .fill_rect = noopFill,
        .draw_text = null,
        .text_size = null,
        .blit = countBlit,
        .caps = &no_blit_caps,
    };
    const px = [_]u8{ 0x10, 0x20, 0x30, 0x40 };
    var img = abi.image_widget.ImageWidget{
        .paint = &panel_paint,
        .pixels = &px,
        .width = 2,
        .height = 2,
        .scale = .fill,
        .placeholder_fill = 0xFF,
        .placeholder_border = 0x20,
        .reserved = 0,
        .placeholder_border_width = 1,
    };
    var img_w = widget(.{ .x = 0, .y = 0, .w = 2, .h = 2 });
    try std.testing.expectEqual(abi.types.err.ok, abi.image_widget.fw_widget_image_init(&img_w, &img));
    img_w.vt.?.render.?(&img_w);
}

test "host backend composes an image widget and publishes its panel record" {
    const allocator = std.testing.allocator;
    var canvas = try host.Canvas.init(allocator, 1072, 1448, 255);
    defer canvas.deinit(allocator);
    const paint = abi.types.Paint{ .user = &canvas, .fill_rect = host.Canvas.fillRect, .draw_text = null, .text_size = null };
    const pixels = [_]u8{ 20, 40, 60, 80, 100, 120, 140, 160, 180 };
    var descriptor = abi.image_widget.ImageWidget{
        .paint = &paint,
        .pixels = &pixels,
        .width = 3,
        .height = 3,
        .scale = .fit,
        .placeholder_fill = 255,
        .placeholder_border = 80,
        .reserved = 0,
        .placeholder_border_width = 2,
    };
    var image_widget = widget(.{ .x = 0, .y = 0, .w = 0, .h = 0 });
    try std.testing.expectEqual(abi.types.err.ok, abi.image_widget.fw_widget_image_init(&image_widget, &descriptor));
    image_widget.fixed = 640;
    var spacer = widget(.{ .x = 0, .y = 0, .w = 0, .h = 0 });
    spacer.visible = true;
    spacer.fixed = 808;
    var kids = [_]abi.types.Widget{ image_widget, spacer };
    try std.testing.expectEqual(abi.types.err.ok, debug.fw_widget_debug_register(@ptrCast(&kids[0]), "cover", "image", "loaded"));
    defer _ = debug.fw_widget_debug_unregister(@ptrCast(&kids[0]));
    var scratch: [3]abi.core.Box = @splat(.{});
    var panel = abi.panel.Panel{
        .children = &kids,
        .box_scratch = @ptrCast(&scratch),
        .count = 2,
        .box_cap = 3,
        .gap = 0,
        .pad = 0,
        .axis = .col,
        .reserved = 0,
        .paint = &paint,
        .bg = 255,
    };
    var panel_widget = widget(.{ .x = 0, .y = 0, .w = 0, .h = 0 });
    try std.testing.expectEqual(abi.types.err.ok, abi.panel.fw_widget_panel_init(&panel_widget, &panel));
    const frame: abi.types.Rect = .{ .x = 0, .y = 0, .w = 1072, .h = 1448 };
    var damage: abi.types.Rect = undefined;
    var hint: abi.types.Refresh = .none;
    var dirty: u16 = 0;
    kids[0].dirty = true;
    kids[0].refresh = @backingInt(abi.types.Refresh.quality);
    try std.testing.expectEqual(abi.types.err.ok, abi.panel.fw_widget_panel_compose(&panel_widget, &frame, &damage, &hint, &dirty));
    try std.testing.expectEqual(kids[0].rect, damage);
    try std.testing.expectEqual(@as(u16, 1), dirty);
    try std.testing.expectEqual(@as(u16, 3), debug.fw_widget_debug_tree.count);
    try std.testing.expectEqualSlices(u8, "image", std.mem.sliceTo(&debug.fw_widget_debug_tree.records[1].kind, 0));

    const rendered = try canvas.ppm(allocator);
    defer allocator.free(rendered);
    try expectGoldenPpm(allocator, "tests/golden/image_panel.ppm.gz", @embedFile("golden/image_panel.ppm.gz"), rendered);
}

test "host backend renders nav icons into the strip golden" {
    const allocator = std.testing.allocator;
    var canvas = try host.Canvas.init(allocator, 1072, 1448, 255);
    defer canvas.deinit(allocator);
    const paint = abi.types.Paint{ .user = &canvas, .fill_rect = host.Canvas.fillRect, .draw_text = host.Canvas.drawText, .text_size = host.Canvas.textSize };
    const labels = [_]?[*:0]const u8{ "Home", "Library", "Music", "Settings", "Search" };
    const icons = [_]abi.nav_bar.Icon{ .home, .library, .music, .settings, .search };
    var nav = abi.nav_bar.NavBar{
        .paint = &paint,
        .items = &labels,
        .on_select = null,
        .bg = 0xffffff,
        .fg_active = 0x202020,
        .fg_muted = 0x888888,
        .count = labels.len,
        .active = 1,
        .selected = 0xffff,
        .icons = &icons,
    };
    var nav_widget = widget(.{ .x = 0, .y = 1280, .w = 1072, .h = 120 });
    try std.testing.expectEqual(abi.types.err.ok, abi.nav_bar.fw_widget_nav_bar_init(&nav_widget, &nav));
    nav_widget.vt.?.render.?(&nav_widget);
    const rendered = try canvas.ppm(allocator);
    defer allocator.free(rendered);
    try expectGoldenPpm(allocator, "tests/golden/nav_bar_icons.ppm.gz", @embedFile("golden/nav_bar_icons.ppm.gz"), rendered);
}

test "icon sample returns zero for out-of-range coordinates and raw enum values" {
    try std.testing.expectEqual(@as(u2, 0), abi.icons.sample(.none, 0, 0));
    try std.testing.expectEqual(@as(u2, 0), abi.icons.sample(.home, 16, 0));
    try std.testing.expectEqual(@as(u2, 0), abi.icons.sample(.home, 0, 16));
    var raw: u8 = 99;
    const bogus_ptr: *const abi.icons.Icon = @ptrCast(&raw);
    try std.testing.expectEqual(@as(u2, 0), abi.icons.sample(bogus_ptr.*, 0, 0));
}

fn renderTextFieldGolden(name: []const u8, buffer: []u8, len: u16, expected: []const u8) !void {
    const allocator = std.testing.allocator;
    var canvas = try host.Canvas.init(allocator, 1072, 1448, 255);
    defer canvas.deinit(allocator);
    const paint = abi.types.Paint{
        .user = &canvas,
        .fill_rect = host.Canvas.fillRect,
        .draw_text = host.Canvas.drawText,
        .text_size = host.Canvas.textSize,
        .draw_text_face = host.Canvas.drawTextFace,
        .text_size_face = host.Canvas.textSizeFace,
        .draw_text_style = host.Canvas.drawTextStyle,
        .text_size_style = host.Canvas.textSizeStyle,
    };
    var field = abi.text_field.TextField{
        .paint = &paint,
        .buffer = buffer.ptr,
        .capacity = @intCast(buffer.len),
        .len = len,
        .placeholder = "Search books",
        .fg = 0x222222,
        .bg = 0xffffff,
        .caret = 0x111111,
        .pad = 24,
        .face = .sans,
        .focused = true,
    };
    var field_widget = widget(.{ .x = 128, .y = 180, .w = 816, .h = 96 });
    try std.testing.expectEqual(abi.types.err.ok, abi.text_field.fw_widget_text_field_init(&field_widget, &field));
    field_widget.vt.?.render.?(&field_widget);
    const rendered = try canvas.ppm(allocator);
    defer allocator.free(rendered);
    const path = try std.fmt.allocPrint(allocator, "tests/golden/{s}", .{name});
    defer allocator.free(path);
    try expectGoldenPpm(allocator, path, expected, rendered);
}

test "host text-field states match empty, mid-entry and full-buffer goldens" {
    var empty: [32]u8 = @splat(0);
    try renderTextFieldGolden("text_field_empty.ppm.gz", &empty, 0, field_empty_expected);
    var mid: [32]u8 = @splat(0);
    @memcpy(mid[0..5], "shelf");
    try renderTextFieldGolden("text_field_mid.ppm.gz", &mid, 5, field_mid_expected);
    var full: [8]u8 = @splat(0);
    @memcpy(full[0..7], "archive");
    try renderTextFieldGolden("text_field_full.ppm.gz", &full, 7, field_full_expected);
}
