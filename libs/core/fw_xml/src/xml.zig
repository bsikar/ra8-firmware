//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Markup-scanning half (RA8FW-1158) and DOCTYPE validator (RA8FW-1206) of the
//! `xml` reader library, backed by decode primitives in `xml_decode.zig`.

const std = @import("std");
const decode = @import("xml_decode.zig");

pub const ra8_err_t = decode.ra8_err_t;
pub const k_ra8_ok = decode.k_ra8_ok;
pub const k_ra8_err_no_mem = decode.k_ra8_err_no_mem;
pub const k_ra8_err_null_ptr = decode.k_ra8_err_null_ptr;
pub const k_ra8_err_invalid_size = decode.k_ra8_err_invalid_size;
pub const k_ra8_err_validation_failed = decode.k_ra8_err_validation_failed;

pub const xml_span_t = decode.xml_span_t;

const k_priv_xml_encoding_bytes = decode.k_priv_xml_encoding_bytes;
const k_priv_xml_cdata_open_bytes = decode.k_priv_xml_cdata_open_bytes;
const k_priv_xml_doctype_open_bytes = decode.k_priv_xml_doctype_open_bytes;
const k_priv_utf8_bom_first = decode.k_priv_utf8_bom_first;
const k_priv_utf8_bom_second = decode.k_priv_utf8_bom_second;
const k_priv_utf8_bom_third = decode.k_priv_utf8_bom_third;

const priv_xml_span_valid = decode.priv_xml_span_valid;
const priv_xml_bytes_equal = decode.priv_xml_bytes_equal;
const priv_xml_raw = decode.priv_xml_raw;
pub const xml_decode = decode.xml_decode;
pub const xml_decode_prefix = decode.xml_decode_prefix;
pub const xml_decoded_size = decode.xml_decoded_size;
pub const xml_span_equal = decode.xml_span_equal;
pub const xml_span_local_equal = decode.xml_span_local_equal;
pub const xml_decoded_equal = decode.xml_decoded_equal;

// Markup-scanning half of the strict XML pull reader.
// QName scanning, attribute parsing and duplicate rejection, start/end/text/
// CDATA/comment/PI/declaration events, and the pull-reader driver.

// ---- xml.h reader types (extern layout matches the C header) ---------------
pub const k_xml_max_element_depth: u16 = 499;
pub const k_xml_workspace_frames: u16 = 512;

pub const k_xml_event_none: u8 = 0;
pub const k_xml_event_start: u8 = 1;
pub const k_xml_event_end: u8 = 2;
pub const k_xml_event_text: u8 = 3;
pub const k_xml_event_cdata: u8 = 4;

pub const xml_attribute_t = extern struct { name: xml_span_t, value: xml_span_t };
pub const xml_frame_t = extern struct { name_offset: u32, name_length: u16, consumer: u16 };
pub const xml_workspace_t = extern struct { frames: [k_xml_workspace_frames]xml_frame_t };
pub const xml_event_t = extern struct {
    markup: xml_span_t,
    name: xml_span_t,
    depth: u16,
    attribute_count: u16,
    kind: u8,
    self_closing: u8,
};
pub const xml_attr_cursor_t = extern struct { position: u32, emitted: u16 };
pub const xml_reader_t = extern struct {
    source: ?[*]const u8,
    source_len: usize,
    position: usize,
    workspace: [*c]xml_workspace_t,
    stack_size: u16,
    root_count: u8,
    root_closed: u8,
    declaration_seen: u8,
    doctype_seen: u8,
    finished: u8,
};

// DOCTYPE validator: rejects DOCTYPE declarations and enforces well-formedness.
// verbatim. Accepts and ignores lexically valid bare, SYSTEM, and PUBLIC
// declarations before the root without resolving external resources;
// internal subsets and unsupported declaration forms fail closed.

/// Skip XML spacing and report whether at least one byte was consumed;
/// advances only inside the supplied half-open byte range.
fn internal_skip_space(source: [*]const u8, end: usize, position: *usize) bool {
    const initial = position.*;
    while ((position.* < end) and internal_space(source[position.*])) {
        position.* += 1;
    }
    return position.* != initial;
}

/// The XML PubidChar subset accepted in public identifiers: XML spacing,
/// alphanumerics, and XML punctuation.
fn internal_pubid_byte(byte: u8) bool {
    const punctuation = "-'()+,./:=?;!*#@$_%";
    return (byte == ' ') or (byte == '\r') or (byte == '\n') or
        ((byte >= 'A') and (byte <= 'Z')) or
        ((byte >= 'a') and (byte <= 'z')) or
        ((byte >= '0') and (byte <= '9')) or
        ((byte != 0) and (std.mem.indexOfScalar(u8, punctuation, byte) != null));
}

/// Parse one quoted system or public identifier literal: respects either
/// quote and validates optional PubidChar bytes; no resource is fetched.
fn internal_literal(source: [*]const u8, end: usize, position: *usize, public_id: bool) ra8_err_t {
    if ((position.* >= end) or
        ((source[position.*] != '\'') and (source[position.*] != '"')))
    {
        return k_ra8_err_validation_failed;
    }
    const quote = source[position.*];
    position.* += 1;
    const start = position.*;
    while ((position.* < end) and (source[position.*] != quote)) {
        if (public_id and !internal_pubid_byte(source[position.*])) {
            return k_ra8_err_validation_failed;
        }
        position.* += 1;
    }
    if (position.* >= end) {
        return k_ra8_err_validation_failed;
    }
    const err: ra8_err_t = if (public_id) k_ra8_ok else priv_xml_raw(source, start, position.*);
    position.* += 1;
    return err;
}

/// Consume an exact ASCII keyword followed by required spacing; matching is
/// intentionally case-sensitive.
fn internal_keyword(source: [*]const u8, end: usize, position: *usize, keyword: []const u8) ra8_err_t {
    if ((position.* + keyword.len > end) or
        !priv_xml_bytes_equal(source, position.*, keyword.ptr, keyword.len))
    {
        return k_ra8_err_validation_failed;
    }
    position.* += keyword.len;
    return if (internal_skip_space(source, end, position)) k_ra8_ok else k_ra8_err_validation_failed;
}

/// Parse a SYSTEM or PUBLIC external identifier; external identifiers are
/// checked but never resolved.
fn internal_external_id(source: [*]const u8, end: usize, position: *usize) ra8_err_t {
    if (((position.* + 6) <= end) and priv_xml_bytes_equal(source, position.*, "SYSTEM".ptr, "SYSTEM".len)) {
        const err = internal_keyword(source, end, position, "SYSTEM");
        return if (err == k_ra8_ok) internal_literal(source, end, position, false) else err;
    }
    if (((position.* + 6) <= end) and priv_xml_bytes_equal(source, position.*, "PUBLIC".ptr, "PUBLIC".len)) {
        var err = internal_keyword(source, end, position, "PUBLIC");
        if (err == k_ra8_ok) {
            err = internal_literal(source, end, position, true);
        }
        if ((err == k_ra8_ok) and !internal_skip_space(source, end, position)) {
            err = k_ra8_err_validation_failed;
        }
        return if (err == k_ra8_ok) internal_literal(source, end, position, false) else err;
    }
    return k_ra8_err_validation_failed;
}

/// Bounded external-only DOCTYPE validator: the markup scanner reaches it at
/// the same seam the C-era TU used, and the export keeps the symbol stable
/// for the ABI callers that link the reader archive.
fn priv_xml_doctype(reader_opt: ?*xml_reader_t) callconv(.c) ra8_err_t {
    const reader = reader_opt orelse return k_ra8_err_null_ptr;
    const src = reader.source orelse return k_ra8_err_null_ptr;
    const end = reader.source_len;
    var position = reader.*.position;
    if ((reader.*.root_count != 0) or (reader.*.doctype_seen != 0) or
        ((position + k_priv_xml_doctype_open_bytes) > end) or
        !internal_matches(src, position, "<!DOCTYPE"))
    {
        return k_ra8_err_validation_failed;
    }
    position += k_priv_xml_doctype_open_bytes;
    if (!internal_skip_space(src, end, &position)) {
        return k_ra8_err_validation_failed;
    }
    var name_end: usize = 0;
    if (priv_xml_qname(src, end, position, &name_end) != k_ra8_ok) {
        return k_ra8_err_validation_failed;
    }
    position = name_end;
    const separated = internal_skip_space(src, end, &position);
    if ((position < end) and (src[position] != '>')) {
        if (!separated or (internal_external_id(src, end, &position) != k_ra8_ok)) {
            return k_ra8_err_validation_failed;
        }
        _ = internal_skip_space(src, end, &position);
    }
    if ((position >= end) or (src[position] != '>')) {
        return k_ra8_err_validation_failed;
    }
    reader.*.doctype_seen = 1;
    reader.*.position = position + 1;
    return k_ra8_ok;
}

fn empty_attribute() xml_attribute_t {
    return .{ .name = .{ .offset = 0, .length = 0 }, .value = .{ .offset = 0, .length = 0 } };
}

fn empty_event() xml_event_t {
    return .{
        .markup = .{ .offset = 0, .length = 0 },
        .name = .{ .offset = 0, .length = 0 },
        .depth = 0,
        .attribute_count = 0,
        .kind = k_xml_event_none,
        .self_closing = 0,
    };
}

/// XML spacing: space, tab, carriage return, and line feed only.
fn internal_space(c: u8) bool {
    return (c == ' ') or (c == '\t') or (c == '\n') or (c == '\r');
}

/// Locale-independent ASCII-letter classification.
fn internal_ascii_letter(c: u8) bool {
    return ((c >= 'A') and (c <= 'Z')) or ((c >= 'a') and (c <= 'z'));
}

/// Supported NCName start byte: ASCII letter or underscore.
fn internal_name_start(c: u8) bool {
    return internal_ascii_letter(c) or (c == '_');
}

/// Supported later NCName byte: start set plus digits, dot, and dash.
fn internal_name_continue(c: u8) bool {
    return internal_name_start(c) or ((c >= '0') and (c <= '9')) or (c == '.') or (c == '-');
}

/// Compare @p length source bytes at two offsets (the C memcmp name checks).
fn internal_bytes_same(source: [*]const u8, a: u32, b: u32, length: u32) bool {
    var i: u32 = 0;
    while (i < length) : (i += 1) {
        if (source[a + i] != source[b + i]) {
            return false;
        }
    }
    return true;
}

/// Compare bounded source bytes against a literal of known length.
fn internal_matches(source: [*]const u8, offset: usize, literal: []const u8) bool {
    return priv_xml_bytes_equal(source, offset, literal.ptr, literal.len);
}

/// Scan the supported QName subset over a bounded byte range: one or two
/// ASCII NCName components separated by at most one interior colon.
fn priv_xml_qname(source_opt: ?[*]const u8, end: usize, start: usize, out_end_opt: ?*usize) callconv(.c) ra8_err_t {
    const source = source_opt orelse return k_ra8_err_null_ptr;
    const out_end = out_end_opt orelse return k_ra8_err_null_ptr;
    if ((start >= end) or !internal_name_start(source[start])) {
        return k_ra8_err_validation_failed;
    }
    var cursor: usize = start + 1;
    var saw_colon = false;
    while (cursor < end) {
        const byte = source[cursor];
        if (internal_name_continue(byte)) {
            cursor += 1;
        } else if ((byte == ':') and !saw_colon and ((cursor + 1) < end) and
            internal_name_start(source[cursor + 1]))
        {
            saw_colon = true;
            cursor += 2;
        } else {
            break;
        }
    }
    out_end.* = cursor;
    return k_ra8_ok;
}

/// Initialise source-order attribute iteration for a start event.
pub fn xml_attr_begin(event_opt: ?*const xml_event_t, cursor_opt: ?*xml_attr_cursor_t) callconv(.c) void {
    const event = event_opt orelse return;
    const cursor = cursor_opt orelse return;
    cursor.position = event.name.offset +% event.name.length;
    cursor.emitted = 0;
}

/// Parse the equals sign, quote, and value of one XML attribute. Skips
/// allowed XML whitespace, requires a quoted value, rejects a literal
/// less-than sign, and advances the caller past the closing quote.
fn internal_attr_value(source: [*]const u8, end: u32, position: *u32, out: *xml_attribute_t) ra8_err_t {
    var cursor: u32 = position.*;
    while ((cursor < end) and internal_space(source[cursor])) {
        cursor += 1;
    }
    if ((cursor >= end) or (source[cursor] != '=')) {
        return k_ra8_err_validation_failed;
    }
    cursor += 1;
    while ((cursor < end) and internal_space(source[cursor])) {
        cursor += 1;
    }
    if ((cursor >= end) or ((source[cursor] != '\'') and (source[cursor] != '"'))) {
        return k_ra8_err_validation_failed;
    }
    const quote = source[cursor];
    cursor += 1;
    const value_start: u32 = cursor;
    while ((cursor < end) and (source[cursor] != quote)) {
        if (source[cursor] == '<') {
            return k_ra8_err_validation_failed;
        }
        cursor += 1;
    }
    if (cursor >= end) {
        return k_ra8_err_validation_failed;
    }
    out.*.value = .{ .offset = value_start, .length = cursor - value_start };
    position.* = cursor + 1;
    return k_ra8_ok;
}

/// Parse one attribute at a bounded tag cursor: QName, quoting, decoded
/// value, and cursor progression.
fn internal_attr_parse(source: [*]const u8, source_len: usize, end: u32, cursor: *xml_attr_cursor_t, out: *xml_attribute_t) ra8_err_t {
    var position: u32 = cursor.*.position;
    while ((position < end) and internal_space(source[position])) {
        position += 1;
    }
    const name_start: u32 = position;
    var name_end: usize = 0;
    if (priv_xml_qname(source, @as(usize, end), @as(usize, name_start), &name_end) != k_ra8_ok) {
        return k_ra8_err_validation_failed;
    }
    position = @intCast(name_end);
    out.*.name = .{ .offset = name_start, .length = position - name_start };
    var err = internal_attr_value(source, end, &position, out);
    if (err == k_ra8_ok) {
        cursor.*.position = position;
        cursor.*.emitted += 1;
        var decoded: usize = 0;
        err = xml_decoded_size(source, source_len, out.*.value, &decoded);
    }
    return err;
}

/// Detect a duplicate attribute name by replaying prior source-order
/// attributes and comparing raw QName bytes. Fails closed on replay
/// inconsistency.
fn internal_attr_duplicate(source: [*]const u8, source_len: usize, event: *const xml_event_t, current: *const xml_attribute_t, prior_count: u16) bool {
    var prior: xml_attr_cursor_t = .{ .position = 0, .emitted = 0 };
    xml_attr_begin(event, &prior);
    const end: u32 = event.*.markup.offset +% event.*.markup.length -% 1;
    var i: u16 = 0;
    while (i < prior_count) : (i += 1) {
        var attribute = empty_attribute();
        if (internal_attr_parse(source, source_len, end, &prior, &attribute) != k_ra8_ok) {
            return true;
        }
        if ((attribute.name.length == current.*.name.length) and
            internal_bytes_same(source, attribute.name.offset, current.*.name.offset, current.*.name.length))
        {
            return true;
        }
    }
    return false;
}

/// Return the next source-order attribute of a start event.
pub fn xml_attr_next(source_opt: ?[*]const u8, source_len: usize, event_opt: ?*const xml_event_t, cursor_opt: ?*xml_attr_cursor_t, out_attribute_opt: ?*xml_attribute_t, out_has_value_opt: ?*bool) callconv(.c) ra8_err_t {
    const source = source_opt orelse return k_ra8_err_null_ptr;
    const event = event_opt orelse return k_ra8_err_null_ptr;
    const cursor = cursor_opt orelse return k_ra8_err_null_ptr;
    const out_attribute = out_attribute_opt orelse return k_ra8_err_null_ptr;
    const out_has_value = out_has_value_opt orelse return k_ra8_err_null_ptr;
    if (cursor.*.emitted >= event.*.attribute_count) {
        out_has_value.* = false;
        return k_ra8_ok;
    }
    if (!priv_xml_span_valid(source_len, event.*.markup) or
        !priv_xml_span_valid(source_len, event.*.name) or (event.*.markup.length == 0))
    {
        return k_ra8_err_validation_failed;
    }
    const end: u32 = event.*.markup.offset +% event.*.markup.length -% 1;
    const err = internal_attr_parse(source, source_len, end, cursor, out_attribute);
    out_has_value.* = (err == k_ra8_ok);
    return err;
}

/// Locate a markup closing byte while respecting quotes: ignores
/// greater-than bytes inside single or double quoted values.
fn internal_markup_end(source: [*]const u8, length: usize, start: usize, out_end: *usize) ra8_err_t {
    var quote: u8 = 0;
    var i: usize = start + 1;
    while (i < length) : (i += 1) {
        const byte = source[i];
        if (quote != 0) {
            if (byte == quote) {
                quote = 0;
            }
            continue;
        }
        if ((byte == '\'') or (byte == '"')) {
            quote = byte;
            continue;
        }
        if (byte == '>') {
            out_end.* = i;
            return k_ra8_ok;
        }
    }
    return k_ra8_err_validation_failed;
}

/// Count and validate one start tag's attributes: unique names, quoted
/// decoded values, and an exact tag tail.
fn internal_attributes(source: [*]const u8, source_len: usize, event: *xml_event_t) ra8_err_t {
    var cursor: xml_attr_cursor_t = .{ .position = 0, .emitted = 0 };
    xml_attr_begin(event, &cursor);
    const end: u32 = event.*.markup.offset +% event.*.markup.length -% 1;
    var count: u16 = 0;
    while (true) {
        var position: u32 = cursor.position;
        while ((position < end) and internal_space(source[position])) {
            position += 1;
        }
        if ((position >= end) or (source[position] == '/')) {
            cursor.position = position;
            break;
        }
        var attribute = empty_attribute();
        const err = internal_attr_parse(source, source_len, end, &cursor, &attribute);
        // mcdc-deactivated: internal_attributes attribute-count saturation
        // guard; it exists to stop `count` wrapping the uint16_t
        // event->attribute_count, and flipping it needs 65535 mutually
        // distinct attributes on ONE element while internal_attr_duplicate
        // re-parses every prior attribute per new one -- a quadratic
        // ~2.1e9-parse input that no bounded unit test can drive.
        if ((err != k_ra8_ok) or (count == @as(u16, 65535)) or
            internal_attr_duplicate(source, source_len, event, &attribute, count))
        {
            return k_ra8_err_validation_failed;
        }
        count += 1;
    }
    if (event.*.self_closing != 0) {
        // mcdc-deactivated: internal_attributes self-closing slash recheck;
        // the attribute loop above breaks only on `position >= end` or
        // `source[position] == '/'`, and self_closing was set from a
        // non-space '/' that lies inside the still-unscanned range, so the
        // loop necessarily stopped on that slash -- both conditions are
        // constant-false here.
        if ((cursor.position >= end) or (source[cursor.position] != '/')) {
            return k_ra8_err_validation_failed;
        }
        cursor.position += 1;
    }
    while ((cursor.position < end) and internal_space(source[cursor.position])) {
        cursor.position += 1;
    }
    if (cursor.position != end) {
        return k_ra8_err_validation_failed;
    }
    event.*.attribute_count = count;
    return k_ra8_ok;
}

/// Parse one start element and update nesting. Validates QName,
/// attributes, root, and depth before pushing a live frame.
fn internal_start(reader: *xml_reader_t, end: usize, event: *xml_event_t) ra8_err_t {
    var cursor: usize = reader.*.position + 1;
    const name_start: usize = cursor;
    if ((priv_xml_qname(reader.source.?, end, name_start, &cursor) != k_ra8_ok) or
        (reader.*.root_closed != 0) or
        (@as(usize, reader.*.stack_size) >= @as(usize, k_xml_max_element_depth)))
    {
        return k_ra8_err_validation_failed;
    }
    event.*.kind = k_xml_event_start;
    event.*.depth = reader.*.stack_size;
    event.*.name = .{ .offset = @intCast(name_start), .length = @intCast(cursor - name_start) };
    event.*.markup = .{ .offset = @intCast(reader.*.position), .length = @intCast(end - reader.*.position + 1) };
    var tail: usize = end;
    while ((tail > cursor) and internal_space(reader.source.?[tail - 1])) {
        tail -= 1;
    }
    event.*.self_closing = if ((tail > cursor) and (reader.source.?[tail - 1] == '/')) 1 else 0;
    const attr_err = internal_attributes(reader.source.?, reader.*.source_len, event);
    if (attr_err != k_ra8_ok) {
        return attr_err;
    }
    if (reader.*.stack_size == 0) {
        if (reader.*.root_count != 0) {
            return k_ra8_err_validation_failed;
        }
        reader.*.root_count = 1;
    }
    if (event.*.self_closing != 0) {
        if (reader.*.stack_size == 0) {
            reader.*.root_closed = 1;
        }
    } else {
        if (event.*.name.length > 0xFFFF) return k_ra8_err_invalid_size;
        const frame = &reader.workspace.*.frames[reader.*.stack_size];
        reader.*.stack_size += 1;
        frame.* = .{
            .name_offset = event.*.name.offset,
            .name_length = @intCast(event.*.name.length),
            .consumer = 0,
        };
    }
    reader.*.position = end + 1;
    return k_ra8_ok;
}

/// Parse one close element and update nesting. Allows trailing XML spacing
/// and requires an exact open-name match.
fn internal_end(reader: *xml_reader_t, end: usize, event: *xml_event_t) ra8_err_t {
    var cursor: usize = reader.*.position + 2;
    const name_start: usize = cursor;
    if (priv_xml_qname(reader.source.?, end, name_start, &cursor) != k_ra8_ok) {
        return k_ra8_err_validation_failed;
    }
    const name_end: usize = cursor;
    while ((cursor < end) and internal_space(reader.source.?[cursor])) {
        cursor += 1;
    }
    if ((cursor != end) or (reader.*.stack_size == 0)) {
        return k_ra8_err_validation_failed;
    }
    const frame = &reader.workspace.*.frames[reader.*.stack_size - 1];
    const name_length: usize = name_end - name_start;
    if ((name_length != @as(usize, frame.*.name_length)) or
        !internal_bytes_same(reader.source.?, @intCast(name_start), frame.*.name_offset, @intCast(name_length)))
    {
        return k_ra8_err_validation_failed;
    }
    reader.*.stack_size -= 1;
    event.*.kind = k_xml_event_end;
    event.*.depth = reader.*.stack_size;
    event.*.name = .{ .offset = @intCast(name_start), .length = @intCast(name_length) };
    event.*.markup = .{ .offset = @intCast(reader.*.position), .length = @intCast(end - reader.*.position + 1) };
    if (reader.*.stack_size == 0) {
        reader.*.root_closed = 1;
    }
    reader.*.position = end + 1;
    return k_ra8_ok;
}

/// Locate a literal terminator in a bounded source: forward byte-exact
/// search without sentinel reads.
fn internal_terminator(source: [*]const u8, length: usize, start: usize, terminator: []const u8, out_start: *usize) ra8_err_t {
    const term_len = terminator.len;
    var i: usize = start;
    while ((i + term_len) <= length) : (i += 1) {
        if (internal_matches(source, i, terminator)) {
            out_start.* = i;
            return k_ra8_ok;
        }
    }
    return k_ra8_err_validation_failed;
}

/// Validate and skip one XML comment: rejects an internal double dash and a
/// payload ending in dash.
fn internal_comment(reader: *xml_reader_t) ra8_err_t {
    const content: usize = reader.*.position + 4;
    var term: usize = 0;
    var err = internal_terminator(reader.source.?, reader.*.source_len, content, "-->", &term);
    if (err != k_ra8_ok) {
        return err;
    }
    if ((term > content) and (reader.source.?[term - 1] == '-')) {
        return k_ra8_err_validation_failed;
    }
    var i: usize = content;
    while ((i + 1) < term) : (i += 1) {
        if ((reader.source.?[i] == '-') and (reader.source.?[i + 1] == '-')) {
            return k_ra8_err_validation_failed;
        }
    }
    err = priv_xml_raw(reader.source.?, content, term);
    if (err == k_ra8_ok) {
        reader.*.position = term + 3;
    }
    return err;
}

/// Test for the reserved case-insensitive PI target XML.
fn internal_xml_target(source: [*]const u8, start: usize, end: usize) bool {
    return ((end - start) == 3) and
        ((source[start] | 0x20) == 'x') and
        ((source[start + 1] | 0x20) == 'm') and
        ((source[start + 2] | 0x20) == 'l');
}

/// Validate an XML declaration encoding name: exactly `UTF-8` or `utf-8`.
fn internal_encoding(source: [*]const u8, value: xml_span_t) bool {
    return (@as(usize, value.length) == k_priv_xml_encoding_bytes) and
        (internal_matches(source, @as(usize, value.offset), "UTF-8") or
            internal_matches(source, @as(usize, value.offset), "utf-8"));
}

/// Validate one ordered XML-declaration pseudo-attribute: version first,
/// then optional encoding and standalone.
fn internal_declaration_attr(source: [*]const u8, source_len: usize, attribute: *const xml_attribute_t, ordinal: u16, saw_encoding: *bool, saw_standalone: *bool) bool {
    if (ordinal == 0) {
        return xml_span_equal(source, source_len, attribute.*.name, "version") and
            xml_span_equal(source, source_len, attribute.*.value, "1.0");
    }
    if (!saw_encoding.* and !saw_standalone.* and
        xml_span_equal(source, source_len, attribute.*.name, "encoding"))
    {
        saw_encoding.* = true;
        return internal_encoding(source, attribute.*.value);
    }
    if (!saw_standalone.* and
        xml_span_equal(source, source_len, attribute.*.name, "standalone"))
    {
        saw_standalone.* = true;
        return xml_span_equal(source, source_len, attribute.*.value, "yes") or
            xml_span_equal(source, source_len, attribute.*.value, "no");
    }
    return false;
}

/// Validate and skip the leading XML declaration: byte-zero/BOM-zero
/// placement and ordered declaration grammar.
fn internal_declaration(reader: *xml_reader_t, target_end: usize, term: usize) ra8_err_t {
    const initial = (reader.*.position == 0) or
        ((reader.*.position == 3) and (reader.source.?[0] == k_priv_utf8_bom_first));
    // mcdc-deactivated: internal_declaration placement gate; `initial` is
    // only true at offset 0 or at offset 3 behind a BOM, and both
    // declaration_seen and root_count are set by passes that leave
    // reader->position beyond those offsets, so conditions 2 and 3 cannot be
    // true while condition 1 is false. Condition 5 is likewise constant:
    // internal_pi has already rejected `(target_end < term) &&
    // !internal_space(source[target_end])`, so reaching here with
    // `target_end < term` implies the byte IS spacing. Only the
    // `target_end >= term` condition varies.
    if (!initial or (reader.*.declaration_seen != 0) or (reader.*.root_count != 0) or
        (target_end >= term) or !internal_space(reader.source.?[target_end]))
    {
        return k_ra8_err_validation_failed;
    }
    var cursor: xml_attr_cursor_t = .{ .position = @intCast(target_end), .emitted = 0 };
    var saw_encoding = false;
    var saw_standalone = false;
    var count: u16 = 0;
    while (@as(usize, cursor.position) < term) {
        while ((@as(usize, cursor.position) < term) and
            internal_space(reader.source.?[cursor.position]))
        {
            cursor.position += 1;
        }
        if (@as(usize, cursor.position) == term) {
            break;
        }
        var attribute = empty_attribute();
        const err = internal_attr_parse(reader.source.?, reader.*.source_len, @intCast(term), &cursor, &attribute);
        if ((err != k_ra8_ok) or
            !internal_declaration_attr(reader.source.?, reader.*.source_len, &attribute, count, &saw_encoding, &saw_standalone))
        {
            return k_ra8_err_validation_failed;
        }
        count += 1;
    }
    if (count == 0) {
        return k_ra8_err_validation_failed;
    }
    reader.*.declaration_seen = 1;
    reader.*.position = term + 2;
    return k_ra8_ok;
}

/// Validate and skip a PI or the leading XML declaration. QName-validates
/// the target and reserves case-insensitive XML.
fn internal_pi(reader: *xml_reader_t) ra8_err_t {
    const target_start: usize = reader.*.position + 2;
    var term: usize = 0;
    var err = internal_terminator(reader.source.?, reader.*.source_len, target_start, "?>", &term);
    if (err != k_ra8_ok) {
        return err;
    }
    var target_end: usize = 0;
    err = priv_xml_qname(reader.source.?, term, target_start, &target_end);
    if ((err != k_ra8_ok) or
        ((target_end < term) and !internal_space(reader.source.?[target_end])))
    {
        return k_ra8_err_validation_failed;
    }
    if (internal_xml_target(reader.source.?, target_start, target_end)) {
        if (!internal_matches(reader.source.?, target_start, "xml")) {
            return k_ra8_err_validation_failed;
        }
        return internal_declaration(reader, target_end, term);
    }
    err = priv_xml_raw(reader.source.?, target_end, term);
    if (err == k_ra8_ok) {
        reader.*.position = term + 2;
    }
    return err;
}

/// Validate and emit one CDATA payload. CDATA is accepted only within a
/// live element and aliases source.
fn internal_cdata(reader: *xml_reader_t, event: *xml_event_t) ra8_err_t {
    if (reader.*.stack_size == 0) {
        return k_ra8_err_validation_failed;
    }
    const content: usize = reader.*.position + k_priv_xml_cdata_open_bytes;
    var term: usize = 0;
    var err = internal_terminator(reader.source.?, reader.*.source_len, content, "]]>", &term);
    if (err != k_ra8_ok) {
        return err;
    }
    err = priv_xml_raw(reader.source.?, content, term);
    if (err != k_ra8_ok) {
        return err;
    }
    event.*.kind = k_xml_event_cdata;
    event.*.depth = reader.*.stack_size;
    event.*.markup = .{ .offset = @intCast(content), .length = @intCast(term - content) };
    reader.*.position = term + 3;
    return k_ra8_ok;
}

/// Dispatch comment, CDATA, DOCTYPE, or processing instruction. Fails
/// closed for unsupported declarations and malformed openers.
fn internal_special(reader: *xml_reader_t, event: *xml_event_t, out_emitted: *bool) ra8_err_t {
    const pos: usize = reader.*.position;
    out_emitted.* = false;
    if (((pos + 4) <= reader.*.source_len) and internal_matches(reader.source.?, pos, "<!--")) {
        return internal_comment(reader);
    }
    if (((pos + k_priv_xml_cdata_open_bytes) <= reader.*.source_len) and
        internal_matches(reader.source.?, pos, "<![CDATA["))
    {
        const err = internal_cdata(reader, event);
        out_emitted.* = (err == k_ra8_ok);
        return err;
    }
    if (((pos + k_priv_xml_doctype_open_bytes) <= reader.*.source_len) and
        internal_matches(reader.source.?, pos, "<!DOCTYPE"))
    {
        return priv_xml_doctype(reader);
    }
    // mcdc-deactivated: internal_special processing-instruction probe;
    // xml_reader_next rejects `(position + 1U) >= source_len` before
    // dispatching here, so `(pos + 2U) <= source_len` holds on every
    // reachable call and only the '?' byte test varies.
    if (((pos + 2) <= reader.*.source_len) and (reader.source.?[pos + 1] == '?')) {
        return internal_pi(reader);
    }
    return k_ra8_err_validation_failed;
}

/// Validate and emit one text run: validates UTF-8/entities, rejects raw
/// `]]>`, and enforces outer whitespace-only placement.
fn internal_text(reader: *xml_reader_t, event: *xml_event_t) ra8_err_t {
    const start: usize = reader.*.position;
    while ((reader.*.position < reader.*.source_len) and
        (reader.source.?[reader.position] != '<'))
    {
        reader.*.position += 1;
    }
    const span = xml_span_t{ .offset = @intCast(start), .length = @intCast(reader.*.position - start) };
    var decoded: usize = 0;
    const err = xml_decoded_size(reader.source.?, reader.*.source_len, span, &decoded);
    if (err != k_ra8_ok) {
        return err;
    }
    var i: usize = start;
    while ((i + 2) < reader.*.position) : (i += 1) {
        if ((reader.source.?[i] == ']') and (reader.source.?[i + 1] == ']') and
            (reader.source.?[i + 2] == '>'))
        {
            return k_ra8_err_validation_failed;
        }
    }
    if (reader.*.stack_size == 0) {
        var j: usize = start;
        while (j < reader.*.position) : (j += 1) {
            if (!internal_space(reader.source.?[j])) {
                return k_ra8_err_validation_failed;
            }
        }
    }
    event.*.kind = k_xml_event_text;
    event.*.depth = reader.*.stack_size;
    event.*.markup = span;
    return k_ra8_ok;
}

/// Initialise a pull pass over immutable bytes. A leading UTF-8 BOM is
/// consumed only when it begins at byte zero.
pub fn xml_reader_init(reader_opt: ?*xml_reader_t, source_opt: ?[*]const u8, source_len: usize, workspace_opt: ?*xml_workspace_t) callconv(.c) ra8_err_t {
    const reader = reader_opt orelse return k_ra8_err_null_ptr;
    const source = source_opt orelse return k_ra8_err_null_ptr;
    const workspace = workspace_opt orelse return k_ra8_err_null_ptr;
    if ((source_len == 0) or (source_len > std.math.maxInt(u32))) {
        return k_ra8_err_invalid_size;
    }
    reader.* = .{
        .source = source,
        .source_len = source_len,
        .position = 0,
        .workspace = workspace,
        .stack_size = 0,
        .root_count = 0,
        .root_closed = 0,
        .declaration_seen = 0,
        .doctype_seen = 0,
        .finished = 0,
    };
    if ((source_len >= 3) and (source[0] == k_priv_utf8_bom_first) and
        (source[1] == k_priv_utf8_bom_second) and (source[2] == k_priv_utf8_bom_third))
    {
        reader.*.position = 3;
    }
    return k_ra8_ok;
}

/// Return the next semantic event and validate syntax incrementally.
pub fn xml_reader_next(reader_opt: ?*xml_reader_t, out_event_opt: ?*xml_event_t) callconv(.c) ra8_err_t {
    const reader = reader_opt orelse return k_ra8_err_null_ptr;
    const out_event = out_event_opt orelse return k_ra8_err_null_ptr;
    out_event.* = empty_event();
    while (reader.*.position < reader.*.source_len) {
        if (reader.source.?[reader.position] != '<') {
            return internal_text(reader, out_event);
        }
        if ((reader.*.position + 1) >= reader.*.source_len) {
            return k_ra8_err_validation_failed;
        }
        const next = reader.source.?[reader.position + 1];
        if ((next == '!') or (next == '?')) {
            var emitted = false;
            const err = internal_special(reader, out_event, &emitted);
            if ((err != k_ra8_ok) or emitted) {
                return err;
            }
            continue;
        }
        var end: usize = 0;
        const scan_err = internal_markup_end(reader.source.?, reader.*.source_len, reader.*.position, &end);
        if (scan_err != k_ra8_ok) {
            return scan_err;
        }
        if (next == '/') {
            return internal_end(reader, end, out_event);
        }
        return internal_start(reader, end, out_event);
    }
    // mcdc-deactivated: xml_reader_next end-of-document completeness gate;
    // root_closed is set by the only two ways the element stack can drain
    // back to zero after a root was started (a self-closing root in
    // internal_start, a matching end tag in internal_end), so
    // `stack_size == 0 && root_count == 1 && root_closed == 0` is
    // unreachable and the third condition cannot flip independently.
    if ((reader.*.stack_size != 0) or (reader.*.root_count != 1) or (reader.*.root_closed == 0)) {
        return k_ra8_err_validation_failed;
    }
    reader.*.finished = 1;
    return k_ra8_ok;
}

/// Validate a complete document before any consumer mutation.
pub fn xml_validate(source: ?[*]const u8, source_len: usize, workspace: ?*xml_workspace_t) callconv(.c) ra8_err_t {
    var reader: xml_reader_t = undefined;
    var err = xml_reader_init(&reader, source, source_len, workspace);
    while (err == k_ra8_ok) {
        var event = empty_event();
        err = xml_reader_next(&reader, &event);
        if ((err != k_ra8_ok) or (event.kind == k_xml_event_none)) {
            break;
        }
    }
    return err;
}

/// C-ABI link-time extern declarations for consumers linked against `xml_reader`
/// (`libfw_xml.a`) so separate static archives share one compiled XML parser.
pub const abi = struct {
    pub extern fn xml_decode(
        source: ?[*]const u8,
        source_len: usize,
        span: xml_span_t,
        destination: ?[*]u8,
        capacity: usize,
        out_length: ?*usize,
    ) callconv(.c) ra8_err_t;
    pub extern fn xml_decode_prefix(
        source: ?[*]const u8,
        source_len: usize,
        span: xml_span_t,
        destination: ?[*]u8,
        capacity: usize,
        out_length: ?*usize,
    ) callconv(.c) ra8_err_t;
    pub extern fn xml_decoded_size(source: ?[*]const u8, source_len: usize, span: xml_span_t, out_length: ?*usize) callconv(.c) ra8_err_t;
    pub extern fn xml_span_equal(source: ?[*]const u8, source_len: usize, span: xml_span_t, literal: ?[*]const u8) callconv(.c) bool;
    pub extern fn xml_span_local_equal(source: ?[*]const u8, source_len: usize, span: xml_span_t, literal: ?[*]const u8) callconv(.c) bool;
    pub extern fn xml_decoded_equal(source: ?[*]const u8, source_len: usize, left: xml_span_t, right: xml_span_t) callconv(.c) bool;
    pub extern fn xml_attr_begin(event: ?*const xml_event_t, cursor: ?*xml_attr_cursor_t) callconv(.c) void;
    pub extern fn xml_attr_next(
        source: ?[*]const u8,
        source_len: usize,
        event: ?*const xml_event_t,
        cursor: ?*xml_attr_cursor_t,
        out_attribute: ?*xml_attribute_t,
        out_has_value: ?*bool,
    ) callconv(.c) ra8_err_t;
    pub extern fn xml_reader_init(
        reader: ?*xml_reader_t,
        source: ?[*]const u8,
        source_len: usize,
        workspace: ?*xml_workspace_t,
    ) callconv(.c) ra8_err_t;
    pub extern fn xml_reader_next(reader: ?*xml_reader_t, out_event: ?*xml_event_t) callconv(.c) ra8_err_t;
    pub extern fn xml_validate(source: ?[*]const u8, source_len: usize, workspace: ?*xml_workspace_t) callconv(.c) ra8_err_t;
};

test "priv_xml_doctype rejects truncated and mistyped DOCTYPE headers" {
    const truncated = "<!DOC";
    const mistyped = "<!DOCTYPX a>";
    var workspace = std.mem.zeroes(xml_workspace_t);
    var reader = std.mem.zeroes(xml_reader_t);
    try std.testing.expectEqual(k_ra8_ok, xml_reader_init(&reader, truncated.ptr, truncated.len, &workspace));
    try std.testing.expectEqual(k_ra8_err_validation_failed, priv_xml_doctype(&reader));
    try std.testing.expectEqual(k_ra8_ok, xml_reader_init(&reader, mistyped.ptr, mistyped.len, &workspace));
    try std.testing.expectEqual(k_ra8_err_validation_failed, priv_xml_doctype(&reader));
}

test "priv_xml_qname accepts qualified names and rejects invalid starts" {
    var out: usize = 0;
    const simple = "svg:rect";
    try std.testing.expectEqual(k_ra8_ok, priv_xml_qname(simple.ptr, simple.len, 0, &out));
    try std.testing.expectEqual(@as(usize, 8), out);
    const two_colons = "a:b:c";
    try std.testing.expectEqual(k_ra8_ok, priv_xml_qname(two_colons.ptr, two_colons.len, 0, &out));
    try std.testing.expectEqual(@as(usize, 3), out);
    const digit_start = "1abc";
    try std.testing.expectEqual(k_ra8_err_validation_failed, priv_xml_qname(digit_start.ptr, digit_start.len, 0, &out));
}

test "xml_reader_init and xml_validate reject null pointers and malformed comments" {
    var workspace = std.mem.zeroes(xml_workspace_t);
    var reader = std.mem.zeroes(xml_reader_t);
    const doc = "<root/>";
    try std.testing.expectEqual(k_ra8_err_null_ptr, xml_reader_init(null, doc.ptr, doc.len, &workspace));
    try std.testing.expectEqual(k_ra8_err_null_ptr, xml_reader_init(&reader, doc.ptr, doc.len, null));
    const bad_comment = "<!-- a -- b --><root/>";
    try std.testing.expectEqual(k_ra8_err_validation_failed, xml_validate(bad_comment.ptr, bad_comment.len, &workspace));
}
