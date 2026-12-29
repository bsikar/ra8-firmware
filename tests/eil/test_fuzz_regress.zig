//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tier-2 White-Box CoW Fuzz Regression Suite (`zig build test-fuzz-regress`, RA8FW-1938):
//! - Direct `ra8.session.fuzz.engine.Engine` + `CowSnapshot` + `EdgeBitmap` deterministic replay
//! - Multi-worker `EdgeBitmap` virgin-map merge monotonicity
//! - Optional replay over committed `tests/fuzz_corpora/` seeds when present alongside `tests/eil/`

const std = @import("std");
const eil = @import("eil_kit");
const ra8 = @import("ra8");

const fuzz = ra8.session.fuzz;

fn countCoveredInVirgin(virgin: *const [fuzz.coverage.map_size]u8) usize {
    var count: usize = 0;
    for (virgin) |b| {
        if (b != 0xFF) count += 1;
    }
    return count;
}

test "fuzz engine CoW replay is deterministic and detects smoke parser crash" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try fuzz.smoke.buildElf(alloc);
    defer alloc.free(elf_bytes);

    const seeds = [_][]const u8{
        "R",
        "RA",
        "RA8",
        "RA8!",
    };
    const cfg: fuzz.engine.Config = .{
        .trigger_pc = fuzz.smoke.trigger_pc,
        .stop_pc = fuzz.smoke.stop_pc,
        .max_instructions = 2_000,
        .max_iterations = 4,
        .seed = 0x1938_F001,
    };

    var e1 = try fuzz.engine.Engine.init(alloc, io, elf_bytes, cfg, null, null, &seeds);
    defer e1.deinit();
    var crashes1: usize = 0;
    for (seeds) |s| {
        const r = try e1.runOne(s);
        if (r.crash != null) crashes1 += 1;
    }
    const s1 = e1.summary();

    var e2 = try fuzz.engine.Engine.init(alloc, io, elf_bytes, cfg, null, null, &seeds);
    defer e2.deinit();
    var crashes2: usize = 0;
    for (seeds) |s| {
        const r = try e2.runOne(s);
        if (r.crash != null) crashes2 += 1;
    }
    const s2 = e2.summary();

    try std.testing.expectEqual(@as(usize, 1), crashes1);
    try std.testing.expectEqual(crashes1, crashes2);
    try std.testing.expect(s1.edges_covered > 0);
    try std.testing.expectEqual(s1.edges_covered, s2.edges_covered);
    try std.testing.expect(s1.cow_restores >= seeds.len);
    try std.testing.expectEqual(s1.cow_restores, s2.cow_restores);
}

test "multi-worker EdgeBitmap merge combines disjoint worker coverage monotonically" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try fuzz.smoke.buildElf(alloc);
    defer alloc.free(elf_bytes);

    const cfg: fuzz.engine.Config = .{
        .trigger_pc = fuzz.smoke.trigger_pc,
        .stop_pc = fuzz.smoke.stop_pc,
        .max_instructions = 2_000,
        .max_iterations = 8,
        .seed = 0x1938_00A1,
    };

    var w1 = try fuzz.engine.Engine.init(alloc, io, elf_bytes, cfg, null, null, &.{"X"});
    defer w1.deinit();
    _ = try w1.runOne("X");
    _ = try w1.runOne("R");

    var w2 = try fuzz.engine.Engine.init(alloc, io, elf_bytes, cfg, null, null, &.{"RA8"});
    defer w2.deinit();
    _ = try w2.runOne("RA");
    _ = try w2.runOne("RA8");

    var v1: [fuzz.coverage.map_size]u8 = undefined;
    var v2: [fuzz.coverage.map_size]u8 = undefined;
    w1.bitmap.copyVirginTo(&v1);
    w2.bitmap.copyVirginTo(&v2);

    var merged: [fuzz.coverage.map_size]u8 = undefined;
    for (0..fuzz.coverage.map_size) |i| {
        merged[i] = v1[i] & v2[i];
    }

    const c1 = countCoveredInVirgin(&v1);
    const c2 = countCoveredInVirgin(&v2);
    const cm = countCoveredInVirgin(&merged);
    try std.testing.expect(c1 > 0);
    try std.testing.expect(c2 >= c1);
    try std.testing.expect(cm >= @max(c1, c2));
}

test "corpus seed replay handles arbitrary binary/text parser inputs without panic" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try fuzz.smoke.buildElf(alloc);
    defer alloc.free(elf_bytes);

    const cfg: fuzz.engine.Config = .{
        .trigger_pc = fuzz.smoke.trigger_pc,
        .stop_pc = fuzz.smoke.stop_pc,
        .max_instructions = 2_000,
        .max_iterations = 16,
        .seed = 0x1938_C0DE,
    };

    const fallback_seeds = [_][]const u8{
        "PK\x03\x04\x14\x00", // EPUB/ZIP magic
        "NPU1\x01\x00\x00\x00", // .npub magic
        "\x89PNG\r\n\x1a\n", // PNG magic
        "RIFF\x00\x00\x00\x00WEBP", // WebP magic
        "AT+GMR\r\nOK\r\n", // AT modem
        "RMOD\x01\x00\x00\x00", // RMOD loader
    };

    var eng = try fuzz.engine.Engine.init(alloc, io, elf_bytes, cfg, null, null, &fallback_seeds);
    defer eng.deinit();

    for (fallback_seeds) |seed| {
        const res = try eng.runOne(seed);
        try std.testing.expect(res.crash == null);
    }

    // If committed `../fuzz_corpora/` is present in the checkout, replay its first
    // bounded slice of seeds cleanly as well (zero hard failure when run standalone).
    if (std.Io.Dir.cwd().openDir(io, "../fuzz_corpora", .{ .iterate = true })) |dir_const| {
        var dir = dir_const;
        defer dir.close(io);
        var it = dir.iterate();
        var replayed: usize = 0;
        while (try it.next(io)) |entry| {
            if (entry.kind != .directory) continue;
            var sub = dir.openDir(io, entry.name, .{ .iterate = true }) catch continue;
            defer sub.close(io);
            var sub_it = sub.iterate();
            while (try sub_it.next(io)) |f| {
                if (f.kind != .file or replayed >= 16) continue;
                const data = sub.readFileAlloc(io, f.name, alloc, .limited(64 * 1024)) catch continue;
                defer alloc.free(data);
                const slice = data[0..@min(data.len, cfg.max_input_len)];
                _ = try eng.runOne(slice);
                replayed += 1;
            }
        }
    } else |_| {}

    try std.testing.expect(eng.summary().cow_restores >= fallback_seeds.len);
}
