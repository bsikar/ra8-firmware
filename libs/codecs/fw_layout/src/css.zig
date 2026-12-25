//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded-arena CSS tokenizer and parser for EPUB stylesheets.
//! Parses selector lists (type, universal, id, multi-class, attribute, pseudo-
//! class, descendant/child/sibling combinators), declarations, `!important`,
//! `@font-face`, `@page`, `@media`, lengths, colors, and box/font shorthands.

const std = @import("std");
const arena_mod = @import("arena.zig");
const xhtml = @import("xhtml.zig");
const FixedArena = arena_mod.FixedArena;

pub const Color = packed struct(u32) {
    r: u8 = 0,
    g: u8 = 0,
    b: u8 = 0,
    a: u8 = 255,

    pub const transparent: Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    pub const black: Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
    pub const white: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
    pub const link_blue: Color = .{ .r = 0, .g = 0, .b = 238, .a = 255 };
    pub const rule_gray: Color = .{ .r = 128, .g = 128, .b = 128, .a = 255 };

    pub fn fromRgb24(rgb: u24) Color {
        return .{
            .r = @intCast((rgb >> 16) & 0xFF),
            .g = @intCast((rgb >> 8) & 0xFF),
            .b = @intCast(rgb & 0xFF),
            .a = 255,
        };
    }

    pub fn toRgb24(self: Color) u24 {
        return (@as(u24, self.r) << 16) | (@as(u24, self.g) << 8) | @as(u24, self.b);
    }

    pub fn eql(self: Color, other: Color) bool {
        return @as(u32, @bitCast(self)) == @as(u32, @bitCast(other));
    }
};

pub const Unit = enum(u8) {
    none,
    px,
    em,
    rem,
    pt,
    pct,
    auto,
    inherit,
};

/// Fixed-point length value: `val_100` stores `value * 100` (e.g., 1.5em = 150)
/// for deterministic freestanding integer arithmetic without float rounding drift.
pub const Length = struct {
    val_100: i32 = 0,
    unit: Unit = .none,

    pub fn px(v: i32) Length {
        return .{ .val_100 = v *| 100, .unit = .px };
    }

    pub fn em100(v_100: i32) Length {
        return .{ .val_100 = v_100, .unit = .em };
    }

    pub fn pct(v: i32) Length {
        return .{ .val_100 = v *| 100, .unit = .pct };
    }

    pub const auto_val: Length = .{ .val_100 = 0, .unit = .auto };
    pub const zero: Length = .{ .val_100 = 0, .unit = .px };
    pub const unset: Length = .{ .val_100 = 0, .unit = .none };

    pub noinline fn resolve(self: Length, font_px: i32, root_font_px: i32, ref_px: i32) i32 {
        const v: i64 = self.val_100;
        const raw: i64 = switch (self.unit) {
            .none, .auto, .inherit => 0,
            .px => @divTrunc(v + (if (v >= 0) @as(i64, 50) else @as(i64, -50)), 100),
            .em => @divTrunc(v * @as(i64, font_px) + (if (v >= 0) @as(i64, 50) else @as(i64, -50)), 100),
            .rem => @divTrunc(v * @as(i64, root_font_px) + (if (v >= 0) @as(i64, 50) else @as(i64, -50)), 100),
            // 1pt = 4/3 px
            .pt => @divTrunc(v * 4 + (if (v >= 0) @as(i64, 150) else @as(i64, -150)), 300),
            .pct => @divTrunc(v * @as(i64, ref_px) + (if (v >= 0) @as(i64, 5000) else @as(i64, -5000)), 10000),
        };
        return @intCast(std.math.clamp(raw, @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32))));
    }
};

pub const Specificity = struct {
    ids: u16 = 0,
    classes: u16 = 0,
    types: u16 = 0,

    pub fn cmp(a: Specificity, b: Specificity) std.math.Order {
        if (a.ids != b.ids) return std.math.order(a.ids, b.ids);
        if (a.classes != b.classes) return std.math.order(a.classes, b.classes);
        return std.math.order(a.types, b.types);
    }
};

pub const Combinator = enum(u8) {
    none, // subject (rightmost) or single compound
    descendant, // ' '
    child, // '>'
    adjacent_sibling, // '+'
    general_sibling, // '~'
};

pub const AttrOp = enum(u8) {
    none,
    exists, // [attr]
    equals, // [attr=val]
    includes, // [attr~=val]
    prefix, // [attr^=val]
};

pub const AttrMatcher = struct {
    name: []const u8,
    op: AttrOp,
    value: []const u8 = "",
};

pub const PseudoClass = enum(u8) {
    none,
    first_child,
    last_child,
    only_child,
    root,
    empty,
};

pub const CompoundSelector = struct {
    tag: ?xhtml.Tag = null,
    universal: bool = false,
    id: ?[]const u8 = null,
    classes: []const []const u8 = &.{},
    attr: ?AttrMatcher = null,
    pseudo: PseudoClass = .none,
    /// Combinator connecting THIS compound (ancestor/prev-sibling) to the NEXT compound to its right.
    combinator_to_next: Combinator = .none,
};

pub const Selector = struct {
    parts: []const CompoundSelector,
    specificity: Specificity,
};

pub const Declaration = struct {
    name: []const u8,
    value: []const u8,
    important: bool = false,
};

pub const Rule = struct {
    selectors: []const Selector,
    declarations: []const Declaration,
    order: u32,
};

pub const FontFace = struct {
    family: []const u8 = "",
    src: []const u8 = "",
    bold: bool = false,
    italic: bool = false,
};

pub const PageRule = struct {
    margin_top: Length = .unset,
    margin_right: Length = .unset,
    margin_bottom: Length = .unset,
    margin_left: Length = .unset,
};

pub const Stylesheet = struct {
    rules: FixedArena.List(Rule) = .{},
    font_faces: FixedArena.List(FontFace) = .{},
    page_rule: PageRule = .{},
    next_order: u32 = 0,

    pub fn parseAppend(self: *Stylesheet, arena: *FixedArena, source: []const u8) arena_mod.Error!void {
        var p = Parser{ .src = source };
        while (p.pos < p.src.len) {
            p.skipWsAndComments();
            if (p.pos >= p.src.len) break;

            if (p.src[p.pos] == '@') {
                try p.parseAtRule(arena, self);
                continue;
            }

            const sel_start = p.pos;
            while (p.pos < p.src.len and p.src[p.pos] != '{' and p.src[p.pos] != '}') : (p.pos += 1) {
                if (p.src[p.pos] == '/' and p.pos + 1 < p.src.len and p.src[p.pos + 1] == '*') {
                    p.skipComment();
                    if (p.pos > 0) p.pos -= 1;
                }
            }
            if (p.pos >= p.src.len or p.src[p.pos] != '{') {
                if (p.pos < p.src.len) p.pos += 1;
                continue;
            }
            const sel_text = p.src[sel_start..p.pos];
            p.pos += 1; // skip '{'

            const decl_start = p.pos;
            var brace_depth: usize = 1;
            while (p.pos < p.src.len and brace_depth > 0) : (p.pos += 1) {
                if (p.src[p.pos] == '/' and p.pos + 1 < p.src.len and p.src[p.pos + 1] == '*') {
                    p.skipComment();
                    if (p.pos > 0) p.pos -= 1;
                    continue;
                }
                if (p.src[p.pos] == '{') {
                    brace_depth += 1;
                } else if (p.src[p.pos] == '}') {
                    brace_depth -= 1;
                }
            }
            const decl_end = if (brace_depth == 0 and p.pos > 0) p.pos - 1 else p.pos;
            const decl_text = p.src[decl_start..decl_end];

            const selectors = try parseSelectorList(arena, sel_text);
            if (selectors.len == 0) continue;
            const declarations = try parseDeclarationBlock(arena, decl_text);
            if (declarations.len == 0) continue;

            const order = self.next_order;
            self.next_order += 1;
            try self.rules.append(arena, .{
                .selectors = selectors,
                .declarations = declarations,
                .order = order,
            });
        }
    }
};

const Parser = struct {
    src: []const u8,
    pos: usize = 0,

    fn skipWsAndComments(self: *Parser) void {
        while (self.pos < self.src.len) {
            if (std.ascii.isWhitespace(self.src[self.pos])) {
                self.pos += 1;
            } else if (self.src[self.pos] == '/' and self.pos + 1 < self.src.len and self.src[self.pos + 1] == '*') {
                self.skipComment();
            } else {
                break;
            }
        }
    }

    fn skipComment(self: *Parser) void {
        self.pos += 2;
        if (std.mem.indexOfPos(u8, self.src, self.pos, "*/")) |end| {
            self.pos = end + 2;
        } else {
            self.pos = self.src.len;
        }
    }

    fn parseAtRule(self: *Parser, arena: *FixedArena, sheet: *Stylesheet) arena_mod.Error!void {
        self.pos += 1; // skip '@'
        const name_start = self.pos;
        while (self.pos < self.src.len and (std.ascii.isAlphanumeric(self.src[self.pos]) or self.src[self.pos] == '-')) : (self.pos += 1) {}
        const name = self.src[name_start..self.pos];

        const prelude_start = self.pos;
        while (self.pos < self.src.len and self.src[self.pos] != '{' and self.src[self.pos] != ';') : (self.pos += 1) {}
        const prelude = trimAny(u8, self.src[prelude_start..self.pos], " \t\r\n");

        if (self.pos >= self.src.len) return;
        if (self.src[self.pos] == ';') {
            self.pos += 1;
            return;
        }

        // Consume '{ ... }'
        self.pos += 1;
        const body_start = self.pos;
        var depth: usize = 1;
        while (self.pos < self.src.len and depth > 0) : (self.pos += 1) {
            if (self.src[self.pos] == '{') {
                depth += 1;
            } else if (self.src[self.pos] == '}') {
                depth -= 1;
            }
        }
        const body_end = if (depth == 0 and self.pos > 0) self.pos - 1 else self.pos;
        const body = self.src[body_start..body_end];

        if (eqlCI(name, "font-face")) {
            const decls = try parseDeclarationBlock(arena, body);
            var ff: FontFace = .{};
            for (decls) |d| {
                if (eqlCI(d.name, "font-family")) {
                    ff.family = stripQuotes(d.value);
                } else if (eqlCI(d.name, "src")) {
                    ff.src = extractUrl(d.value);
                } else if (eqlCI(d.name, "font-weight")) {
                    ff.bold = isBoldWeight(d.value);
                } else if (eqlCI(d.name, "font-style")) {
                    ff.italic = eqlCI(d.value, "italic") or eqlCI(d.value, "oblique");
                }
            }
            if (ff.family.len > 0) {
                try sheet.font_faces.append(arena, ff);
            }
        } else if (eqlCI(name, "page")) {
            const decls = try parseDeclarationBlock(arena, body);
            for (decls) |d| {
                if (eqlCI(d.name, "margin")) {
                    const edges = parseBoxShorthand(d.value);
                    sheet.page_rule.margin_top = edges[0];
                    sheet.page_rule.margin_right = edges[1];
                    sheet.page_rule.margin_bottom = edges[2];
                    sheet.page_rule.margin_left = edges[3];
                } else if (eqlCI(d.name, "margin-top")) {
                    sheet.page_rule.margin_top = parseLength(d.value);
                } else if (eqlCI(d.name, "margin-right")) {
                    sheet.page_rule.margin_right = parseLength(d.value);
                } else if (eqlCI(d.name, "margin-bottom")) {
                    sheet.page_rule.margin_bottom = parseLength(d.value);
                } else if (eqlCI(d.name, "margin-left")) {
                    sheet.page_rule.margin_left = parseLength(d.value);
                }
            }
        } else if (eqlCI(name, "media")) {
            // Apply rules inside `@media all`, `@media screen`, `@media paged`, or empty prelude
            if (prelude.len == 0 or
                indexOfIgnoreCase(prelude, "all") != null or
                indexOfIgnoreCase(prelude, "screen") != null or
                indexOfIgnoreCase(prelude, "paged") != null)
            {
                if (indexOfIgnoreCase(prelude, "not ") == null) {
                    try sheet.parseAppend(arena, body);
                }
            }
        }
    }
};

pub fn parseSelectorList(arena: *FixedArena, raw: []const u8) arena_mod.Error![]const Selector {
    var list: FixedArena.List(Selector) = .{};
    var it = std.mem.splitScalar(u8, raw, ',');
    while (it.next()) |part| {
        const trimmed = trimCss(part);
        if (trimmed.len == 0) continue;
        if (try parseSingleSelector(arena, trimmed)) |sel| {
            try list.append(arena, sel);
        }
    }
    return list.items;
}

fn parseSingleSelector(arena: *FixedArena, raw: []const u8) arena_mod.Error!?Selector {
    var parts: FixedArena.List(CompoundSelector) = .{};
    var spec: Specificity = .{};
    var pos: usize = 0;

    while (pos < raw.len) {
        while (pos < raw.len and std.ascii.isWhitespace(raw[pos])) : (pos += 1) {}
        if (pos >= raw.len) break;

        if (parts.items.len > 0) {
            var comb: Combinator = .descendant;
            if (raw[pos] == '>') {
                comb = .child;
                pos += 1;
            } else if (raw[pos] == '+') {
                comb = .adjacent_sibling;
                pos += 1;
            } else if (raw[pos] == '~') {
                comb = .general_sibling;
                pos += 1;
            }
            while (pos < raw.len and std.ascii.isWhitespace(raw[pos])) : (pos += 1) {}
            if (pos >= raw.len) return null;
            parts.items[parts.items.len - 1].combinator_to_next = comb;
        }

        const compound = (try parseCompound(arena, raw, &pos, &spec)) orelse return null;
        try parts.append(arena, compound);
    }

    if (parts.items.len == 0) return null;
    return .{
        .parts = parts.items,
        .specificity = spec,
    };
}

fn parseCompound(arena: *FixedArena, raw: []const u8, pos: *usize, spec: *Specificity) arena_mod.Error!?CompoundSelector {
    var comp: CompoundSelector = .{};
    var classes: FixedArena.List([]const u8) = .{};
    var consumed_any = false;

    while (pos.* < raw.len) {
        const ch = raw[pos.*];
        if (std.ascii.isWhitespace(ch) or ch == '>' or ch == '+' or ch == '~') break;

        if (ch == '*') {
            comp.universal = true;
            pos.* += 1;
            consumed_any = true;
        } else if (ch == '#') {
            pos.* += 1;
            const start = pos.*;
            while (pos.* < raw.len and isIdentChar(raw[pos.*])) : (pos.* += 1) {}
            if (pos.* == start) return null;
            comp.id = raw[start..pos.*];
            spec.ids +|= 1;
            consumed_any = true;
        } else if (ch == '.') {
            pos.* += 1;
            const start = pos.*;
            while (pos.* < raw.len and isIdentChar(raw[pos.*])) : (pos.* += 1) {}
            if (pos.* == start) return null;
            try classes.append(arena, raw[start..pos.*]);
            spec.classes +|= 1;
            consumed_any = true;
        } else if (ch == '[') {
            pos.* += 1;
            const close = std.mem.indexOfScalarPos(u8, raw, pos.*, ']') orelse return null;
            const inside = trimAny(u8, raw[pos.*..close], " \t");
            pos.* = close + 1;
            if (inside.len == 0) return null;
            if (std.mem.indexOfScalar(u8, inside, '=')) |eq| {
                var op: AttrOp = .equals;
                var name_end = eq;
                if (eq > 0 and inside[eq - 1] == '~') {
                    op = .includes;
                    name_end = eq - 1;
                } else if (eq > 0 and inside[eq - 1] == '^') {
                    op = .prefix;
                    name_end = eq - 1;
                }
                comp.attr = .{
                    .name = trimAny(u8, inside[0..name_end], " \t"),
                    .op = op,
                    .value = stripQuotes(trimAny(u8, inside[eq + 1 ..], " \t")),
                };
            } else {
                comp.attr = .{ .name = inside, .op = .exists };
            }
            spec.classes +|= 1;
            consumed_any = true;
        } else if (ch == ':') {
            // Skip unsupported pseudo-elements (`::before` etc.) by failing selector
            if (raw.len - pos.* > 1 and raw[pos.* + 1] == ':') return null;
            pos.* += 1;
            const start = pos.*;
            while (pos.* < raw.len and isIdentChar(raw[pos.*])) : (pos.* += 1) {}
            const pname = raw[start..pos.*];
            const pseudos = [_]struct { k: []const u8, v: PseudoClass }{
                .{ .k = "first-child", .v = .first_child },
                .{ .k = "last-child", .v = .last_child },
                .{ .k = "only-child", .v = .only_child },
                .{ .k = "root", .v = .root },
                .{ .k = "empty", .v = .empty },
            };
            var matched_p: ?PseudoClass = null;
            for (pseudos) |ps| {
                if (eqlCI(pname, ps.k)) {
                    matched_p = ps.v;
                    break;
                }
            }
            comp.pseudo = matched_p orelse return null;
            spec.classes +|= 1;
            consumed_any = true;
        } else if (isIdentStart(ch)) {
            const start = pos.*;
            while (pos.* < raw.len and isIdentChar(raw[pos.*])) : (pos.* += 1) {}
            const tag = xhtml.Tag.fromName(raw[start..pos.*]);
            if (tag == .unknown) return null;
            comp.tag = tag;
            spec.types +|= 1;
            consumed_any = true;
        } else {
            return null;
        }
    }

    if (!consumed_any) return null;
    comp.classes = classes.items;
    return comp;
}

pub fn parseDeclarationBlock(arena: *FixedArena, raw: []const u8) arena_mod.Error![]const Declaration {
    var list: FixedArena.List(Declaration) = .{};
    var pos: usize = 0;

    while (pos < raw.len) {
        // Skip comments and whitespace
        while (pos < raw.len) {
            if (std.ascii.isWhitespace(raw[pos]) or raw[pos] == ';') {
                pos += 1;
            } else if (raw[pos] == '/' and raw.len - pos > 1 and raw[pos + 1] == '*') {
                pos += 2;
                if (std.mem.indexOfPos(u8, raw, pos, "*/")) |end| {
                    pos = end + 2;
                } else {
                    pos = raw.len;
                }
            } else {
                break;
            }
        }
        if (pos >= raw.len) break;

        const name_start = pos;
        while (pos < raw.len and raw[pos] != ':' and raw[pos] != ';') : (pos += 1) {}
        if (pos >= raw.len or raw[pos] != ':') {
            if (pos < raw.len) pos += 1;
            continue;
        }
        const name = trimAny(u8, raw[name_start..pos], " \t\r\n");
        pos += 1; // skip ':'

        const val_start = pos;
        var in_quote: u8 = 0;
        while (pos < raw.len) : (pos += 1) {
            const ch = raw[pos];
            if (in_quote != 0) {
                if (ch == in_quote) in_quote = 0;
            } else if (ch == '"' or ch == '\'') {
                in_quote = ch;
            } else if (ch == ';') {
                break;
            }
        }
        var val = trimCss(raw[val_start..pos]);
        if (pos < raw.len and raw[pos] == ';') pos += 1;

        var important = false;
        if (val.len >= 10) {
            const tail = val[val.len - 10 ..];
            if (eqlCI(tail, "!important")) {
                important = true;
                val = trimAny(u8, val[0 .. val.len - 10], " \t\r\n");
            }
        } else if (std.mem.lastIndexOfScalar(u8, val, '!')) |bang| {
            const after = trimAny(u8, val[bang + 1 ..], " \t\r\n");
            if (eqlCI(after, "important")) {
                important = true;
                val = trimAny(u8, val[0..bang], " \t\r\n");
            }
        }

        if (name.len > 0 and val.len > 0) {
            try list.append(arena, .{
                .name = name,
                .value = val,
                .important = important,
            });
        }
    }
    return list.items;
}

pub fn parseLength(raw: []const u8) Length {
    const s = trimAny(u8, raw, " \t\r\n");
    if (s.len == 0) return .unset;
    if (eqlCI(s, "auto")) return .auto_val;
    if (eqlCI(s, "inherit")) return .{ .unit = .inherit };
    if (eqlCI(s, "thin")) return Length.px(1);
    if (eqlCI(s, "medium")) return Length.px(2);
    if (eqlCI(s, "thick")) return Length.px(4);

    var idx: usize = 0;
    var neg = false;
    if (s[idx] == '-') {
        neg = true;
        idx += 1;
    } else if (s[idx] == '+') {
        idx += 1;
    }
    if (idx >= s.len) return .unset;

    var int_part: i32 = 0;
    var frac_part: i32 = 0;
    var frac_digits: u8 = 0;
    var has_digits = false;

    while (idx < s.len and std.ascii.isDigit(s[idx])) : (idx += 1) {
        has_digits = true;
        int_part = std.math.mul(i32, int_part, 10) catch return .unset;
        int_part = std.math.add(i32, int_part, @as(i32, s[idx] - '0')) catch return .unset;
    }
    if (idx < s.len and s[idx] == '.') {
        idx += 1;
        while (idx < s.len and std.ascii.isDigit(s[idx])) : (idx += 1) {
            has_digits = true;
            if (frac_digits < 2) {
                frac_part = frac_part * 10 + @as(i32, s[idx] - '0');
                frac_digits += 1;
            }
        }
    }
    if (!has_digits) return .unset;
    if (frac_digits == 1) frac_part *= 10;

    var val_100 = std.math.mul(i32, int_part, 100) catch return .unset;
    val_100 = std.math.add(i32, val_100, frac_part) catch return .unset;
    if (neg) val_100 = -val_100;

    const unit_str = trimAny(u8, s[idx..], " \t");
    const unit: Unit = if (unit_str.len == 0)
        (if (val_100 == 0) .px else .none)
    else if (eqlCI(unit_str, "px"))
        .px
    else if (eqlCI(unit_str, "em"))
        .em
    else if (eqlCI(unit_str, "rem"))
        .rem
    else if (eqlCI(unit_str, "pt"))
        .pt
    else if (std.mem.eql(u8, unit_str, "%"))
        .pct
    else
        return .unset;

    return .{ .val_100 = val_100, .unit = unit };
}

/// Parse 1..4 CSS box shorthand values into [top, right, bottom, left].
pub fn parseBoxShorthand(raw: []const u8) [4]Length {
    var vals: [4]Length = .{ .unset, .unset, .unset, .unset };
    var count: usize = 0;
    var it = std.mem.tokenizeAny(u8, raw, " \t\r\n");
    while (it.next()) |tok| {
        if (count >= 4) break;
        const len = parseLength(tok);
        if (len.unit == .none) return .{ .unset, .unset, .unset, .unset };
        vals[count] = len;
        count += 1;
    }
    return switch (count) {
        1 => .{ vals[0], vals[0], vals[0], vals[0] },
        2 => .{ vals[0], vals[1], vals[0], vals[1] },
        3 => .{ vals[0], vals[1], vals[2], vals[1] },
        4 => vals,
        else => .{ .unset, .unset, .unset, .unset },
    };
}

pub fn parseColor(raw: []const u8) ?Color {
    const s = trimAny(u8, raw, " \t\r\n");
    if (s.len == 0) return null;
    if (eqlCI(s, "transparent")) return Color.transparent;

    if (s[0] == '#') {
        const hex = s[1..];
        if (hex.len == 3) {
            var ch: [3]u8 = undefined;
            for (0..3) |idx| {
                const nib = parseHexNibble(hex[idx]) orelse return null;
                ch[idx] = nib * 17;
            }
            return .{ .r = ch[0], .g = ch[1], .b = ch[2], .a = 255 };
        } else if (hex.len == 6 or hex.len == 8) {
            var ch: [4]u8 = .{ 0, 0, 0, 255 };
            const n = hex.len / 2;
            for (0..n) |idx| {
                ch[idx] = parseHexByte(hex[idx * 2 .. idx * 2 + 2]) orelse return null;
            }
            return .{ .r = ch[0], .g = ch[1], .b = ch[2], .a = ch[3] };
        }
        return null;
    }

    if (s.len >= 5 and (std.ascii.startsWithIgnoreCase(s, "rgb(") or std.ascii.startsWithIgnoreCase(s, "rgba("))) {
        const lparen = std.mem.indexOfScalar(u8, s, '(') orelse return null;
        const rparen = std.mem.lastIndexOfScalar(u8, s, ')') orelse return null;
        if (rparen <= lparen) return null;
        var it = std.mem.tokenizeAny(u8, s[lparen + 1 .. rparen], ", /");
        var rgb_ch: [3]u8 = undefined;
        for (0..3) |idx| {
            rgb_ch[idx] = parseByteClamp(it.next() orelse return null) orelse return null;
        }
        const r = rgb_ch[0];
        const g = rgb_ch[1];
        const b = rgb_ch[2];
        var a: u8 = 255;
        if (it.next()) |a_str| {
            const len = parseLength(a_str);
            if (len.unit != .none and len.val_100 >= 0) {
                const scaled = @divTrunc(@as(i64, len.val_100) * 255, 100);
                a = @intCast(std.math.clamp(scaled, @as(i64, 0), @as(i64, 255)));
            }
        }
        return .{ .r = r, .g = g, .b = b, .a = a };
    }

    for (named_colors) |nc| {
        if (eqlCI(nc.k, s)) return Color.fromRgb24(nc.v);
    }
    return null;
}

const NamedColor = struct { k: []const u8, v: u24 };
const named_colors = [_]NamedColor{
    .{ .k = "black", .v = 0x000000 },
    .{ .k = "white", .v = 0xFFFFFF },
    .{ .k = "red", .v = 0xFF0000 },
    .{ .k = "green", .v = 0x008000 },
    .{ .k = "blue", .v = 0x0000FF },
    .{ .k = "navy", .v = 0x000080 },
    .{ .k = "gray", .v = 0x808080 },
    .{ .k = "grey", .v = 0x808080 },
    .{ .k = "silver", .v = 0xC0C0C0 },
    .{ .k = "darkgray", .v = 0xA9A9A9 },
    .{ .k = "lightgray", .v = 0xD3D3D3 },
    .{ .k = "yellow", .v = 0xFFFF00 },
    .{ .k = "orange", .v = 0xFFA500 },
    .{ .k = "purple", .v = 0x800080 },
    .{ .k = "maroon", .v = 0x800000 },
    .{ .k = "olive", .v = 0x808000 },
    .{ .k = "teal", .v = 0x008080 },
    .{ .k = "aqua", .v = 0x00FFFF },
    .{ .k = "cyan", .v = 0x00FFFF },
    .{ .k = "fuchsia", .v = 0xFF00FF },
    .{ .k = "magenta", .v = 0xFF00FF },
    .{ .k = "lime", .v = 0x00FF00 },
    .{ .k = "brown", .v = 0xA52A2A },
    .{ .k = "crimson", .v = 0xDC143C },
    .{ .k = "gold", .v = 0xFFD700 },
    .{ .k = "indigo", .v = 0x4B0082 },
    .{ .k = "ivory", .v = 0xFFFFF0 },
    .{ .k = "beige", .v = 0xF5F5DC },
    .{ .k = "wheat", .v = 0xF5DEB3 },
    .{ .k = "slategray", .v = 0x708090 },
    .{ .k = "darkslategray", .v = 0x2F4F4F },
    .{ .k = "midnightblue", .v = 0x191970 },
    .{ .k = "steelblue", .v = 0x4682B4 },
    .{ .k = "royalblue", .v = 0x4169E1 },
};

noinline fn trimAny(comptime T: type, s: []const T, chars: []const T) []const T {
    return std.mem.trim(T, s, chars);
}

pub noinline fn eqlCI(a: []const u8, b: []const u8) bool {
    return std.ascii.eqlIgnoreCase(a, b);
}

pub noinline fn parseSignedDec(raw: []const u8) ?i32 {
    const s = trimAny(u8, raw, " \t\r\n");
    if (s.len == 0) return null;
    var i: usize = 0;
    var neg = false;
    if (s[0] == '-') {
        neg = true;
        i = 1;
    } else if (s[0] == '+') {
        i = 1;
    }
    if (i >= s.len) return null;
    var acc: i64 = 0;
    const limit: i64 = if (neg) 2147483648 else 2147483647;
    while (i < s.len) : (i += 1) {
        const ch = s[i];
        if (ch < '0' or ch > '9') return null;
        acc = acc * 10 + (ch - '0');
        if (acc > limit) return null;
    }
    return @intCast(if (neg) -acc else acc);
}

pub fn isBoldWeight(val: []const u8) bool {
    const s = trimAny(u8, val, " \t");
    if (eqlCI(s, "bold") or eqlCI(s, "bolder")) return true;
    const n = parseSignedDec(s) orelse return false;
    return n >= 600;
}

pub fn indexOfIgnoreCase(haystack: []const u8, needle: []const u8) ?usize {
    if (needle.len == 0) return 0;
    if (needle.len > haystack.len) return null;
    var i: usize = 0;
    while (i <= haystack.len - needle.len) : (i += 1) {
        if (eqlCI(haystack[i .. i + needle.len], needle)) return i;
    }
    return null;
}

pub fn stripQuotes(raw: []const u8) []const u8 {
    const s = trimAny(u8, raw, " \t\r\n");
    if (s.len >= 2 and ((s[0] == '"' and s[s.len - 1] == '"') or (s[0] == '\'' and s[s.len - 1] == '\''))) {
        return s[1 .. s.len - 1];
    }
    return s;
}

fn extractUrl(raw: []const u8) []const u8 {
    if (indexOfIgnoreCase(raw, "url(")) |start| {
        const after = raw[start + 4 ..];
        if (std.mem.indexOfScalar(u8, after, ')')) |end| {
            return stripQuotes(after[0..end]);
        }
    }
    return stripQuotes(raw);
}

fn trimCss(raw: []const u8) []const u8 {
    var s = trimAny(u8, raw, " \t\r\n");
    while (std.mem.startsWith(u8, s, "/*")) {
        if (std.mem.indexOf(u8, s[2..], "*/")) |end| {
            s = trimAny(u8, s[end + 4 ..], " \t\r\n");
        } else {
            return "";
        }
    }
    return s;
}

fn isIdentStart(ch: u8) bool {
    return std.ascii.isAlphabetic(ch) or ch == '_' or ch == '-';
}

fn isIdentChar(ch: u8) bool {
    return std.ascii.isAlphanumeric(ch) or ch == '_' or ch == '-';
}

fn parseHexNibble(ch: u8) ?u8 {
    if (ch >= '0' and ch <= '9') return ch - '0';
    if (ch >= 'a' and ch <= 'f') return ch - 'a' + 10;
    if (ch >= 'A' and ch <= 'F') return ch - 'A' + 10;
    return null;
}

fn parseHexByte(pair: []const u8) ?u8 {
    const hi = parseHexNibble(pair[0]) orelse return null;
    const lo = parseHexNibble(pair[1]) orelse return null;
    return (hi << 4) | lo;
}

fn parseByteClamp(s: []const u8) ?u8 {
    const n = parseSignedDec(s) orelse return null;
    return @intCast(std.math.clamp(n, 0, 255));
}

test "CSS parser handles selectors, specificity, important, colors, lengths, at-rules" {
    var buf: [16384]u8 align(8) = undefined;
    var a = FixedArena.init(&buf);
    var sheet: Stylesheet = .{};
    const css_src =
        \\/* EPUB stylesheet */
        \\@font-face { font-family: "Literata"; src: url("fonts/Literata-Bold.ttf"); font-weight: bold; }
        \\@page { margin: 20px 16px; }
        \\div.chapter > p#lead.intro:first-child { color: #123456 !important; margin: 1.5em 8px; }
        \\table td, table th { padding: 4px 6px; border: 1px solid #ccc; }
    ;
    try sheet.parseAppend(&a, css_src);
    try std.testing.expectEqual(@as(usize, 1), sheet.font_faces.items.len);
    try std.testing.expectEqualStrings("Literata", sheet.font_faces.items[0].family);
    try std.testing.expect(sheet.font_faces.items[0].bold);
    try std.testing.expectEqual(@as(i32, 20), sheet.page_rule.margin_top.resolve(16, 16, 400));
    try std.testing.expectEqual(@as(usize, 2), sheet.rules.items.len);

    const r0 = sheet.rules.items[0];
    try std.testing.expectEqual(@as(u16, 1), r0.selectors[0].specificity.ids);
    try std.testing.expectEqual(@as(u16, 3), r0.selectors[0].specificity.classes);
    try std.testing.expectEqual(@as(u16, 2), r0.selectors[0].specificity.types);
    try std.testing.expect(r0.declarations[0].important);
    const parsed_color = parseColor(r0.declarations[0].value) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(Color.fromRgb24(0x123456), parsed_color);
}

test "Length.px and Length.pct saturate extreme values without signed overflow" {
    const big_px = Length.px(std.math.maxInt(i32));
    try std.testing.expectEqual(std.math.maxInt(i32), big_px.val_100);
    const big_pct = Length.pct(std.math.minInt(i32));
    try std.testing.expectEqual(std.math.minInt(i32), big_pct.val_100);
}
