//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1798 integration test running the full host performance & RAM-ceiling
//! benchmark suite over synthetic large CBZ, PDF, EPUB/rabook, and EN/JA dict
//! workloads.

const std = @import("std");
const fw_reader = @import("fw_reader");

const bench = fw_reader.bench;

var g_bench_ws: bench.BenchWorkspace = .{};

test "RA8FW-1798 host performance and RAM-ceiling benchmark suite" {
    const report = try bench.runAll(&g_bench_ws);

    try std.testing.expect(report.allCeilingsRespected());
    try std.testing.expectEqual(bench.HilStatus.ek_ra8d2_silicon_hil_pending, report.cbz_200p.hil_status);
    try std.testing.expectEqual(@as(u64, 200), report.cbz_200p.iterations);
    try std.testing.expectEqual(@as(u64, 500), report.pdf_500p.iterations);
    try std.testing.expectEqual(@as(u64, 400), report.epub_rabook_400p.iterations);
    try std.testing.expectEqual(@as(u64, 80_000), report.dict_en_ja.iterations);

    // Prefetch pipeline achieves high hit rate across all 3 document workloads.
    try std.testing.expect(report.cbz_200p.cache_hit_bps >= 9800);
    try std.testing.expect(report.pdf_500p.cache_hit_bps >= 9900);
    try std.testing.expect(report.epub_rabook_400p.cache_hit_bps >= 9800);

    // RAM ceilings strictly enforced.
    try std.testing.expect(report.cbz_200p.peak_ram_bytes <= 256 * 1024);
    try std.testing.expect(report.pdf_500p.peak_ram_bytes <= 128 * 1024);
    try std.testing.expect(report.epub_rabook_400p.peak_ram_bytes <= 192 * 1024);

    // Format CSV rows cleanly.
    var row_buf: [256]u8 = undefined;
    const cbz_row = report.cbz_200p.formatCsvRow(&row_buf);
    try std.testing.expect(std.mem.indexOf(u8, cbz_row, "cbz_200p_tile_cache") != null);
    try std.testing.expect(std.mem.indexOf(u8, cbz_row, "ek_ra8d2_silicon_hil_pending") != null);
}
