// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/xml/tests/src/test_xml.c`.

const std = @import("std");
const xml = @import("fw_xml");

const k_priv_utf8_bom_first: u8 = 0xEF;
const k_priv_utf8_bom_second: u8 = 0xBB;
const k_priv_utf8_bom_third: u8 = 0xBF;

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
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_validate(source.ptr, source.len, &workspace),
    );
}

fn expectNoBom(source: []const u8) !void {
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var reader = std.mem.zeroes(xml.xml_reader_t);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(@as(u32, 0), reader.position);
}

test "depth bound" {
    var s_source: [4096]u8 = @splat(0);
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var length = try deepDocument(&s_source, xml.k_xml_max_element_depth);
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(&s_source, length, &workspace));
    length = try deepDocument(&s_source, xml.k_xml_max_element_depth + 1);
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_validate(&s_source, length, &workspace),
    );
}

test "independent readers" {
    const left = "<a><b x='1'/>left</a>";
    const right = "<r><s/>right</r>";
    var left_workspace = std.mem.zeroes(xml.xml_workspace_t);
    var right_workspace = std.mem.zeroes(xml.xml_workspace_t);
    var left_reader = std.mem.zeroes(xml.xml_reader_t);
    var right_reader = std.mem.zeroes(xml.xml_reader_t);
    var event = std.mem.zeroes(xml.xml_event_t);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_reader_init(&left_reader, left.ptr, left.len, &left_workspace),
    );
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_reader_init(&right_reader, right.ptr, right.len, &right_workspace),
    );
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&left_reader, &event));
    try std.testing.expect(xml.xml_span_equal(left.ptr, left.len, event.name, "a"));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&right_reader, &event));
    try std.testing.expect(xml.xml_span_equal(right.ptr, right.len, event.name, "r"));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&left_reader, &event));
    try std.testing.expect(xml.xml_span_equal(left.ptr, left.len, event.name, "b"));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&right_reader, &event));
    try std.testing.expect(xml.xml_span_equal(right.ptr, right.len, event.name, "s"));
    try std.testing.expectEqual(@as(u32, 1), left_workspace.frames[0].name_offset);
    try std.testing.expectEqual(@as(u32, 1), right_workspace.frames[0].name_offset);
}

test "public reader guards" {
    const source = "<a x='1'/>";
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var reader = std.mem.zeroes(xml.xml_reader_t);
    var event = std.mem.zeroes(xml.xml_event_t);
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_reader_init(null, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_reader_init(&reader, null, source.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_reader_init(&reader, source.ptr, source.len, null),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_invalid_size,
        xml.xml_reader_init(&reader, source.ptr, 0, &workspace),
    );
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.k_ra8_err_null_ptr, xml.xml_reader_next(null, &event));
    try std.testing.expectEqual(xml.k_ra8_err_null_ptr, xml.xml_reader_next(&reader, null));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor: xml.xml_attr_cursor_t = .{ .position = 7, .emitted = 8 };
    xml.xml_attr_begin(null, &cursor);
    try std.testing.expectEqual(@as(u32, 7), cursor.position);
    try std.testing.expectEqual(@as(u16, 8), cursor.emitted);
    xml.xml_attr_begin(&event, null);
    xml.xml_attr_begin(&event, &cursor);
    var attribute = std.mem.zeroes(xml.xml_attribute_t);
    var present: bool = false;
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_attr_next(null, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, null, &cursor, &attribute, &present),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, &event, null, &attribute, &present),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, null, &present),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, null),
    );
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expect(present);

    var forged = event;
    forged.markup.offset = std.math.maxInt(u32);
    xml.xml_attr_begin(&forged, &cursor);
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &forged, &cursor, &attribute, &present),
    );
}

test "entities and faults" {
    const source = "<r a='A&amp;&#x42;&#67;' b=\"q\"> x &lt; y </r>";
    var snapshot: [source.len]u8 = @splat(0);
    @memcpy(&snapshot, source);
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(source.ptr, source.len, &workspace));
    try std.testing.expectEqualSlices(u8, &snapshot, source);

    var reader = std.mem.zeroes(xml.xml_reader_t);
    var event = std.mem.zeroes(xml.xml_event_t);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&reader, &event));
    try std.testing.expectEqual(@as(u16, 2), event.attribute_count);

    var cursor = std.mem.zeroes(xml.xml_attr_cursor_t);
    var attribute = std.mem.zeroes(xml.xml_attribute_t);
    var present: bool = false;
    xml.xml_attr_begin(&event, &cursor);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expect(present and xml.xml_span_equal(source.ptr, source.len, attribute.name, "a"));

    var decoded: [8]u8 = @splat(0);
    var decoded_len: usize = 0;
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_decode(source.ptr, source.len, attribute.value, &decoded, decoded.len, &decoded_len),
    );
    try std.testing.expectEqual(@as(usize, 4), decoded_len);
    try std.testing.expectEqualStrings("A&BC", std.mem.sliceTo(&decoded, 0));

    const mismatch = "<a><b></a></b>";
    const bad_entity = "<a>&unknown;</a>";
    const duplicate = "<a x='1' x='2'/>";
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_validate(mismatch.ptr, mismatch.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_validate(bad_entity.ptr, bad_entity.len, &workspace),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_validate(duplicate.ptr, duplicate.len, &workspace),
    );
}

test "entity comparison" {
    const source = [_]u8{
        '<', 'r', ' ', 'a', '=', '\'', 0xC3, 0xA9, '\'', ' ', 'b', '=', '\'', '&', '#', 'x', 'E', '9', ';', '\'', '/', '>',
    };
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var reader = std.mem.zeroes(xml.xml_reader_t);
    var event = std.mem.zeroes(xml.xml_event_t);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_reader_init(&reader, &source, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor = std.mem.zeroes(xml.xml_attr_cursor_t);
    var left = std.mem.zeroes(xml.xml_attribute_t);
    var right = std.mem.zeroes(xml.xml_attribute_t);
    var present: bool = false;
    xml.xml_attr_begin(&event, &cursor);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_attr_next(&source, source.len, &event, &cursor, &left, &present),
    );
    try std.testing.expect(present);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_attr_next(&source, source.len, &event, &cursor, &right, &present),
    );
    try std.testing.expect(present);
    try std.testing.expect(xml.xml_decoded_equal(&source, source.len, left.value, right.value));
}

test "hostile syntax" {
    const close_space = "<a></a >";
    const good_colon = "<a:b c:d='1'/>";
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(close_space.ptr, close_space.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(good_colon.ptr, good_colon.len, &workspace));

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
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(names.ptr, names.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(entities.ptr, entities.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(utf8.ptr, utf8.len, &workspace));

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
    bom[0] = @intCast(k_priv_utf8_bom_first);
    bom[1] = @intCast(k_priv_utf8_bom_second);
    bom[2] = @intCast(k_priv_utf8_bom_third);
    @memcpy(bom[3..], bom_tail);

    const feff_text = [_]u8{ '<', 'a', '>', 0xEF, 0xBB, 0xBF, '<', '/', 'a', '>' };
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(declaration.ptr, declaration.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(lower_encoding.ptr, lower_encoding.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(doctype.ptr, doctype.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(system_id.ptr, system_id.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(public_id.ptr, public_id.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(valid_pi.ptr, valid_pi.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(&bom, bom.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(&feff_text, feff_text.len, &workspace));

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
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var reader = std.mem.zeroes(xml.xml_reader_t);
    var event = std.mem.zeroes(xml.xml_event_t);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_reader_init(&reader, source.ptr, source.len, &workspace),
    );
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor = std.mem.zeroes(xml.xml_attr_cursor_t);
    var attribute = std.mem.zeroes(xml.xml_attribute_t);
    var present: bool = false;
    xml.xml_attr_begin(&event, &cursor);
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_attr_next(source.ptr, source.len, &event, &cursor, &attribute, &present),
    );
    try std.testing.expect(present);

    var decoded: [5]u8 = @splat(0);
    var length: usize = 0;
    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_decode_prefix(source.ptr, source.len, attribute.value, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(@as(usize, 4), length);
    try std.testing.expectEqualStrings("123&", std.mem.sliceTo(&decoded, 0));

    const forged: xml.xml_span_t = .{ .offset = std.math.maxInt(u32), .length = 8 };
    try std.testing.expect(!xml.xml_span_equal(source.ptr, source.len, forged, "x"));
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_decoded_size(source.ptr, source.len, forged, &length),
    );
}

test "public span guards" {
    const names = "ns:a";
    const values = "A&amp;A&amp;B";
    const name: xml.xml_span_t = .{ .offset = 0, .length = 4 };
    const left: xml.xml_span_t = .{ .offset = 0, .length = 6 };
    const right: xml.xml_span_t = .{ .offset = 6, .length = 6 };
    const different: xml.xml_span_t = .{ .offset = 12, .length = 1 };
    const forged: xml.xml_span_t = .{ .offset = std.math.maxInt(u32), .length = 8 };
    var decoded: [3]u8 = @splat(0);
    var length: usize = 0;

    try std.testing.expectEqual(
        xml.k_ra8_ok,
        xml.xml_decode(values.ptr, values.len, left, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(@as(usize, 2), length);
    try std.testing.expectEqualStrings("A&", std.mem.sliceTo(&decoded, 0));
    try std.testing.expectEqual(
        xml.k_ra8_err_no_mem,
        xml.xml_decode(values.ptr, values.len, left, &decoded, 2, &length),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_decode(null, values.len, left, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_decode(values.ptr, values.len, left, null, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_decode(values.ptr, values.len, left, &decoded, decoded.len, null),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_decode_prefix(null, values.len, left, &decoded, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_decode_prefix(values.ptr, values.len, left, null, decoded.len, &length),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_decode_prefix(values.ptr, values.len, left, &decoded, decoded.len, null),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
        xml.xml_decoded_size(null, values.len, left, &length),
    );
    try std.testing.expectEqual(
        xml.k_ra8_err_null_ptr,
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
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    const tab_spacing = "<!DOCTYPE\ta\t\r\n><a/>";
    const double_quoted = "<!DOCTYPE a SYSTEM \"x\"><a/>";
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(tab_spacing.ptr, tab_spacing.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(double_quoted.ptr, double_quoted.len, &workspace));
    try reject("<!DOCTYPE a><!DOCTYPE b><a/>");
    try reject("<!DOCTYPE");
    try reject("<!DOCTYPE a SYSTEM ");
    try reject("<!DOCTYPE a SYSTEM x>");
    try reject("<!DOCTYPE a xy");
    try reject("<!DOCTYPE a ");
    try reject("<!DOCTYPE a'sys'>");
    try reject("<!DOCTYPE a SYSTEM 'x'y>");
}

test "doctype direct seam" {
    const truncated = "<!DOC";
    const mistyped = "<!DOCTYPX a>";
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var reader = std.mem.zeroes(xml.xml_reader_t);
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_init(&reader, truncated.ptr, truncated.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_err_validation_failed, xml.priv_xml_doctype(&reader));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_init(&reader, mistyped.ptr, mistyped.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_err_validation_failed, xml.priv_xml_doctype(&reader));
}

test "xml lexer vectors" {
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    const hex_letter = "<a>&#xab;</a>";
    const hex_upper_x = "<a>&#X41;</a>";
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(hex_letter.ptr, hex_letter.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(hex_upper_x.ptr, hex_upper_x.len, &workspace));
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
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    const slash_space = "<a / >";
    const space_tag = "<a ></a>";
    const spaced_equals = "<a x = '1'/>";
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(slash_space.ptr, slash_space.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(space_tag.ptr, space_tag.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(spaced_equals.ptr, spaced_equals.len, &workspace));
    try reject("<a x></a>");
    try reject("<a x y='1'></a>");
    try reject("<a x=></a>");
    try reject("<a x=1></a>");
    try reject("<a /x>");
}

test "xml attr guard vectors" {
    const source = "<a x='12'/>";
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var reader = std.mem.zeroes(xml.xml_reader_t);
    var event = std.mem.zeroes(xml.xml_event_t);
    var attribute = std.mem.zeroes(xml.xml_attribute_t);
    var present: bool = false;
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_init(&reader, source.ptr, source.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_reader_next(&reader, &event));

    var cursor = std.mem.zeroes(xml.xml_attr_cursor_t);
    var forged_name = event;
    forged_name.name.offset = std.math.maxInt(u32);
    xml.xml_attr_begin(&forged_name, &cursor);
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &forged_name, &cursor, &attribute, &present),
    );

    var empty_markup = event;
    empty_markup.markup.length = 0;
    xml.xml_attr_begin(&empty_markup, &cursor);
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &empty_markup, &cursor, &attribute, &present),
    );

    var parked: xml.xml_attr_cursor_t = .{
        .position = event.markup.offset + event.markup.length - 1,
        .emitted = 0,
    };
    try std.testing.expectEqual(
        xml.k_ra8_err_validation_failed,
        xml.xml_attr_next(source.ptr, source.len, &event, &parked, &attribute, &present),
    );
}

test "xml structure vectors" {
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    const empty_comment = "<a><!----></a>";
    const bracket_text = "<a>]x]]yy</a>";
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(empty_comment.ptr, empty_comment.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(bracket_text.ptr, bracket_text.len, &workspace));
    try reject("<a/><b/>");
    try reject("<a></a x>");
    try reject("</a>");
    try reject("<a></ab>");
    try reject("<!");
}

test "xml pi vectors" {
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    const alt_targets = "<?yml a?><?xnl a?><?xmz a?><a/>";
    const standalone_no = "<?xml version='1.0' standalone='no'?><a/>";
    const trailing_space = "<?xml version='1.0' ?><a/>";
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(alt_targets.ptr, alt_targets.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(standalone_no.ptr, standalone_no.len, &workspace));
    try std.testing.expectEqual(xml.k_ra8_ok, xml.xml_validate(trailing_space.ptr, trailing_space.len, &workspace));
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
    const left: xml.xml_span_t = .{ .offset = 0, .length = 6 };
    const right: xml.xml_span_t = .{ .offset = 6, .length = 6 };
    const overrun: xml.xml_span_t = .{ .offset = 0, .length = values.len + 1 };
    const forged: xml.xml_span_t = .{ .offset = std.math.maxInt(u32), .length = 8 };
    var decoded: [3]u8 = @splat(0);
    var length: usize = 0;
    var workspace = std.mem.zeroes(xml.xml_workspace_t);
    var reader = std.mem.zeroes(xml.xml_reader_t);
    try std.testing.expect(!xml.xml_span_equal(values.ptr, values.len, overrun, "A&"));
    try std.testing.expectEqual(
        xml.k_ra8_err_no_mem,
        xml.xml_decode(values.ptr, values.len, left, &decoded, 0, &length),
    );
    try std.testing.expect(!xml.xml_decoded_equal(values.ptr, values.len, forged, right));
    try std.testing.expectEqual(
        xml.k_ra8_err_invalid_size,
        xml.xml_reader_init(&reader, values.ptr, @as(usize, std.math.maxInt(u32)) + 1, &workspace),
    );
    try expectNoBom(&short_bom);
    try expectNoBom(&wrong_two);
    try expectNoBom(&wrong_three);
}
