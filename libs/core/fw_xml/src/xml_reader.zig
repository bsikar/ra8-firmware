//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig compatibility facade for `fw_xml` (zero C-ABI `@export` emissions).

pub const xml = @import("xml.zig");

test "xml_reader re-exports xml.zig pull reader" {
    const std = @import("std");
    var ws: xml.XmlWorkspace = .{};
    const doc = "<a/>";
    try std.testing.expectEqual(xml.ra8_ok, xml.xml_validate(doc.ptr, doc.len, &ws));
}
