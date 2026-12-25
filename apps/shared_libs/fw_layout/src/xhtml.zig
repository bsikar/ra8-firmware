//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded-arena XHTML/HTML streaming tokenizer and DOM builder.
//! Handles EPUB XHTML 1.1 / HTML5 content documents: comments, PIs, DOCTYPE,
//! CDATA, void/self-closing elements, entity decoding (named + numeric UTF-8),
//! implicit tag closure recovery, `<style>` extraction, and `<link>` refs.

const std = @import("std");
const arena_mod = @import("arena.zig");
const FixedArena = arena_mod.FixedArena;

pub const NodeIndex = u32;
pub const none: NodeIndex = std.math.maxInt(NodeIndex);

pub const Tag = enum(u8) {
    unknown,
    html,
    head,
    title,
    meta,
    link,
    style,
    script,
    body,
    div,
    section,
    article,
    header,
    footer,
    nav,
    aside,
    main,
    figure,
    figcaption,
    p,
    h1,
    h2,
    h3,
    h4,
    h5,
    h6,
    blockquote,
    pre,
    ul,
    ol,
    li,
    dl,
    dt,
    dd,
    hr,
    br,
    wbr,
    span,
    a,
    em,
    i,
    strong,
    b,
    u,
    s,
    del,
    sup,
    sub,
    code,
    small,
    img,
    svg,
    table,
    thead,
    tbody,
    tfoot,
    tr,
    th,
    td,
    caption,
    colgroup,
    col,

    pub noinline fn fromName(name: []const u8) Tag {
        const local = if (std.mem.lastIndexOfScalar(u8, name, ':')) |colon|
            name[colon + 1 ..]
        else
            name;
        if (local.len == 0) return .unknown;
        for (tag_names, 1..) |tn, idx| {
            if (xhtmlEqlCI(tn, local)) return @fromBackingInt(@intCast(idx));
        }
        return .unknown;
    }

    pub fn isVoid(self: Tag) bool {
        return switch (self) {
            .br, .hr, .img, .link, .meta, .col, .wbr => true,
            else => false,
        };
    }

    pub fn isRawText(self: Tag) bool {
        return self == .style or self == .script;
    }
};

const tag_names = [_][]const u8{
    "html",
    "head",
    "title",
    "meta",
    "link",
    "style",
    "script",
    "body",
    "div",
    "section",
    "article",
    "header",
    "footer",
    "nav",
    "aside",
    "main",
    "figure",
    "figcaption",
    "p",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "blockquote",
    "pre",
    "ul",
    "ol",
    "li",
    "dl",
    "dt",
    "dd",
    "hr",
    "br",
    "wbr",
    "span",
    "a",
    "em",
    "i",
    "strong",
    "b",
    "u",
    "s",
    "del",
    "sup",
    "sub",
    "code",
    "small",
    "img",
    "svg",
    "table",
    "thead",
    "tbody",
    "tfoot",
    "tr",
    "th",
    "td",
    "caption",
    "colgroup",
    "col",
};

pub const NodeKind = enum(u8) {
    document,
    element,
    text,
};

pub const Attr = struct {
    name: []const u8,
    value: []const u8,
};

pub const Node = struct {
    kind: NodeKind,
    tag: Tag = .unknown,
    tag_name: []const u8 = "",
    text: []const u8 = "",
    attrs: []const Attr = &.{},
    parent: NodeIndex = none,
    first_child: NodeIndex = none,
    last_child: NodeIndex = none,
    prev_sibling: NodeIndex = none,
    next_sibling: NodeIndex = none,

    pub fn getAttr(self: *const Node, name: []const u8) ?[]const u8 {
        for (self.attrs) |attr| {
            if (xhtmlEqlCI(attr.name, name)) return attr.value;
        }
        return null;
    }

    pub fn id(self: *const Node) ?[]const u8 {
        return self.getAttr("id");
    }

    pub fn classList(self: *const Node) ?[]const u8 {
        return self.getAttr("class");
    }

    pub fn hasClass(self: *const Node, needle: []const u8) bool {
        const cls = self.classList() orelse return false;
        var it = std.mem.tokenizeAny(u8, cls, " \t\r\n\x0c");
        while (it.next()) |tok| {
            if (std.mem.eql(u8, tok, needle)) return true;
        }
        return false;
    }

    pub fn getAttrInt(self: *const Node, name: []const u8) ?i32 {
        const val = self.getAttr(name) orelse return null;
        const trimmed = std.mem.trim(u8, val, " \t\r\n");
        if (trimmed.len == 0) return null;
        const num_str = if (trimmed.len >= 2 and xhtmlEqlCI(trimmed[trimmed.len - 2 ..], "px"))
            trimmed[0 .. trimmed.len - 2]
        else
            trimmed;
        return parseDecI32(num_str);
    }
};

pub const Document = struct {
    nodes: []Node,
    root: NodeIndex,
    body: NodeIndex,
    style_blocks: [][]const u8,
    stylesheet_hrefs: [][]const u8,

    pub fn node(self: *const Document, idx: NodeIndex) *const Node {
        return &self.nodes[idx];
    }

    pub fn nodeMut(self: *Document, idx: NodeIndex) *Node {
        return &self.nodes[idx];
    }
};

pub const TokenKind = enum(u8) {
    start_tag,
    end_tag,
    text,
    eof,
};

pub const Token = struct {
    kind: TokenKind,
    name: []const u8 = "",
    tag: Tag = .unknown,
    self_closing: bool = false,
    attrs: []const Attr = &.{},
    text: []const u8 = "",
};

pub const Tokenizer = struct {
    input: []const u8,
    pos: usize = 0,
    raw_end_tag: ?Tag = null,

    pub fn init(input: []const u8) Tokenizer {
        const start: usize = if (input.len >= 3 and input[0] == 0xEF and input[1] == 0xBB and input[2] == 0xBF) 3 else 0;
        return .{ .input = input, .pos = start };
    }

    pub fn next(self: *Tokenizer, arena: *FixedArena) arena_mod.Error!Token {
        while (self.pos < self.input.len) {
            if (self.raw_end_tag) |raw_tag| {
                return self.scanRawText(raw_tag);
            }

            if (self.input[self.pos] == '<') {
                if (self.startsWith("<!--")) {
                    self.skipUntil("-->");
                    continue;
                }
                if (self.startsWith("<![CDATA[")) {
                    self.pos += 9;
                    const start = self.pos;
                    const end = if (std.mem.indexOfPos(u8, self.input, self.pos, "]]>")) |idx| blk: {
                        self.pos = idx + 3;
                        break :blk idx;
                    } else blk: {
                        self.pos = self.input.len;
                        break :blk self.input.len;
                    };
                    if (end > start) {
                        return .{ .kind = .text, .text = self.input[start..end] };
                    }
                    continue;
                }
                if (self.startsWith("<?")) {
                    self.skipUntil("?>");
                    continue;
                }
                if (self.startsWith("<!")) {
                    self.skipDeclaration();
                    continue;
                }
                if (self.pos + 1 < self.input.len and self.input[self.pos + 1] == '/') {
                    return self.scanEndTag();
                }
                if (self.pos + 1 < self.input.len and isTagNameStart(self.input[self.pos + 1])) {
                    return self.scanStartTag(arena);
                }
                return self.scanText(arena);
            }
            return self.scanText(arena);
        }
        return .{ .kind = .eof };
    }

    fn startsWith(self: *const Tokenizer, prefix: []const u8) bool {
        return std.mem.startsWith(u8, self.input[self.pos..], prefix);
    }

    fn skipUntil(self: *Tokenizer, needle: []const u8) void {
        if (std.mem.indexOfPos(u8, self.input, self.pos, needle)) |idx| {
            self.pos = idx + needle.len;
        } else {
            self.pos = self.input.len;
        }
    }

    fn skipDeclaration(self: *Tokenizer) void {
        self.pos += 2;
        var depth: usize = 1;
        while (self.pos < self.input.len and depth > 0) : (self.pos += 1) {
            const ch = self.input[self.pos];
            if (ch == '[') {
                depth += 1;
            } else if (ch == ']') {
                if (depth > 1) depth -= 1;
            } else if (ch == '>' and depth == 1) {
                self.pos += 1;
                return;
            }
        }
    }

    fn scanRawText(self: *Tokenizer, raw_tag: Tag) Token {
        const start = self.pos;
        const target = if (raw_tag == .style) "</style" else "</script";
        var i = self.pos;
        while (i < self.input.len) : (i += 1) {
            if (self.input[i] == '<' and target.len <= self.input.len - i) {
                if (xhtmlEqlCI(self.input[i .. i + target.len], target)) {
                    const after = i + target.len;
                    if (after == self.input.len or self.input[after] == '>' or std.ascii.isWhitespace(self.input[after])) {
                        self.raw_end_tag = null;
                        self.pos = i;
                        if (i > start) {
                            return .{ .kind = .text, .text = self.input[start..i] };
                        }
                        return self.scanEndTag();
                    }
                }
            }
        }
        self.raw_end_tag = null;
        self.pos = self.input.len;
        return .{ .kind = .text, .text = self.input[start..self.pos] };
    }

    fn scanEndTag(self: *Tokenizer) Token {
        self.pos += 2;
        self.skipWs();
        const name_start = self.pos;
        while (self.pos < self.input.len and isTagNameChar(self.input[self.pos])) : (self.pos += 1) {}
        const name = self.input[name_start..self.pos];
        while (self.pos < self.input.len and self.input[self.pos] != '>') : (self.pos += 1) {}
        if (self.pos < self.input.len) self.pos += 1;
        return .{
            .kind = .end_tag,
            .name = name,
            .tag = Tag.fromName(name),
        };
    }

    fn scanStartTag(self: *Tokenizer, arena: *FixedArena) arena_mod.Error!Token {
        self.pos += 1;
        const name_start = self.pos;
        while (self.pos < self.input.len and isTagNameChar(self.input[self.pos])) : (self.pos += 1) {}
        const name = self.input[name_start..self.pos];
        const tag = Tag.fromName(name);

        var attrs: FixedArena.List(Attr) = .{};
        var self_closing = false;

        while (self.pos < self.input.len) {
            self.skipWs();
            if (self.pos >= self.input.len) break;
            if (self.input[self.pos] == '>') {
                self.pos += 1;
                break;
            }
            if (self.input[self.pos] == '/' and self.pos + 1 < self.input.len and self.input[self.pos + 1] == '>') {
                self_closing = true;
                self.pos += 2;
                break;
            }
            if (self.input[self.pos] == '/') {
                self.pos += 1;
                continue;
            }

            const attr_start = self.pos;
            while (self.pos < self.input.len and isAttrNameChar(self.input[self.pos])) : (self.pos += 1) {}
            if (self.pos == attr_start) {
                self.pos += 1;
                continue;
            }
            const attr_name = self.input[attr_start..self.pos];
            self.skipWs();

            var attr_val: []const u8 = "";
            if (self.pos < self.input.len and self.input[self.pos] == '=') {
                self.pos += 1;
                self.skipWs();
                if (self.pos < self.input.len and (self.input[self.pos] == '"' or self.input[self.pos] == '\'')) {
                    const quote = self.input[self.pos];
                    self.pos += 1;
                    const val_start = self.pos;
                    while (self.pos < self.input.len and self.input[self.pos] != quote) : (self.pos += 1) {}
                    const raw_val = self.input[val_start..self.pos];
                    if (self.pos < self.input.len) self.pos += 1;
                    attr_val = try decodeEntities(arena, raw_val);
                } else {
                    const val_start = self.pos;
                    while (self.pos < self.input.len and !std.ascii.isWhitespace(self.input[self.pos]) and self.input[self.pos] != '>' and self.input[self.pos] != '/') : (self.pos += 1) {}
                    attr_val = try decodeEntities(arena, self.input[val_start..self.pos]);
                }
            }
            try attrs.append(arena, .{ .name = attr_name, .value = attr_val });
        }

        if (!self_closing and tag.isRawText()) {
            self.raw_end_tag = tag;
        }

        return .{
            .kind = .start_tag,
            .name = name,
            .tag = tag,
            .self_closing = self_closing or tag.isVoid(),
            .attrs = attrs.items,
        };
    }

    fn scanText(self: *Tokenizer, arena: *FixedArena) arena_mod.Error!Token {
        const start = self.pos;
        if (self.input[self.pos] == '<') self.pos += 1;
        while (self.pos < self.input.len and self.input[self.pos] != '<') : (self.pos += 1) {}
        const decoded = try decodeEntities(arena, self.input[start..self.pos]);
        return .{ .kind = .text, .text = decoded };
    }

    fn skipWs(self: *Tokenizer) void {
        while (self.pos < self.input.len and std.ascii.isWhitespace(self.input[self.pos])) : (self.pos += 1) {}
    }
};

fn isTagNameStart(ch: u8) bool {
    return std.ascii.isAlphabetic(ch) or ch == '_';
}

fn isTagNameChar(ch: u8) bool {
    return std.ascii.isAlphanumeric(ch) or ch == '-' or ch == '_' or ch == ':' or ch == '.';
}

fn isAttrNameChar(ch: u8) bool {
    return !std.ascii.isWhitespace(ch) and ch != '=' and ch != '>' and ch != '/' and ch != '<';
}

pub fn decodeEntities(arena: *FixedArena, raw: []const u8) arena_mod.Error![]const u8 {
    if (std.mem.indexOfScalar(u8, raw, '&') == null) return raw;
    var out = try arena.alloc(u8, raw.len);
    var out_len: usize = 0;
    var i: usize = 0;
    while (i < raw.len) {
        if (raw[i] == '&') {
            if (std.mem.indexOfScalarPos(u8, raw, i + 1, ';')) |semi| {
                const ent = raw[i + 1 .. semi];
                if (ent.len > 0 and ent.len <= 16) {
                    if (decodeEntityCodepoint(ent)) |cp| {
                        var utf8_buf: [4]u8 = undefined;
                        if (std.unicode.utf8Encode(cp, &utf8_buf)) |n| {
                            if (n <= out.len - out_len) {
                                @memcpy(out[out_len .. out_len + n], utf8_buf[0..n]);
                                out_len += n;
                                i = semi + 1;
                                continue;
                            }
                        } else |_| {}
                    }
                }
            }
        }
        if (out_len < out.len) {
            out[out_len] = raw[i];
            out_len += 1;
        }
        i += 1;
    }
    return out[0..out_len];
}

noinline fn xhtmlEqlCI(a: []const u8, b: []const u8) bool {
    return std.ascii.eqlIgnoreCase(a, b);
}

noinline fn parseUintBase(raw: []const u8, base: u8) ?u32 {
    if (raw.len == 0) return null;
    var acc: u64 = 0;
    for (raw) |ch| {
        const d: u8 = if (ch >= '0' and ch <= '9')
            ch - '0'
        else if (base == 16 and ch >= 'a' and ch <= 'f')
            ch - 'a' + 10
        else if (base == 16 and ch >= 'A' and ch <= 'F')
            ch - 'A' + 10
        else
            return null;
        acc = acc * base + d;
        if (acc > 0xFFFFFFFF) return null;
    }
    return @intCast(acc);
}

fn parseDecI32(raw: []const u8) ?i32 {
    if (raw.len == 0) return null;
    var i: usize = 0;
    var neg = false;
    if (raw[0] == '-') {
        neg = true;
        i = 1;
    } else if (raw[0] == '+') {
        i = 1;
    }
    const u = parseUintBase(raw[i..], 10) orelse return null;
    if (u > 0x7FFFFFFF) return null;
    const v: i32 = @intCast(u);
    return if (neg) -v else v;
}

fn decodeEntityCodepoint(ent: []const u8) ?u21 {
    if (ent[0] == '#') {
        if (ent.len < 2) return null;
        const val: u32 = if (ent[1] == 'x' or ent[1] == 'X')
            parseUintBase(ent[2..], 16) orelse return null
        else
            parseUintBase(ent[1..], 10) orelse return null;
        if (val == 0 or val > 0x10FFFF or (val >= 0xD800 and val <= 0xDFFF)) return 0xFFFD;
        return @intCast(val);
    }
    for (named_entities) |e| {
        if (std.mem.eql(u8, e.k, ent)) return e.v;
    }
    return null;
}

const EntityEntry = struct { k: []const u8, v: u21 };
const named_entities = [_]EntityEntry{
    .{ .k = "amp", .v = '&' },
    .{ .k = "lt", .v = '<' },
    .{ .k = "gt", .v = '>' },
    .{ .k = "quot", .v = '"' },
    .{ .k = "apos", .v = '\'' },
    .{ .k = "nbsp", .v = 0x00A0 },
    .{ .k = "shy", .v = 0x00AD },
    .{ .k = "ndash", .v = 0x2013 },
    .{ .k = "mdash", .v = 0x2014 },
    .{ .k = "hellip", .v = 0x2026 },
    .{ .k = "lsquo", .v = 0x2018 },
    .{ .k = "rsquo", .v = 0x2019 },
    .{ .k = "ldquo", .v = 0x201C },
    .{ .k = "rdquo", .v = 0x201D },
    .{ .k = "bull", .v = 0x2022 },
    .{ .k = "middot", .v = 0x00B7 },
    .{ .k = "copy", .v = 0x00A9 },
    .{ .k = "reg", .v = 0x00AE },
    .{ .k = "trade", .v = 0x2122 },
    .{ .k = "times", .v = 0x00D7 },
    .{ .k = "divide", .v = 0x00F7 },
    .{ .k = "laquo", .v = 0x00AB },
    .{ .k = "raquo", .v = 0x00BB },
    .{ .k = "sect", .v = 0x00A7 },
    .{ .k = "para", .v = 0x00B6 },
    .{ .k = "ensp", .v = 0x2002 },
    .{ .k = "emsp", .v = 0x2003 },
    .{ .k = "thinsp", .v = 0x2009 },
    .{ .k = "zwnj", .v = 0x200C },
    .{ .k = "zwj", .v = 0x200D },
    .{ .k = "lrm", .v = 0x200E },
    .{ .k = "rlm", .v = 0x200F },
};

const max_nesting: usize = 128;

pub fn parse(arena: *FixedArena, input: []const u8) arena_mod.Error!Document {
    var nodes: FixedArena.List(Node) = .{};
    var style_blocks: FixedArena.List([]const u8) = .{};
    var stylesheet_hrefs: FixedArena.List([]const u8) = .{};

    try nodes.append(arena, .{ .kind = .document });
    var stack: [max_nesting]NodeIndex = undefined;
    stack[0] = 0;
    var depth: usize = 1;

    var body_idx: NodeIndex = none;
    var tok = Tokenizer.init(input);

    while (true) {
        const token = try tok.next(arena);
        switch (token.kind) {
            .eof => break,
            .start_tag => {
                implicitClose(&nodes, &stack, &depth, token.tag);

                const parent_idx = stack[depth - 1];
                const new_idx: NodeIndex = std.math.cast(NodeIndex, nodes.items.len) orelse return error.OutOfMemory;
                if (new_idx == none) return error.OutOfMemory;
                try nodes.append(arena, .{
                    .kind = .element,
                    .tag = token.tag,
                    .tag_name = token.name,
                    .attrs = token.attrs,
                    .parent = parent_idx,
                });
                linkChild(&nodes, parent_idx, new_idx);

                if (token.tag == .body and body_idx == none) {
                    body_idx = new_idx;
                }
                if (token.tag == .link) {
                    const el = &nodes.items[new_idx];
                    if (el.getAttr("rel")) |rel| {
                        if (xhtmlEqlCI(std.mem.trim(u8, rel, " \t"), "stylesheet")) {
                            if (el.getAttr("href")) |href| {
                                if (href.len > 0) try stylesheet_hrefs.append(arena, href);
                            }
                        }
                    }
                }

                if (!token.self_closing and depth < max_nesting) {
                    stack[depth] = new_idx;
                    depth += 1;
                }
            },
            .end_tag => {
                var match_pos: ?usize = null;
                var d: usize = depth;
                while (d > 1) {
                    d -= 1;
                    const n = &nodes.items[stack[d]];
                    if ((token.tag != .unknown and n.tag == token.tag) or
                        (token.tag == .unknown and xhtmlEqlCI(n.tag_name, token.name)))
                    {
                        match_pos = d;
                        break;
                    }
                }
                if (match_pos) |pos| {
                    depth = pos;
                }
            },
            .text => {
                if (token.text.len == 0) continue;
                const parent_idx = stack[depth - 1];
                const parent = &nodes.items[parent_idx];
                if (parent.tag == .style) {
                    try style_blocks.append(arena, token.text);
                    continue;
                }
                if (parent.tag == .script) continue;

                const new_idx: NodeIndex = std.math.cast(NodeIndex, nodes.items.len) orelse return error.OutOfMemory;
                if (new_idx == none) return error.OutOfMemory;
                try nodes.append(arena, .{
                    .kind = .text,
                    .text = token.text,
                    .parent = parent_idx,
                });
                linkChild(&nodes, parent_idx, new_idx);
            },
        }
    }

    return .{
        .nodes = nodes.items,
        .root = 0,
        .body = if (body_idx != none) body_idx else 0,
        .style_blocks = style_blocks.items,
        .stylesheet_hrefs = stylesheet_hrefs.items,
    };
}

fn linkChild(nodes: *FixedArena.List(Node), parent_idx: NodeIndex, child_idx: NodeIndex) void {
    const parent = &nodes.items[parent_idx];
    if (parent.first_child == none) {
        parent.first_child = child_idx;
        parent.last_child = child_idx;
    } else {
        const prev = parent.last_child;
        nodes.items[prev].next_sibling = child_idx;
        nodes.items[child_idx].prev_sibling = prev;
        parent.last_child = child_idx;
    }
}

fn implicitClose(nodes: *FixedArena.List(Node), stack: *[max_nesting]NodeIndex, depth: *usize, incoming: Tag) void {
    if (depth.* <= 1) return;
    const top_tag = nodes.items[stack[depth.* - 1]].tag;
    if (top_tag == .p and isPCloser(incoming)) {
        depth.* -= 1;
    } else if (top_tag == .li and incoming == .li) {
        depth.* -= 1;
    } else if ((top_tag == .td or top_tag == .th) and (incoming == .td or incoming == .th or incoming == .tr)) {
        depth.* -= 1;
    } else if (top_tag == .tr and incoming == .tr) {
        depth.* -= 1;
    }
}

fn isPCloser(tag: Tag) bool {
    return switch (tag) {
        .p, .div, .section, .article, .header, .footer, .nav, .aside, .main, .blockquote, .pre, .ul, .ol, .dl, .hr, .table, .h1, .h2, .h3, .h4, .h5, .h6 => true,
        else => false,
    };
}

test "parse XHTML with entities, style, link, and implicit close" {
    var buf: [16384]u8 align(8) = undefined;
    var a = FixedArena.init(&buf);
    const html =
        \\<?xml version="1.0" encoding="utf-8"?>
        \\<!DOCTYPE html>
        \\<html xmlns="http://www.w3.org/1999/xhtml">
        \\<head>
        \\  <link rel="stylesheet" href="styles/main.css"/>
        \\  <style>p { color: #333; }</style>
        \\</head>
        \\<body>
        \\  <p id="p1" class="lead intro">Hello &amp; welcome&#8212;soft&shy;hyphen&#x21;
        \\  <p>Second paragraph</p>
        \\</body>
        \\</html>
    ;
    const doc = try parse(&a, html);
    try std.testing.expectEqual(@as(usize, 1), doc.style_blocks.len);
    try std.testing.expectEqualStrings("p { color: #333; }", doc.style_blocks[0]);
    try std.testing.expectEqual(@as(usize, 1), doc.stylesheet_hrefs.len);
    try std.testing.expectEqualStrings("styles/main.css", doc.stylesheet_hrefs[0]);

    const body = doc.node(doc.body);
    try std.testing.expectEqual(Tag.body, body.tag);
    var child = body.first_child;
    var p_count: usize = 0;
    while (child != none) {
        const n = doc.node(child);
        if (n.kind == .element and n.tag == .p) {
            p_count += 1;
            if (p_count == 1) {
                const node_id = n.id() orelse return error.TestUnexpectedResult;
                try std.testing.expectEqualStrings("p1", node_id);
                try std.testing.expect(n.hasClass("lead"));
                try std.testing.expect(n.hasClass("intro"));
                const txt = doc.node(n.first_child).text;
                try std.testing.expect(std.mem.indexOf(u8, txt, "Hello & welcome\u{2014}soft\u{00AD}hyphen!") != null);
            }
        }
        child = n.next_sibling;
    }
    try std.testing.expectEqual(@as(usize, 2), p_count);
}
