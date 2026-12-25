// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cross-target pure-Zig smoke test for `libs/core/fw_translate`.
//! Pins the extern ABI struct layouts exported by `fw_translate`.

const std = @import("std");
const fw_translate = @import("fw_translate");

comptime {
    if (@sizeOf(fw_translate.SidecarHeader) != 76) @compileError("smoke header size");
    if (@sizeOf(fw_translate.PageEntry) != 12) @compileError("smoke page size");
    if (@sizeOf(fw_translate.BubbleRecord) != 44) @compileError("smoke bubble size");
    if (@sizeOf(fw_translate.VocabHeader) != 36) @compileError("smoke vocab header size");
    if (@sizeOf(fw_translate.OverlayStyle) != 24) @compileError("smoke overlay style size");
    if (@sizeOf(fw_translate.OverlayBubbleSpec) != 16) @compileError("smoke overlay bubble spec size");
    if (@sizeOf(fw_translate.OverlayFitResult) != 12) @compileError("smoke overlay fit size");
    if (@sizeOf(fw_translate.CtcCharsetHeader) != 32) @compileError("smoke ctc header size");
    if (@sizeOf(fw_translate.CtcDecodeResult) != 24) @compileError("smoke ctc result size");
    if (@sizeOf(fw_translate.DetLine) != 16) @compileError("smoke det line size");
    if (@sizeOf(fw_translate.DetBubble) != 20) @compileError("smoke det bubble size");
    if (@sizeOf(fw_translate.DetCfg) != 32) @compileError("smoke det cfg size");
    if (@sizeOf(fw_translate.JobChapter) != 68) @compileError("smoke job chapter size");
    if (@sizeOf(fw_translate.JobPolicy) != 32) @compileError("smoke job policy size");
    if (@sizeOf(fw_translate.JobEnv) != 4) @compileError("smoke job env size");
    if (@sizeOf(fw_translate.JobOcrBubble) != 24) @compileError("smoke job ocr bubble size");
    if (@sizeOf(fw_translate.JobSpan) != 8) @compileError("smoke job span size");
    if (@sizeOf(fw_translate.JobStatus) != 32) @compileError("smoke job status size");
    if (@sizeOf(fw_translate.JobHooks) != @sizeOf(?*anyopaque) * 8) @compileError("smoke job hooks size");
    if (@sizeOf(fw_translate.MarianHeader) != 64) @compileError("smoke marian hdr size");
    if (@sizeOf(fw_translate.MarianStats) != 16) @compileError("smoke marian stats size");
    if (@sizeOf(fw_translate.MarianBatchCfg) != 12) @compileError("smoke batch cfg size");
    if (@sizeOf(fw_translate.MarianBatchJob) != 24) @compileError("smoke batch job size");
    if (@sizeOf(fw_translate.MarianBatchStats) != 24) @compileError("smoke batch stats size");
}

pub export fn fw_translate_header_contract_smoke(
    hdr: ?*const fw_translate.SidecarHeader,
) callconv(.c) c_int {
    var work_bytes: usize = 0;
    _ = fw_translate.abi.fw_translate_job_work_bytes(&work_bytes);
    return if (hdr != null) @intFromBool(work_bytes != 0) else 0;
}

test "fw_translate header contract smoke reports nonzero work bytes" {
    var hdr = std.mem.zeroes(fw_translate.SidecarHeader);
    try std.testing.expectEqual(@as(c_int, 0), fw_translate_header_contract_smoke(null));
    try std.testing.expectEqual(@as(c_int, 1), fw_translate_header_contract_smoke(&hdr));
}
