//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `fw_rabook_xml_shim` (`inc/fw_rabook_xml_shim.h`).

const t = @import("rabook_types");
const impl = @import("fw_rabook_xml_shim.zig");

pub export fn priv_ra8_rabook_xml_select_unvalidated_test(
    source: ?[*]const u8,
    source_len: usize,
    ws: *t.XmlShimWorkspace,
) callconv(.c) t.ra8_err_t {
    return impl.priv_ra8_rabook_xml_select_unvalidated_test(source, source_len, ws);
}

pub export fn priv_ra8_rabook_xml_emit_unvalidated_test(
    source: ?[*]const u8,
    source_len: usize,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
) callconv(.c) t.ra8_err_t {
    return impl.priv_ra8_rabook_xml_emit_unvalidated_test(source, source_len, ctx, ws);
}

pub export fn fw_rabook_xml_parse_chapter(
    xhtml_bytes_opt: ?[*]const u8,
    xhtml_len: usize,
    ctx_opt: ?*t.Ctx,
    chapter_href_opt: ?[*:0]const u8,
    chapter_title_opt: ?[*:0]const u8,
    ws_opt: ?*t.XmlShimWorkspace,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_xml_parse_chapter(xhtml_bytes_opt, xhtml_len, ctx_opt, chapter_href_opt, chapter_title_opt, ws_opt);
}
