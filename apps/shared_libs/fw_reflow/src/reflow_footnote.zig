// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Footnote/endnote link recognition (`epub:type="noteref"`) and inline popup
//! preview card extraction (RA8FW-1778).
//!
//! Pure freestanding Zig, zero heap allocation.
//! - Recognizes EPUB 3 `epub:type="noteref"`, DPUB-ARIA `role="doc-noteref"`,
//!   and optional EPUB 2 footnote link conventions (`class="footnote-ref"` / `<sup><a>`).
//! - Resolves local (`#fn1`) and cross-chapter (`notes.xhtml#en3`) footnote/endnote
//!   targets (`<aside epub:type="footnote|endnote|rearnote">`, `role="doc-footnote"`,
//!   or any container carrying `id="..."`).
//! - Extracts clean plain-text preview cards (stripping nested HTML tags & backlinks,
//!   decoding XML/HTML entities, normalizing whitespace, truncating cleanly on a
//!   UTF-8 word boundary with `"…"`).
//! - Computes viewport-clamped popup card geometry anchored above/below a tapped link.

const std = @import("std");

pub const NoteKind = enum(u2) {
    footnote = 0,
    endnote = 1,
    rearnote = 2,
    unknown = 3,
};

/// Recognized footnote/endnote reference link in XHTML markup.
pub const NoteRef = struct {
    href: []const u8,
    target_file: []const u8,
    target_id: []const u8,
    label: []const u8,
    tag_start: usize,
    tag_end: usize,
    is_cross_chapter: bool,
    is_semantic_noteref: bool,
};

/// Geometry of an inline popup preview card clamped inside the viewport.
pub const PopupRect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    arrow_x: i32,
    placed_above: bool,
};

pub const PreviewConfig = struct {
    max_chars: usize = 240,
    max_width_px: i32 = 340,
    min_width_px: i32 = 160,
    char_width_px: i32 = 8,
    line_height_px: i32 = 20,
    pad_x: i32 = 12,
    pad_y: i32 = 10,
    anchor_gap_px: i32 = 8,
    viewport_margin_px: i32 = 12,
};

/// Extracted footnote popup preview card.
pub const FootnotePreview = struct {
    target_id: []const u8,
    note_kind: NoteKind,
    text: []const u8,
    line_count: u16,
    truncated: bool,
};

/// Scan XHTML markup for footnote/endnote `<a ...>` references.
/// When `include_epub2_heuristics` is true, also accepts links inside `<sup>`
/// or with `class` containing `"footnote"`/`"noteref"` that target a `#fragment`.
pub fn scanNoteRefs(
    xhtml: []const u8,
    include_epub2_heuristics: bool,
    out_refs: []NoteRef,
) usize {
    var count: usize = 0;
    var i: usize = 0;
    var sup_depth: usize = 0;

    while (i < xhtml.len and count < out_refs.len) {
        const lt = std.mem.indexOfScalarPos(u8, xhtml, i, '<') orelse break;
        const gt = std.mem.indexOfScalarPos(u8, xhtml, lt + 1, '>') orelse break;
        const body = trimWs(xhtml[lt + 1 .. gt]);

        if (isTagNamed(body, "sup")) {
            sup_depth += 1;
            i = gt + 1;
            continue;
        }
        if (body.len > 1 and body[0] == '/' and isTagNamed(body[1..], "sup")) {
            if (sup_depth > 0) sup_depth -= 1;
            i = gt + 1;
            continue;
        }

        if (isTagNamed(body, "a")) {
            const close_a = findTagClose(xhtml, gt + 1, "a") orelse TagSpan{ .start = gt + 1, .end = gt + 1 };
            const href = findAttrValue(body, "href") orelse {
                i = close_a.end;
                continue;
            };
            const epub_type = findAttrValue(body, "epub:type") orelse "";
            const role = findAttrValue(body, "role") orelse "";
            const class_attr = findAttrValue(body, "class") orelse "";

            const is_semantic = hasTokenIgnoreCase(epub_type, "noteref") or
                hasTokenIgnoreCase(role, "doc-noteref");
            const has_frag = std.mem.indexOfScalar(u8, href, '#') != null;
            const is_heuristic = include_epub2_heuristics and has_frag and
                (sup_depth > 0 or containsIgnoreCase(class_attr, "noteref") or containsIgnoreCase(class_attr, "footnote"));

            if (is_semantic or is_heuristic) {
                const split = splitHref(href);
                if (split.frag.len > 0) {
                    const label = trimWs(stripOuterTags(xhtml[gt + 1 .. close_a.start]));
                    out_refs[count] = .{
                        .href = href,
                        .target_file = split.file,
                        .target_id = split.frag,
                        .label = label,
                        .tag_start = lt,
                        .tag_end = close_a.end,
                        .is_cross_chapter = split.file.len > 0,
                        .is_semantic_noteref = is_semantic,
                    };
                    count += 1;
                }
            }
            i = close_a.end;
            continue;
        }

        i = gt + 1;
    }
    return count;
}

/// Locate the footnote/endnote element with `id="<target_id>"` inside `xhtml`,
/// clean its content into `out_text_buf`, and return a `FootnotePreview`.
pub fn extractPreviewCard(
    xhtml: []const u8,
    target_id: []const u8,
    cfg: PreviewConfig,
    out_text_buf: []u8,
) ?FootnotePreview {
    if (target_id.len == 0 or out_text_buf.len == 0) return null;

    const elem = findElementById(xhtml, target_id) orelse return null;
    const cleaned = cleanHtmlIntoBuffer(elem.inner, cfg.max_chars, out_text_buf);
    if (cleaned.len == 0) return null;

    const text = out_text_buf[0..cleaned.len];
    const inner_w = @max(cfg.max_width_px - cfg.pad_x * 2, cfg.char_width_px);
    const lines = countPreviewLines(text, inner_w, cfg.char_width_px);

    return .{
        .target_id = target_id,
        .note_kind = elem.kind,
        .text = text,
        .line_count = @intCast(@min(lines, std.math.maxInt(u16))),
        .truncated = cleaned.truncated,
    };
}

/// Compute viewport-clamped popup card placement anchored to a tapped link rect
/// `(tap_x, tap_y, tap_w, tap_h)` inside `(viewport_w, viewport_h)`.
pub fn computePopupRect(
    preview: FootnotePreview,
    tap_x: i32,
    tap_y: i32,
    tap_w: i32,
    tap_h: i32,
    viewport_w: i32,
    viewport_h: i32,
    cfg: PreviewConfig,
) PopupRect {
    const max_w = @min(cfg.max_width_px, @max(viewport_w - cfg.viewport_margin_px * 2, cfg.min_width_px));
    const est64: i64 = @as(i64, @intCast(countCodepoints(preview.text))) * @as(i64, @max(cfg.char_width_px, 1)) + @as(i64, cfg.pad_x) * 2;
    const min_w: i64 = @min(cfg.min_width_px, max_w);
    const card_w: i32 = @intCast(std.math.clamp(est64, min_w, @as(i64, max_w)));
    const inner_w = @max(card_w - cfg.pad_x * 2, cfg.char_width_px);
    const lines: i32 = @intCast(countPreviewLines(preview.text, inner_w, cfg.char_width_px));
    const card_h = lines * cfg.line_height_px + cfg.pad_y * 2;

    const anchor_cx = tap_x + @divTrunc(tap_w, 2);
    const min_x = cfg.viewport_margin_px;
    const max_x = @max(min_x, viewport_w - cfg.viewport_margin_px - card_w);
    const card_x = std.math.clamp(anchor_cx - @divTrunc(card_w, 2), min_x, max_x);

    // Prefer placing below the tapped link; flip above if bottom would overflow viewport.
    const below_y = tap_y + tap_h + cfg.anchor_gap_px;
    const above_y = tap_y - cfg.anchor_gap_px - card_h;
    var placed_above = false;
    var card_y = below_y;
    if (below_y + card_h > viewport_h - cfg.viewport_margin_px and above_y >= cfg.viewport_margin_px) {
        card_y = above_y;
        placed_above = true;
    } else {
        const max_y = @max(cfg.viewport_margin_px, viewport_h - cfg.viewport_margin_px - card_h);
        card_y = std.math.clamp(below_y, cfg.viewport_margin_px, max_y);
    }

    const arrow_x = std.math.clamp(anchor_cx, card_x + 12, @max(card_x + 12, card_x + card_w - 12));
    return .{
        .x = card_x,
        .y = card_y,
        .w = card_w,
        .h = card_h,
        .arrow_x = arrow_x,
        .placed_above = placed_above,
    };
}

// Internal helpers

const FoundElement = struct {
    kind: NoteKind,
    inner: []const u8,
};

fn findElementById(xhtml: []const u8, target_id: []const u8) ?FoundElement {
    var i: usize = 0;
    while (i < xhtml.len) {
        const lt = std.mem.indexOfScalarPos(u8, xhtml, i, '<') orelse return null;
        const gt = std.mem.indexOfScalarPos(u8, xhtml, lt + 1, '>') orelse return null;
        const body = trimWs(xhtml[lt + 1 .. gt]);
        if (body.len == 0 or body[0] == '/' or body[0] == '!' or body[0] == '?') {
            i = gt + 1;
            continue;
        }
        if (findAttrValue(body, "id")) |id_val| {
            if (std.mem.eql(u8, id_val, target_id)) {
                const tag_name = extractTagName(body);
                const end_span = findMatchingClose(xhtml, gt + 1, tag_name);
                const inner = xhtml[gt + 1 .. end_span.start];
                return .{
                    .kind = classifyNoteKind(body),
                    .inner = inner,
                };
            }
        }
        i = gt + 1;
    }
    return null;
}

fn classifyNoteKind(tag_body: []const u8) NoteKind {
    const epub_type = findAttrValue(tag_body, "epub:type") orelse "";
    const role = findAttrValue(tag_body, "role") orelse "";
    if (hasTokenIgnoreCase(epub_type, "footnote") or hasTokenIgnoreCase(role, "doc-footnote")) return .footnote;
    if (hasTokenIgnoreCase(epub_type, "endnote") or hasTokenIgnoreCase(role, "doc-endnote")) return .endnote;
    if (hasTokenIgnoreCase(epub_type, "rearnote") or hasTokenIgnoreCase(role, "doc-rearnote")) return .rearnote;
    return .unknown;
}

fn findMatchingClose(xhtml: []const u8, from: usize, tag_name: []const u8) TagSpan {
    var depth: usize = 1;
    var i = from;
    while (i < xhtml.len) {
        const lt = std.mem.indexOfScalarPos(u8, xhtml, i, '<') orelse break;
        const gt = std.mem.indexOfScalarPos(u8, xhtml, lt + 1, '>') orelse break;
        const body = trimWs(xhtml[lt + 1 .. gt]);
        if (body.len > 0 and body[0] == '/') {
            if (isTagNamed(body[1..], tag_name)) {
                depth -= 1;
                if (depth == 0) return .{ .start = lt, .end = gt + 1 };
            }
        } else if (body.len > 0 and body[body.len - 1] != '/' and isTagNamed(body, tag_name)) {
            depth += 1;
        }
        i = gt + 1;
    }
    return .{ .start = xhtml.len, .end = xhtml.len };
}

fn cleanHtmlIntoBuffer(inner: []const u8, max_chars: usize, out_buf: []u8) struct { len: usize, truncated: bool } {
    var dst: usize = 0;
    var chars_written: usize = 0;
    var last_ws = true;
    var truncated = false;
    var i: usize = 0;

    while (i < inner.len) {
        if (inner[i] == '<') {
            const gt = std.mem.indexOfScalarPos(u8, inner, i + 1, '>') orelse break;
            const body = trimWs(inner[i + 1 .. gt]);
            // Skip backlink anchors (`role="doc-backlink"`, `epub:type="backlink"`, `class="footnote-back"`).
            if (isTagNamed(body, "a") and isBacklinkTag(body)) {
                if (findTagClose(inner, gt + 1, "a")) |c| {
                    i = c.end;
                    continue;
                }
            }
            // Insert space on block boundaries (`</p>`, `<br/>`) so sentences don't glue together.
            if (!last_ws and (isTagNamed(body, "br") or (body.len > 1 and body[0] == '/' and isTagNamed(body[1..], "p")))) {
                if (dst < out_buf.len and chars_written < max_chars) {
                    out_buf[dst] = ' ';
                    dst += 1;
                    chars_written += 1;
                    last_ws = true;
                }
            }
            i = gt + 1;
            continue;
        }

        // Decode entity or UTF-8 char.
        var cp: u21 = 0;
        if (inner[i] == '&') {
            const ent = decodeEntity(inner, i);
            cp = ent.cp;
            i = ent.next;
        } else {
            const seq = std.unicode.utf8ByteSequenceLength(inner[i]) catch 1;
            if (seq <= inner.len - i) {
                cp = std.unicode.utf8Decode(inner[i .. i + seq]) catch inner[i];
                i += seq;
            } else {
                cp = inner[i];
                i += 1;
            }
        }

        // Strip standalone backlink glyphs (`↩` U+21A9, `↑` U+2191).
        if (cp == 0x21A9 or cp == 0x2191) continue;

        if (cp == ' ' or cp == '\t' or cp == '\n' or cp == '\r' or cp == 0x00A0) {
            if (!last_ws) {
                if (chars_written >= max_chars or dst >= out_buf.len) {
                    truncated = true;
                    break;
                }
                out_buf[dst] = ' ';
                dst += 1;
                chars_written += 1;
                last_ws = true;
            }
            continue;
        }

        var enc: [4]u8 = undefined;
        const enc_len = std.unicode.utf8Encode(cp, &enc) catch continue;
        if (chars_written >= max_chars or enc_len > out_buf.len - dst) {
            truncated = true;
            break;
        }
        @memcpy(out_buf[dst .. dst + enc_len], enc[0..enc_len]);
        dst += enc_len;
        chars_written += 1;
        last_ws = false;
    }

    // Trim trailing space.
    while (dst > 0 and out_buf[dst - 1] == ' ') : (dst -= 1) {}

    // If truncated, backtrack to a clean word boundary and append UTF-8 ellipsis.
    if (truncated) {
        const ellipsis = "\xE2\x80\xA6"; // U+2026
        var cut = dst;
        while (cut > 0 and out_buf[cut - 1] != ' ' and (dst - cut) < 24) : (cut -= 1) {}
        if (cut > 0 and out_buf[cut - 1] == ' ') {
            while (cut > 0 and out_buf[cut - 1] == ' ') : (cut -= 1) {}
            dst = cut;
        }
        // Make room for 3-byte ellipsis if buffer is full.
        while (ellipsis.len > out_buf.len - dst and dst > 0) {
            dst -= 1;
            while (dst > 0 and (out_buf[dst] & 0xC0) == 0x80) : (dst -= 1) {}
        }
        if (ellipsis.len <= out_buf.len - dst) {
            @memcpy(out_buf[dst .. dst + ellipsis.len], ellipsis);
            dst += ellipsis.len;
        }
    }

    return .{ .len = dst, .truncated = truncated };
}

fn isBacklinkTag(body: []const u8) bool {
    const role = findAttrValue(body, "role") orelse "";
    const et = findAttrValue(body, "epub:type") orelse "";
    const cls = findAttrValue(body, "class") orelse "";
    return hasTokenIgnoreCase(role, "doc-backlink") or
        hasTokenIgnoreCase(et, "backlink") or
        containsIgnoreCase(cls, "backlink") or
        containsIgnoreCase(cls, "footnote-back");
}

fn decodeEntity(s: []const u8, amp_pos: usize) struct { cp: u21, next: usize } {
    const semi = std.mem.indexOfScalarPos(u8, s, amp_pos + 1, ';') orelse return .{ .cp = '&', .next = amp_pos + 1 };
    if (semi - amp_pos > 12) return .{ .cp = '&', .next = amp_pos + 1 };
    const name = s[amp_pos + 1 .. semi];
    if (std.mem.eql(u8, name, "amp")) return .{ .cp = '&', .next = semi + 1 };
    if (std.mem.eql(u8, name, "lt")) return .{ .cp = '<', .next = semi + 1 };
    if (std.mem.eql(u8, name, "gt")) return .{ .cp = '>', .next = semi + 1 };
    if (std.mem.eql(u8, name, "quot")) return .{ .cp = '"', .next = semi + 1 };
    if (std.mem.eql(u8, name, "apos")) return .{ .cp = '\'', .next = semi + 1 };
    if (std.mem.eql(u8, name, "nbsp")) return .{ .cp = ' ', .next = semi + 1 };
    if (std.mem.eql(u8, name, "mdash")) return .{ .cp = 0x2014, .next = semi + 1 };
    if (std.mem.eql(u8, name, "ndash")) return .{ .cp = 0x2013, .next = semi + 1 };
    if (name.len >= 2 and name[0] == '#') {
        const is_hex = name[1] == 'x' or name[1] == 'X';
        const digits = if (is_hex) name[2..] else name[1..];
        const parsed = std.fmt.parseInt(u21, digits, if (is_hex) 16 else 10) catch return .{ .cp = '&', .next = amp_pos + 1 };
        return .{ .cp = parsed, .next = semi + 1 };
    }
    return .{ .cp = '&', .next = amp_pos + 1 };
}

fn splitHref(href: []const u8) struct { file: []const u8, frag: []const u8 } {
    if (std.mem.indexOfScalar(u8, href, '#')) |hash| {
        return .{ .file = href[0..hash], .frag = href[hash + 1 ..] };
    }
    return .{ .file = href, .frag = &.{} };
}

fn countPreviewLines(text: []const u8, inner_w: i32, char_w: i32) usize {
    const max_cols: usize = @intCast(@max(@divTrunc(inner_w, @max(char_w, 1)), 1));
    var lines: usize = 1;
    var col: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        while (i < text.len and text[i] == ' ') : (i += 1) {}
        if (i >= text.len) break;
        var w_chars: usize = 0;
        while (i < text.len and text[i] != ' ') {
            const seq = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
            i += @min(seq, text.len - i);
            w_chars += 1;
        }
        if (col > 0 and col + 1 + w_chars > max_cols) {
            lines += 1;
            col = w_chars;
        } else {
            col += (if (col > 0) @as(usize, 1) else 0) + w_chars;
        }
        while (col > max_cols) {
            lines += 1;
            col -= max_cols;
        }
    }
    return lines;
}

fn countCodepoints(s: []const u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        const seq = std.unicode.utf8ByteSequenceLength(s[i]) catch 1;
        i += @min(seq, s.len - i);
        n += 1;
    }
    return n;
}

const TagSpan = struct { start: usize, end: usize };

fn findTagClose(html: []const u8, from: usize, name: []const u8) ?TagSpan {
    var i = from;
    while (i < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, i, '<') orelse return null;
        const gt = std.mem.indexOfScalarPos(u8, html, lt + 1, '>') orelse return null;
        const body = trimWs(html[lt + 1 .. gt]);
        if (body.len > 0 and body[0] == '/' and isTagNamed(body[1..], name)) {
            return .{ .start = lt, .end = gt + 1 };
        }
        i = gt + 1;
    }
    return null;
}

fn extractTagName(body: []const u8) []const u8 {
    var end: usize = 0;
    while (end < body.len and !isWs(body[end]) and body[end] != '/') : (end += 1) {}
    return body[0..end];
}

fn isTagNamed(body: []const u8, name: []const u8) bool {
    const trimmed = trimWs(body);
    if (trimmed.len < name.len) return false;
    for (0..name.len) |k| {
        if (toLower(trimmed[k]) != name[k]) return false;
    }
    if (trimmed.len == name.len) return true;
    const nxt = trimmed[name.len];
    return isWs(nxt) or nxt == '/';
}

fn findAttrValue(tag: []const u8, attr_name: []const u8) ?[]const u8 {
    if (attr_name.len > std.math.maxInt(usize) - 2 or tag.len < attr_name.len + 2) return null;
    var i: usize = 0;
    while (i < tag.len - attr_name.len) : (i += 1) {
        var matched = true;
        for (0..attr_name.len) |k| {
            if (toLower(tag[i + k]) != attr_name[k]) {
                matched = false;
                break;
            }
        }
        if (!matched) continue;
        if (i > 0 and isAttrChar(tag[i - 1])) continue;
        var j = i + attr_name.len;
        while (j < tag.len and isWs(tag[j])) : (j += 1) {}
        if (j >= tag.len or tag[j] != '=') continue;
        j += 1;
        while (j < tag.len and isWs(tag[j])) : (j += 1) {}
        if (j >= tag.len) return null;
        if (tag[j] == '"' or tag[j] == '\'') {
            const q = tag[j];
            j += 1;
            const end = std.mem.indexOfScalarPos(u8, tag, j, q) orelse tag.len;
            return tag[j..end];
        }
        const start = j;
        while (j < tag.len and !isWs(tag[j]) and tag[j] != '>') : (j += 1) {}
        return tag[start..j];
    }
    return null;
}

fn stripOuterTags(s: []const u8) []const u8 {
    var out = s;
    while (out.len > 0 and out[0] == '<') {
        const gt = std.mem.indexOfScalar(u8, out, '>') orelse break;
        out = out[gt + 1 ..];
    }
    while (out.len > 0 and out[out.len - 1] == '>') {
        const lt = std.mem.lastIndexOfScalar(u8, out, '<') orelse break;
        out = out[0..lt];
    }
    return out;
}

fn hasTokenIgnoreCase(attr: []const u8, tok: []const u8) bool {
    var i: usize = 0;
    while (i < attr.len) {
        while (i < attr.len and isWs(attr[i])) : (i += 1) {}
        const start = i;
        while (i < attr.len and !isWs(attr[i])) : (i += 1) {}
        if (i > start and eqlIgnoreCase(attr[start..i], tok)) return true;
    }
    return false;
}

inline fn isWs(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

inline fn toLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

inline fn isAttrChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '-' or c == '_' or c == ':';
}

fn trimWs(s: []const u8) []const u8 {
    var a: usize = 0;
    var b: usize = s.len;
    while (a < b and isWs(s[a])) : (a += 1) {}
    while (b > a and isWs(s[b - 1])) : (b -= 1) {}
    return s[a..b];
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (toLower(ca) != toLower(cb)) return false;
    }
    return true;
}

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (haystack.len < needle.len) return false;
    var i: usize = 0;
    while (i <= haystack.len - needle.len) : (i += 1) {
        if (eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

test "reflow_footnote guards tiny output buffer, truncated utf8 and popup width overflow" {
    const testing = std.testing;
    const xhtml = "<aside id=\"fn1\" epub:type=\"footnote\">hello world\xE2\x80</aside>";
    var tiny: [2]u8 = undefined;
    // Truncated output in a 2-byte buffer cannot fit 3-byte ellipsis -> returns null cleanly.
    try testing.expect(extractPreviewCard(xhtml, "fn1", .{ .max_chars = 10 }, &tiny) == null);

    var buf: [64]u8 = undefined;
    const card = extractPreviewCard(xhtml, "fn1", .{}, &buf) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(NoteKind.footnote, card.note_kind);
    const rect = computePopupRect(card, 10, 10, 20, 20, 480, 640, .{ .char_width_px = 100_000_000 });
    try testing.expect(rect.w <= 340);
}
