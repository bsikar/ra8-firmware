//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit, CoW fan-out, forensic `.ra8bundle`, and OS-isolated supervisor tests
//! for `tools/eil_harness` (`ra8_eil`, RFC 0002 Rev 2 §3 & §4).

const std = @import("std");
const eh = @import("eil_harness");
const ra8 = @import("ra8");
const fw_rpc = @import("fw_rpc");
const ra8_target_model = @import("ra8_target_model");
const build_paths = @import("build_paths");

/// Build a tiny valid 32-bit ARM little-endian ELF32 image loaded at `0x0200_0000`
/// (MRAM base) containing a Cortex-M vector table (SP = `0x2200_8000`, Reset = `0x0200_0021`)
/// and the supplied Thumb-16 instruction sequence.
fn buildMinimalCortexMElf(alloc: std.mem.Allocator, thumb_insns: []const u16) ![]u8 {
    const ehdr_size: usize = 52;
    const phdr_size: usize = 32;
    const payload_off: usize = 0x100;
    const load_addr: u32 = 0x0200_0000;
    const code_off: usize = 0x20;
    const payload_len: usize = code_off + thumb_insns.len * 2;
    const total_len: usize = payload_off + payload_len;

    const buf = try alloc.alloc(u8, total_len);
    @memset(buf, 0);

    // ELF32 header
    @memcpy(buf[0..4], "\x7fELF");
    buf[4] = 1; // ELFCLASS32
    buf[5] = 1; // ELFDATA2LSB
    buf[6] = 1; // EV_CURRENT
    std.mem.writeInt(u16, buf[16..18], 2, .little); // ET_EXEC
    std.mem.writeInt(u16, buf[18..20], 40, .little); // EM_ARM
    std.mem.writeInt(u32, buf[20..24], 1, .little); // EV_CURRENT
    std.mem.writeInt(u32, buf[24..28], load_addr + @as(u32, code_off) + 1, .little); // e_entry (Thumb)
    std.mem.writeInt(u32, buf[28..32], ehdr_size, .little); // e_phoff
    std.mem.writeInt(u32, buf[36..40], 0x0500_0000, .little); // EABI5
    std.mem.writeInt(u16, buf[40..42], ehdr_size, .little); // e_ehsize
    std.mem.writeInt(u16, buf[42..44], phdr_size, .little); // e_phentsize
    std.mem.writeInt(u16, buf[44..46], 1, .little); // e_phnum

    // Single PT_LOAD segment at 0x0200_0000
    const p = buf[ehdr_size .. ehdr_size + phdr_size];
    std.mem.writeInt(u32, p[0..4], 1, .little); // PT_LOAD
    std.mem.writeInt(u32, p[4..8], payload_off, .little); // p_offset
    std.mem.writeInt(u32, p[8..12], load_addr, .little); // p_vaddr
    std.mem.writeInt(u32, p[12..16], load_addr, .little); // p_paddr
    std.mem.writeInt(u32, p[16..20], @intCast(payload_len), .little); // p_filesz
    std.mem.writeInt(u32, p[20..24], @intCast(payload_len), .little); // p_memsz
    std.mem.writeInt(u32, p[24..28], 5, .little); // PF_R | PF_X
    std.mem.writeInt(u32, p[28..32], 4, .little); // p_align

    // Cortex-M vector table at load_addr
    const vec = buf[payload_off .. payload_off + code_off];
    std.mem.writeInt(u32, vec[0..4], 0x2200_8000, .little); // initial MSP
    std.mem.writeInt(u32, vec[4..8], load_addr + @as(u32, code_off) + 1, .little); // Reset_Handler

    for (thumb_insns, 0..) |ins, i| {
        const at = payload_off + code_off + i * 2;
        std.mem.writeInt(u16, buf[at..][0..2], ins, .little);
    }
    return buf;
}

test "comptime diamond pointer identity matches across leaves and ra8" {
    comptime {
        if (ra8_target_model != ra8.session.target_model.raw) @compileError("ra8_target_model skew");
        if (fw_rpc != ra8.rpc.wire) @compileError("fw_rpc skew");
    }
    try std.testing.expectEqual(ra8_target_model.device.mem.mram_base, ra8.session.target_model.device.mem.mram_base);
}

test "fw_rpc framed IPC round-trip and oversize rejection" {
    const alloc = std.testing.allocator;
    var aw: std.Io.Writer.Allocating = .init(alloc);
    defer aw.deinit();

    try eh.ipc.writeFrameStruct(eh.ipc.ProgressMsg, &aw.writer, .progress, .{
        .case_index = 7,
        .retired_instructions = 123_456,
        .virtual_ns = 9_876_543,
    });
    const resp_json = try eh.ipc.encodeResponseJson(alloc, .{
        .case_index = 7,
        .verdict = .pass,
        .detail = "uart ok",
        .duration_ms = 42,
    });
    defer alloc.free(resp_json);
    try eh.ipc.writeFrameRaw(&aw.writer, .case_result, resp_json);
    try eh.ipc.writeFrameRaw(&aw.writer, .shutdown, &.{});

    var reader = std.Io.Reader.fixed(aw.written());

    const f1 = (try eh.ipc.readFrame(alloc, &reader)).?;
    defer f1.deinit(alloc);
    try std.testing.expectEqual(eh.ipc.MsgKind.progress, f1.kind);
    const prog = try eh.ipc.decodeProgress(f1.payload);
    try std.testing.expectEqual(@as(u32, 7), prog.case_index);
    try std.testing.expectEqual(@as(u64, 123_456), prog.retired_instructions);

    const f2 = (try eh.ipc.readFrame(alloc, &reader)).?;
    defer f2.deinit(alloc);
    try std.testing.expectEqual(eh.ipc.MsgKind.case_result, f2.kind);
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const decoded = try eh.ipc.decodeResponseJson(arena_state.allocator(), f2.payload);
    try std.testing.expectEqual(eh.ipc.Verdict.pass, decoded.verdict);
    try std.testing.expectEqualStrings("uart ok", decoded.detail);

    const f3 = (try eh.ipc.readFrame(alloc, &reader)).?;
    defer f3.deinit(alloc);
    try std.testing.expectEqual(eh.ipc.MsgKind.shutdown, f3.kind);

    try std.testing.expect((try eh.ipc.readFrame(alloc, &reader)) == null);

    // Oversize header must be rejected before allocating body.
    var bad_hdr: [fw_rpc.frame.Header.bytes]u8 = undefined;
    (fw_rpc.frame.Header{ .length = @intCast(eh.ipc.max_frame_payload + 1), .kind = 1 }).write(&bad_hdr);
    var bad_reader = std.Io.Reader.fixed(&bad_hdr);
    try std.testing.expectError(error.Oversize, eh.ipc.readFrame(alloc, &bad_reader));
}

test "StderrRing retains trailing bytes across wraparound" {
    const alloc = std.testing.allocator;
    var ring: eh.os_limits.StderrRing = .{};
    const chunk = "0123456789ABCDEF";
    for (0..2048) |_| ring.append(chunk);
    ring.append("PANIC_TAIL");
    const out = try ring.sliceCopy(alloc);
    defer alloc.free(out);
    try std.testing.expectEqual(ring.buf.len, out.len);
    try std.testing.expect(std.mem.endsWith(u8, out, "PANIC_TAIL"));
}

test "manifest_loader parses manifest.json and applies LPT ordering" {
    const alloc = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const mjson =
        \\{
        \\  "schema_version": 1,
        \\  "cases": [
        \\    {
        \\      "id": "examples/ek_ra8d2/hw_validated/hil/fast_app",
        \\      "app": "fast_app",
        \\      "board": "ek-ra8d2",
        \\      "elf_rel": "zig-out/arm/fast_app.elf",
        \\      "shared": { "lanes": ["ek-ra8d2"], "mode": "uart_scrape", "expect": "fast: PASS", "expect_negative": ["FAIL"], "hil_timeout_s": 30, "fixtures": { "usb_loop": true } },
        \\      "eil": { "device": "ek-ra8d2", "budgets": { "max_virtual_ms": 2000, "max_instructions": 1000000 } }
        \\    },
        \\    {
        \\      "id": "examples/ek_ra8d2/hw_validated/hil/heavy_app",
        \\      "app": "heavy_app",
        \\      "board": "ek-ra8d2",
        \\      "elf_rel": "zig-out/arm/heavy_app.elf",
        \\      "shared": { "lanes": ["ek-ra8d2"], "mode": "uart_scrape", "expect": "heavy: PASS", "expect_negative": [], "hil_timeout_s": 60, "fixtures": { "click_board": true } },
        \\      "eil": { "device": "ek-ra8d2", "budgets": { "max_virtual_ms": 2000, "max_instructions": 5000000 } }
        \\    }
        \\  ]
        \\}
    ;

    const cases = try eh.manifest_loader.parseManifestJson(arena, mjson, "/repo", null, null);
    try std.testing.expectEqual(@as(usize, 2), cases.len);
    eh.manifest_loader.applyLptOrder(arena, cases, "{\"fast_app\": 150, \"heavy_app\": 4200}");
    // Heaviest app must be scheduled first (LPT).
    try std.testing.expectEqualStrings("heavy_app", cases[0].app);
    try std.testing.expectEqualStrings("fast_app", cases[1].app);
}

test "hardware_truth CountRule and evaluateRules catch faults and budget overruns" {
    const alloc = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    try std.testing.expect((eh.manifest_loader.CountRule{ .op = "exact", .value = 0 }).matches(0));
    try std.testing.expect(!(eh.manifest_loader.CountRule{ .op = "exact", .value = 0 }).matches(1));
    try std.testing.expect((eh.manifest_loader.CountRule{ .op = "max", .value = 2 }).matches(2));
    try std.testing.expect((eh.manifest_loader.CountRule{ .op = "min", .value = 1 }).matches(3));
    try std.testing.expect((eh.manifest_loader.CountRule{ .op = "range", .min = 1, .max = 3 }).matches(2));

    var snap: eh.hardware_truth.HardwareTruthSnapshot = .{};
    try std.testing.expect((try eh.hardware_truth.evaluateRules(arena, .{}, .{}, snap)) == null);

    snap.counters.mpu_violations = 1;
    try std.testing.expect((try eh.hardware_truth.evaluateRules(arena, .{}, .{}, snap)) != null);

    snap.counters.mpu_violations = 0;
    snap.counters.bkpt_hits = 1;
    try std.testing.expect((try eh.hardware_truth.evaluateRules(arena, .{}, .{}, snap)) != null);
    try std.testing.expect((try eh.hardware_truth.evaluateRules(arena, .{ .allow_bkpt = true }, .{}, snap)) == null);

    snap.counters.bkpt_hits = 0;
    snap.metrics.msp_used_bytes = 2048;
    try std.testing.expect((try eh.hardware_truth.evaluateRules(arena, .{}, .{ .max_msp_used_bytes = 1024 }, snap)) != null);
}

test "reports format valid eil-report.json, eil-junit.xml, timings, and markdown" {
    const alloc = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const summary: eh.reports.SuiteSummary = .{
        .total = 2,
        .passed = 1,
        .failed = 1,
        .wall_ms = 250,
        .worker_respawns = 1,
        .cases = &.{
            .{ .id = "a", .app = "blink", .board = "ek-ra8d2", .verdict = .pass, .duration_ms = 50, .retired_instructions = 1000 },
            .{ .id = "b", .app = "bad_app", .board = "ra8p1", .verdict = .fail, .failure_class = "cpu_fault", .detail = "BKPT halt", .duration_ms = 120 },
        },
    };

    const rjson = try eh.reports.formatReportJson(arena, summary);
    const parsed = try std.json.parseFromSlice(std.json.Value, arena, rjson, .{});
    try std.testing.expect(!parsed.value.object.get("ok").?.bool);
    try std.testing.expectEqual(@as(i64, 2), parsed.value.object.get("counts").?.object.get("total").?.integer);

    const junit = try eh.reports.formatJunitXml(arena, summary);
    try std.testing.expect(std.mem.indexOf(u8, junit, "<testsuite name=\"ra8_eil\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, junit, "<failure type=\"FAIL\"") != null);

    const md = try eh.reports.formatMarkdownSummary(arena, summary);
    try std.testing.expect(std.mem.indexOf(u8, md, "| `blink` |") != null);

    const tjson = try eh.reports.formatTimingsJson(arena, summary);
    const tparsed = try std.json.parseFromSlice(std.json.Value, arena, tjson, .{});
    try std.testing.expectEqual(@as(i64, 50), tparsed.value.object.get("blink").?.integer);
}

test "forensics PNG encoder generates valid display_final and display_diff PNGs" {
    const alloc = std.testing.allocator;
    const actual = [_]u32{ 0xFF10_2030, 0xFF40_5060, 0xFF70_8090, 0xFFA0_B0C0 };
    const golden = [_]u32{ 0xFF10_2030, 0xFF40_5060, 0xFF00_0000, 0xFFA0_B0C0 };

    const png = try eh.forensics.encodeFramePng(alloc, 2, 2, &actual);
    defer alloc.free(png);
    try std.testing.expect(std.mem.startsWith(u8, png, &ra8.render.png.signature));

    const diff = try eh.forensics.encodeDiffPng(alloc, 2, 2, &actual, &golden);
    defer alloc.free(diff);
    try std.testing.expect(std.mem.startsWith(u8, diff, &ra8.render.png.signature));
}

test "in-process runner executes clean ELF and captures readable <=10MiB forensic .ra8bundle on intentional failure" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });

    // 1. Clean Thumb-16 tight loop: `b .` (0xE7FE)
    const clean_elf = try buildMinimalCortexMElf(arena, &.{ 0xBF00, 0xE7FE });
    const clean_path = try std.fs.path.join(arena, &.{ base, "clean.elf" });
    try eh.reports.writeFileCreatingParents(io, clean_path, clean_elf);

    var bundles_written: u32 = 0;
    const clean_resp = try eh.runner.executeCase(arena, io, .{
        .id = "selftest/clean",
        .app = "clean",
        .board = "ek-ra8d2",
        .device = "ek-ra8d2",
        .elf_path = clean_path,
        .mode = "alive",
        .budgets = .{ .max_virtual_ms = 50, .max_instructions = 2000 },
    }, 0, .{ .artifacts_dir = base, .bundles_written = &bundles_written });
    try std.testing.expectEqual(eh.ipc.Verdict.pass, clean_resp.verdict);
    try std.testing.expect(clean_resp.retired_instructions >= 1000);
    try std.testing.expectEqual(@as(u32, 0), bundles_written);

    // 2. Intentional failing ELF: `nop; bkpt #0` (0xBF00, 0xBE00) -> triggers Pass 2 capsule!
    const fail_elf = try buildMinimalCortexMElf(arena, &.{ 0xBF00, 0xBE00 });
    const fail_path = try std.fs.path.join(arena, &.{ base, "bkpt_fail.elf" });
    try eh.reports.writeFileCreatingParents(io, fail_path, fail_elf);

    const fail_resp = try eh.runner.executeCase(arena, io, .{
        .id = "selftest/bkpt_fail",
        .app = "bkpt_fail",
        .board = "ek-ra8d2",
        .device = "ek-ra8d2",
        .elf_path = fail_path,
        .mode = "alive",
        .budgets = .{ .max_virtual_ms = 50, .max_instructions = 2000 },
    }, 1, .{ .artifacts_dir = base, .bundles_written = &bundles_written });
    try std.testing.expectEqual(eh.ipc.Verdict.fail, fail_resp.verdict);
    try std.testing.expectEqual(@as(u32, 1), bundles_written);
    try std.testing.expect(fail_resp.bundle_path.len > 0);

    // Verify exported `.ra8bundle` is <= 10 MiB and opens cleanly with `ra8.snapshot.bundle.reader`!
    const bundle_bytes = try std.Io.Dir.cwd().readFileAlloc(io, fail_resp.bundle_path, arena, .limited(eh.forensics.max_bundle_bytes));
    try std.testing.expect(bundle_bytes.len > 0 and bundle_bytes.len <= eh.forensics.max_bundle_bytes);
    var br = std.Io.Reader.fixed(bundle_bytes);
    var parsed_bundle = try ra8.snapshot.bundle.reader.Reader.init(arena, &br, .{});
    defer parsed_bundle.deinit();
    try std.testing.expectEqualStrings("ek-ra8d2", parsed_bundle.metadata.value.board);
    try std.testing.expectEqualStrings("bkpt_fail.elf", parsed_bundle.metadata.value.elf0.name);

    // Verify sibling `verdict.json` and `hardware_truth.json` exist and are valid JSON.
    const fail_dir = std.fs.path.dirname(fail_resp.bundle_path).?;
    const ht_bytes = try std.Io.Dir.cwd().readFileAlloc(io, try std.fs.path.join(arena, &.{ fail_dir, "hardware_truth.json" }), arena, .limited(1024 * 1024));
    const ht_parsed = try std.json.parseFromSlice(std.json.Value, arena, ht_bytes, .{});
    const stop_r = ht_parsed.value.object.get("crash").?.object.get("stop_reason").?.string;
    try std.testing.expect(!std.mem.eql(u8, stop_r, "clean"));
}

test "GuestSnapshot CoW fault fan-out captures once and runs multiple scenarios cleanly" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });

    const loop_elf = try buildMinimalCortexMElf(arena, &.{ 0xBF00, 0xE7FE });
    const elf_path = try std.fs.path.join(arena, &.{ base, "cow_loop.elf" });
    try eh.reports.writeFileCreatingParents(io, elf_path, loop_elf);

    var bundles_written: u32 = 0;
    const resp = try eh.runner.executeCase(arena, io, .{
        .id = "selftest/cow_fanout",
        .app = "cow_loop",
        .board = "ek-ra8d2",
        .device = "ek-ra8d2",
        .elf_path = elf_path,
        .mode = "alive",
        .budgets = .{ .max_virtual_ms = 5, .max_instructions = 500 },
        .fault_scenarios = &.{
            .{
                .name = "sd_power_cut_1",
                .checkpoint = .{ .kind = "at_virtual_ms", .value_ms = 1 },
                .actions = &.{.{ .at_offset_ms = 0, .op = "power_cut_sd", .bus = 0 }},
                .expect = .{ .no_crash = true, .max_virtual_ms = 2 },
            },
            .{
                .name = "sd_unplug_2",
                .checkpoint = .{ .kind = "at_virtual_ms", .value_ms = 1 },
                .actions = &.{.{ .at_offset_ms = 0, .op = "unplug", .target = "sd@spi:0" }},
                .expect = .{ .no_crash = true, .max_virtual_ms = 2 },
            },
        },
    }, 0, .{ .bundles_written = &bundles_written });
    try std.testing.expectEqual(eh.ipc.Verdict.pass, resp.verdict);
    try std.testing.expectEqual(@as(u32, 2), resp.fault_scenarios_run);
    try std.testing.expectEqual(@as(u32, 2), resp.fault_scenarios_passed);
}

test "supervisor isolates worker panic, SIGSEGV, OOM, and hang while sibling cases PASS and workers respawn" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const worker_path = build_paths.ra8_eil_bin;

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });

    const clean_elf = try buildMinimalCortexMElf(arena, &.{ 0xBF00, 0xE7FE });
    const clean_path = try std.fs.path.join(arena, &.{ base, "clean_pool.elf" });
    try eh.reports.writeFileCreatingParents(io, clean_path, clean_elf);

    // Crash-isolation pool uses generous watchdog headroom so Debug DWARF
    // stack unwinding under heavy host contention never races the watchdog.
    const crash_cases = [_]eh.manifest_loader.CaseSpec{
        .{ .id = "iso/panic", .app = "panic_case", .elf_path = clean_path, .mode = "alive", .selftest_fault = "panic" },
        .{ .id = "iso/pass1", .app = "pass_1", .elf_path = clean_path, .mode = "alive", .budgets = .{ .max_virtual_ms = 5, .max_instructions = 500 } },
        .{ .id = "iso/segv", .app = "segv_case", .elf_path = clean_path, .mode = "alive", .selftest_fault = "segv" },
        .{ .id = "iso/oom", .app = "oom_case", .elf_path = clean_path, .mode = "alive", .selftest_fault = "oom" },
    };

    const crash_summary = try eh.supervisor.runPool(alloc, arena, io, &crash_cases, .{
        .worker_exe = worker_path,
        .workers = 2,
        .mem_limit_bytes = 1024 * 1024 * 1024, // 1 GiB per-worker RLIMIT_AS
        .case_timeout_ms = 15_000,
        .heartbeat_timeout_ms = 15_000,
    });

    try std.testing.expectEqual(@as(usize, 4), crash_summary.total);
    try std.testing.expectEqual(@as(usize, 1), crash_summary.passed);
    try std.testing.expectEqual(@as(usize, 3), crash_summary.crashes);
    try std.testing.expectEqual(@as(usize, 0), crash_summary.timeouts);
    try std.testing.expect(crash_summary.worker_respawns >= 3);

    try std.testing.expectEqual(eh.ipc.Verdict.crash, crash_summary.cases[0].verdict); // panic
    try std.testing.expect(std.mem.indexOf(u8, crash_summary.cases[0].detail, "panic") != null);
    try std.testing.expectEqual(eh.ipc.Verdict.pass, crash_summary.cases[1].verdict); // pass_1
    try std.testing.expectEqual(eh.ipc.Verdict.crash, crash_summary.cases[2].verdict); // segv
    try std.testing.expectEqual(eh.ipc.Verdict.crash, crash_summary.cases[3].verdict); // oom

    // Separate short-timeout pool exercises watchdog hang kill (SIGABRT -> SIGKILL) + respawn.
    const hang_cases = [_]eh.manifest_loader.CaseSpec{
        .{ .id = "iso/hang", .app = "hang_case", .elf_path = clean_path, .mode = "alive", .selftest_fault = "hang" },
        .{ .id = "iso/pass2", .app = "pass_2", .elf_path = clean_path, .mode = "alive", .budgets = .{ .max_virtual_ms = 5, .max_instructions = 500 } },
    };

    const hang_summary = try eh.supervisor.runPool(alloc, arena, io, &hang_cases, .{
        .worker_exe = worker_path,
        .workers = 2,
        .mem_limit_bytes = 1024 * 1024 * 1024,
        .case_timeout_ms = 1500,
        .heartbeat_timeout_ms = 1500,
    });

    try std.testing.expectEqual(@as(usize, 2), hang_summary.total);
    try std.testing.expectEqual(@as(usize, 1), hang_summary.passed);
    try std.testing.expectEqual(@as(usize, 0), hang_summary.crashes);
    try std.testing.expectEqual(@as(usize, 1), hang_summary.timeouts);
    try std.testing.expect(hang_summary.worker_respawns >= 1);
    try std.testing.expectEqual(eh.ipc.Verdict.timeout, hang_summary.cases[0].verdict); // hang
    try std.testing.expectEqual(eh.ipc.Verdict.pass, hang_summary.cases[1].verdict); // pass_2
}

test "reports formatSarifJson emits valid SARIF 2.1.0 for non-pass cases only" {
    const alloc = std.testing.allocator;
    const cases = [_]eh.reports.SuiteCaseResult{
        .{ .id = "examples/ek_ra8d2/blink", .app = "blink", .board = "ek-ra8d2", .verdict = .pass, .duration_ms = 12 },
        .{ .id = "examples/ek_ra8d2/fault_app", .app = "fault_app", .board = "ek-ra8d2", .verdict = .fail, .failure_class = "cpu_fault", .detail = "BusFault at 0x02000100", .duration_ms = 40 },
        .{ .id = "examples/ra8p1/flaky_app", .app = "flaky_app", .board = "ra8p1", .verdict = .flake, .failure_class = "flake", .detail = "Pass 2 passed", .duration_ms = 55 },
        .{ .id = "examples/ek_ra8d2/skip_app", .app = "skip_app", .board = "ek-ra8d2", .verdict = .skip, .detail = "excluded", .duration_ms = 0 },
    };
    const summary = eh.reports.SuiteSummary{
        .total = 4,
        .passed = 1,
        .failed = 1,
        .skipped = 1,
        .flakes = 1,
        .wall_ms = 107,
        .worker_respawns = 1,
        .cases = &cases,
    };

    const sarif = try eh.reports.formatSarifJson(alloc, summary);
    defer alloc.free(sarif);

    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, sarif, .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    try std.testing.expectEqualStrings("2.1.0", root.get("version").?.string);
    const runs = root.get("runs").?.array.items;
    try std.testing.expectEqual(@as(usize, 1), runs.len);
    const results = runs[0].object.get("results").?.array.items;
    // Only FAIL and FLAKE appear in SARIF results (PASS and SKIP omitted).
    try std.testing.expectEqual(@as(usize, 2), results.len);
    try std.testing.expectEqualStrings("EIL001", results[0].object.get("ruleId").?.string);
    try std.testing.expectEqualStrings("error", results[0].object.get("level").?.string);
    try std.testing.expectEqualStrings("EIL005", results[1].object.get("ruleId").?.string);
    try std.testing.expectEqualStrings("warning", results[1].object.get("level").?.string);
}

test "reports formatFlakeSummaryJson and Markdown highlight unstable quarantine candidates" {
    const alloc = std.testing.allocator;
    const cases = [_]eh.reports.SuiteCaseResult{
        .{ .id = "a/pass_case", .app = "pass_case", .board = "ek-ra8d2", .verdict = .pass, .duration_ms = 10 },
        .{ .id = "a/flake_case", .app = "flake_case", .board = "ra8p1", .verdict = .flake, .failure_class = "flake", .detail = "pass2 ok", .duration_ms = 25 },
        .{ .id = "a/crash_case", .app = "crash_case", .board = "ek-ra8d2", .verdict = .crash, .failure_class = "worker_crash", .detail = "SIGSEGV", .duration_ms = 30 },
        .{ .id = "a/timeout_case", .app = "timeout_case", .board = "fpb-ra8e1", .verdict = .timeout, .failure_class = "worker_timeout", .detail = "hang", .duration_ms = 1500 },
    };
    const summary = eh.reports.SuiteSummary{
        .total = 4,
        .passed = 1,
        .flakes = 1,
        .crashes = 1,
        .timeouts = 1,
        .wall_ms = 1565,
        .worker_respawns = 2,
        .cases = &cases,
    };

    const fjson = try eh.reports.formatFlakeSummaryJson(alloc, summary);
    defer alloc.free(fjson);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, fjson, .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    try std.testing.expectEqual(@as(i64, 4), root.get("total_cases").?.integer);
    try std.testing.expectEqual(@as(i64, 1), root.get("flake_count").?.integer);
    try std.testing.expectEqual(@as(i64, 1), root.get("crash_count").?.integer);
    try std.testing.expectEqual(@as(i64, 1), root.get("timeout_count").?.integer);
    try std.testing.expectEqual(@as(i64, 3), root.get("unstable_count").?.integer);
    try std.testing.expectEqual(@as(usize, 3), root.get("quarantine_candidates").?.array.items.len);

    const md = try eh.reports.formatMarkdownSummary(alloc, summary);
    defer alloc.free(md);
    try std.testing.expect(std.mem.indexOf(u8, md, "### Flakes & Instability Summary") != null);
    try std.testing.expect(std.mem.indexOf(u8, md, "flake_case") != null);
}

test "bench measures execution MIPS, CoW restore latency, and N-worker pool RSS" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    const elf_bytes = try buildMinimalCortexMElf(arena, &.{ 0xBF00, 0xE7FE });
    const elf_path = try std.fs.path.join(arena, &.{ base, "bench.elf" });
    try eh.reports.writeFileCreatingParents(io, elf_path, elf_bytes);

    const res = try eh.bench.run(alloc, arena, io, .{
        .elf_path = elf_path,
        .device = "ek-ra8d2",
        .instructions = 2000,
        .cow_iters = 5,
        .workers = 2,
        .worker_exe = build_paths.ra8_eil_bin,
    });
    try std.testing.expect(res.retired_instructions >= 2000);
    try std.testing.expect(res.mips > 0.0);
    try std.testing.expectEqual(@as(u32, 5), res.cow_iters);
    try std.testing.expect(res.cow_max_us >= res.cow_min_us);
    try std.testing.expectEqual(@as(usize, 2), res.pool_cases);
    try std.testing.expect(res.pool_retired >= 4000);

    const jtxt = try eh.bench.formatBenchJson(arena, res);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, jtxt, .{});
    defer parsed.deinit();
    try std.testing.expectEqual(@as(i64, 1), parsed.value.object.get("schema_version").?.integer);
    try std.testing.expect(parsed.value.object.get("cow_restore").?.object.get("p95_us") != null);
}

fn buildMinimalCortexMElfAt(
    alloc: std.mem.Allocator,
    base_addr: u32,
    sp_addr: u32,
    code: []const u16,
) ![]u8 {
    const ehdr_size: usize = 52;
    const phdr_size: usize = 32;
    const seg_off: usize = 0x100;
    const code_off: usize = 0x20;
    const seg_len: usize = code_off + code.len * 2;
    const total_len: usize = seg_off + seg_len;
    const buf = try alloc.alloc(u8, total_len);
    @memset(buf, 0);

    @memcpy(buf[0..4], "\x7fELF");
    buf[4] = 1;
    buf[5] = 1;
    buf[6] = 1;
    std.mem.writeInt(u16, buf[16..18], 2, .little);
    std.mem.writeInt(u16, buf[18..20], 40, .little);
    std.mem.writeInt(u32, buf[20..24], 1, .little);
    std.mem.writeInt(u32, buf[24..28], base_addr + @as(u32, code_off) + 1, .little);
    std.mem.writeInt(u32, buf[28..32], ehdr_size, .little);
    std.mem.writeInt(u16, buf[40..42], ehdr_size, .little);
    std.mem.writeInt(u16, buf[42..44], phdr_size, .little);
    std.mem.writeInt(u16, buf[44..46], 1, .little);

    const p = buf[ehdr_size .. ehdr_size + phdr_size];
    std.mem.writeInt(u32, p[0..4], 1, .little);
    std.mem.writeInt(u32, p[4..8], seg_off, .little);
    std.mem.writeInt(u32, p[8..12], base_addr, .little);
    std.mem.writeInt(u32, p[12..16], base_addr, .little);
    std.mem.writeInt(u32, p[16..20], @intCast(seg_len), .little);
    std.mem.writeInt(u32, p[20..24], @intCast(seg_len), .little);
    std.mem.writeInt(u32, p[24..28], 5, .little);
    std.mem.writeInt(u32, p[28..32], 4, .little);

    const seg = buf[seg_off..];
    std.mem.writeInt(u32, seg[0..4], sp_addr, .little);
    std.mem.writeInt(u32, seg[4..8], base_addr + @as(u32, code_off) + 1, .little);
    for (code, 0..) |insn, i| {
        std.mem.writeInt(u16, seg[code_off + i * 2 ..][0..2], insn, .little);
    }
    return buf;
}

test "in-process runner attaches and executes dual-core ra8p1 CPU0 + CPU1 ELFs cleanly" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });

    const cpu0_elf = try buildMinimalCortexMElfAt(arena, 0x0200_0000, 0x2201_0000, &.{ 0xBF00, 0xE7FE });
    const cpu1_elf = try buildMinimalCortexMElfAt(arena, 0x020C_0000, 0x2219_FC00, &.{ 0xBF00, 0xE7FE });
    const cpu0_path = try std.fs.path.join(arena, &.{ base, "cpu0.elf" });
    const cpu1_path = try std.fs.path.join(arena, &.{ base, "cpu1.elf" });
    try eh.reports.writeFileCreatingParents(io, cpu0_path, cpu0_elf);
    try eh.reports.writeFileCreatingParents(io, cpu1_path, cpu1_elf);

    var bundles_written: u32 = 0;
    const resp = try eh.runner.executeCase(arena, io, .{
        .id = "ra8p1/dualcore_smoke",
        .app = "dualcore_smoke",
        .board = "ra8p1",
        .device = "ra8p1",
        .elf_path = cpu0_path,
        .cpu1_elf_path = cpu1_path,
        .mode = "alive",
        .budgets = .{ .max_virtual_ms = 5, .max_instructions = 500 },
    }, 0, .{ .bundles_written = &bundles_written });

    try std.testing.expectEqual(eh.ipc.Verdict.pass, resp.verdict);
    try std.testing.expect(resp.retired_instructions >= 500);
}

test "executeCase fails closed on unsupported mode and skips c6_camera_livestream" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var bundles_written: u32 = 0;
    const bad = try eh.runner.executeCase(arena, io, .{
        .id = "ek-ra8d2/unknown_mode_case",
        .app = "unknown_mode_case",
        .elf_path = "nonexistent.elf",
        .mode = "unsupported_future_mode",
    }, 0, .{ .bundles_written = &bundles_written });
    try std.testing.expectEqual(eh.ipc.Verdict.fail, bad.verdict);
    try std.testing.expectEqualStrings("unsupported_mode", bad.failure_class);

    const cam = try eh.runner.executeCase(arena, io, .{
        .id = "ek-ra8d2/c6_camera_livestream",
        .app = "c6_camera_livestream",
        .elf_path = "nonexistent.elf",
        .mode = "c6_camera_livestream",
    }, 1, .{ .bundles_written = &bundles_written });
    try std.testing.expectEqual(eh.ipc.Verdict.skip, cam.verdict);
}

test "ra8_eil CLI fails closed with exit code 2 when manifest matches 0 cases" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    const manifest_path = try std.fs.path.join(arena, &.{ base, "empty_manifest.json" });
    try eh.reports.writeFileCreatingParents(io, manifest_path, "{\"schema_version\":1,\"cases\":[]}\n");

    const res = try std.process.run(alloc, io, .{
        .argv = &.{
            build_paths.ra8_eil_bin,
            "run",
            "--manifest",
            manifest_path,
            "--repo-root",
            base,
            "-j",
            "1",
        },
    });
    defer alloc.free(res.stdout);
    defer alloc.free(res.stderr);

    switch (res.term) {
        .exited => |code| try std.testing.expectEqual(@as(u8, 2), code),
        else => return error.UnexpectedTerm,
    }
    try std.testing.expect(std.mem.indexOf(u8, res.stderr, "matched 0 cases (fail-closed)") != null);
}

test "in-process runner wires TrustZone security and separate NS ELF cleanly" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });

    const s_elf = try buildMinimalCortexMElfAt(arena, 0x0200_0000, 0x2201_0000, &.{ 0xBF00, 0xE7FE });
    const ns_elf = try buildMinimalCortexMElfAt(arena, 0x3210_0000, 0x3211_0000, &.{ 0xBF00, 0xE7FE });
    const s_path = try std.fs.path.join(arena, &.{ base, "tz_s.elf" });
    const ns_path = try std.fs.path.join(arena, &.{ base, "tz_ns.elf" });
    try eh.reports.writeFileCreatingParents(io, s_path, s_elf);
    try eh.reports.writeFileCreatingParents(io, ns_path, ns_elf);

    var bundles_written: u32 = 0;
    const resp = try eh.runner.executeCase(arena, io, .{
        .id = "ek-ra8d2/tz_sep_smoke",
        .app = "tz_sep_smoke",
        .board = "ek-ra8d2",
        .device = "ek-ra8d2",
        .elf_path = s_path,
        .ns_elf_path = ns_path,
        .attribution = true,
        .mode = "alive",
        .budgets = .{ .max_virtual_ms = 5, .max_instructions = 500 },
    }, 0, .{ .bundles_written = &bundles_written });

    try std.testing.expectEqual(eh.ipc.Verdict.pass, resp.verdict);
    try std.testing.expect(resp.retired_instructions >= 500);
}

test "parseManifestJson filters eil.enabled=false in board runs but allows explicit --only" {
    const alloc = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const json =
        \\{
        \\  "schema_version": 1,
        \\  "cases": [
        \\    {
        \\      "id": "examples/ek_ra8d2/blink",
        \\      "app": "blink",
        \\      "board": "ek-ra8d2",
        \\      "elf_rel": "zig-out/arm/blink.elf",
        \\      "excluded": null,
        \\      "shared": { "lanes": ["ek-ra8d2"], "mode": "alive" },
        \\      "eil": { "enabled": true, "device": "ek-ra8d2", "budgets": { "max_virtual_ms": 5000, "max_instructions": 1000 } }
        \\    },
        \\    {
        \\      "id": "examples/ek_ra8d2/c6_wifi_join",
        \\      "app": "c6_wifi_join",
        \\      "board": "ek-ra8d2",
        \\      "elf_rel": "zig-out/arm/c6_wifi_join.elf",
        \\      "excluded": null,
        \\      "shared": { "lanes": ["ek-ra8d2"], "mode": "uart_scrape", "expect": "PASS" },
        \\      "eil": { "enabled": false, "skip_reason": "HIL-only", "device": "ek-ra8d2", "budgets": { "max_virtual_ms": 5000, "max_instructions": 1000 } }
        \\    }
        \\  ]
        \\}
    ;

    const board_cases = try eh.manifest_loader.parseManifestJson(arena, json, "/repo", "ek-ra8d2", null);
    try std.testing.expectEqual(@as(usize, 1), board_cases.len);
    try std.testing.expectEqualStrings("blink", board_cases[0].app);

    const only_cases = try eh.manifest_loader.parseManifestJson(arena, json, "/repo", "ek-ra8d2", "c6_wifi_join");
    try std.testing.expectEqual(@as(usize, 1), only_cases.len);
    try std.testing.expectEqualStrings("c6_wifi_join", only_cases[0].app);
    try std.testing.expect(!only_cases[0].eil_enabled);

    const csv_cases = try eh.manifest_loader.parseManifestJson(arena, json, "/repo", "ek-ra8d2", "blink,c6_wifi_join");
    try std.testing.expectEqual(@as(usize, 2), csv_cases.len);
}

test "in-process runner wires Click I2C slaves and supports virtual-time-only budget (max_instructions=0)" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    const elf = try buildMinimalCortexMElfAt(arena, 0x0200_0000, 0x2201_0000, &.{ 0xBF00, 0xE7FE });
    const elf_path = try std.fs.path.join(arena, &.{ base, "click_smoke.elf" });
    try eh.reports.writeFileCreatingParents(io, elf_path, elf);

    var bundles_written: u32 = 0;
    const resp = try eh.runner.executeCase(arena, io, .{
        .id = "ek-ra8d2/click_smoke",
        .app = "click_smoke",
        .board = "ek-ra8d2",
        .device = "ek-ra8d2",
        .elf_path = elf_path,
        .mode = "alive",
        .fixtures = .{ .click_board = true },
        .budgets = .{ .max_virtual_ms = 1, .max_instructions = 0 },
    }, 0, .{ .bundles_written = &bundles_written });

    try std.testing.expectEqual(eh.ipc.Verdict.pass, resp.verdict);
    try std.testing.expect(resp.virtual_ns >= 1_000_000);
}
