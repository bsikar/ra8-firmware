//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic arena-backed display list, page table, link hitboxes,
//! anchor index, font/image measurement seams, and golden snapshot hasher.

const std = @import("std");
const arena_mod = @import("arena.zig");
const css = @import("css.zig");
const bidi = @import("bidi.zig");

const FixedArena = arena_mod.FixedArena;

pub const Rect = struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,

    pub fn right(self: Rect) i32 {
        return self.x + self.w;
    }

    pub fn bottom(self: Rect) i32 {
        return self.y + self.h;
    }

    pub fn contains(self: Rect, px: i32, py: i32) bool {
        return px >= self.x and px < self.x + self.w and py >= self.y and py < self.y + self.h;
    }
};

pub const FontFlags = packed struct(u8) {
    bold: bool = false,
    italic: bool = false,
    underline: bool = false,
    line_through: bool = false,
    monospace: bool = false,
    rtl: bool = false,
    _pad: u2 = 0,
};

pub const OpKind = enum(u8) {
    fill_rect,
    border_rect,
    text_run,
    image,
    rule,
    list_marker,
};

pub const PaintOp = struct {
    kind: OpKind,
    rect: Rect,
    color: css.Color = css.Color.black,
    font_px: u16 = 0,
    flags: FontFlags = .{},
    border_top: u16 = 0,
    border_right: u16 = 0,
    border_bottom: u16 = 0,
    border_left: u16 = 0,
    baseline_y: i32 = 0,
    text: []const u8 = "",
    link_index: u32 = no_link,
    page_index: u32 = 0,
};

pub const no_link: u32 = std.math.maxInt(u32);

pub const Page = struct {
    op_first: u32 = 0,
    op_count: u32 = 0,
    content_height: i32 = 0,
};

pub const LinkTarget = struct {
    href: []const u8,
};

pub const LinkRect = struct {
    rect: Rect,
    target_index: u32,
    page_index: u32,
};

pub const Anchor = struct {
    id: []const u8,
    y: i32,
    page_index: u32,
};

pub const BreakAtom = struct {
    y_top: i32,
    y_bottom: i32,
    force_before: bool = false,
    force_after: bool = false,
    avoid_after: bool = false,
};

pub const DisplayList = struct {
    ops: FixedArena.List(PaintOp) = .{},
    pages: FixedArena.List(Page) = .{},
    link_targets: FixedArena.List(LinkTarget) = .{},
    link_rects: FixedArena.List(LinkRect) = .{},
    anchors: FixedArena.List(Anchor) = .{},
    atoms: FixedArena.List(BreakAtom) = .{},
    document_width: i32 = 0,
    document_height: i32 = 0,

    pub fn internLink(self: *DisplayList, arena: *FixedArena, href: []const u8) arena_mod.Error!u32 {
        for (self.link_targets.items, 0..) |t, idx| {
            if (std.mem.eql(u8, t.href, href)) return @intCast(idx);
        }
        const idx: u32 = @intCast(self.link_targets.items.len);
        try self.link_targets.append(arena, .{ .href = href });
        return idx;
    }

    pub fn pageOps(self: *const DisplayList, page_idx: usize) []const PaintOp {
        if (page_idx >= self.pages.items.len) return &.{};
        const p = self.pages.items[page_idx];
        return self.ops.items[p.op_first .. p.op_first + p.op_count];
    }

    pub fn hitTestLink(self: *const DisplayList, page_idx: u32, x: i32, y: i32) ?[]const u8 {
        for (self.link_rects.items) |lr| {
            if (lr.page_index == page_idx and lr.rect.contains(x, y)) {
                return self.link_targets.items[lr.target_index].href;
            }
        }
        return null;
    }

    pub fn findAnchor(self: *const DisplayList, id: []const u8) ?Anchor {
        for (self.anchors.items) |anc| {
            if (std.mem.eql(u8, anc.id, id)) return anc;
        }
        return null;
    }

    pub fn digest64(self: *const DisplayList) u64 {
        var h: u64 = 0xcbf29ce484222325;
        hashInt(&h, self.document_width);
        hashInt(&h, self.document_height);
        hashInt(&h, @as(u32, @intCast(self.pages.items.len)));
        for (self.pages.items) |p| {
            hashInt(&h, p.op_first);
            hashInt(&h, p.op_count);
            hashInt(&h, p.content_height);
        }
        for (self.ops.items) |op| {
            hashByte(&h, @backingInt(op.kind));
            hashInt(&h, op.rect.x);
            hashInt(&h, op.rect.y);
            hashInt(&h, op.rect.w);
            hashInt(&h, op.rect.h);
            hashInt(&h, @as(u32, @bitCast(op.color)));
            hashInt(&h, op.font_px);
            hashByte(&h, @as(u8, @bitCast(op.flags)));
            hashInt(&h, op.baseline_y);
            hashInt(&h, op.page_index);
            hashBytes(&h, op.text);
        }
        for (self.link_rects.items) |lr| {
            hashInt(&h, lr.rect.x);
            hashInt(&h, lr.rect.y);
            hashInt(&h, lr.rect.w);
            hashInt(&h, lr.rect.h);
            hashInt(&h, lr.page_index);
            hashBytes(&h, self.link_targets.items[lr.target_index].href);
        }
        for (self.anchors.items) |anc| {
            hashInt(&h, anc.page_index);
            hashInt(&h, anc.y);
            hashBytes(&h, anc.id);
        }
        return h;
    }

    pub fn formatGolden(self: *const DisplayList, out_buf: []u8) []const u8 {
        var pos: usize = 0;
        pos = appendFmt(out_buf, pos, "DOC w={d} h={d} pages={d} ops={d}\n", .{
            self.document_width,
            self.document_height,
            self.pages.items.len,
            self.ops.items.len,
        });
        for (self.pages.items, 0..) |p, pi| {
            pos = appendFmt(out_buf, pos, "PAGE {d} ops={d} h={d}\n", .{ pi, p.op_count, p.content_height });
            for (self.ops.items[p.op_first .. p.op_first + p.op_count]) |op| {
                pos = appendFmt(out_buf, pos, "  {s} ({d},{d} {d}x{d})", .{
                    @tagName(op.kind), op.rect.x, op.rect.y, op.rect.w, op.rect.h,
                });
                if (op.kind == .text_run or op.kind == .list_marker) {
                    pos = appendFmt(out_buf, pos, " fs={d} base={d} \"{s}\"", .{ op.font_px, op.baseline_y, op.text });
                } else if (op.kind == .image) {
                    pos = appendFmt(out_buf, pos, " src=\"{s}\"", .{op.text});
                }
                pos = appendFmt(out_buf, pos, "\n", .{});
            }
        }
        return out_buf[0..pos];
    }
};

fn appendFmt(buf: []u8, pos: usize, comptime fmt: []const u8, args: anytype) usize {
    if (pos >= buf.len) return pos;
    const written = std.fmt.bufPrint(buf[pos..], fmt, args) catch return buf.len;
    return pos + written.len;
}

fn hashByte(h: *u64, b: u8) void {
    h.* ^= b;
    h.* *%= 0x100000001b3;
}

fn hashBytes(h: *u64, bytes: []const u8) void {
    for (bytes) |b| hashByte(h, b);
    hashByte(h, 0xFF);
}

fn hashInt(h: *u64, val: anytype) void {
    const le = std.mem.nativeToLittle(@TypeOf(val), val);
    const bytes = std.mem.asBytes(&le);
    for (bytes) |b| hashByte(h, b);
}

pub const ImageSize = struct {
    w: i32,
    h: i32,
};

pub const FontMeasurer = struct {
    ctx: ?*anyopaque = null,
    measure_cp_fn: ?*const fn (ctx: ?*anyopaque, cp: u21, font_px: u16, flags: FontFlags) i32 = null,

    pub fn measureCodepoint(self: FontMeasurer, cp: u21, font_px: u16, flags: FontFlags) i32 {
        if (self.measure_cp_fn) |f| return f(self.ctx, cp, font_px, flags);
        return defaultMeasureCodepoint(cp, font_px, flags);
    }

    pub fn measureText(self: FontMeasurer, text: []const u8, font_px: u16, flags: FontFlags) i32 {
        var total: i32 = 0;
        var pos: usize = 0;
        while (pos < text.len) {
            const d = bidi.decodeUtf8(text, pos);
            if (d.len == 0) break;
            pos += d.len;
            if (bidi.isSoftHyphen(d.cp) or bidi.isZeroWidthSpace(d.cp)) continue;
            total += self.measureCodepoint(d.cp, font_px, flags);
        }
        return total;
    }

    pub fn ascent(font_px: u16) i32 {
        return @divTrunc(@as(i32, font_px) * 4 + 2, 5);
    }
};

pub fn defaultMeasureCodepoint(cp: u21, font_px: u16, flags: FontFlags) i32 {
    const fs: i32 = @intCast(font_px);
    if (bidi.isSoftHyphen(cp) or bidi.isZeroWidthSpace(cp)) return 0;
    if (bidi.isCjkBreakable(cp)) return fs;
    if (flags.monospace) return @max(1, @divTrunc(fs * 6 + 5, 10));
    const num: i32 = switch (cp) {
        ' ' => 30,
        0x00A0 => 30,
        'i', 'l', 'I', '!', '.', ',', ':', ';', '|', '\'' => 28,
        'f', 'j', 'r', 't', '-', '(', ')', '[', ']' => 36,
        'm', 'w', 'M', 'W', 0x2014 => 78,
        'A'...'H', 'J'...'L', 'N'...'V', 'X'...'Z' => 64,
        else => 52,
    };
    const bold_bump: i32 = if (flags.bold) 4 else 0;
    return @max(1, @divTrunc(fs * (num + bold_bump) + 50, 100));
}

pub const ImageProber = struct {
    ctx: ?*anyopaque = null,
    probe_fn: ?*const fn (ctx: ?*anyopaque, src: []const u8) ?ImageSize = null,

    pub fn probe(self: ImageProber, src: []const u8) ImageSize {
        if (self.probe_fn) |f| {
            if (f(self.ctx, src)) |sz| return sz;
        }
        return .{ .w = 64, .h = 64 };
    }
};

test "display list deterministic digest and hit test" {
    var buf: [8192]u8 align(8) = undefined;
    var a = FixedArena.init(&buf);
    var dl: DisplayList = .{ .document_width = 400, .document_height = 600 };
    const link_id = try dl.internLink(&a, "ch02.xhtml#sec1");
    try dl.ops.append(&a, .{
        .kind = .text_run,
        .rect = .{ .x = 16, .y = 20, .w = 80, .h = 18 },
        .font_px = 18,
        .baseline_y = 34,
        .text = "Chapter 2",
        .link_index = link_id,
    });
    try dl.link_rects.append(&a, .{
        .rect = .{ .x = 16, .y = 20, .w = 80, .h = 18 },
        .target_index = link_id,
        .page_index = 0,
    });
    try dl.pages.append(&a, .{ .op_first = 0, .op_count = 1, .content_height = 38 });

    try std.testing.expectEqualStrings("ch02.xhtml#sec1", dl.hitTestLink(0, 30, 25).?);
    try std.testing.expect(dl.hitTestLink(0, 200, 25) == null);
    try std.testing.expect(dl.digest64() != 0);
}
