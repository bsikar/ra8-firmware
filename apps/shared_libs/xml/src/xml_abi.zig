//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `apps/shared_libs/xml`, re-exporting `xml.zig`.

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

pub const priv_xml_span_valid = xml.priv_xml_span_valid;
pub const xml_decode = xml.xml_decode;
pub const xml_decode_prefix = xml.xml_decode_prefix;
pub const xml_decoded_size = xml.xml_decoded_size;
pub const xml_span_equal = xml.xml_span_equal;
pub const xml_span_local_equal = xml.xml_span_local_equal;
pub const xml_decoded_equal = xml.xml_decoded_equal;
pub const priv_xml_raw = xml.priv_xml_raw;
pub const priv_xml_qname = xml.priv_xml_qname;
pub const xml_attr_begin = xml.xml_attr_begin;
pub const xml_attr_next = xml.xml_attr_next;
pub const xml_reader_init = xml.xml_reader_init;
pub const xml_reader_next = xml.xml_reader_next;
pub const xml_validate = xml.xml_validate;
pub const priv_xml_bytes_equal = xml.priv_xml_bytes_equal;
pub const priv_xml_doctype = xml.priv_xml_doctype;

comptime {
    @export(&xml.priv_xml_span_valid, .{ .name = "priv_xml_span_valid" });
    @export(&xml.xml_decode, .{ .name = "xml_decode" });
    @export(&xml.xml_decode_prefix, .{ .name = "xml_decode_prefix" });
    @export(&xml.xml_decoded_size, .{ .name = "xml_decoded_size" });
    @export(&xml.xml_span_equal, .{ .name = "xml_span_equal" });
    @export(&xml.xml_span_local_equal, .{ .name = "xml_span_local_equal" });
    @export(&xml.xml_decoded_equal, .{ .name = "xml_decoded_equal" });
    @export(&xml.priv_xml_raw, .{ .name = "priv_xml_raw" });
    @export(&xml.priv_xml_qname, .{ .name = "priv_xml_qname" });
    @export(&xml.xml_attr_begin, .{ .name = "xml_attr_begin" });
    @export(&xml.xml_attr_next, .{ .name = "xml_attr_next" });
    @export(&xml.xml_reader_init, .{ .name = "xml_reader_init" });
    @export(&xml.xml_reader_next, .{ .name = "xml_reader_next" });
    @export(&xml.xml_validate, .{ .name = "xml_validate" });
    @export(&xml.priv_xml_bytes_equal, .{ .name = "priv_xml_bytes_equal" });
    @export(&xml.priv_xml_doctype, .{ .name = "priv_xml_doctype" });
}
