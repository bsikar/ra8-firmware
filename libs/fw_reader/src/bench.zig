//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1798: Host performance & RAM-ceiling benchmark harness over synthetic
//! large CBZ (200p), PDF (500p), EPUB/rabook (400p), and offline EN/JA
//! dictionary workloads. Reports real measured host timing and static `@sizeOf`
//! memory budgets; explicitly tags EK-RA8D2 silicon HIL as pending hardware.
//! Tag: [Ring 2 / App Lib] {World: NS}

const builtin = @import("builtin");
const std = @import("std");
const fmt = @import("format.zig");
const facade = @import("facade.zig");
const adapters = @import("adapters.zig");
const tile_cache = @import("tile_cache.zig");
const prerender = @import("prerender_queue.zig");
const dict_trie = @import("dict_trie.zig");
const dict_builtin = @import("dict_builtin.zig");

/// Honest provenance tag for all benchmark metrics (never fabricate silicon numbers).
pub const MeasurementEnv = enum(u8) {
    host_x86_64 = 0,
    host_other = 1,
    freestanding_unmeasured = 2,

    pub fn current() MeasurementEnv {
        if (builtin.os.tag == .freestanding) return .freestanding_unmeasured;
        if (builtin.cpu.arch == .x86_64) return .host_x86_64;
        return .host_other;
    }

    pub fn label(self: MeasurementEnv) []const u8 {
        return switch (self) {
            .host_x86_64 => "host_x86_64",
            .host_other => "host_other",
            .freestanding_unmeasured => "freestanding_unmeasured",
        };
    }
};

/// Explicit HIL verification status embedded into every benchmark summary.
pub const HilStatus = enum(u8) {
    silicon_hil_pending = 0,

    pub fn label(self: HilStatus) []const u8 {
        return switch (self) {
            .silicon_hil_pending => "silicon_hil_pending",
        };
    }
};

/// Compile-time static footprint audit against EK-RA8D2 SRAM/SDRAM budgets.
pub const StaticMemoryAudit = struct {
    session_bytes: usize = @sizeOf(facade.DocumentSession),
    adapter_pool_bytes: usize = @sizeOf(adapters.UnifiedAdapterPool),
    compact_cache_bytes: usize = @sizeOf(tile_cache.CompactTileCache),
    standard_cache_bytes: usize = @sizeOf(tile_cache.StandardTileCache),
    compact_mailbox_bytes: usize = @sizeOf(prerender.CompactPrerenderMailbox),
    shared_header_bytes: usize = @sizeOf(prerender.SharedMailboxHeader),
    dictionary_handle_bytes: usize = @sizeOf(dict_trie.Dictionary),
    target_sram_bytes: usize = 1664 * 1024,
    target_sdram_bytes: usize = 64 * 1024 * 1024,

    pub fn compactTotalSramBytes(self: StaticMemoryAudit) usize {
        return self.session_bytes + self.adapter_pool_bytes + self.compact_cache_bytes +
            self.compact_mailbox_bytes + self.dictionary_handle_bytes;
    }

    pub fn fitsTargetSram(self: StaticMemoryAudit) bool {
        return self.compactTotalSramBytes() < (self.target_sram_bytes / 2);
    }
};

/// Single measured workload outcome.
pub const WorkloadResult = struct {
    name: []const u8,
    measurement_env: MeasurementEnv = MeasurementEnv.current(),
    hil_status: HilStatus = .silicon_hil_pending,
    iterations: u64 = 0,
    total_ns: u64 = 0,
    ns_per_op: u64 = 0,
    ops_per_s: u64 = 0,
    peak_ram_bytes: usize = 0,
    ram_ceiling_bytes: usize = 0,
    ceiling_respected: bool = true,
    cache_hit_bps: u16 = 0,
    prefetch_hits: u64 = 0,
    evictions: u64 = 0,
    sink_checksum: u32 = 0,

    pub fn formatCsvRow(self: WorkloadResult, out: []u8) []const u8 {
        return std.fmt.bufPrint(
            out,
            "{s},{s},{s},{d},{d},{d},{d},{d},{d},{d},{d}",
            .{
                self.name,
                self.measurement_env.label(),
                self.hil_status.label(),
                self.iterations,
                self.ns_per_op,
                self.ops_per_s,
                self.peak_ram_bytes,
                self.ram_ceiling_bytes,
                self.cache_hit_bps,
                self.prefetch_hits,
                self.evictions,
            },
        ) catch "";
    }
};

/// Complete 4-workload benchmark suite output.
pub const BenchmarkSuiteReport = struct {
    audit: StaticMemoryAudit = .{},
    cbz_200p: WorkloadResult = .{ .name = "cbz_200p_tile_cache" },
    pdf_500p: WorkloadResult = .{ .name = "pdf_500p_autocrop_tile" },
    epub_rabook_400p: WorkloadResult = .{ .name = "epub_rabook_400p_flow" },
    dict_en_ja: WorkloadResult = .{ .name = "dict_en_ja_tap_lookup" },
    en_rad1_bytes: usize = 0,
    ja_rad1_bytes: usize = 0,

    pub fn allCeilingsRespected(self: BenchmarkSuiteReport) bool {
        return self.cbz_200p.ceiling_respected and
            self.pdf_500p.ceiling_respected and
            self.epub_rabook_400p.ceiling_respected and
            self.dict_en_ja.ceiling_respected and
            self.audit.fitsTargetSram();
    }
};

/// Monotonic wall-clock nanoseconds on Linux host; `0` on freestanding targets.
fn nowNs() u64 {
    if (builtin.os.tag == .linux) {
        var ts: std.os.linux.timespec = .{ .sec = 0, .nsec = 0 };
        _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
        const sec: u64 = @bitCast(@as(i64, ts.sec));
        const nsec: u64 = @bitCast(@as(i64, ts.nsec));
        return sec *% 1_000_000_000 +% nsec;
    }
    return 0;
}

/// Convert Armv8-M DWT `CYCCNT` delta cycles into nanoseconds at `cpu_hz`.
pub fn dwtCyclesToNs(cycles: u64, cpu_hz: u64) u64 {
    if (cpu_hz == 0) return 0;
    const wide: u128 = (@as(u128, cycles) * 1_000_000_000) / @as(u128, cpu_hz);
    return @intCast(wide);
}

fn finalizeTiming(res: *WorkloadResult, start_ns: u64, end_ns: u64, ops: u64) void {
    const elapsed = end_ns -% start_ns;
    res.iterations = ops;
    res.total_ns = elapsed;
    res.ns_per_op = if (ops > 0) elapsed / ops else 0;
    res.ops_per_s = if (elapsed > 0)
        @intCast((@as(u128, ops) * 1_000_000_000) / @as(u128, elapsed))
    else
        0;
    res.ceiling_respected = (res.peak_ram_bytes <= res.ram_ceiling_bytes);
}

/// Caller-owned zero-heap workspace shared across all 4 benchmark workloads.
pub const BenchWorkspace = struct {
    cache: tile_cache.CompactTileCache = tile_cache.CompactTileCache.init(),
    mailbox: prerender.CompactPrerenderMailbox = .{},
    en_blob: [8192]u8 = @splat(0),
    ja_blob: [8192]u8 = @splat(0),
};

/// Workload 1: 200-page CBZ manga archive with 128x128 gray8 tiles (16 KiB/tile)
/// under a strict 256 KiB RAM ceiling + CPU1 next/prev page background pre-render.
pub fn runCbz200pWorkload(ws: *BenchWorkspace) !WorkloadResult {
    const ceiling: usize = 256 * 1024;
    ws.cache = tile_cache.CompactTileCache.initWithCeiling(ceiling);
    ws.mailbox = .{};

    var comic = adapters.ComicAdapter.init(.cbz, .{
        .title = "Synthetic Manga Vol. 1 (200p)",
        .page_count = 200,
        .reading_direction = .rtl,
        .seed = 0xCB20_0200,
    });
    const provider = comic.provider();
    const planner: prerender.PrefetchPlanner = .{ .lookahead_next = 2, .lookahead_prev = 1 };

    var checksum: u32 = 0;
    const ops: u64 = 200;
    const t0 = nowNs();

    var page: u32 = 0;
    while (page < ops) : (page += 1) {
        const req: facade.TileRequest = .{
            .page_index = page,
            .tile_x = 0,
            .tile_y = 0,
            .tile_w = 128,
            .tile_h = 128,
            .pixel_format = .gray8,
        };
        const pixels = try ws.cache.fetchOrRender(1, provider, req);
        checksum ^= pixels[0];

        _ = planner.submitMissing(1, page, 200, req, &ws.cache, &ws.mailbox);
        _ = ws.mailbox.runCpu1Batch(provider, 4);
        _ = ws.mailbox.drainCompletions(&ws.cache);
    }

    const t1 = nowNs();
    var res: WorkloadResult = .{
        .name = "cbz_200p_tile_cache",
        .peak_ram_bytes = ws.cache.stats.peak_bytes,
        .ram_ceiling_bytes = ceiling,
        .cache_hit_bps = ws.cache.stats.hitRateBps(),
        .prefetch_hits = ws.cache.stats.prefetch_hits,
        .evictions = ws.cache.stats.evictions,
        .sink_checksum = checksum,
    };
    finalizeTiming(&res, t0, t1, ops);
    return res;
}

/// Workload 2: 500-page PDF with margin auto-crop, 128x128 gray4 tiles (8 KiB/tile),
/// strict 128 KiB RAM ceiling, CPU1 pre-render, and page text extraction.
pub fn runPdf500pWorkload(ws: *BenchWorkspace) !WorkloadResult {
    const ceiling: usize = 128 * 1024;
    ws.cache = tile_cache.CompactTileCache.initWithCeiling(ceiling);
    ws.mailbox = .{};

    var pdf = adapters.PdfAdapter.init(.{
        .title = "RA8D2 Reference Manual (500p)",
        .page_count = 500,
        .chapter_count = 64,
        .seed = 0x5044_4605,
    });
    const provider = pdf.provider();
    const planner: prerender.PrefetchPlanner = .{ .lookahead_next = 1, .lookahead_prev = 1 };

    var text_buf: [128]u8 = undefined;
    var checksum: u32 = 0;
    const ops: u64 = 500;
    const t0 = nowNs();

    var page: u32 = 0;
    while (page < ops) : (page += 1) {
        const req: facade.TileRequest = .{
            .page_index = page,
            .tile_x = 48,
            .tile_y = 48,
            .tile_w = 128,
            .tile_h = 128,
            .pixel_format = .gray4,
            .margin_auto_crop = true,
        };
        const pixels = try ws.cache.fetchOrRender(2, provider, req);
        const tlen = try provider.extractText(page, &text_buf);
        checksum ^= @as(u32, pixels[0]) ^ @as(u32, @truncate(tlen));

        _ = planner.submitMissing(2, page, 500, req, &ws.cache, &ws.mailbox);
        _ = ws.mailbox.runCpu1Batch(provider, 2);
        _ = ws.mailbox.drainCompletions(&ws.cache);
    }

    const t1 = nowNs();
    var res: WorkloadResult = .{
        .name = "pdf_500p_autocrop_tile",
        .peak_ram_bytes = ws.cache.stats.peak_bytes,
        .ram_ceiling_bytes = ceiling,
        .cache_hit_bps = ws.cache.stats.hitRateBps(),
        .prefetch_hits = ws.cache.stats.prefetch_hits,
        .evictions = ws.cache.stats.evictions,
        .sink_checksum = checksum,
    };
    finalizeTiming(&res, t0, t1, ops);
    return res;
}

/// Workload 3: 400-page reflowable EPUB + `.rabook` reading session under 192 KiB ceiling.
pub fn runEpubRabook400pWorkload(ws: *BenchWorkspace) !WorkloadResult {
    const ceiling: usize = 192 * 1024;
    ws.cache = tile_cache.CompactTileCache.initWithCeiling(ceiling);
    ws.mailbox = .{};

    var epub = adapters.EpubAdapter.init(.{
        .title = "Classic Novel (200p EPUB)",
        .page_count = 200,
        .chapter_count = 40,
        .seed = 0x4550_5542,
    });
    var rabook = adapters.RabookAdapter.init(.{
        .title = "Japanese Anthology (200p RBKC)",
        .page_count = 200,
        .chapter_count = 40,
        .reading_direction = .vertical_rl,
        .language = "ja",
        .seed = 0x5242_4B43,
    });
    const planner: prerender.PrefetchPlanner = .{ .lookahead_next = 2, .lookahead_prev = 1 };

    var checksum: u32 = 0;
    const ops: u64 = 400;
    const t0 = nowNs();

    var step: u32 = 0;
    while (step < ops) : (step += 1) {
        const use_rabook = (step >= 200);
        const doc_id: u32 = if (use_rabook) 4 else 3;
        const page = if (use_rabook) step - 200 else step;
        const provider = if (use_rabook) rabook.provider() else epub.provider();

        const req: facade.TileRequest = .{
            .page_index = page,
            .tile_x = 0,
            .tile_y = 0,
            .tile_w = 128,
            .tile_h = 128,
            .pixel_format = .gray4,
        };
        const pixels = try ws.cache.fetchOrRender(doc_id, provider, req);
        checksum ^= pixels[0];

        _ = planner.submitMissing(doc_id, page, 200, req, &ws.cache, &ws.mailbox);
        _ = ws.mailbox.runCpu1Batch(provider, 3);
        _ = ws.mailbox.drainCompletions(&ws.cache);
    }

    const t1 = nowNs();
    var res: WorkloadResult = .{
        .name = "epub_rabook_400p_flow",
        .peak_ram_bytes = ws.cache.stats.peak_bytes,
        .ram_ceiling_bytes = ceiling,
        .cache_hit_bps = ws.cache.stats.hitRateBps(),
        .prefetch_hits = ws.cache.stats.prefetch_hits,
        .evictions = ws.cache.stats.evictions,
        .sink_checksum = checksum,
    };
    finalizeTiming(&res, t0, t1, ops);
    return res;
}

/// Workload 4: Offline EN (StarDict-style) + JA (JMdict-style) tap-to-define trie lookups.
pub fn runDictLookupWorkload(ws: *BenchWorkspace, en_len: usize, ja_len: usize) !WorkloadResult {
    const en_dict = try dict_trie.Dictionary.open(ws.en_blob[0..en_len]);
    const ja_dict = try dict_trie.Dictionary.open(ws.ja_blob[0..ja_len]);

    const en_queries = [_][]const u8{
        "Ephemeral,",
        "libraries",
        "reading",
        "typography",
        "caches",
        "annotations",
        "algorithmic",
        "rendering",
    };
    const ja_queries = [_][]const u8{
        "「日本語の本」",
        "電子書籍を読む",
        "食べます",
        "読みました",
        "美しく",
        "図書館",
        "縦書き",
        "振り仮名",
    };

    var def: dict_trie.Definition = .{};
    var checksum: u32 = 0;
    const rounds: u64 = 5000;
    const ops: u64 = rounds * (en_queries.len + ja_queries.len);
    const t0 = nowNs();

    var r: u64 = 0;
    while (r < rounds) : (r += 1) {
        for (en_queries) |q| {
            if (en_dict.lookupTap(q, &def)) checksum +%= @truncate(def.gloss.len);
        }
        for (ja_queries) |q| {
            if (ja_dict.lookupTap(q, &def)) checksum +%= @truncate(def.reading.len);
        }
    }

    const t1 = nowNs();
    const dict_footprint = en_len + ja_len;
    var res: WorkloadResult = .{
        .name = "dict_en_ja_tap_lookup",
        .peak_ram_bytes = dict_footprint,
        .ram_ceiling_bytes = ws.en_blob.len + ws.ja_blob.len,
        .cache_hit_bps = 10_000,
        .sink_checksum = checksum,
    };
    finalizeTiming(&res, t0, t1, ops);
    return res;
}

/// Execute all 4 synthetic benchmark workloads and return a complete report.
pub fn runAll(ws: *BenchWorkspace) !BenchmarkSuiteReport {
    var report: BenchmarkSuiteReport = .{};
    report.en_rad1_bytes = try dict_builtin.buildBuiltinEnglish(&ws.en_blob);
    report.ja_rad1_bytes = try dict_builtin.buildBuiltinJapanese(&ws.ja_blob);
    report.cbz_200p = try runCbz200pWorkload(ws);
    report.pdf_500p = try runPdf500pWorkload(ws);
    report.epub_rabook_400p = try runEpubRabook400pWorkload(ws);
    report.dict_en_ja = try runDictLookupWorkload(ws, report.en_rad1_bytes, report.ja_rad1_bytes);
    return report;
}

test "StaticMemoryAudit fits EK-RA8D2 SRAM budget and dwtCyclesToNs scales accurately" {
    const audit: StaticMemoryAudit = .{};
    try std.testing.expect(audit.fitsTargetSram());
    try std.testing.expectEqual(@as(usize, 64), audit.shared_header_bytes);
    try std.testing.expectEqual(@as(u64, 1_000_000), dwtCyclesToNs(1_000_000_000, 1_000_000_000) / 1000);
    try std.testing.expectEqual(@as(u64, 4_000), dwtCyclesToNs(1_000, 250_000_000));
}

test "inline bench finalizeTiming handles zero ops, zero elapsed, and RAM ceiling" {
    var r = WorkloadResult{ .name = "t", .ram_ceiling_bytes = 1024, .peak_ram_bytes = 512 };
    finalizeTiming(&r, 100, 100, 0);
    try std.testing.expectEqual(@as(u64, 0), r.ns_per_op);
    try std.testing.expectEqual(@as(u64, 0), r.ops_per_s);
    try std.testing.expect(r.ceiling_respected);

    r.peak_ram_bytes = 2048;
    finalizeTiming(&r, 1_000, 2_001_000, 1_000);
    try std.testing.expectEqual(@as(u64, 2_000), r.ns_per_op);
    try std.testing.expectEqual(@as(u64, 500_000), r.ops_per_s);
    try std.testing.expect(!r.ceiling_respected);
}
