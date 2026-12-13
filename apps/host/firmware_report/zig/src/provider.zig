//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig allocation-free deterministic firmware image analysis.

/// FNV-1a 64-bit offset basis.
pub const fnv_offset_basis: u64 = 0xcbf2_9ce4_8422_2325;
/// FNV-1a 64-bit prime.
pub const fnv_prime: u64 = 0x0000_0100_0000_01b3;

/// Stable values returned through the public C23 representation (`firmware_report_summary_t`).
pub const ReportSummary = extern struct {
    /// Complete input size in bytes.
    byte_count: u64,
    /// Count of bytes equal to zero.
    zero_count: u64,
    /// Count of bytes equal to erased-flash value `0xff`.
    erased_count: u64,
    /// FNV-1a 64-bit digest of the complete image.
    fnv1a64: u64,
};

comptime {
    if (@sizeOf(ReportSummary) != 32) @compileError("ABI summary size mismatch");
    if (@alignOf(ReportSummary) != 8) @compileError("ABI summary alignment mismatch");
    if (@offsetOf(ReportSummary, "byte_count") != 0) @compileError("ABI byte_count offset mismatch");
    if (@offsetOf(ReportSummary, "zero_count") != 8) @compileError("ABI zero_count offset mismatch");
    if (@offsetOf(ReportSummary, "erased_count") != 16) @compileError("ABI erased_count offset mismatch");
    if (@offsetOf(ReportSummary, "fnv1a64") != 24) @compileError("ABI digest offset mismatch");
}

/// Analyze a complete firmware image deterministically.
pub fn summarize(image: []const u8) ReportSummary {
    var summary = ReportSummary{
        .byte_count = image.len,
        .zero_count = 0,
        .erased_count = 0,
        .fnv1a64 = fnv_offset_basis,
    };
    for (image) |byte| {
        if (byte == 0) summary.zero_count += 1;
        if (byte == 0xff) summary.erased_count += 1;
        summary.fnv1a64 ^= @as(u64, byte);
        summary.fnv1a64 *%= fnv_prime;
    }
    return summary;
}
