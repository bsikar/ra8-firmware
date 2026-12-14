//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `apps/shared_libs/xml`, delegating to `xml.zig`.

const xml = @import("xml.zig");

pub const ra8_err_t = xml.ra8_err_t;
pub const k_ra8_ok = xml.k_ra8_ok;
pub const k_ra8_err_no_mem = xml.k_ra8_err_no_mem;
pub const k_ra8_err_null_ptr = xml.k_ra8_err_null_ptr;
pub const k_ra8_err_validation_failed = xml.k_ra8_err_validation_failed;

pub const k_xml_event_none = xml.k_xml_event_none;
pub const k_xml_event_start = xml.k_xml_event_start;
pub const k_xml_event_end = xml.k_xml_event_end;
pub const k_xml_event_text = xml.k_xml_event_text;
pub const k_xml_event_cdata = xml.k_xml_event_cdata;

pub const xml_span_t = xml.xml_span_t;
pub const xml_attribute_t = xml.xml_attribute_t;
pub const xml_workspace_t = xml.xml_workspace_t;
pub const xml_event_t = xml.xml_event_t;
pub const xml_attr_cursor_t = xml.xml_attr_cursor_t;
pub const xml_reader_t = xml.xml_reader_t;

pub export fn priv_xml_span_valid(source_len: usize, span: xml_span_t) callconv(.c) bool {
    return xml.priv_xml_span_valid(source_len, span);
}

pub export fn xml_decode(
    source: [*c]const u8,
    source_len: usize,
    span: xml_span_t,
    destination: [*c]u8,
    capacity: usize,
    out_length: [*c]usize,
) callconv(.c) ra8_err_t {
    return xml.xml_decode(source, source_len, span, destination, capacity, out_length);
}

pub export fn xml_decode_prefix(
    source: [*c]const u8,
    source_len: usize,
    span: xml_span_t,
    destination: [*c]u8,
    capacity: usize,
    out_length: [*c]usize,
) callconv(.c) ra8_err_t {
    return xml.xml_decode_prefix(source, source_len, span, destination, capacity, out_length);
}

pub export fn xml_decoded_size(source: [*c]const u8, source_len: usize, span: xml_span_t, out_length: [*c]usize) callconv(.c) ra8_err_t {
    return xml.xml_decoded_size(source, source_len, span, out_length);
}

pub export fn xml_span_equal(source: [*c]const u8, source_len: usize, span: xml_span_t, literal: [*c]const u8) callconv(.c) bool {
    return xml.xml_span_equal(source, source_len, span, literal);
}

pub export fn xml_span_local_equal(source: [*c]const u8, source_len: usize, span: xml_span_t, literal: [*c]const u8) callconv(.c) bool {
    return xml.xml_span_local_equal(source, source_len, span, literal);
}

pub export fn xml_decoded_equal(source: [*c]const u8, source_len: usize, left: xml_span_t, right: xml_span_t) callconv(.c) bool {
    return xml.xml_decoded_equal(source, source_len, left, right);
}

pub export fn priv_xml_raw(source: [*c]const u8, start: usize, end: usize) callconv(.c) ra8_err_t {
    return xml.priv_xml_raw(source, start, end);
}

pub export fn priv_xml_qname(source: [*c]const u8, end: usize, start: usize, out_end: [*c]usize) callconv(.c) ra8_err_t {
    return xml.priv_xml_qname(source, end, start, out_end);
}

pub export fn xml_attr_begin(event: [*c]const xml_event_t, cursor: [*c]xml_attr_cursor_t) callconv(.c) void {
    xml.xml_attr_begin(event, cursor);
}

pub export fn xml_attr_next(
    source: [*c]const u8,
    source_len: usize,
    event: [*c]const xml_event_t,
    cursor: [*c]xml_attr_cursor_t,
    out_attribute: [*c]xml_attribute_t,
    out_has_value: [*c]bool,
) callconv(.c) ra8_err_t {
    return xml.xml_attr_next(source, source_len, event, cursor, out_attribute, out_has_value);
}

pub export fn xml_reader_init(
    reader: [*c]xml_reader_t,
    source: [*c]const u8,
    source_len: usize,
    workspace: [*c]xml_workspace_t,
) callconv(.c) ra8_err_t {
    return xml.xml_reader_init(reader, source, source_len, workspace);
}

pub export fn xml_reader_next(reader: [*c]xml_reader_t, out_event: [*c]xml_event_t) callconv(.c) ra8_err_t {
    return xml.xml_reader_next(reader, out_event);
}

pub export fn xml_validate(source: [*c]const u8, source_len: usize, workspace: [*c]xml_workspace_t) callconv(.c) ra8_err_t {
    return xml.xml_validate(source, source_len, workspace);
}

pub export fn priv_xml_bytes_equal(source: [*c]const u8, offset: usize, literal: [*c]const u8, length: usize) callconv(.c) bool {
    return xml.priv_xml_bytes_equal(source, offset, literal, length);
}

pub export fn priv_xml_doctype(reader: [*c]xml_reader_t) callconv(.c) ra8_err_t {
    return xml.priv_xml_doctype(reader);
}
