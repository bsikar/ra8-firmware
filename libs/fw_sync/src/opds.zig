//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1788: Pure-Zig Atom (RFC 4287) and OPDS Catalog 1.2 XML feed parser
//! with zero heap allocation. Supports navigation and acquisition feeds,
//! pagination links, facets, OpenSearch 1.1 description parsing & template
//! expansion, and cover/thumbnail link extraction.

const std = @import("std");
const http = @import("http.zig");

pub const max_entry_links: usize = 12;
pub const max_entry_categories: usize = 8;
pub const max_feed_facets: usize = 16;

pub const OpdsError = error{
    MalformedXml,
    UnexpectedEof,
    ArenaExhausted,
    BufferTooSmall,
    NotAnAtomFeed,
    MissingSearchTemplate,
    InvalidUrl,
};

/// Bump arena over caller-provided scratch memory for entity-decoded strings.
pub const TextArena = struct {
    buf: []u8,
    pos: usize = 0,

    pub fn init(buf: []u8) TextArena {
        return .{ .buf = buf, .pos = 0 };
    }

    pub fn allocDecodeXml(self: *TextArena, raw: []const u8) OpdsError![]const u8 {
        const trimmed = std.mem.trim(u8, raw, " \t\r\n");
        if (trimmed.len == 0) return "";
        const out = decodeXmlEntities(trimmed, self.buf[self.pos..]) catch return error.ArenaExhausted;
        self.pos += out.len;
        return out;
    }

    pub fn allocCopy(self: *TextArena, raw: []const u8) OpdsError![]const u8 {
        if (raw.len == 0) return "";
        if (self.pos + raw.len > self.buf.len) return error.ArenaExhausted;
        const dst = self.buf[self.pos .. self.pos + raw.len];
        @memcpy(dst, raw);
        self.pos += raw.len;
        return dst;
    }
};

/// Classification of OPDS / Atom link relations.
pub const LinkKind = enum {
    navigation,
    subsection,
    acquisition,
    acquisition_open_access,
    acquisition_borrow,
    acquisition_buy,
    acquisition_sample,
    acquisition_subscribe,
    image,
    thumbnail,
    search,
    self,
    start,
    next,
    previous,
    first,
    last,
    up,
    facet,
    alternate,
    other,

    pub fn isAcquisition(self: LinkKind) bool {
        return switch (self) {
            .acquisition,
            .acquisition_open_access,
            .acquisition_borrow,
            .acquisition_buy,
            .acquisition_sample,
            .acquisition_subscribe,
            => true,
            else => false,
        };
    }
};

/// Single Atom/OPDS `<link>` element.
pub const Link = struct {
    rel: []const u8 = "",
    href: []const u8 = "",
    media_type: []const u8 = "",
    title: []const u8 = "",
    kind: LinkKind = .other,
    length: ?u64 = null,
    facet_group: []const u8 = "",
    active_facet: bool = false,
    count: ?u32 = null,
};

/// Atom `<category>` tag.
pub const Category = struct {
    term: []const u8 = "",
    label: []const u8 = "",
    scheme: []const u8 = "",
};

/// Parsed Atom/OPDS `<entry>`.
pub const Entry = struct {
    id: []const u8 = "",
    title: []const u8 = "",
    summary: []const u8 = "",
    content: []const u8 = "",
    updated: []const u8 = "",
    published: []const u8 = "",
    author_name: []const u8 = "",
    author_uri: []const u8 = "",
    language: []const u8 = "",
    publisher: []const u8 = "",
    issued: []const u8 = "",
    identifier: []const u8 = "",
    cover_href: []const u8 = "",
    cover_type: []const u8 = "",
    thumbnail_href: []const u8 = "",
    thumbnail_type: []const u8 = "",
    links: [max_entry_links]Link = @splat(.{}),
    link_count: usize = 0,
    categories: [max_entry_categories]Category = @splat(.{}),
    category_count: usize = 0,

    pub fn linkSlice(self: *const Entry) []const Link {
        return self.links[0..self.link_count];
    }

    pub fn categorySlice(self: *const Entry) []const Category {
        return self.categories[0..self.category_count];
    }

    pub fn hasAcquisition(self: *const Entry) bool {
        for (self.linkSlice()) |lnk| {
            if (lnk.kind.isAcquisition()) return true;
        }
        return false;
    }

    /// Return the first navigation or subsection link href, if any.
    pub fn navigationHref(self: *const Entry) ?[]const u8 {
        for (self.linkSlice()) |lnk| {
            if (lnk.kind == .navigation or lnk.kind == .subsection) {
                if (lnk.href.len > 0) return lnk.href;
            }
        }
        for (self.linkSlice()) |lnk| {
            if (http.asciiContainsIgnoreCase(lnk.media_type, "application/atom+xml") and lnk.href.len > 0) {
                return lnk.href;
            }
        }
        return null;
    }

    /// Pick the best acquisition link matching `preferred_media_types` in order,
    /// falling back to the first available acquisition link.
    pub fn preferredAcquisition(self: *const Entry, preferred_media_types: []const []const u8) ?Link {
        for (preferred_media_types) |wanted| {
            for (self.linkSlice()) |lnk| {
                if (lnk.kind.isAcquisition() and http.asciiContainsIgnoreCase(lnk.media_type, wanted)) {
                    return lnk;
                }
            }
        }
        for (self.linkSlice()) |lnk| {
            if (lnk.kind.isAcquisition() and lnk.href.len > 0) return lnk;
        }
        return null;
    }
};

/// Feed-level navigation, pagination, and OpenSearch links.
pub const FeedLinks = struct {
    self_href: []const u8 = "",
    start_href: []const u8 = "",
    next_href: []const u8 = "",
    prev_href: []const u8 = "",
    first_href: []const u8 = "",
    last_href: []const u8 = "",
    up_href: []const u8 = "",
    search_href: []const u8 = "",
    search_type: []const u8 = "",

    pub fn isOpenSearchDescription(self: *const FeedLinks) bool {
        return http.asciiContainsIgnoreCase(self.search_type, "opensearchdescription+xml");
    }
};

/// Feed-level metadata extracted from `<feed>`.
pub const FeedMeta = struct {
    id: []const u8 = "",
    title: []const u8 = "",
    subtitle: []const u8 = "",
    updated: []const u8 = "",
    author_name: []const u8 = "",
    icon: []const u8 = "",
    links: FeedLinks = .{},
    facets: [max_feed_facets]Link = @splat(.{}),
    facet_count: usize = 0,
    total_results: ?u32 = null,
    items_per_page: ?u32 = null,
    start_index: ?u32 = null,

    pub fn facetSlice(self: *const FeedMeta) []const Link {
        return self.facets[0..self.facet_count];
    }
};

/// OPDS 1.2 feed kind inferred from parsed entries.
pub const FeedKind = enum {
    empty,
    navigation,
    acquisition,
    mixed,
};

/// Result of parsing an OPDS/Atom feed.
pub const ParsedFeed = struct {
    kind: FeedKind = .empty,
    meta: FeedMeta = .{},
    entries_parsed: usize = 0,
    entries_total: usize = 0,
};

/// Parsed OpenSearch 1.1 description XML (`<OpenSearchDescription>`).
pub const OpenSearchDescription = struct {
    short_name: []const u8 = "",
    description: []const u8 = "",
    template: []const u8 = "",
    media_type: []const u8 = "",
};

/// Parse an Atom/OPDS 1.2 XML feed into `out_entries`, storing decoded text
/// inside caller-provided `arena_buf`.
pub fn parseFeed(xml: []const u8, arena_buf: []u8, out_entries: []Entry) OpdsError!ParsedFeed {
    const Capture = struct {
        dst: []Entry,
        filled: usize = 0,
        fn onEntry(ctx: *anyopaque, entry: *const Entry) bool {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (self.filled < self.dst.len) {
                self.dst[self.filled] = entry.*;
                self.filled += 1;
            }
            return true;
        }
    };
    var cap: Capture = .{ .dst = out_entries };
    var res = try parseFeedStreaming(xml, arena_buf, Capture.onEntry, &cap);
    res.entries_parsed = cap.filled;
    return res;
}

/// Stream-parse an Atom/OPDS 1.2 XML feed, invoking `entry_cb` for every
/// `<entry>` without requiring caller storage for all entries.
pub fn parseFeedStreaming(
    xml: []const u8,
    arena_buf: []u8,
    entry_cb: *const fn (ctx: *anyopaque, entry: *const Entry) bool,
    cb_ctx: *anyopaque,
) OpdsError!ParsedFeed {
    var arena = TextArena.init(arena_buf);
    var scanner = XmlScanner{ .src = xml };
    var result: ParsedFeed = .{};

    var saw_feed = false;
    var in_feed = false;
    var in_entry = false;
    var in_author = false;
    var current_entry: Entry = .{};
    var current_tag_buf: [64]u8 = undefined;
    var current_tag_len: usize = 0;
    var acq_entries: usize = 0;
    var nav_entries: usize = 0;
    var stop_early = false;

    while (try scanner.next()) |tok| {
        switch (tok) {
            .start_tag => |tag| {
                const local = stripNsPrefix(tag.name);
                if (!in_feed) {
                    if (http.asciiEqlIgnoreCase(local, "feed")) {
                        saw_feed = true;
                        in_feed = true;
                    }
                    continue;
                }
                if (!in_entry) {
                    if (http.asciiEqlIgnoreCase(local, "entry")) {
                        in_entry = true;
                        in_author = false;
                        current_entry = .{};
                        current_tag_len = 0;
                    } else if (http.asciiEqlIgnoreCase(local, "author")) {
                        in_author = true;
                    } else if (http.asciiEqlIgnoreCase(local, "link")) {
                        const lnk = try parseLinkTag(tag.attrs, &arena);
                        recordFeedLink(&result.meta, lnk);
                    } else if (!tag.self_closing) {
                        current_tag_len = copyLower(&current_tag_buf, local);
                    }
                } else {
                    if (http.asciiEqlIgnoreCase(local, "author")) {
                        in_author = true;
                    } else if (http.asciiEqlIgnoreCase(local, "link")) {
                        const lnk = try parseLinkTag(tag.attrs, &arena);
                        recordEntryLink(&current_entry, lnk);
                    } else if (http.asciiEqlIgnoreCase(local, "category")) {
                        const cat = try parseCategoryTag(tag.attrs, &arena);
                        if (current_entry.category_count < max_entry_categories) {
                            current_entry.categories[current_entry.category_count] = cat;
                            current_entry.category_count += 1;
                        }
                    } else if (!tag.self_closing) {
                        current_tag_len = copyLower(&current_tag_buf, local);
                    }
                }
            },
            .end_tag => |name| {
                const local = stripNsPrefix(name);
                if (in_entry and http.asciiEqlIgnoreCase(local, "entry")) {
                    result.entries_total += 1;
                    if (current_entry.hasAcquisition()) {
                        acq_entries += 1;
                    } else if (current_entry.navigationHref() != null) {
                        nav_entries += 1;
                    }
                    if (!stop_early) {
                        if (!entry_cb(cb_ctx, &current_entry)) {
                            stop_early = true;
                        } else {
                            result.entries_parsed += 1;
                        }
                    }
                    in_entry = false;
                    in_author = false;
                    current_tag_len = 0;
                } else if (http.asciiEqlIgnoreCase(local, "author")) {
                    in_author = false;
                    current_tag_len = 0;
                } else if (http.asciiEqlIgnoreCase(local, "feed")) {
                    in_feed = false;
                    current_tag_len = 0;
                } else {
                    current_tag_len = 0;
                }
            },
            .text => |raw_text| {
                if (!in_feed or current_tag_len == 0) continue;
                const tag_name = current_tag_buf[0..current_tag_len];
                if (std.mem.trim(u8, raw_text, " \t\r\n").len == 0) continue;

                if (!in_entry) {
                    try applyFeedText(&result.meta, tag_name, in_author, raw_text, &arena);
                } else {
                    try applyEntryText(&current_entry, tag_name, in_author, raw_text, &arena);
                }
            },
        }
    }

    if (!saw_feed) return error.NotAnAtomFeed;

    result.kind = if (acq_entries > 0 and nav_entries > 0)
        .mixed
    else if (acq_entries > 0)
        .acquisition
    else if (nav_entries > 0)
        .navigation
    else
        .empty;

    return result;
}

/// Parse an OpenSearch 1.1 `<OpenSearchDescription>` XML document.
pub fn parseOpenSearchDescription(xml: []const u8, arena_buf: []u8) OpdsError!OpenSearchDescription {
    var arena = TextArena.init(arena_buf);
    var scanner = XmlScanner{ .src = xml };
    var osd: OpenSearchDescription = .{};
    var tag_buf: [64]u8 = undefined;
    var tag_len: usize = 0;
    var atom_selected = false;

    while (try scanner.next()) |tok| {
        switch (tok) {
            .start_tag => |tag| {
                const local = stripNsPrefix(tag.name);
                if (http.asciiEqlIgnoreCase(local, "Url")) {
                    var tpl: []const u8 = "";
                    var mtype: []const u8 = "";
                    var it = AttrIter{ .src = tag.attrs };
                    while (try it.next()) |attr| {
                        const aname = stripNsPrefix(attr.name);
                        if (http.asciiEqlIgnoreCase(aname, "template")) {
                            tpl = try arena.allocDecodeXml(attr.value);
                        } else if (http.asciiEqlIgnoreCase(aname, "type")) {
                            mtype = try arena.allocDecodeXml(attr.value);
                        }
                    }
                    if (tpl.len > 0) {
                        const is_atom = http.asciiContainsIgnoreCase(mtype, "application/atom+xml");
                        if (is_atom or (!atom_selected and osd.template.len == 0)) {
                            osd.template = tpl;
                            osd.media_type = mtype;
                            if (is_atom) atom_selected = true;
                        }
                    }
                } else if (!tag.self_closing) {
                    tag_len = copyLower(&tag_buf, local);
                }
            },
            .end_tag => {
                tag_len = 0;
            },
            .text => |raw| {
                if (tag_len == 0) continue;
                const tname = tag_buf[0..tag_len];
                if (std.mem.eql(u8, tname, "shortname")) {
                    osd.short_name = try arena.allocDecodeXml(raw);
                } else if (std.mem.eql(u8, tname, "description")) {
                    osd.description = try arena.allocDecodeXml(raw);
                }
            },
        }
    }

    if (osd.template.len == 0) return error.MissingSearchTemplate;
    return osd;
}

/// Expand an OpenSearch URL template (`{searchTerms}`, `{startPage?}`,
/// `{count?}`, `{startIndex?}`) into `out`, URL-encoding `query`.
pub fn expandSearchTemplate(
    template: []const u8,
    query: []const u8,
    start_page: ?u32,
    count: ?u32,
    out: []u8,
) OpdsError![]const u8 {
    var pos: usize = 0;
    var i: usize = 0;
    var enc_buf: [256]u8 = undefined;
    const encoded_query = http.urlEncode(query, &enc_buf) catch return error.BufferTooSmall;

    while (i < template.len) {
        if (template[i] == '{') {
            const close = std.mem.indexOfScalarPos(u8, template, i + 1, '}') orelse return error.InvalidUrl;
            const raw_token = template[i + 1 .. close];
            const optional = raw_token.len > 0 and raw_token[raw_token.len - 1] == '?';
            const token = if (optional) raw_token[0 .. raw_token.len - 1] else raw_token;
            const local = stripNsPrefix(token);

            if (http.asciiEqlIgnoreCase(local, "searchTerms")) {
                if (pos + encoded_query.len > out.len) return error.BufferTooSmall;
                @memcpy(out[pos .. pos + encoded_query.len], encoded_query);
                pos += encoded_query.len;
            } else if (http.asciiEqlIgnoreCase(local, "startPage")) {
                if (start_page) |sp| {
                    const s = std.fmt.bufPrint(out[pos..], "{d}", .{sp}) catch return error.BufferTooSmall;
                    pos += s.len;
                } else if (!optional) {
                    const s = std.fmt.bufPrint(out[pos..], "1", .{}) catch return error.BufferTooSmall;
                    pos += s.len;
                }
            } else if (http.asciiEqlIgnoreCase(local, "count")) {
                if (count) |cnt| {
                    const s = std.fmt.bufPrint(out[pos..], "{d}", .{cnt}) catch return error.BufferTooSmall;
                    pos += s.len;
                }
            } else if (http.asciiEqlIgnoreCase(local, "startIndex")) {
                if (start_page) |sp| {
                    const idx: u32 = if (sp > 0) (sp - 1) * (count orelse 20) + 1 else 1;
                    const s = std.fmt.bufPrint(out[pos..], "{d}", .{idx}) catch return error.BufferTooSmall;
                    pos += s.len;
                }
            } else if (!optional) {
                // Keep unknown mandatory placeholder empty only when optional.
                const seg = template[i .. close + 1];
                if (pos + seg.len > out.len) return error.BufferTooSmall;
                @memcpy(out[pos .. pos + seg.len], seg);
                pos += seg.len;
            }
            i = close + 1;
        } else {
            if (pos >= out.len) return error.BufferTooSmall;
            out[pos] = template[i];
            pos += 1;
            i += 1;
        }
    }
    return out[0..pos];
}

/// Decode XML built-in entities and numeric character references into `dst`.
pub fn decodeXmlEntities(src: []const u8, dst: []u8) error{BufferTooSmall}![]const u8 {
    var out_pos: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        if (src[i] == '&') {
            if (std.mem.indexOfScalarPos(u8, src, i + 1, ';')) |semi| {
                const ent = src[i + 1 .. semi];
                if (std.mem.eql(u8, ent, "amp")) {
                    try appendByte(dst, &out_pos, '&');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "lt")) {
                    try appendByte(dst, &out_pos, '<');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "gt")) {
                    try appendByte(dst, &out_pos, '>');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "quot")) {
                    try appendByte(dst, &out_pos, '"');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "apos")) {
                    try appendByte(dst, &out_pos, '\'');
                    i = semi + 1;
                    continue;
                } else if (ent.len >= 2 and ent[0] == '#') {
                    const cp: ?u21 = if (ent[1] == 'x' or ent[1] == 'X')
                        std.fmt.parseInt(u21, ent[2..], 16) catch null
                    else
                        std.fmt.parseInt(u21, ent[1..], 10) catch null;
                    if (cp) |codepoint| {
                        var utf8_buf: [4]u8 = undefined;
                        if (std.unicode.utf8Encode(codepoint, &utf8_buf)) |ulen| {
                            if (out_pos + ulen > dst.len) return error.BufferTooSmall;
                            @memcpy(dst[out_pos .. out_pos + ulen], utf8_buf[0..ulen]);
                            out_pos += ulen;
                            i = semi + 1;
                            continue;
                        } else |_| {}
                    }
                }
            }
        }
        try appendByte(dst, &out_pos, src[i]);
        i += 1;
    }
    return dst[0..out_pos];
}

fn appendByte(dst: []u8, pos: *usize, b: u8) error{BufferTooSmall}!void {
    if (pos.* >= dst.len) return error.BufferTooSmall;
    dst[pos.*] = b;
    pos.* += 1;
}

fn stripNsPrefix(name: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, name, ':')) |colon| {
        return name[colon + 1 ..];
    }
    return name;
}

fn copyLower(dst: []u8, src: []const u8) usize {
    const n = @min(dst.len, src.len);
    for (0..n) |idx| {
        dst[idx] = http.asciiLower(src[idx]);
    }
    return n;
}

fn classifyLink(rel: []const u8, media_type: []const u8) LinkKind {
    if (std.mem.eql(u8, rel, "http://opds-spec.org/acquisition") or std.mem.eql(u8, rel, "acquisition")) {
        return .acquisition;
    }
    if (std.mem.eql(u8, rel, "http://opds-spec.org/acquisition/open-access")) return .acquisition_open_access;
    if (std.mem.eql(u8, rel, "http://opds-spec.org/acquisition/borrow")) return .acquisition_borrow;
    if (std.mem.eql(u8, rel, "http://opds-spec.org/acquisition/buy")) return .acquisition_buy;
    if (std.mem.eql(u8, rel, "http://opds-spec.org/acquisition/sample")) return .acquisition_sample;
    if (std.mem.eql(u8, rel, "http://opds-spec.org/acquisition/subscribe")) return .acquisition_subscribe;
    if (std.mem.eql(u8, rel, "http://opds-spec.org/image") or std.mem.eql(u8, rel, "http://opds-spec.org/cover")) {
        return .image;
    }
    if (std.mem.eql(u8, rel, "http://opds-spec.org/image/thumbnail") or std.mem.eql(u8, rel, "http://opds-spec.org/thumbnail")) {
        return .thumbnail;
    }
    if (std.mem.eql(u8, rel, "http://opds-spec.org/facet")) return .facet;
    if (std.mem.eql(u8, rel, "subsection")) return .subsection;
    if (std.mem.eql(u8, rel, "search")) return .search;
    if (std.mem.eql(u8, rel, "self")) return .self;
    if (std.mem.eql(u8, rel, "start")) return .start;
    if (std.mem.eql(u8, rel, "next")) return .next;
    if (std.mem.eql(u8, rel, "previous") or std.mem.eql(u8, rel, "prev")) return .previous;
    if (std.mem.eql(u8, rel, "first")) return .first;
    if (std.mem.eql(u8, rel, "last")) return .last;
    if (std.mem.eql(u8, rel, "up")) return .up;
    if (std.mem.eql(u8, rel, "alternate")) return .alternate;
    if (http.asciiContainsIgnoreCase(media_type, "kind=navigation") or
        http.asciiContainsIgnoreCase(media_type, "kind=acquisition"))
    {
        return .navigation;
    }
    return .other;
}

fn parseLinkTag(attrs: []const u8, arena: *TextArena) OpdsError!Link {
    var lnk: Link = .{};
    var it = AttrIter{ .src = attrs };
    while (try it.next()) |attr| {
        const local = stripNsPrefix(attr.name);
        if (http.asciiEqlIgnoreCase(local, "rel")) {
            lnk.rel = try arena.allocDecodeXml(attr.value);
        } else if (http.asciiEqlIgnoreCase(local, "href")) {
            lnk.href = try arena.allocDecodeXml(attr.value);
        } else if (http.asciiEqlIgnoreCase(local, "type")) {
            lnk.media_type = try arena.allocDecodeXml(attr.value);
        } else if (http.asciiEqlIgnoreCase(local, "title")) {
            lnk.title = try arena.allocDecodeXml(attr.value);
        } else if (http.asciiEqlIgnoreCase(local, "length")) {
            lnk.length = std.fmt.parseInt(u64, std.mem.trim(u8, attr.value, " \t"), 10) catch null;
        } else if (http.asciiEqlIgnoreCase(local, "facetGroup")) {
            lnk.facet_group = try arena.allocDecodeXml(attr.value);
        } else if (http.asciiEqlIgnoreCase(local, "activeFacet")) {
            lnk.active_facet = http.asciiEqlIgnoreCase(attr.value, "true");
        } else if (http.asciiEqlIgnoreCase(local, "count")) {
            lnk.count = std.fmt.parseInt(u32, std.mem.trim(u8, attr.value, " \t"), 10) catch null;
        }
    }
    lnk.kind = classifyLink(lnk.rel, lnk.media_type);
    return lnk;
}

fn parseCategoryTag(attrs: []const u8, arena: *TextArena) OpdsError!Category {
    var cat: Category = .{};
    var it = AttrIter{ .src = attrs };
    while (try it.next()) |attr| {
        const local = stripNsPrefix(attr.name);
        if (http.asciiEqlIgnoreCase(local, "term")) {
            cat.term = try arena.allocDecodeXml(attr.value);
        } else if (http.asciiEqlIgnoreCase(local, "label")) {
            cat.label = try arena.allocDecodeXml(attr.value);
        } else if (http.asciiEqlIgnoreCase(local, "scheme")) {
            cat.scheme = try arena.allocDecodeXml(attr.value);
        }
    }
    return cat;
}

fn recordFeedLink(meta: *FeedMeta, lnk: Link) void {
    switch (lnk.kind) {
        .self => meta.links.self_href = lnk.href,
        .start => meta.links.start_href = lnk.href,
        .next => meta.links.next_href = lnk.href,
        .previous => meta.links.prev_href = lnk.href,
        .first => meta.links.first_href = lnk.href,
        .last => meta.links.last_href = lnk.href,
        .up => meta.links.up_href = lnk.href,
        .search => {
            // Prefer OpenSearch description or Atom search link.
            if (meta.links.search_href.len == 0 or
                http.asciiContainsIgnoreCase(lnk.media_type, "opensearchdescription+xml"))
            {
                meta.links.search_href = lnk.href;
                meta.links.search_type = lnk.media_type;
            }
        },
        .facet => {
            if (meta.facet_count < max_feed_facets) {
                meta.facets[meta.facet_count] = lnk;
                meta.facet_count += 1;
            }
        },
        else => {},
    }
}

fn recordEntryLink(entry: *Entry, lnk: Link) void {
    if (lnk.kind == .image and entry.cover_href.len == 0) {
        entry.cover_href = lnk.href;
        entry.cover_type = lnk.media_type;
    } else if (lnk.kind == .thumbnail and entry.thumbnail_href.len == 0) {
        entry.thumbnail_href = lnk.href;
        entry.thumbnail_type = lnk.media_type;
    }
    if (entry.link_count < max_entry_links) {
        entry.links[entry.link_count] = lnk;
        entry.link_count += 1;
    }
}

fn applyFeedText(meta: *FeedMeta, tag: []const u8, in_author: bool, raw: []const u8, arena: *TextArena) OpdsError!void {
    if (in_author) {
        if (std.mem.eql(u8, tag, "name") and meta.author_name.len == 0) {
            meta.author_name = try arena.allocDecodeXml(raw);
        }
        return;
    }
    if (std.mem.eql(u8, tag, "id") and meta.id.len == 0) {
        meta.id = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "title") and meta.title.len == 0) {
        meta.title = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "subtitle") and meta.subtitle.len == 0) {
        meta.subtitle = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "updated") and meta.updated.len == 0) {
        meta.updated = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "icon") and meta.icon.len == 0) {
        meta.icon = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "totalresults")) {
        meta.total_results = std.fmt.parseInt(u32, std.mem.trim(u8, raw, " \t\r\n"), 10) catch null;
    } else if (std.mem.eql(u8, tag, "itemsperpage")) {
        meta.items_per_page = std.fmt.parseInt(u32, std.mem.trim(u8, raw, " \t\r\n"), 10) catch null;
    } else if (std.mem.eql(u8, tag, "startindex")) {
        meta.start_index = std.fmt.parseInt(u32, std.mem.trim(u8, raw, " \t\r\n"), 10) catch null;
    }
}

fn applyEntryText(entry: *Entry, tag: []const u8, in_author: bool, raw: []const u8, arena: *TextArena) OpdsError!void {
    if (in_author) {
        if (std.mem.eql(u8, tag, "name") and entry.author_name.len == 0) {
            entry.author_name = try arena.allocDecodeXml(raw);
        } else if (std.mem.eql(u8, tag, "uri") and entry.author_uri.len == 0) {
            entry.author_uri = try arena.allocDecodeXml(raw);
        }
        return;
    }
    if (std.mem.eql(u8, tag, "id") and entry.id.len == 0) {
        entry.id = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "title") and entry.title.len == 0) {
        entry.title = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "summary") and entry.summary.len == 0) {
        entry.summary = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "content") and entry.content.len == 0) {
        entry.content = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "updated") and entry.updated.len == 0) {
        entry.updated = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "published") and entry.published.len == 0) {
        entry.published = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "language") and entry.language.len == 0) {
        entry.language = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "publisher") and entry.publisher.len == 0) {
        entry.publisher = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "issued") and entry.issued.len == 0) {
        entry.issued = try arena.allocDecodeXml(raw);
    } else if (std.mem.eql(u8, tag, "identifier") and entry.identifier.len == 0) {
        entry.identifier = try arena.allocDecodeXml(raw);
    }
}

const XmlToken = union(enum) {
    start_tag: struct {
        name: []const u8,
        attrs: []const u8,
        self_closing: bool,
    },
    end_tag: []const u8,
    text: []const u8,
};

const XmlScanner = struct {
    src: []const u8,
    pos: usize = 0,

    fn next(self: *XmlScanner) OpdsError!?XmlToken {
        while (self.pos < self.src.len) {
            if (self.src[self.pos] == '<') {
                if (std.mem.startsWith(u8, self.src[self.pos..], "<!--")) {
                    const end = std.mem.indexOfPos(u8, self.src, self.pos + 4, "-->") orelse
                        return error.UnexpectedEof;
                    self.pos = end + 3;
                    continue;
                }
                if (std.mem.startsWith(u8, self.src[self.pos..], "<![CDATA[")) {
                    const end = std.mem.indexOfPos(u8, self.src, self.pos + 9, "]]>") orelse
                        return error.UnexpectedEof;
                    const text = self.src[self.pos + 9 .. end];
                    self.pos = end + 3;
                    return .{ .text = text };
                }
                if (std.mem.startsWith(u8, self.src[self.pos..], "<?")) {
                    const end = std.mem.indexOfPos(u8, self.src, self.pos + 2, "?>") orelse
                        return error.UnexpectedEof;
                    self.pos = end + 2;
                    continue;
                }
                if (std.mem.startsWith(u8, self.src[self.pos..], "<!")) {
                    const end = std.mem.indexOfScalarPos(u8, self.src, self.pos + 2, '>') orelse
                        return error.UnexpectedEof;
                    self.pos = end + 1;
                    continue;
                }
                if (self.pos + 1 < self.src.len and self.src[self.pos + 1] == '/') {
                    const gt = std.mem.indexOfScalarPos(u8, self.src, self.pos + 2, '>') orelse
                        return error.UnexpectedEof;
                    const name = std.mem.trim(u8, self.src[self.pos + 2 .. gt], " \t\r\n");
                    if (name.len == 0) return error.MalformedXml;
                    self.pos = gt + 1;
                    return .{ .end_tag = name };
                }

                // Start tag: scan to closing '>' ignoring quoted attribute values.
                const tag_end = findTagEnd(self.src, self.pos + 1) orelse return error.UnexpectedEof;
                var inner = std.mem.trim(u8, self.src[self.pos + 1 .. tag_end], " \t\r\n");
                self.pos = tag_end + 1;
                if (inner.len == 0) return error.MalformedXml;

                var self_closing = false;
                if (inner[inner.len - 1] == '/') {
                    self_closing = true;
                    inner = std.mem.trimEnd(u8, inner[0 .. inner.len - 1], " \t\r\n");
                }
                const split = std.mem.indexOfAny(u8, inner, " \t\r\n");
                const name = if (split) |s| inner[0..s] else inner;
                const attrs = if (split) |s| inner[s..] else "";
                if (name.len == 0) return error.MalformedXml;
                return .{ .start_tag = .{
                    .name = name,
                    .attrs = attrs,
                    .self_closing = self_closing,
                } };
            } else {
                const lt = std.mem.indexOfScalarPos(u8, self.src, self.pos, '<') orelse self.src.len;
                const text = self.src[self.pos..lt];
                self.pos = lt;
                return .{ .text = text };
            }
        }
        return null;
    }
};

fn findTagEnd(src: []const u8, start: usize) ?usize {
    var i = start;
    var quote: u8 = 0;
    while (i < src.len) : (i += 1) {
        const c = src[i];
        if (quote != 0) {
            if (c == quote) quote = 0;
        } else if (c == '"' or c == '\'') {
            quote = c;
        } else if (c == '>') {
            return i;
        }
    }
    return null;
}

const Attr = struct {
    name: []const u8,
    value: []const u8,
};

const AttrIter = struct {
    src: []const u8,
    pos: usize = 0,

    fn next(self: *AttrIter) OpdsError!?Attr {
        while (self.pos < self.src.len and isXmlWs(self.src[self.pos])) : (self.pos += 1) {}
        if (self.pos >= self.src.len) return null;

        const name_start = self.pos;
        while (self.pos < self.src.len and !isXmlWs(self.src[self.pos]) and self.src[self.pos] != '=') : (self.pos += 1) {}
        const name = self.src[name_start..self.pos];
        if (name.len == 0) return error.MalformedXml;

        while (self.pos < self.src.len and isXmlWs(self.src[self.pos])) : (self.pos += 1) {}
        if (self.pos >= self.src.len or self.src[self.pos] != '=') return error.MalformedXml;
        self.pos += 1;
        while (self.pos < self.src.len and isXmlWs(self.src[self.pos])) : (self.pos += 1) {}
        if (self.pos >= self.src.len) return error.MalformedXml;

        const quote = self.src[self.pos];
        if (quote != '"' and quote != '\'') return error.MalformedXml;
        self.pos += 1;
        const val_start = self.pos;
        const val_end = std.mem.indexOfScalarPos(u8, self.src, val_start, quote) orelse return error.UnexpectedEof;
        const value = self.src[val_start..val_end];
        self.pos = val_end + 1;
        return .{ .name = name, .value = value };
    }
};

fn isXmlWs(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n';
}

// --- tests ---

test "parseFeed classifies navigation feed with OpenSearch and pagination links" {
    const xml =
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<feed xmlns="http://www.w3.org/2005/Atom" xmlns:opensearch="http://a9.com/-/spec/opensearch/1.1/">
        \\  <id>urn:uuid:root-nav</id>
        \\  <title>Calibre &amp; Friends</title>
        \\  <link rel="self" href="/opds" type="application/atom+xml;profile=opds-catalog;kind=navigation"/>
        \\  <link rel="start" href="/opds" type="application/atom+xml;profile=opds-catalog;kind=navigation"/>
        \\  <link rel="search" href="/opds/search.xml" type="application/opensearchdescription+xml"/>
        \\  <link rel="next" href="/opds?page=2&amp;sort=title" type="application/atom+xml;profile=opds-catalog;kind=navigation"/>
        \\  <opensearch:totalResults>42</opensearch:totalResults>
        \\  <entry>
        \\    <id>urn:uuid:recent</id>
        \\    <title>Recently Added</title>
        \\    <link rel="subsection" href="/opds/recent" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/>
        \\  </entry>
        \\</feed>
    ;
    var arena: [2048]u8 = undefined;
    var entries: [4]Entry = undefined;
    const feed = try parseFeed(xml, &arena, &entries);
    try std.testing.expectEqual(FeedKind.navigation, feed.kind);
    try std.testing.expectEqualStrings("Calibre & Friends", feed.meta.title);
    try std.testing.expectEqualStrings("/opds?page=2&sort=title", feed.meta.links.next_href);
    try std.testing.expect(feed.meta.links.isOpenSearchDescription());
    try std.testing.expectEqual(@as(?u32, 42), feed.meta.total_results);
    try std.testing.expectEqual(@as(usize, 1), feed.entries_parsed);
    try std.testing.expectEqualStrings("/opds/recent", entries[0].navigationHref().?);
}

test "parseFeed parses acquisition entries, covers, DC metadata, and preferred MIME" {
    const xml =
        \\<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dc="http://purl.org/dc/terms/">
        \\  <id>urn:uuid:acq</id>
        \\  <title>Science Fiction</title>
        \\  <entry>
        \\    <id>urn:book:1</id>
        \\    <title>Dune &#x2014; Annotated</title>
        \\    <author><name>Frank Herbert</name></author>
        \\    <dc:language>en</dc:language>
        \\    <dc:publisher>Chilton</dc:publisher>
        \\    <dc:issued>1965</dc:issued>
        \\    <summary><![CDATA[Desert planet Arrakis & spice.]]></summary>
        \\    <link rel="http://opds-spec.org/image" href="/covers/1.jpg" type="image/jpeg"/>
        \\    <link rel="http://opds-spec.org/image/thumbnail" href="/covers/1_thumb.jpg" type="image/jpeg"/>
        \\    <link rel="http://opds-spec.org/acquisition" href="/books/1.pdf" type="application/pdf" length="2048000"/>
        \\    <link rel="http://opds-spec.org/acquisition/open-access" href="/books/1.epub" type="application/epub+zip" length="512000"/>
        \\  </entry>
        \\</feed>
    ;
    var arena: [2048]u8 = undefined;
    var entries: [4]Entry = undefined;
    const feed = try parseFeed(xml, &arena, &entries);
    try std.testing.expectEqual(FeedKind.acquisition, feed.kind);
    try std.testing.expectEqual(@as(usize, 1), feed.entries_parsed);
    try std.testing.expectEqualStrings("Frank Herbert", entries[0].author_name);
    try std.testing.expectEqualStrings("en", entries[0].language);
    try std.testing.expectEqualStrings("/covers/1.jpg", entries[0].cover_href);
    try std.testing.expectEqualStrings("/covers/1_thumb.jpg", entries[0].thumbnail_href);

    const pref = entries[0].preferredAcquisition(&.{ "application/epub+zip", "application/pdf" }).?;
    try std.testing.expectEqualStrings("/books/1.epub", pref.href);
    try std.testing.expectEqual(@as(?u64, 512000), pref.length);
}

test "parseOpenSearchDescription and expandSearchTemplate" {
    const osd_xml =
        \\<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
        \\  <ShortName>Komga</ShortName>
        \\  <Description>Search Komga library</Description>
        \\  <Url type="application/atom+xml" template="/opds/v1.2/search?q={searchTerms}&amp;page={startPage?}&amp;n={count?}"/>
        \\</OpenSearchDescription>
    ;
    var arena: [512]u8 = undefined;
    const osd = try parseOpenSearchDescription(osd_xml, &arena);
    try std.testing.expectEqualStrings("Komga", osd.short_name);

    var url_buf: [256]u8 = undefined;
    const expanded = try expandSearchTemplate(osd.template, "cyber punk", 2, 25, &url_buf);
    try std.testing.expectEqualStrings("/opds/v1.2/search?q=cyber%20punk&page=2&n=25", expanded);
}

test "parseFeed parses facets, categories, and streaming early-stop callback" {
    const xml =
        \\<feed xmlns="http://www.w3.org/2005/Atom" xmlns:opds="http://opds-spec.org/2010/catalog" xmlns:thr="http://purl.org/syndication/thread/1.0">
        \\  <id>urn:facets</id>
        \\  <title>Faceted Catalog</title>
        \\  <link rel="http://opds-spec.org/facet" href="/opds?sort=popular" title="Popular" opds:facetGroup="Order" opds:activeFacet="true" thr:count="12"/>
        \\  <entry>
        \\    <id>urn:1</id><title>Book One</title>
        \\    <category term="sci-fi" label="Science Fiction" scheme="http://example.org/genres"/>
        \\    <link rel="http://opds-spec.org/acquisition" href="/b1.epub" type="application/epub+zip"/>
        \\  </entry>
        \\  <entry>
        \\    <id>urn:2</id><title>Book Two</title>
        \\    <link rel="http://opds-spec.org/acquisition" href="/b2.epub" type="application/epub+zip"/>
        \\  </entry>
        \\</feed>
    ;
    const StopAfterOne = struct {
        seen: usize = 0,
        first_cat: []const u8 = "",
        fn cb(ctx: *anyopaque, e: *const Entry) bool {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.seen += 1;
            if (e.category_count > 0) self.first_cat = e.categorySlice()[0].label;
            return false; // stop after first entry
        }
    };
    var stopper: StopAfterOne = .{};
    var arena: [2048]u8 = undefined;
    const res = try parseFeedStreaming(xml, &arena, StopAfterOne.cb, &stopper);
    try std.testing.expectEqual(@as(usize, 1), stopper.seen);
    try std.testing.expectEqual(@as(usize, 2), res.entries_total);
    try std.testing.expectEqualStrings("Science Fiction", stopper.first_cat);
    try std.testing.expectEqual(@as(usize, 1), res.meta.facet_count);
    try std.testing.expect(res.meta.facetSlice()[0].active_facet);
    try std.testing.expectEqual(@as(?u32, 12), res.meta.facetSlice()[0].count);
}
