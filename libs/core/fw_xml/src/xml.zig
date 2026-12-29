//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Markup-scanning half (RA8FW-1158) and DOCTYPE validator (RA8FW-1206) of the
//! `xml` reader library, backed by decode primitives in `xml_decode.zig`.

const std = @import("std");
const decode = @import("xml_decode.zig");

pub const Ra8Err = decode.Ra8Err;
pub const ra8_ok = decode.ra8_ok;
pub const ra8_err_no_mem = decode.ra8_err_no_mem;
pub const ra8_err_null_ptr = decode.ra8_err_null_ptr;
pub const ra8_err_invalid_size = decode.ra8_err_invalid_size;
pub const ra8_err_validation_failed = decode.ra8_err_validation_failed;

pub const XmlSpan = decode.XmlSpan;

const xml_encoding_bytes = decode.xml_encoding_bytes;
const xml_cdata_open_bytes = decode.xml_cdata_open_bytes;
const parseDoctype_open_bytes = decode.parseDoctype_open_bytes;
const utf8_bom_first = decode.utf8_bom_first;
const utf8_bom_second = decode.utf8_bom_second;
const utf8_bom_third = decode.utf8_bom_third;

const spanValid = decode.spanValid;
const validateRaw = decode.validateRaw;
pub const xml_decode = decode.xml_decode;
pub const xml_decode_prefix = decode.xml_decode_prefix;
pub const xml_decoded_size = decode.xml_decoded_size;
pub const xml_span_equal = decode.xml_span_equal;
pub const xml_span_local_equal = decode.xml_span_local_equal;
pub const xml_decoded_equal = decode.xml_decoded_equal;

// Markup-scanning half of the strict XML pull reader.
// QName scanning, attribute parsing and duplicate rejection, start/end/text/
// CDATA/comment/PI/declaration events, and the pull-reader driver.

// ---- XML reader types ---------------
pub const xml_max_element_depth: u16 = 499;
pub const xml_workspace_frames: u16 = 512;

pub const xml_event_none: u8 = 0;
pub const xml_event_start: u8 = 1;
pub const xml_event_end: u8 = 2;
pub const xml_event_text: u8 = 3;
pub const xml_event_cdata: u8 = 4;

pub const XmlAttribute = struct { name: XmlSpan = .{}, value: XmlSpan = .{} };
pub const XmlFrame = struct { name_offset: u32 = 0, name_length: u16 = 0, consumer: u16 = 0 };
pub const XmlWorkspace = struct { frames: [xml_workspace_frames]XmlFrame = @splat(.{}) };
pub const XmlEvent = struct {
    markup: XmlSpan = .{},
    name: XmlSpan = .{},
    depth: u16 = 0,
    attribute_count: u16 = 0,
    kind: u8 = 0,
    self_closing: u8 = 0,
};
pub const XmlAttrCursor = struct { position: u32 = 0, emitted: u16 = 0 };
pub const XmlReader = struct {
    source: []const u8 = &.{},
    position: usize = 0,
    workspace: ?*XmlWorkspace = null,
    stack_size: u16 = 0,
    root_count: u8 = 0,
    root_closed: u8 = 0,
    declaration_seen: u8 = 0,
    doctype_seen: u8 = 0,
    finished: u8 = 0,
};

// DOCTYPE validator: accepts and ignores lexically valid bare, SYSTEM, and
// PUBLIC declarations before the root without resolving external resources;
// internal subsets and unsupported declaration forms fail closed.

/// Skip XML spacing and report whether at least one byte was consumed;
/// advances only inside `source`.
fn skipSpace(source: []const u8, position: *usize) bool {
    const initial = position.*;
    while (position.* < source.len and isSpace(source[position.*])) {
        position.* += 1;
    }
    return position.* != initial;
}

/// The XML PubidChar subset accepted in public identifiers: XML spacing,
/// alphanumerics, and XML punctuation.
fn isPubidByte(byte: u8) bool {
    const punctuation = "-'()+,./:=?;!*#@$_%";
    return byte == ' ' or byte == '\r' or byte == '\n' or
        (byte >= 'A' and byte <= 'Z') or
        (byte >= 'a' and byte <= 'z') or
        (byte >= '0' and byte <= '9') or
        (byte != 0 and std.mem.indexOfScalar(u8, punctuation, byte) != null);
}

/// Parse one quoted system or public identifier literal: respects either
/// quote and validates optional PubidChar bytes; no resource is fetched.
fn parseLiteral(source: []const u8, position: *usize, public_id: bool) Ra8Err {
    if (position.* >= source.len or (source[position.*] != '\'' and source[position.*] != '"')) {
        return ra8_err_validation_failed;
    }
    const quote = source[position.*];
    position.* += 1;
    const start = position.*;
    while (position.* < source.len and source[position.*] != quote) {
        if (public_id and !isPubidByte(source[position.*])) {
            return ra8_err_validation_failed;
        }
        position.* += 1;
    }
    if (position.* >= source.len) {
        return ra8_err_validation_failed;
    }
    const err: Ra8Err = if (public_id) ra8_ok else validateRaw(source.ptr, start, position.*);
    position.* += 1;
    return err;
}

/// Consume an exact ASCII keyword followed by required spacing; matching is
/// intentionally case-sensitive.
fn parseKeyword(source: []const u8, position: *usize, keyword: []const u8) Ra8Err {
    if (!matchesAt(source, position.*, keyword)) {
        return ra8_err_validation_failed;
    }
    position.* += keyword.len;
    return if (skipSpace(source, position)) ra8_ok else ra8_err_validation_failed;
}

/// Parse a SYSTEM or PUBLIC external identifier; external identifiers are
/// checked but never resolved.
fn parseExternalId(source: []const u8, position: *usize) Ra8Err {
    if (matchesAt(source, position.*, "SYSTEM")) {
        const err = parseKeyword(source, position, "SYSTEM");
        return if (err == ra8_ok) parseLiteral(source, position, false) else err;
    }
    if (matchesAt(source, position.*, "PUBLIC")) {
        var err = parseKeyword(source, position, "PUBLIC");
        if (err == ra8_ok) {
            err = parseLiteral(source, position, true);
        }
        if (err == ra8_ok and !skipSpace(source, position)) {
            err = ra8_err_validation_failed;
        }
        return if (err == ra8_ok) parseLiteral(source, position, false) else err;
    }
    return ra8_err_validation_failed;
}

/// Bounded external-only DOCTYPE validator reached from the markup scanner.
fn parseDoctype(reader: *XmlReader) Ra8Err {
    const src = reader.source;
    var position = reader.position;
    if (reader.root_count != 0 or reader.doctype_seen != 0 or
        !matchesAt(src, position, "<!DOCTYPE"))
    {
        return ra8_err_validation_failed;
    }
    position += parseDoctype_open_bytes;
    if (!skipSpace(src, &position)) {
        return ra8_err_validation_failed;
    }
    var name_end: usize = 0;
    if (parseQname(src, position, &name_end) != ra8_ok) {
        return ra8_err_validation_failed;
    }
    position = name_end;
    const separated = skipSpace(src, &position);
    if (position < src.len and src[position] != '>') {
        if (!separated or parseExternalId(src, &position) != ra8_ok) {
            return ra8_err_validation_failed;
        }
        _ = skipSpace(src, &position);
    }
    if (position >= src.len or src[position] != '>') {
        return ra8_err_validation_failed;
    }
    reader.doctype_seen = 1;
    reader.position = position + 1;
    return ra8_ok;
}

fn emptyAttribute() XmlAttribute {
    return .{ .name = .{ .offset = 0, .length = 0 }, .value = .{ .offset = 0, .length = 0 } };
}

fn emptyEvent() XmlEvent {
    return .{
        .markup = .{ .offset = 0, .length = 0 },
        .name = .{ .offset = 0, .length = 0 },
        .depth = 0,
        .attribute_count = 0,
        .kind = xml_event_none,
        .self_closing = 0,
    };
}

/// XML spacing: space, tab, carriage return, and line feed only.
fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

/// Locale-independent ASCII-letter classification.
fn isAsciiLetter(c: u8) bool {
    return (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z');
}

/// Supported NCName start byte: ASCII letter or underscore.
fn isNameStart(c: u8) bool {
    return isAsciiLetter(c) or c == '_';
}

/// Supported later NCName byte: start set plus digits, dot, and dash.
fn isNameContinue(c: u8) bool {
    return isNameStart(c) or (c >= '0' and c <= '9') or c == '.' or c == '-';
}

/// Compare `length` source bytes at two offsets.
fn bytesSame(source: []const u8, a: u32, b: u32, length: u32) bool {
    const end_a: usize = @as(usize, a) + length;
    const end_b: usize = @as(usize, b) + length;
    if (end_a > source.len or end_b > source.len) return false;
    return std.mem.eql(u8, source[a..end_a], source[b..end_b]);
}

/// Compare bounded source bytes against a literal starting at `offset`.
fn matchesAt(source: []const u8, offset: usize, literal: []const u8) bool {
    if (offset > source.len) return false;
    return std.mem.startsWith(u8, source[offset..], literal);
}

fn spanEquals(source: []const u8, span: XmlSpan, literal: []const u8) bool {
    if (!spanValid(source.len, span)) return false;
    const end: usize = @as(usize, span.offset) + span.length;
    return std.mem.eql(u8, source[span.offset..end], literal);
}

fn decodedSize(source: []const u8, span: XmlSpan, out: *usize) Ra8Err {
    return xml_decoded_size(source.ptr, source.len, span, out);
}

/// Scan the supported QName subset over a bounded slice: one or two ASCII
/// NCName components separated by at most one interior colon.
fn parseQname(source: []const u8, start: usize, out_end: *usize) Ra8Err {
    if (start >= source.len or !isNameStart(source[start])) {
        return ra8_err_validation_failed;
    }
    var cursor: usize = start + 1;
    var saw_colon = false;
    while (cursor < source.len) {
        const byte = source[cursor];
        if (isNameContinue(byte)) {
            cursor += 1;
        } else if (byte == ':' and !saw_colon and (cursor + 1) < source.len and
            isNameStart(source[cursor + 1]))
        {
            saw_colon = true;
            cursor += 2;
        } else {
            break;
        }
    }
    out_end.* = cursor;
    return ra8_ok;
}

/// Initialise source-order attribute iteration for a start event.
pub fn xml_attr_begin(event_opt: ?*const XmlEvent, cursor_opt: ?*XmlAttrCursor) void {
    const event = event_opt orelse return;
    const cursor = cursor_opt orelse return;
    cursor.position = event.name.offset +% event.name.length;
    cursor.emitted = 0;
}

/// Parse the equals sign, quote, and value of one XML attribute. Skips
/// allowed XML whitespace, requires a quoted value, rejects a literal
/// less-than sign, and advances the caller past the closing quote.
fn parseAttrValue(source: []const u8, end: u32, position: *u32, out: *XmlAttribute) Ra8Err {
    var cursor: u32 = position.*;
    while (cursor < end and isSpace(source[cursor])) {
        cursor += 1;
    }
    if (cursor >= end or source[cursor] != '=') {
        return ra8_err_validation_failed;
    }
    cursor += 1;
    while (cursor < end and isSpace(source[cursor])) {
        cursor += 1;
    }
    if (cursor >= end or (source[cursor] != '\'' and source[cursor] != '"')) {
        return ra8_err_validation_failed;
    }
    const quote = source[cursor];
    cursor += 1;
    const value_start: u32 = cursor;
    while (cursor < end and source[cursor] != quote) {
        if (source[cursor] == '<') {
            return ra8_err_validation_failed;
        }
        cursor += 1;
    }
    if (cursor >= end) {
        return ra8_err_validation_failed;
    }
    out.value = .{ .offset = value_start, .length = cursor - value_start };
    position.* = cursor + 1;
    return ra8_ok;
}

/// Parse one attribute at a bounded tag cursor: QName, quoting, decoded
/// value, and cursor progression.
fn parseAttr(source: []const u8, end: u32, cursor: *XmlAttrCursor, out: *XmlAttribute) Ra8Err {
    var position: u32 = cursor.position;
    while (position < end and isSpace(source[position])) {
        position += 1;
    }
    const name_start: u32 = position;
    var name_end: usize = 0;
    if (parseQname(source[0..end], name_start, &name_end) != ra8_ok) {
        return ra8_err_validation_failed;
    }
    position = @intCast(name_end);
    out.name = .{ .offset = name_start, .length = position - name_start };
    var err = parseAttrValue(source, end, &position, out);
    if (err == ra8_ok) {
        cursor.position = position;
        cursor.emitted += 1;
        var decoded: usize = 0;
        err = decodedSize(source, out.value, &decoded);
    }
    return err;
}

/// Detect a duplicate attribute name by replaying prior source-order
/// attributes and comparing raw QName bytes. Fails closed on replay
/// inconsistency.
fn isDuplicateAttr(source: []const u8, event: *const XmlEvent, current: *const XmlAttribute, prior_count: u16) bool {
    var prior: XmlAttrCursor = .{ .position = 0, .emitted = 0 };
    xml_attr_begin(event, &prior);
    const end: u32 = event.markup.offset +% event.markup.length -% 1;
    for (0..prior_count) |_| {
        var attribute = emptyAttribute();
        if (parseAttr(source, end, &prior, &attribute) != ra8_ok) {
            return true;
        }
        if (attribute.name.length == current.name.length and
            bytesSame(source, attribute.name.offset, current.name.offset, current.name.length))
        {
            return true;
        }
    }
    return false;
}

/// Return the next source-order attribute of a start event.
pub fn xml_attr_next(source_opt: ?[*]const u8, source_len: usize, event_opt: ?*const XmlEvent, cursor_opt: ?*XmlAttrCursor, out_attribute_opt: ?*XmlAttribute, out_has_value_opt: ?*bool) Ra8Err {
    const source_ptr = source_opt orelse return ra8_err_null_ptr;
    const event = event_opt orelse return ra8_err_null_ptr;
    const cursor = cursor_opt orelse return ra8_err_null_ptr;
    const out_attribute = out_attribute_opt orelse return ra8_err_null_ptr;
    const out_has_value = out_has_value_opt orelse return ra8_err_null_ptr;
    if (cursor.emitted >= event.attribute_count) {
        out_has_value.* = false;
        return ra8_ok;
    }
    if (!spanValid(source_len, event.markup) or
        !spanValid(source_len, event.name) or event.markup.length == 0)
    {
        return ra8_err_validation_failed;
    }
    const end: u32 = event.markup.offset +% event.markup.length -% 1;
    const err = parseAttr(source_ptr[0..source_len], end, cursor, out_attribute);
    out_has_value.* = (err == ra8_ok);
    return err;
}

/// Locate a markup closing byte while respecting quotes: ignores
/// greater-than bytes inside single or double quoted values.
fn findMarkupEnd(source: []const u8, start: usize, out_end: *usize) Ra8Err {
    var quote: u8 = 0;
    var i: usize = start + 1;
    while (i < source.len) : (i += 1) {
        const byte = source[i];
        if (quote != 0) {
            if (byte == quote) {
                quote = 0;
            }
            continue;
        }
        if (byte == '\'' or byte == '"') {
            quote = byte;
            continue;
        }
        if (byte == '>') {
            out_end.* = i;
            return ra8_ok;
        }
    }
    return ra8_err_validation_failed;
}

/// Count and validate one start tag's attributes: unique names, quoted
/// decoded values, and an exact tag tail.
fn parseAttributes(source: []const u8, event: *XmlEvent) Ra8Err {
    var cursor: XmlAttrCursor = .{ .position = 0, .emitted = 0 };
    xml_attr_begin(event, &cursor);
    const end: u32 = event.markup.offset +% event.markup.length -% 1;
    var count: u16 = 0;
    while (true) {
        var position: u32 = cursor.position;
        while (position < end and isSpace(source[position])) {
            position += 1;
        }
        if (position >= end or source[position] == '/') {
            cursor.position = position;
            break;
        }
        var attribute = emptyAttribute();
        const err = parseAttr(source, end, &cursor, &attribute);
        // mcdc-deactivated: parseAttributes attribute-count saturation guard;
        // it exists to stop `count` wrapping the u16 event.attribute_count,
        // and flipping it needs 65535 mutually distinct attributes on ONE
        // element while isDuplicateAttr re-parses every prior attribute per
        // new one -- a quadratic ~2.1e9-parse input that no bounded unit test
        // can drive.
        if (err != ra8_ok or count == @as(u16, 65535) or
            isDuplicateAttr(source, event, &attribute, count))
        {
            return ra8_err_validation_failed;
        }
        count += 1;
    }
    if (event.self_closing != 0) {
        // mcdc-deactivated: parseAttributes self-closing slash recheck; the
        // attribute loop above breaks only on `position >= end` or
        // `source[position] == '/'`, and self_closing was set from a
        // non-space '/' that lies inside the still-unscanned range, so the
        // loop necessarily stopped on that slash -- both conditions are
        // constant-false here.
        if (cursor.position >= end or source[cursor.position] != '/') {
            return ra8_err_validation_failed;
        }
        cursor.position += 1;
    }
    while (cursor.position < end and isSpace(source[cursor.position])) {
        cursor.position += 1;
    }
    if (cursor.position != end) {
        return ra8_err_validation_failed;
    }
    event.attribute_count = count;
    return ra8_ok;
}

/// Parse one start element and update nesting. Validates QName,
/// attributes, root, and depth before pushing a live frame.
fn parseStart(reader: *XmlReader, end: usize, event: *XmlEvent) Ra8Err {
    const src = reader.source;
    var cursor: usize = reader.position + 1;
    const name_start: usize = cursor;
    if (parseQname(src[0..end], name_start, &cursor) != ra8_ok or
        reader.root_closed != 0 or
        @as(usize, reader.stack_size) >= @as(usize, xml_max_element_depth))
    {
        return ra8_err_validation_failed;
    }
    event.kind = xml_event_start;
    event.depth = reader.stack_size;
    event.name = .{ .offset = @intCast(name_start), .length = @intCast(cursor - name_start) };
    event.markup = .{ .offset = @intCast(reader.position), .length = @intCast(end - reader.position + 1) };
    var tail: usize = end;
    while (tail > cursor and isSpace(src[tail - 1])) {
        tail -= 1;
    }
    event.self_closing = if (tail > cursor and src[tail - 1] == '/') 1 else 0;
    const attr_err = parseAttributes(src, event);
    if (attr_err != ra8_ok) {
        return attr_err;
    }
    if (reader.stack_size == 0) {
        if (reader.root_count != 0) {
            return ra8_err_validation_failed;
        }
        reader.root_count = 1;
    }
    if (event.self_closing != 0) {
        if (reader.stack_size == 0) {
            reader.root_closed = 1;
        }
    } else {
        if (event.name.length > 0xFFFF) return ra8_err_invalid_size;
        const ws = reader.workspace orelse return ra8_err_null_ptr;
        const frame = &ws.frames[reader.stack_size];
        reader.stack_size += 1;
        frame.* = .{
            .name_offset = event.name.offset,
            .name_length = @intCast(event.name.length),
            .consumer = 0,
        };
    }
    reader.position = end + 1;
    return ra8_ok;
}

/// Parse one close element and update nesting. Allows trailing XML spacing
/// and requires an exact open-name match.
fn parseEnd(reader: *XmlReader, end: usize, event: *XmlEvent) Ra8Err {
    const src = reader.source;
    var cursor: usize = reader.position + 2;
    const name_start: usize = cursor;
    if (parseQname(src[0..end], name_start, &cursor) != ra8_ok) {
        return ra8_err_validation_failed;
    }
    const name_end: usize = cursor;
    while (cursor < end and isSpace(src[cursor])) {
        cursor += 1;
    }
    if (cursor != end or reader.stack_size == 0) {
        return ra8_err_validation_failed;
    }
    const ws = reader.workspace orelse return ra8_err_null_ptr;
    const frame = &ws.frames[reader.stack_size - 1];
    const name_length: usize = name_end - name_start;
    if (name_length != @as(usize, frame.name_length) or
        !bytesSame(src, @intCast(name_start), frame.name_offset, @intCast(name_length)))
    {
        return ra8_err_validation_failed;
    }
    reader.stack_size -= 1;
    event.kind = xml_event_end;
    event.depth = reader.stack_size;
    event.name = .{ .offset = @intCast(name_start), .length = @intCast(name_length) };
    event.markup = .{ .offset = @intCast(reader.position), .length = @intCast(end - reader.position + 1) };
    if (reader.stack_size == 0) {
        reader.root_closed = 1;
    }
    reader.position = end + 1;
    return ra8_ok;
}

/// Locate a literal terminator in a bounded source without sentinel reads.
fn findTerminator(source: []const u8, start: usize, terminator: []const u8, out_start: *usize) Ra8Err {
    if (start > source.len) return ra8_err_validation_failed;
    const hit = std.mem.indexOfPos(u8, source, start, terminator) orelse
        return ra8_err_validation_failed;
    out_start.* = hit;
    return ra8_ok;
}

/// Validate and skip one XML comment: rejects an internal double dash and a
/// payload ending in dash.
fn parseComment(reader: *XmlReader) Ra8Err {
    const src = reader.source;
    const content: usize = reader.position + 4;
    var term: usize = 0;
    var err = findTerminator(src, content, "-->", &term);
    if (err != ra8_ok) {
        return err;
    }
    if (term > content and src[term - 1] == '-') {
        return ra8_err_validation_failed;
    }
    var i: usize = content;
    while (i + 1 < term) : (i += 1) {
        if (src[i] == '-' and src[i + 1] == '-') {
            return ra8_err_validation_failed;
        }
    }
    err = validateRaw(src.ptr, content, term);
    if (err == ra8_ok) {
        reader.position = term + 3;
    }
    return err;
}

/// Test for the reserved case-insensitive PI target XML.
fn isXmlTarget(source: []const u8, start: usize, end: usize) bool {
    return (end - start) == 3 and
        (source[start] | 0x20) == 'x' and
        (source[start + 1] | 0x20) == 'm' and
        (source[start + 2] | 0x20) == 'l';
}

/// Validate an XML declaration encoding name: exactly `UTF-8` or `utf-8`.
fn isUtf8Encoding(source: []const u8, value: XmlSpan) bool {
    return @as(usize, value.length) == xml_encoding_bytes and
        (matchesAt(source, value.offset, "UTF-8") or
            matchesAt(source, value.offset, "utf-8"));
}

/// Validate one ordered XML-declaration pseudo-attribute: version first,
/// then optional encoding and standalone.
fn parseDeclarationAttr(source: []const u8, attribute: *const XmlAttribute, ordinal: u16, saw_encoding: *bool, saw_standalone: *bool) bool {
    if (ordinal == 0) {
        return spanEquals(source, attribute.name, "version") and
            spanEquals(source, attribute.value, "1.0");
    }
    if (!saw_encoding.* and !saw_standalone.* and spanEquals(source, attribute.name, "encoding")) {
        saw_encoding.* = true;
        return isUtf8Encoding(source, attribute.value);
    }
    if (!saw_standalone.* and spanEquals(source, attribute.name, "standalone")) {
        saw_standalone.* = true;
        return spanEquals(source, attribute.value, "yes") or
            spanEquals(source, attribute.value, "no");
    }
    return false;
}

/// Validate and skip the leading XML declaration: byte-zero/BOM-zero
/// placement and ordered declaration grammar.
fn parseDeclaration(reader: *XmlReader, target_end: usize, term: usize) Ra8Err {
    const src = reader.source;
    const initial = reader.position == 0 or
        (reader.position == 3 and src[0] == utf8_bom_first);
    // mcdc-deactivated: parseDeclaration placement gate; `initial` is only
    // true at offset 0 or at offset 3 behind a BOM, and both declaration_seen
    // and root_count are set by passes that leave reader.position beyond
    // those offsets, so conditions 2 and 3 cannot be true while condition 1 is
    // false. Condition 5 is likewise constant: parsePi has already rejected
    // `(target_end < term) && !isSpace(src[target_end])`, so reaching here
    // with `target_end < term` implies the byte IS spacing. Only the
    // `target_end >= term` condition varies.
    if (!initial or reader.declaration_seen != 0 or reader.root_count != 0 or
        target_end >= term or !isSpace(src[target_end]))
    {
        return ra8_err_validation_failed;
    }
    var cursor: XmlAttrCursor = .{ .position = @intCast(target_end), .emitted = 0 };
    var saw_encoding = false;
    var saw_standalone = false;
    var count: u16 = 0;
    while (@as(usize, cursor.position) < term) {
        while (@as(usize, cursor.position) < term and isSpace(src[cursor.position])) {
            cursor.position += 1;
        }
        if (@as(usize, cursor.position) == term) {
            break;
        }
        var attribute = emptyAttribute();
        const err = parseAttr(src, @intCast(term), &cursor, &attribute);
        if (err != ra8_ok or
            !parseDeclarationAttr(src, &attribute, count, &saw_encoding, &saw_standalone))
        {
            return ra8_err_validation_failed;
        }
        count += 1;
    }
    if (count == 0) {
        return ra8_err_validation_failed;
    }
    reader.declaration_seen = 1;
    reader.position = term + 2;
    return ra8_ok;
}

/// Validate and skip a PI or the leading XML declaration. QName-validates
/// the target and reserves case-insensitive XML.
fn parsePi(reader: *XmlReader) Ra8Err {
    const src = reader.source;
    const target_start: usize = reader.position + 2;
    var term: usize = 0;
    var err = findTerminator(src, target_start, "?>", &term);
    if (err != ra8_ok) {
        return err;
    }
    var target_end: usize = 0;
    err = parseQname(src[0..term], target_start, &target_end);
    if (err != ra8_ok or (target_end < term and !isSpace(src[target_end]))) {
        return ra8_err_validation_failed;
    }
    if (isXmlTarget(src, target_start, target_end)) {
        if (!matchesAt(src, target_start, "xml")) {
            return ra8_err_validation_failed;
        }
        return parseDeclaration(reader, target_end, term);
    }
    err = validateRaw(src.ptr, target_end, term);
    if (err == ra8_ok) {
        reader.position = term + 2;
    }
    return err;
}

/// Validate and emit one CDATA payload. CDATA is accepted only within a
/// live element and aliases source.
fn parseCdata(reader: *XmlReader, event: *XmlEvent) Ra8Err {
    if (reader.stack_size == 0) {
        return ra8_err_validation_failed;
    }
    const src = reader.source;
    const content: usize = reader.position + xml_cdata_open_bytes;
    var term: usize = 0;
    var err = findTerminator(src, content, "]]>", &term);
    if (err != ra8_ok) {
        return err;
    }
    err = validateRaw(src.ptr, content, term);
    if (err != ra8_ok) {
        return err;
    }
    event.kind = xml_event_cdata;
    event.depth = reader.stack_size;
    event.markup = .{ .offset = @intCast(content), .length = @intCast(term - content) };
    reader.position = term + 3;
    return ra8_ok;
}

/// Dispatch comment, CDATA, DOCTYPE, or processing instruction. Fails
/// closed for unsupported declarations and malformed openers.
fn parseSpecial(reader: *XmlReader, event: *XmlEvent, out_emitted: *bool) Ra8Err {
    const src = reader.source;
    const pos: usize = reader.position;
    out_emitted.* = false;
    if (matchesAt(src, pos, "<!--")) {
        return parseComment(reader);
    }
    if (matchesAt(src, pos, "<![CDATA[")) {
        const err = parseCdata(reader, event);
        out_emitted.* = (err == ra8_ok);
        return err;
    }
    if (matchesAt(src, pos, "<!DOCTYPE")) {
        return parseDoctype(reader);
    }
    // mcdc-deactivated: parseSpecial processing-instruction probe;
    // xml_reader_next rejects `(position + 1) >= source.len` before
    // dispatching here, so `(pos + 2) <= source.len` holds on every reachable
    // call and only the '?' byte test varies.
    if (pos + 2 <= src.len and src[pos + 1] == '?') {
        return parsePi(reader);
    }
    return ra8_err_validation_failed;
}

/// Validate and emit one text run: validates UTF-8/entities, rejects raw
/// `]]>`, and enforces outer whitespace-only placement.
fn parseText(reader: *XmlReader, event: *XmlEvent) Ra8Err {
    const src = reader.source;
    const start: usize = reader.position;
    while (reader.position < src.len and src[reader.position] != '<') {
        reader.position += 1;
    }
    const span = XmlSpan{ .offset = @intCast(start), .length = @intCast(reader.position - start) };
    var decoded: usize = 0;
    const err = decodedSize(src, span, &decoded);
    if (err != ra8_ok) {
        return err;
    }
    if (std.mem.indexOf(u8, src[start..reader.position], "]]>") != null) {
        return ra8_err_validation_failed;
    }
    if (reader.stack_size == 0) {
        for (src[start..reader.position]) |byte| {
            if (!isSpace(byte)) {
                return ra8_err_validation_failed;
            }
        }
    }
    event.kind = xml_event_text;
    event.depth = reader.stack_size;
    event.markup = span;
    return ra8_ok;
}

/// Initialise a pull pass over immutable bytes. A leading UTF-8 BOM is
/// consumed only when it begins at byte zero.
pub fn xml_reader_init(reader_opt: ?*XmlReader, source_opt: ?[*]const u8, source_len: usize, workspace_opt: ?*XmlWorkspace) Ra8Err {
    const reader = reader_opt orelse return ra8_err_null_ptr;
    const source_ptr = source_opt orelse return ra8_err_null_ptr;
    const workspace = workspace_opt orelse return ra8_err_null_ptr;
    if (source_len == 0 or source_len > std.math.maxInt(u32)) {
        return ra8_err_invalid_size;
    }
    const source = source_ptr[0..source_len];
    reader.* = .{
        .source = source,
        .position = 0,
        .workspace = workspace,
        .stack_size = 0,
        .root_count = 0,
        .root_closed = 0,
        .declaration_seen = 0,
        .doctype_seen = 0,
        .finished = 0,
    };
    if (source.len >= 3 and source[0] == utf8_bom_first and
        source[1] == utf8_bom_second and source[2] == utf8_bom_third)
    {
        reader.position = 3;
    }
    return ra8_ok;
}

/// Return the next semantic event and validate syntax incrementally.
pub fn xml_reader_next(reader_opt: ?*XmlReader, out_event_opt: ?*XmlEvent) Ra8Err {
    const reader = reader_opt orelse return ra8_err_null_ptr;
    const out_event = out_event_opt orelse return ra8_err_null_ptr;
    const src = reader.source;
    out_event.* = emptyEvent();
    while (reader.position < src.len) {
        if (src[reader.position] != '<') {
            return parseText(reader, out_event);
        }
        if (reader.position + 1 >= src.len) {
            return ra8_err_validation_failed;
        }
        const next = src[reader.position + 1];
        if (next == '!' or next == '?') {
            var emitted = false;
            const err = parseSpecial(reader, out_event, &emitted);
            if (err != ra8_ok or emitted) {
                return err;
            }
            continue;
        }
        var end: usize = 0;
        const scan_err = findMarkupEnd(src, reader.position, &end);
        if (scan_err != ra8_ok) {
            return scan_err;
        }
        if (next == '/') {
            return parseEnd(reader, end, out_event);
        }
        return parseStart(reader, end, out_event);
    }
    // mcdc-deactivated: xml_reader_next end-of-document completeness gate;
    // root_closed is set by the only two ways the element stack can drain
    // back to zero after a root was started (a self-closing root in
    // parseStart, a matching end tag in parseEnd), so
    // `stack_size == 0 && root_count == 1 && root_closed == 0` is unreachable
    // and the third condition cannot flip independently.
    if (reader.stack_size != 0 or reader.root_count != 1 or reader.root_closed == 0) {
        return ra8_err_validation_failed;
    }
    reader.finished = 1;
    return ra8_ok;
}

/// Validate a complete document before any consumer mutation.
pub fn xml_validate(source: ?[*]const u8, source_len: usize, workspace: ?*XmlWorkspace) Ra8Err {
    var reader: XmlReader = undefined;
    var err = xml_reader_init(&reader, source, source_len, workspace);
    while (err == ra8_ok) {
        var event = emptyEvent();
        err = xml_reader_next(&reader, &event);
        if (err != ra8_ok or event.kind == xml_event_none) {
            break;
        }
    }
    return err;
}

test "parseDoctype rejects truncated and mistyped DOCTYPE headers" {
    const truncated = "<!DOC";
    const mistyped = "<!DOCTYPX a>";
    var workspace: XmlWorkspace = .{};
    var reader: XmlReader = .{};
    try std.testing.expectEqual(ra8_ok, xml_reader_init(&reader, truncated.ptr, truncated.len, &workspace));
    try std.testing.expectEqual(ra8_err_validation_failed, parseDoctype(&reader));
    try std.testing.expectEqual(ra8_ok, xml_reader_init(&reader, mistyped.ptr, mistyped.len, &workspace));
    try std.testing.expectEqual(ra8_err_validation_failed, parseDoctype(&reader));
}

test "parseQname accepts qualified names and rejects invalid starts" {
    var out: usize = 0;
    const simple = "svg:rect";
    try std.testing.expectEqual(ra8_ok, parseQname(simple, 0, &out));
    try std.testing.expectEqual(@as(usize, 8), out);
    const two_colons = "a:b:c";
    try std.testing.expectEqual(ra8_ok, parseQname(two_colons, 0, &out));
    try std.testing.expectEqual(@as(usize, 3), out);
    const digit_start = "1abc";
    try std.testing.expectEqual(ra8_err_validation_failed, parseQname(digit_start, 0, &out));
}

test "xml_reader_init and xml_validate reject null pointers and malformed comments" {
    var workspace: XmlWorkspace = .{};
    var reader: XmlReader = .{};
    const doc = "<root/>";
    try std.testing.expectEqual(ra8_err_null_ptr, xml_reader_init(null, doc.ptr, doc.len, &workspace));
    try std.testing.expectEqual(ra8_err_null_ptr, xml_reader_init(&reader, doc.ptr, doc.len, null));
    const bad_comment = "<!-- a -- b --><root/>";
    try std.testing.expectEqual(ra8_err_validation_failed, xml_validate(bad_comment.ptr, bad_comment.len, &workspace));
}

const xml = @This();

fn deepDocument(destination: []u8, levels: u16) !usize {
    const xml_open = "<x>";
    const xml_close = "</x>";
    var used: usize = 0;
    for (0..levels) |_| {
        try std.testing.expect(used + xml_open.len <= destination.len);
        @memcpy(destination[used..][0..xml_open.len], xml_open);
        used += xml_open.len;
    }
    for (0..levels) |_| {
        try std.testing.expect(used + xml_close.len <= destination.len);
        @memcpy(destination[used..][0..xml_close.len], xml_close);
        used += xml_close.len;
    }
    return used;
}

fn reject(source: []const u8) !void {
    var workspace: xml.XmlWorkspace = .{};
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_validate(source.ptr, source.len, &workspace),
    );
}

fn expectNoBom(source: []const u8) !void {
    var workspace: xml.XmlWorkspace = .{};
    var reader: xml.XmlReader = .{};
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(@as(u32, 0), reader.position);
}

test "depth bound" {
    var s_source: [4096]u8 = @splat(0);
    var workspace: xml.XmlWorkspace = .{};
    var length = try deepDocument(&s_source, xml.xml_max_element_depth);
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(&s_source, length, &workspace));
    length = try deepDocument(&s_source, xml.xml_max_element_depth + 1);
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_validate(&s_source, length, &workspace),
    );
}

test "independent readers" {
    const left = "<a><b x='1'/>left</a>";
    const right = "<r><s/>right</r>";
    var left_workspace: xml.XmlWorkspace = .{};
    var right_workspace: xml.XmlWorkspace = .{};
    var left_reader: xml.XmlReader = .{};
    var right_reader: xml.XmlReader = .{};
    var event: xml.XmlEvent = .{};
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_reader_init(&left_reader, left.ptr, left.len, &left_workspace),
    );
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_reader_init(&right_reader, right.ptr, right.len, &right_workspace),
    );
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&left_reader, &event));
    try std.testing.expect(xml.xml_span_equal(left.ptr, left.len, event.name, "a"));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&right_reader, &event));
    try std.testing.expect(xml.xml_span_equal(right.ptr, right.len, event.name, "r"));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&left_reader, &event));
    try std.testing.expect(xml.xml_span_equal(left.ptr, left.len, event.name, "b"));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&right_reader, &event));
    try std.testing.expect(xml.xml_span_equal(right.ptr, right.len, event.name, "s"));
    try std.testing.expectEqual(@as(u32, 1), left_workspace.frames[0].name_offset);
    try std.testing.expectEqual(@as(u32, 1), right_workspace.frames[0].name_offset);
}

test "public reader guards" {
    const source = "<a x='1'/>";
    var workspace: xml.XmlWorkspace = .{};
    var reader: xml.XmlReader = .{};
    var event: xml.XmlEvent = .{};
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_reader_init(null, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_reader_init(&reader, null, source.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_reader_init(&reader, source.ptr, source.len, null),
    );
    try std.testing.expectEqual(
        xml.ra8_err_invalid_size,
        xml.xml_reader_init(&reader, source.ptr, 0, &workspace),
    );
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.ra8_err_null_ptr, xml.xml_reader_next(null, &event));
    try std.testing.expectEqual(xml.ra8_err_null_ptr, xml.xml_reader_next(&reader, null));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor: xml.XmlAttrCursor = .{ .position = 7, .emitted = 8 };
    xml.xml_attr_begin(null, &cursor);
    try std.testing.expectEqual(@as(u32, 7), cursor.position);
    try std.testing.expectEqual(@as(u16, 8), cursor.emitted);
    xml.xml_attr_begin(&event, null);
    xml.xml_attr_begin(&event, &cursor);
    var attribute: xml.XmlAttribute = .{};
    var present: bool = false;
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_attr_next(null, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, null, &cursor, &attribute, &present),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, &event, null, &attribute, &present),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, null, &present),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, null),
    );
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expect(present);

    var forged = event;
    forged.markup.offset = std.math.maxInt(u32);
    xml.xml_attr_begin(&forged, &cursor);
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &forged, &cursor, &attribute, &present),
    );
}

test "entities and faults" {
    const source = "<r a='A&amp;&#x42;&#67;' b=\"q\"> x &lt; y </r>";
    var snapshot: [source.len]u8 = @splat(0);
    @memcpy(&snapshot, source);
    var workspace: xml.XmlWorkspace = .{};
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(source.ptr, source.len, &workspace));
    try std.testing.expectEqualSlices(u8, &snapshot, source);

    var reader: xml.XmlReader = .{};
    var event: xml.XmlEvent = .{};
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&reader, &event));
    try std.testing.expectEqual(@as(u16, 2), event.attribute_count);

    var cursor: xml.XmlAttrCursor = .{};
    var attribute: xml.XmlAttribute = .{};
    var present: bool = false;
    xml.xml_attr_begin(&event, &cursor);
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expect(present and xml.xml_span_equal(source.ptr, source.len, attribute.name, "a"));

    var decoded: [8]u8 = @splat(0);
    var decoded_len: usize = 0;
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_decode(source.ptr, source.len, attribute.value, &decoded, decoded.len, &decoded_len),
    );
    try std.testing.expectEqual(@as(usize, 4), decoded_len);
    try std.testing.expectEqualStrings("A&BC", std.mem.sliceTo(&decoded, 0));

    const mismatch = "<a><b></a></b>";
    const bad_entity = "<a>&unknown;</a>";
    const duplicate = "<a x='1' x='2'/>";
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_validate(mismatch.ptr, mismatch.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_validate(bad_entity.ptr, bad_entity.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_validate(duplicate.ptr, duplicate.len, &workspace),
    );
}

test "entity comparison" {
    const source = [_]u8{
        '<', 'r', ' ', 'a', '=', '\'', 0xC3, 0xA9, '\'', ' ', 'b', '=', '\'', '&', '#', 'x', 'E', '9', ';', '\'', '/', '>',
    };
    var workspace: xml.XmlWorkspace = .{};
    var reader: xml.XmlReader = .{};
    var event: xml.XmlEvent = .{};
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_reader_init(&reader, &source, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor: xml.XmlAttrCursor = .{};
    var left: xml.XmlAttribute = .{};
    var right: xml.XmlAttribute = .{};
    var present: bool = false;
    xml.xml_attr_begin(&event, &cursor);
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_attr_next(&source, source.len, &event, &cursor, &left, &present),
    );
    try std.testing.expect(present);
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_attr_next(&source, source.len, &event, &cursor, &right, &present),
    );
    try std.testing.expect(present);
    try std.testing.expect(xml.xml_decoded_equal(&source, source.len, left.value, right.value));
}

test "hostile syntax" {
    const close_space = "<a></a >";
    const good_colon = "<a:b c:d='1'/>";
    var workspace: xml.XmlWorkspace = .{};
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(close_space.ptr, close_space.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(good_colon.ptr, good_colon.len, &workspace));

    try reject("<1a/>");
    try reject("<-a/>");
    try reject("<:a/>");
    try reject("<a:/>");
    try reject("<a:b:c/>");
    try reject("<a>&#1;</a>");
    try reject("<a>&#0;</a>");
    try reject("<a>]]></a>");
    try reject("<a><!--x--y--></a>");
    try reject("<a><!--x---></a>");
    try reject("<!--x--><?xml version='1.0'?><a/>");
    try reject(&[_]u8{ '<', 'a', '>', 1, '<', '/', 'a', '>' });
    try reject(&[_]u8{ '<', 'a', '>', 0, '<', '/', 'a', '>' });
    try reject(&[_]u8{ '<', 'a', '>', 0xC0, 0x80, '<', '/', 'a', '>' });
    try reject(&[_]u8{ '<', 'a', ' ', 'x', '=', '\'', 0xC0, 0x80, '\'', '/', '>' });
}

test "character classes" {
    const names = "<_A:b-c.d1\tq='1'\nr='2'\rs='3' />";
    const entities = "<a>&amp;&lt;&gt;&quot;&apos;&#65;&#x42;</a>";
    const utf8 = "<a>\xC3\xA9\xE2\x82\xAC\xF0\x90\x80\x80</a>";
    var workspace: xml.XmlWorkspace = .{};
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(names.ptr, names.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(entities.ptr, entities.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(utf8.ptr, utf8.len, &workspace));

    try reject(&[_]u8{ '<', 'a', '>', 0xE0, 0x80, 0x80, '<', '/', 'a', '>' });
    try reject(&[_]u8{ '<', 'a', '>', 0xF0, 0x80, 0x80, 0x80, '<', '/', 'a', '>' });
    try reject(&[_]u8{ '<', 'a', '>', 0xED, 0xA0, 0x80, '<', '/', 'a', '>' });
    try reject(&[_]u8{ '<', 'a', '>', 0xF4, 0x90, 0x80, 0x80, '<', '/', 'a', '>' });
    try reject(&[_]u8{ '<', 'a', '>', 0xE2, 0x82 });
    try reject("<a>&#x;</a>");
    try reject("<a>&#xG;</a>");
    try reject("<a>&#x110000;</a>");
}

test "declarations and bom" {
    const declaration = "<?xml version='1.0' encoding='UTF-8' standalone='yes'?><a/>";
    const lower_encoding = "<?xml version='1.0' encoding='utf-8'?><a/>";
    const doctype = "<!DOCTYPE html><html/>";
    const system_id = "<!DOCTYPE html SYSTEM 'urn:x>y'><html/>";
    const public_id = "<!DOCTYPE html PUBLIC '-//W3C//DTD XHTML 1.1//EN' 'xhtml11.dtd'><html/>";
    const valid_pi = "<?build target?><a><?inside?></a><?after?>";
    const bom_tail = "<?xml version='1.0' encoding='UTF-8'?><!DOCTYPE a><a/>";
    var bom: [3 + bom_tail.len]u8 = @splat(0);
    bom[0] = @intCast(utf8_bom_first);
    bom[1] = @intCast(utf8_bom_second);
    bom[2] = @intCast(utf8_bom_third);
    @memcpy(bom[3..], bom_tail);

    const feff_text = [_]u8{ '<', 'a', '>', 0xEF, 0xBB, 0xBF, '<', '/', 'a', '>' };
    var workspace: xml.XmlWorkspace = .{};
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(declaration.ptr, declaration.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(lower_encoding.ptr, lower_encoding.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(doctype.ptr, doctype.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(system_id.ptr, system_id.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(public_id.ptr, public_id.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(valid_pi.ptr, valid_pi.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(&bom, bom.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(&feff_text, feff_text.len, &workspace));

    try reject("<?XML version='1.0'?><a/>");
    try reject("<?xml version='1.1'?><a/>");
    try reject("<?xml version='1.0' encoding='ISO-8859-1'?><a/>");
    try reject("<?xml version='1.0' encoding='Utf-8'?><a/>");
    try reject("<?1build?><a/>");
    try reject("<!DOCTYPE a [<!ENTITY x 'x'>]><a/>");
    try reject("<!ENTITY x 'x'><a/>");
    try reject("<a/><!DOCTYPE a>");
    try reject(&[_]u8{ 0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF, '<', 'a', '/', '>' });
    try reject(&[_]u8{ ' ', 0xEF, 0xBB, 0xBF, '<', 'a', '/', '>' });
}

test "declaration faults" {
    try reject("<?xml version='1.0'?><?xml version='1.0'?><a/>");
    try reject("<?xml version='1.0' other='x'?><a/>");
    try reject("<?xml version='1.0' encoding='UTF-8' encoding='UTF-8'?><a/>");
    try reject("<?xml version='1.0' standalone='maybe'?><a/>");
    try reject("<!DOCTYPE a PUBLIC '[' 'sys'><a/>");
    try reject("<!DOCTYPE a SYSTEM><a/>");
    try reject("<!DOCTYPE a PUBLIC 'id'><a/>");
    try reject("<!DOCTYPE a SYSTEMX 'sys'><a/>");
    try reject("<!DOCTYPE a SYSTEM 'sys><a/>");
}

test "span bounds and prefix" {
    const source = "<r a='123&amp;456'/>";
    var workspace: xml.XmlWorkspace = .{};
    var reader: xml.XmlReader = .{};
    var event: xml.XmlEvent = .{};
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor: xml.XmlAttrCursor = .{};
    var attribute: xml.XmlAttribute = .{};
    var present: bool = false;
    xml.xml_attr_begin(&event, &cursor);
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expect(present);

    var decoded: [5]u8 = @splat(0);
    var length: usize = 0;
    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_decode_prefix(source.ptr, source.len, attribute.value, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(@as(usize, 4), length);
    try std.testing.expectEqualStrings("123&", std.mem.sliceTo(&decoded, 0));

    const forged: xml.XmlSpan = .{ .offset = std.math.maxInt(u32), .length = 8 };
    try std.testing.expect(!xml.xml_span_equal(source.ptr, source.len, forged, "x"));
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_decoded_size(source.ptr, source.len, forged, &length),
    );
}

test "public span guards" {
    const names = "ns:a";
    const values = "A&amp;A&amp;B";
    const name: xml.XmlSpan = .{ .offset = 0, .length = 4 };
    const left: xml.XmlSpan = .{ .offset = 0, .length = 6 };
    const right: xml.XmlSpan = .{ .offset = 6, .length = 6 };
    const different: xml.XmlSpan = .{ .offset = 12, .length = 1 };
    const forged: xml.XmlSpan = .{ .offset = std.math.maxInt(u32), .length = 8 };
    var decoded: [3]u8 = @splat(0);
    var length: usize = 0;

    try std.testing.expectEqual(
        xml.ra8_ok,
        xml.xml_decode(values.ptr, values.len, left, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(@as(usize, 2), length);
    try std.testing.expectEqualStrings("A&", std.mem.sliceTo(&decoded, 0));
    try std.testing.expectEqual(
        xml.ra8_err_no_mem,
        xml.xml_decode(values.ptr, values.len, left, &decoded, 2, &length),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decode(null, values.len, left, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decode(values.ptr, values.len, left, null, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decode(values.ptr, values.len, left, &decoded, decoded.len, null),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decode_prefix(null, values.len, left, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decode_prefix(values.ptr, values.len, left, null, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decode_prefix(values.ptr, values.len, left, &decoded, decoded.len, null),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decoded_size(null, values.len, left, &length),
    );
    try std.testing.expectEqual(
        xml.ra8_err_null_ptr,
        xml.xml_decoded_size(values.ptr, values.len, left, null),
    );
    try std.testing.expect(xml.xml_span_equal(names.ptr, names.len, name, "ns:a"));
    try std.testing.expect(!xml.xml_span_equal(null, names.len, name, "ns:a"));
    try std.testing.expect(!xml.xml_span_equal(names.ptr, names.len, name, null));
    try std.testing.expect(!xml.xml_span_equal(names.ptr, names.len, name, "ns:b"));
    try std.testing.expect(!xml.xml_span_equal(names.ptr, names.len, name, "ns:ab"));
    try std.testing.expect(!xml.xml_span_equal(names.ptr, names.len, name, "ns:"));
    try std.testing.expect(xml.xml_span_local_equal(names.ptr, names.len, name, "a"));
    try std.testing.expect(!xml.xml_span_local_equal(names.ptr, names.len, name, null));
    try std.testing.expect(!xml.xml_span_local_equal(null, names.len, name, "a"));
    try std.testing.expect(!xml.xml_span_local_equal(names.ptr, names.len, forged, "a"));
    try std.testing.expect(xml.xml_decoded_equal(values.ptr, values.len, left, right));
    try std.testing.expect(!xml.xml_decoded_equal(values.ptr, values.len, left, different));
    try std.testing.expect(!xml.xml_decoded_equal(values.ptr, values.len, left, forged));
    try std.testing.expect(!xml.xml_decoded_equal(null, values.len, left, right));
}

test "doctype lexer vectors" {
    var workspace: xml.XmlWorkspace = .{};
    const tab_spacing = "<!DOCTYPE\ta\t\r\n><a/>";
    const double_quoted = "<!DOCTYPE a SYSTEM \"x\"><a/>";
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(tab_spacing.ptr, tab_spacing.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(double_quoted.ptr, double_quoted.len, &workspace));
    try reject("<!DOCTYPE a><!DOCTYPE b><a/>");
    try reject("<!DOCTYPE");
    try reject("<!DOCTYPE a SYSTEM ");
    try reject("<!DOCTYPE a SYSTEM x>");
    try reject("<!DOCTYPE a xy");
    try reject("<!DOCTYPE a ");
    try reject("<!DOCTYPE a'sys'>");
    try reject("<!DOCTYPE a SYSTEM 'x'y>");
}

test "xml lexer vectors" {
    var workspace: xml.XmlWorkspace = .{};
    const hex_letter = "<a>&#xab;</a>";
    const hex_upper_x = "<a>&#X41;</a>";
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(hex_letter.ptr, hex_letter.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(hex_upper_x.ptr, hex_upper_x.len, &workspace));
    try reject("<a{/>");
    try reject("<>");
    try reject("<a:>");
    try reject(&[_]u8{ '<', 'a', '>', 0xF5, '<', '/', 'a', '>' });
    try reject("<a>&#+1;</a>");
    try reject("<a>&#xg;</a>");
    try reject("<a>&#x/;</a>");
    try reject("<a>&#41</a>");
}

test "xml attribute vectors" {
    var workspace: xml.XmlWorkspace = .{};
    const slash_space = "<a / >";
    const space_tag = "<a ></a>";
    const spaced_equals = "<a x = '1'/>";
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(slash_space.ptr, slash_space.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(space_tag.ptr, space_tag.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(spaced_equals.ptr, spaced_equals.len, &workspace));
    try reject("<a x></a>");
    try reject("<a x y='1'></a>");
    try reject("<a x=></a>");
    try reject("<a x=1></a>");
    try reject("<a /x>");
}

test "xml attr guard vectors" {
    const source = "<a x='12'/>";
    var workspace: xml.XmlWorkspace = .{};
    var reader: xml.XmlReader = .{};
    var event: xml.XmlEvent = .{};
    var attribute: xml.XmlAttribute = .{};
    var present: bool = false;
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_init(&reader, source.ptr, source.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor: xml.XmlAttrCursor = .{};
    var forged_name = event;
    forged_name.name.offset = std.math.maxInt(u32);
    xml.xml_attr_begin(&forged_name, &cursor);
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &forged_name, &cursor, &attribute, &present),
    );

    var empty_markup = event;
    empty_markup.markup.length = 0;
    xml.xml_attr_begin(&empty_markup, &cursor);
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &empty_markup, &cursor, &attribute, &present),
    );

    var parked: xml.XmlAttrCursor = .{
        .position = event.markup.offset + event.markup.length - 1,
        .emitted = 0,
    };
    try std.testing.expectEqual(
        xml.ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &event, &parked, &attribute, &present),
    );
}

test "xml structure vectors" {
    var workspace: xml.XmlWorkspace = .{};
    const empty_comment = "<a><!----></a>";
    const bracket_text = "<a>]x]]yy</a>";
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(empty_comment.ptr, empty_comment.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(bracket_text.ptr, bracket_text.len, &workspace));
    try reject("<a/><b/>");
    try reject("<a></a x>");
    try reject("</a>");
    try reject("<a></ab>");
    try reject("<!");
}

test "xml pi vectors" {
    var workspace: xml.XmlWorkspace = .{};
    const alt_targets = "<?yml a?><?xnl a?><?xmz a?><a/>";
    const standalone_no = "<?xml version='1.0' standalone='no'?><a/>";
    const trailing_space = "<?xml version='1.0' ?><a/>";
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(alt_targets.ptr, alt_targets.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(standalone_no.ptr, standalone_no.len, &workspace));
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(trailing_space.ptr, trailing_space.len, &workspace));
    try reject("<?xml encoding='UTF-8'?><a/>");
    try reject("<?xml version='1.0' standalone='yes' encoding='UTF-8'?><a/>");
    try reject("   <?xml version='1.0'?><a/>");
    try reject("<?xml?><a/>");
    try reject("<?xml version='1.0' x?><a/>");
    try reject("<?xml version='1.0?><a/>");
    try reject("<?ab'c'?><a/>");
}

test "xml public boundary vectors" {
    const values = "A&amp;A&amp;B";
    const short_bom = [_]u8{ 0xEF, 0xBB };
    const wrong_two = [_]u8{ 0xEF, 0x41, 0x42 };
    const wrong_three = [_]u8{ 0xEF, 0xBB, 0x41 };
    const left: xml.XmlSpan = .{ .offset = 0, .length = 6 };
    const right: xml.XmlSpan = .{ .offset = 6, .length = 6 };
    const overrun: xml.XmlSpan = .{ .offset = 0, .length = values.len + 1 };
    const forged: xml.XmlSpan = .{ .offset = std.math.maxInt(u32), .length = 8 };
    var decoded: [3]u8 = @splat(0);
    var length: usize = 0;
    var workspace: xml.XmlWorkspace = .{};
    var reader: xml.XmlReader = .{};
    try std.testing.expect(!xml.xml_span_equal(values.ptr, values.len, overrun, "A&"));
    try std.testing.expectEqual(
        xml.ra8_err_no_mem,
        xml.xml_decode(values.ptr, values.len, left, &decoded, 0, &length),
    );
    try std.testing.expect(!xml.xml_decoded_equal(values.ptr, values.len, forged, right));
    try std.testing.expectEqual(
        xml.ra8_err_invalid_size,
        xml.xml_reader_init(&reader, values.ptr, @as(usize, std.math.maxInt(u32)) + 1, &workspace),
    );
    try expectNoBom(&short_bom);
    try expectNoBom(&wrong_two);
    try expectNoBom(&wrong_three);
}
