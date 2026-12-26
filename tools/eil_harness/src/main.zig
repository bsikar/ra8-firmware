//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_eil` single-binary Supervisor + `--worker` entrypoint (RFC 0002 Rev 2 §3).

const std = @import("std");
const eh = @import("eil_harness");

fn printUsage(w: *std.Io.Writer) !void {
    try w.writeAll(
        \\usage:
        \\  ra8_eil run [options]        Run EIL suite via OS-isolated persistent worker pool
        \\  ra8_eil bench [options]      Measure MIPS, CoW restore latency, and worker RSS
        \\  ra8_eil --worker [options]   Internal worker mode (framed fw_rpc pipe IPC on stdin/stdout)
        \\
        \\options (run):
        \\  --manifest <path>            Path to zig-out/verify/manifest.json
        \\  --repo-root <dir>            Firmware repository root (default: cwd)
        \\  --elf <path>                 Run a single ad-hoc ELF without a manifest
        \\  --device <dev>               Device for --elf (ek-ra8d2|fpb-ra8e1|fpb-ra4t1|ra8p1)
        \\  --expect <str>               Expected UART banner for --elf
        \\  --board <board>              Filter manifest cases by board
        \\  --only <app>                 Filter manifest cases by app name or case ID
        \\  -j <N>                       Worker process count (default: CPU count)
        \\  --artifacts <dir>            Output directory for reports & Pass-2 .ra8bundle capsules
        \\  --timings <path>             Optional .eil-timings.json for LPT scheduling & update
        \\  --sd-fixtures <dir>          Directory of pre-baked read-only SD fixture images
        \\  --mem-limit-mb <MiB>         Per-worker OS memory limit (default: 1024 MiB)
        \\  --timeout-ms <ms>            Per-case watchdog timeout (default: 90000 ms)
        \\  --sarif <path>               Explicit SARIF 2.1.0 output path
        \\  --flake-summary <path>       Explicit flake-summary JSON output path
        \\
    );
    try w.flush();
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const gpa = init.gpa;
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);

    var stdout_buf: [8192]u8 = undefined;
    var stderr_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);

    if (argv.len < 2 or std.mem.eql(u8, argv[1], "-h") or std.mem.eql(u8, argv[1], "--help")) {
        try printUsage(&stdout.interface);
        return 0;
    }

    if (std.mem.eql(u8, argv[1], "--worker")) {
        var mem_bytes: u64 = eh.os_limits.default_worker_mem_limit_bytes;
        var i: usize = 2;
        while (i < argv.len) : (i += 1) {
            if (std.mem.eql(u8, argv[i], "--mem-limit-bytes") and i + 1 < argv.len) {
                i += 1;
                mem_bytes = std.fmt.parseInt(u64, argv[i], 10) catch mem_bytes;
            }
        }
        return eh.supervisor.runWorkerLoop(gpa, io, mem_bytes);
    }

    if (std.mem.eql(u8, argv[1], "bench")) {
        var b_elf: ?[]const u8 = null;
        var b_dev: []const u8 = "ek-ra8d2";
        var b_insns: u64 = 200_000;
        var b_cow: u32 = 50;
        var b_workers: usize = 2;
        var b_json: ?[]const u8 = null;
        var bi: usize = 2;
        while (bi < argv.len) : (bi += 1) {
            if (std.mem.eql(u8, argv[bi], "--elf") and bi + 1 < argv.len) {
                bi += 1;
                b_elf = argv[bi];
            } else if (std.mem.eql(u8, argv[bi], "--device") and bi + 1 < argv.len) {
                bi += 1;
                b_dev = argv[bi];
            } else if (std.mem.eql(u8, argv[bi], "--instructions") and bi + 1 < argv.len) {
                bi += 1;
                b_insns = try std.fmt.parseInt(u64, argv[bi], 10);
            } else if (std.mem.eql(u8, argv[bi], "--cow-iters") and bi + 1 < argv.len) {
                bi += 1;
                b_cow = try std.fmt.parseInt(u32, argv[bi], 10);
            } else if ((std.mem.eql(u8, argv[bi], "--workers") or std.mem.eql(u8, argv[bi], "-j")) and bi + 1 < argv.len) {
                bi += 1;
                b_workers = try std.fmt.parseInt(usize, argv[bi], 10);
            } else if (std.mem.eql(u8, argv[bi], "--json") and bi + 1 < argv.len) {
                bi += 1;
                b_json = argv[bi];
            } else {
                try stderr.interface.print("ra8_eil bench: unknown argument '{s}'\n", .{argv[bi]});
                try stderr.interface.flush();
                return 2;
            }
        }
        const ep = b_elf orelse {
            try stderr.interface.writeAll("ra8_eil bench: --elf <path> is required\n");
            try stderr.interface.flush();
            return 2;
        };
        const res = try eh.bench.run(gpa, arena, io, .{
            .elf_path = ep,
            .device = b_dev,
            .instructions = b_insns,
            .cow_iters = b_cow,
            .workers = b_workers,
            .worker_exe = argv[0],
        });
        const tbl = try eh.bench.formatBenchTable(arena, res);
        try stdout.interface.writeAll(tbl);
        try stdout.interface.flush();
        if (b_json) |jp| {
            const jdata = try eh.bench.formatBenchJson(arena, res);
            try eh.reports.writeFileCreatingParents(io, jp, jdata);
        }
        return 0;
    }

    var arg_start: usize = 1;
    if (std.mem.eql(u8, argv[1], "run")) arg_start = 2;

    var manifest_path: ?[]const u8 = null;
    var repo_root: []const u8 = ".";
    var adhoc_elf: ?[]const u8 = null;
    var adhoc_device: []const u8 = "ek-ra8d2";
    var adhoc_expect: ?[]const u8 = null;
    var board_filter: ?[]const u8 = null;
    var only_filter: ?[]const u8 = null;
    var workers: usize = 0;
    var artifacts_dir: ?[]const u8 = null;
    var timings_path: ?[]const u8 = null;
    var sd_fixtures_dir: ?[]const u8 = null;
    var mem_limit_mb: u64 = 1024;
    var timeout_ms: u64 = 90_000;
    var sarif_path: ?[]const u8 = null;
    var flake_summary_path: ?[]const u8 = null;

    var i: usize = arg_start;
    while (i < argv.len) : (i += 1) {
        if (std.mem.eql(u8, argv[i], "--manifest") and i + 1 < argv.len) {
            i += 1;
            manifest_path = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--repo-root") and i + 1 < argv.len) {
            i += 1;
            repo_root = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--elf") and i + 1 < argv.len) {
            i += 1;
            adhoc_elf = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--device") and i + 1 < argv.len) {
            i += 1;
            adhoc_device = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--expect") and i + 1 < argv.len) {
            i += 1;
            adhoc_expect = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--board") and i + 1 < argv.len) {
            i += 1;
            board_filter = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--only") and i + 1 < argv.len) {
            i += 1;
            only_filter = argv[i];
        } else if (std.mem.eql(u8, argv[i], "-j") and i + 1 < argv.len) {
            i += 1;
            workers = try std.fmt.parseInt(usize, argv[i], 10);
        } else if (std.mem.eql(u8, argv[i], "--artifacts") and i + 1 < argv.len) {
            i += 1;
            artifacts_dir = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--timings") and i + 1 < argv.len) {
            i += 1;
            timings_path = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--sd-fixtures") and i + 1 < argv.len) {
            i += 1;
            sd_fixtures_dir = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--mem-limit-mb") and i + 1 < argv.len) {
            i += 1;
            mem_limit_mb = try std.fmt.parseInt(u64, argv[i], 10);
        } else if (std.mem.eql(u8, argv[i], "--timeout-ms") and i + 1 < argv.len) {
            i += 1;
            timeout_ms = try std.fmt.parseInt(u64, argv[i], 10);
        } else if (std.mem.eql(u8, argv[i], "--sarif") and i + 1 < argv.len) {
            i += 1;
            sarif_path = argv[i];
        } else if (std.mem.eql(u8, argv[i], "--flake-summary") and i + 1 < argv.len) {
            i += 1;
            flake_summary_path = argv[i];
        } else {
            try stderr.interface.print("ra8_eil: unknown argument '{s}'\n", .{argv[i]});
            try stderr.interface.flush();
            return 2;
        }
    }

    var cases: []eh.manifest_loader.CaseSpec = &.{};
    if (adhoc_elf) |ep| {
        const one = try arena.alloc(eh.manifest_loader.CaseSpec, 1);
        one[0] = .{
            .id = ep,
            .app = std.fs.path.stem(ep),
            .board = adhoc_device,
            .device = adhoc_device,
            .elf_path = ep,
            .mode = if (adhoc_expect != null) "uart_scrape" else "alive",
            .expect = adhoc_expect,
        };
        cases = one;
    } else {
        const mpath = manifest_path orelse try std.fs.path.join(arena, &.{ repo_root, "zig-out/verify/manifest.json" });
        const mbytes = std.Io.Dir.cwd().readFileAlloc(io, mpath, arena, .limited(32 * 1024 * 1024)) catch |err| {
            try stderr.interface.print("ra8_eil: failed reading manifest '{s}': {s}\n", .{ mpath, @errorName(err) });
            try stderr.interface.flush();
            return 2;
        };
        cases = try eh.manifest_loader.parseManifestJson(arena, mbytes, repo_root, board_filter, only_filter);
        if (cases.len == 0) {
            try stderr.interface.print("ra8_eil: error: manifest '{s}' matched 0 cases (fail-closed)\n", .{mpath});
            try stderr.interface.flush();
            return 2;
        }
    }

    const timings_bytes: ?[]const u8 = if (timings_path) |tp|
        std.Io.Dir.cwd().readFileAlloc(io, tp, arena, .limited(4 * 1024 * 1024)) catch null
    else
        null;
    eh.manifest_loader.applyLptOrder(arena, cases, timings_bytes);

    const summary = try eh.supervisor.runPool(gpa, arena, io, cases, .{
        .worker_exe = argv[0],
        .workers = workers,
        .mem_limit_bytes = mem_limit_mb * 1024 * 1024,
        .case_timeout_ms = timeout_ms,
        .artifacts_dir = artifacts_dir,
        .sd_fixture_dir = sd_fixtures_dir,
    });

    // Write suite reports (eil-report.json, eil-junit.xml, .eil-timings.json, step summary).
    if (artifacts_dir) |adir| {
        const rjson = try eh.reports.formatReportJson(arena, summary);
        try eh.reports.writeFileCreatingParents(io, try std.fs.path.join(arena, &.{ adir, "eil-report.json" }), rjson);

        const junit = try eh.reports.formatJunitXml(arena, summary);
        try eh.reports.writeFileCreatingParents(io, try std.fs.path.join(arena, &.{ adir, "eil-junit.xml" }), junit);

        const md = try eh.reports.formatMarkdownSummary(arena, summary);
        try eh.reports.writeFileCreatingParents(io, try std.fs.path.join(arena, &.{ adir, "step-summary.md" }), md);

        const sarif = try eh.reports.formatSarifJson(arena, summary);
        try eh.reports.writeFileCreatingParents(io, try std.fs.path.join(arena, &.{ adir, "eil-results.sarif" }), sarif);

        const flakes = try eh.reports.formatFlakeSummaryJson(arena, summary);
        try eh.reports.writeFileCreatingParents(io, try std.fs.path.join(arena, &.{ adir, "eil-flakes.json" }), flakes);
    }
    if (sarif_path) |sp| {
        const sarif = try eh.reports.formatSarifJson(arena, summary);
        try eh.reports.writeFileCreatingParents(io, sp, sarif);
    }
    if (flake_summary_path) |fp| {
        const flakes = try eh.reports.formatFlakeSummaryJson(arena, summary);
        try eh.reports.writeFileCreatingParents(io, fp, flakes);
    }
    if (timings_path) |tp| {
        const tjson = try eh.reports.formatTimingsJson(arena, summary);
        try eh.reports.writeFileCreatingParents(io, tp, tjson);
    }
    if (init.environ_map.get("GITHUB_STEP_SUMMARY")) |gpath| {
        if (gpath.len > 0) {
            const md = try eh.reports.formatMarkdownSummary(arena, summary);
            eh.reports.writeFileCreatingParents(io, gpath, md) catch {};
        }
    }

    for (summary.cases) |r| {
        if (r.verdict != .pass and r.verdict != .skip) {
            try stderr.interface.print(
                "ra8_eil: {s} {s} [{s}] ({d}ms, insns={d}, vns={d}): {s}\n",
                .{
                    @tagName(r.verdict),
                    r.id,
                    r.failure_class,
                    r.duration_ms,
                    r.retired_instructions,
                    r.virtual_ns,
                    r.detail,
                },
            );
        }
    }
    try stderr.interface.flush();
    try stdout.interface.print("ra8_eil: {s} total={d} pass={d} fail={d} timeout={d} crash={d} flake={d} skip={d} wall={d}ms respawns={d}\n", .{
        if (summary.ok()) "PASS" else "FAIL",
        summary.total,
        summary.passed,
        summary.failed,
        summary.timeouts,
        summary.crashes,
        summary.flakes,
        summary.skipped,
        summary.wall_ms,
        summary.worker_respawns,
    });
    try stdout.interface.flush();
    return if (summary.ok()) 0 else 1;
}
