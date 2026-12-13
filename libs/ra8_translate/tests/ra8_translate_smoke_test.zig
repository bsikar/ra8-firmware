// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cross-target Zig port of `libs/ra8_translate/tests/ra8_translate_smoke.c`.
//! Pins C23 struct layouts in `inc/ra8_translate.h` via translate-c.

const std = @import("std");
const c = @import("c");

comptime {
    if (@sizeOf(c.ra8_translate_sidecar_header_t) != 76) @compileError("smoke header size");
    if (@sizeOf(c.ra8_translate_sidecar_page_t) != 12) @compileError("smoke page size");
    if (@sizeOf(c.ra8_translate_sidecar_bubble_t) != 44) @compileError("smoke bubble size");
    if (@sizeOf(c.ra8_translate_vocab_header_t) != 36) @compileError("smoke vocab header size");
    if (@sizeOf(c.ra8_translate_overlay_style_t) != 24) @compileError("smoke overlay style size");
    if (@sizeOf(c.ra8_translate_overlay_bubble_spec_t) != 16) @compileError("smoke overlay bubble spec size");
    if (@sizeOf(c.ra8_translate_overlay_fit_t) != 12) @compileError("smoke overlay fit size");
    if (@sizeOf(c.ra8_translate_ctc_charset_header_t) != 32) @compileError("smoke ctc header size");
    if (@sizeOf(c.ra8_translate_ctc_result_t) != 24) @compileError("smoke ctc result size");
    if (@sizeOf(c.ra8_translate_det_line_t) != 16) @compileError("smoke det line size");
    if (@sizeOf(c.ra8_translate_det_bubble_t) != 20) @compileError("smoke det bubble size");
    if (@sizeOf(c.ra8_translate_det_cfg_t) != 32) @compileError("smoke det cfg size");
    if (@sizeOf(c.ra8_translate_job_chapter_t) != 68) @compileError("smoke job chapter size");
    if (@sizeOf(c.ra8_translate_job_policy_t) != 32) @compileError("smoke job policy size");
    if (@sizeOf(c.ra8_translate_job_env_t) != 4) @compileError("smoke job env size");
    if (@sizeOf(c.ra8_translate_job_ocr_bubble_t) != 24) @compileError("smoke job ocr bubble size");
    if (@sizeOf(c.ra8_translate_job_span_t) != 8) @compileError("smoke job span size");
    if (@sizeOf(c.ra8_translate_job_status_t) != 32) @compileError("smoke job status size");
    if (@sizeOf(c.ra8_translate_job_hooks_t) != @sizeOf(?*anyopaque) * 8) @compileError("smoke job hooks size");
    if (@sizeOf(c.ra8_translate_marian_header_t) != 64) @compileError("smoke marian hdr size");
    if (@sizeOf(c.ra8_translate_marian_stats_t) != 16) @compileError("smoke marian stats size");
    if (@sizeOf(c.ra8_translate_marian_batch_cfg_t) != 12) @compileError("smoke batch cfg size");
    if (@sizeOf(c.ra8_translate_marian_batch_job_t) != 24) @compileError("smoke batch job size");
    if (@sizeOf(c.ra8_translate_marian_batch_stats_t) != 24) @compileError("smoke batch stats size");
}

pub export fn ra8_translate_header_contract_smoke(
    hdr: ?*const c.ra8_translate_sidecar_header_t,
) callconv(.c) c_int {
    var work_bytes: usize = 0;
    _ = c.ra8_translate_job_work_bytes(&work_bytes);
    return if (hdr != null) @intFromBool(work_bytes != 0) else 0;
}

test "ra8_translate header contract smoke reports nonzero work bytes" {
    var hdr: c.ra8_translate_sidecar_header_t = .{};
    try std.testing.expectEqual(@as(c_int, 0), ra8_translate_header_contract_smoke(null));
    try std.testing.expectEqual(@as(c_int, 1), ra8_translate_header_contract_smoke(&hdr));
}
