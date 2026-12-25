//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Suite report emitters for `ra8_eil` (RFC 0002 Rev 2 §4):
//! - `eil-report.json` (telemetry payload compatible with `ra8ci:telemetry-emit`)
//! - `eil-junit.xml` (standard JUnit XML)
//! - `.eil-timings.json` (LPT timing cache for future runs)
//! - Markdown table for `$GITHUB_STEP_SUMMARY`

const std = @import("std");
const ipc = @import("ipc.zig");

pub const SuiteCaseResult = struct {
    id: []const u8,
    app: []const u8,
    board: []const u8,
    verdict: ipc.Verdict,
    failure_class: []const u8 = "",
    detail: []const u8 = "",
    duration_ms: u64 = 0,
    virtual_ns: u64 = 0,
    retired_instructions: u64 = 0,
    fault_scenarios_run: u32 = 0,
    fault_scenarios_passed: u32 = 0,
    bundle_path: []const u8 = "",
};

pub const SuiteSummary = struct {
    total: usize = 0,
    passed: usize = 0,
    failed: usize = 0,
    skipped: usize = 0,
    timeouts: usize = 0,
    crashes: usize = 0,
    flakes: usize = 0,
    wall_ms: u64 = 0,
    worker_respawns: u32 = 0,
    cases: []const SuiteCaseResult = &.{},

    pub fn ok(self: SuiteSummary) bool {
        return self.failed == 0 and self.timeouts == 0 and self.crashes == 0 and self.flakes == 0;
    }
};

pub fn writeJsonString(w: *std.Io.Writer, s: []const u8) !void {
    try w.writeByte('"');
    for (s) |c| {
        switch (c) {
            '"' => try w.writeAll("\\\""),
            '\\' => try w.writeAll("\\\\"),
            '\n' => try w.writeAll("\\n"),
            '\r' => try w.writeAll("\\r"),
            '\t' => try w.writeAll("\\t"),
            else => {
                if (c < 0x20) {
                    try w.print("\\u{x:0>4}", .{c});
                } else {
                    try w.writeByte(c);
                }
            },
        }
    }
    try w.writeByte('"');
}

fn writeXmlEscaped(w: *std.Io.Writer, s: []const u8) !void {
    for (s) |c| {
        switch (c) {
            '&' => try w.writeAll("&amp;"),
            '<' => try w.writeAll("&lt;"),
            '>' => try w.writeAll("&gt;"),
            '"' => try w.writeAll("&quot;"),
            '\'' => try w.writeAll("&apos;"),
            else => try w.writeByte(c),
        }
    }
}

pub fn formatReportJson(alloc: std.mem.Allocator, summary: SuiteSummary) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;

    try w.print(
        "{{\n  \"schema_version\": 1,\n  \"engine\": \"ra8_eil\",\n  \"ok\": {},\n  \"wall_ms\": {d},\n  \"worker_respawns\": {d},\n  \"counts\": {{\"total\":{d},\"passed\":{d},\"failed\":{d},\"skipped\":{d},\"timeouts\":{d},\"crashes\":{d},\"flakes\":{d}}},\n  \"cases\": [",
        .{
            summary.ok(),
            summary.wall_ms,
            summary.worker_respawns,
            summary.total,
            summary.passed,
            summary.failed,
            summary.skipped,
            summary.timeouts,
            summary.crashes,
            summary.flakes,
        },
    );
    for (summary.cases, 0..) |c, i| {
        if (i > 0) try w.writeByte(',');
        try w.writeAll("\n    {\"id\":");
        try writeJsonString(w, c.id);
        try w.writeAll(",\"app\":");
        try writeJsonString(w, c.app);
        try w.writeAll(",\"board\":");
        try writeJsonString(w, c.board);
        try w.print(",\"verdict\":\"{s}\",\"failure_class\":", .{c.verdict.name()});
        try writeJsonString(w, c.failure_class);
        try w.writeAll(",\"detail\":");
        try writeJsonString(w, c.detail);
        try w.print(",\"duration_ms\":{d},\"virtual_ns\":{d},\"retired_instructions\":{d},\"fault_scenarios_run\":{d},\"fault_scenarios_passed\":{d},\"bundle_path\":", .{
            c.duration_ms,
            c.virtual_ns,
            c.retired_instructions,
            c.fault_scenarios_run,
            c.fault_scenarios_passed,
        });
        try writeJsonString(w, c.bundle_path);
        try w.writeByte('}');
    }
    try w.writeAll("\n  ]\n}\n");
    return aw.toOwnedSlice();
}

pub fn formatTimingsJson(alloc: std.mem.Allocator, summary: SuiteSummary) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;
    try w.writeAll("{\n");
    for (summary.cases, 0..) |c, i| {
        if (i > 0) try w.writeAll(",\n");
        try w.writeAll("  ");
        try writeJsonString(w, c.app);
        try w.print(": {d}", .{@max(@as(u64, 1), c.duration_ms)});
    }
    try w.writeAll("\n}\n");
    return aw.toOwnedSlice();
}

pub fn formatJunitXml(alloc: std.mem.Allocator, summary: SuiteSummary) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;

    const total_fail = summary.failed + summary.timeouts + summary.crashes + summary.flakes;
    const secs = @as(f64, @floatFromInt(summary.wall_ms)) / 1000.0;
    try w.writeAll("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
    try w.print("<testsuite name=\"ra8_eil\" tests=\"{d}\" failures=\"{d}\" skipped=\"{d}\" time=\"{d:.3}\">\n", .{
        summary.total,
        total_fail,
        summary.skipped,
        secs,
    });
    for (summary.cases) |c| {
        const csec = @as(f64, @floatFromInt(c.duration_ms)) / 1000.0;
        try w.writeAll("  <testcase classname=\"");
        try writeXmlEscaped(w, c.board);
        try w.writeAll("\" name=\"");
        try writeXmlEscaped(w, c.app);
        try w.print("\" time=\"{d:.3}\">", .{csec});
        switch (c.verdict) {
            .pass => {},
            .skip => {
                try w.writeAll("<skipped message=\"");
                try writeXmlEscaped(w, c.detail);
                try w.writeAll("\"/>");
            },
            .fail, .timeout, .crash, .flake => {
                try w.print("<failure type=\"{s}\" message=\"", .{c.verdict.name()});
                try writeXmlEscaped(w, c.detail);
                try w.writeAll("\"/>");
            },
        }
        try w.writeAll("</testcase>\n");
    }
    try w.writeAll("</testsuite>\n");
    return aw.toOwnedSlice();
}

pub fn formatMarkdownSummary(alloc: std.mem.Allocator, summary: SuiteSummary) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;

    try w.print(
        "## `ra8_eil` Summary\n\n- **Status:** {s}\n- **Cases:** {d} total | {d} PASS | {d} FAIL | {d} TIMEOUT | {d} CRASH | {d} FLAKE | {d} SKIP\n- **Wall time:** {d} ms (worker respawns: {d})\n\n",
        .{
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
        },
    );
    try w.writeAll("| App | Board | Verdict | Wall (ms) | Instructions | Detail |\n| --- | --- | --- | ---: | ---: | --- |\n");
    for (summary.cases) |c| {
        try w.print("| `{s}` | `{s}` | **{s}** | {d} | {d} | {s} |\n", .{
            c.app,
            c.board,
            c.verdict.name(),
            c.duration_ms,
            c.retired_instructions,
            c.detail,
        });
    }
    const unstable = summary.flakes + summary.crashes + summary.timeouts;
    if (unstable > 0) {
        try w.writeAll("\n### Flakes & Instability Summary\n\n");
        try w.print(
            "- **Unstable cases:** {d} ({d} FLAKE, {d} CRASH, {d} TIMEOUT)\n\n",
            .{ unstable, summary.flakes, summary.crashes, summary.timeouts },
        );
        try w.writeAll("| App | Board | Verdict | Failure Class | Detail |\n| --- | --- | --- | --- | --- |\n");
        for (summary.cases) |c| {
            switch (c.verdict) {
                .flake, .crash, .timeout => {
                    try w.print("| `{s}` | `{s}` | **{s}** | `{s}` | {s} |\n", .{
                        c.app,
                        c.board,
                        c.verdict.name(),
                        c.failure_class,
                        c.detail,
                    });
                },
                else => {},
            }
        }
    }
    return aw.toOwnedSlice();
}

const SarifRule = struct {
    id: []const u8,
    name: []const u8,
    short_desc: []const u8,
    level: []const u8,
};

fn sarifRuleForCase(c: SuiteCaseResult) SarifRule {
    if (c.verdict == .flake) {
        return .{
            .id = "EIL005",
            .name = "FlakeDetected",
            .short_desc = "Case failed Pass 1 but passed deterministic Pass 2 replay",
            .level = "warning",
        };
    }
    if (c.verdict == .timeout) {
        return .{
            .id = "EIL004",
            .name = "WorkerTimeout",
            .short_desc = "Worker process exceeded wall-clock or heartbeat watchdog timeout",
            .level = "error",
        };
    }
    if (c.verdict == .crash) {
        return .{
            .id = "EIL003",
            .name = "WorkerCrash",
            .short_desc = "Worker process terminated via panic, signal, or OS memory cap",
            .level = "error",
        };
    }
    if (std.mem.eql(u8, c.failure_class, "cpu_fault")) {
        return .{
            .id = "EIL001",
            .name = "CpuArchitecturalFault",
            .short_desc = "Firmware triggered an unexpected Cortex-M architectural fault",
            .level = "error",
        };
    }
    if (std.mem.eql(u8, c.failure_class, "hardware_truth")) {
        return .{
            .id = "EIL002",
            .name = "HardwareTruthViolation",
            .short_desc = "Hardware truth counter or budget exceeded declared verify.zon limits",
            .level = "error",
        };
    }
    return .{
        .id = "EIL006",
        .name = "VerificationAssertionFailed",
        .short_desc = "Firmware verification assertion or display/fault expectation failed",
        .level = "error",
    };
}

/// Emit GitHub Code Scanning compatible SARIF 2.1.0 JSON for all failing,
/// crashing, timing-out, or flaky cases.
pub fn formatSarifJson(alloc: std.mem.Allocator, summary: SuiteSummary) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;

    try w.writeAll(
        \\{
        \\  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
        \\  "version": "2.1.0",
        \\  "runs": [
        \\    {
        \\      "tool": {
        \\        "driver": {
        \\          "name": "ra8_eil",
        \\          "version": "0.1.0",
        \\          "informationUri": "https://github.com/bsikar/ra8-firmware",
        \\          "rules": [
        \\            {"id":"EIL001","name":"CpuArchitecturalFault","shortDescription":{"text":"Firmware triggered an unexpected Cortex-M architectural fault"}},
        \\            {"id":"EIL002","name":"HardwareTruthViolation","shortDescription":{"text":"Hardware truth counter or budget exceeded declared verify.zon limits"}},
        \\            {"id":"EIL003","name":"WorkerCrash","shortDescription":{"text":"Worker process terminated via panic, signal, or OS memory cap"}},
        \\            {"id":"EIL004","name":"WorkerTimeout","shortDescription":{"text":"Worker process exceeded wall-clock or heartbeat watchdog timeout"}},
        \\            {"id":"EIL005","name":"FlakeDetected","shortDescription":{"text":"Case failed Pass 1 but passed deterministic Pass 2 replay"}},
        \\            {"id":"EIL006","name":"VerificationAssertionFailed","shortDescription":{"text":"Firmware verification assertion or expectation failed"}}
        \\          ]
        \\        }
        \\      },
        \\      "results": [
    );

    var emitted: usize = 0;
    for (summary.cases) |c| {
        if (c.verdict == .pass or c.verdict == .skip) continue;
        if (emitted > 0) try w.writeByte(',');
        emitted += 1;
        const rule = sarifRuleForCase(c);
        const uri = if (std.mem.endsWith(u8, c.id, ".zon") or std.mem.endsWith(u8, c.id, ".elf"))
            c.id
        else if (std.mem.indexOfScalar(u8, c.id, '/') == null)
            "verify.zon"
        else
            try std.fmt.allocPrint(alloc, "{s}/verify.zon", .{c.id});
        defer if (uri.ptr != c.id.ptr) alloc.free(uri);

        try w.writeAll("\n        {\"ruleId\":\"");
        try w.writeAll(rule.id);
        try w.writeAll("\",\"level\":\"");
        try w.writeAll(rule.level);
        try w.writeAll("\",\"message\":{\"text\":");
        const msg = try std.fmt.allocPrint(
            alloc,
            "[{s}] {s} ({s}): {s}",
            .{ c.verdict.name(), c.app, c.board, c.detail },
        );
        defer alloc.free(msg);
        try writeJsonString(w, msg);
        try w.writeAll("},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":");
        try writeJsonString(w, uri);
        try w.writeAll("}}}],\"properties\":{\"case_id\":");
        try writeJsonString(w, c.id);
        try w.writeAll(",\"app\":");
        try writeJsonString(w, c.app);
        try w.writeAll(",\"board\":");
        try writeJsonString(w, c.board);
        try w.print(",\"verdict\":\"{s}\",\"failure_class\":", .{c.verdict.name()});
        try writeJsonString(w, c.failure_class);
        try w.print(",\"duration_ms\":{d},\"retired_instructions\":{d},\"virtual_ns\":{d},\"bundle_path\":", .{
            c.duration_ms,
            c.retired_instructions,
            c.virtual_ns,
        });
        try writeJsonString(w, c.bundle_path);
        try w.writeAll("}}");
    }

    try w.writeAll("\n      ]\n    }\n  ]\n}\n");
    return aw.toOwnedSlice();
}

/// Emit a machine-readable flake & instability summary (`eil-flakes.json`)
/// identifying quarantine candidates (`FLAKE`, `CRASH`, `TIMEOUT`).
pub fn formatFlakeSummaryJson(alloc: std.mem.Allocator, summary: SuiteSummary) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;

    const unstable = summary.flakes + summary.crashes + summary.timeouts;
    const flake_rate_pct: f64 = if (summary.total > 0)
        (@as(f64, @floatFromInt(summary.flakes)) * 100.0) / @as(f64, @floatFromInt(summary.total))
    else
        0.0;

    try w.print(
        "{{\n  \"schema_version\": 1,\n  \"engine\": \"ra8_eil\",\n  \"total_cases\": {d},\n  \"flake_count\": {d},\n  \"crash_count\": {d},\n  \"timeout_count\": {d},\n  \"unstable_count\": {d},\n  \"flake_rate_pct\": {d:.2},\n  \"quarantine_candidates\": [",
        .{
            summary.total,
            summary.flakes,
            summary.crashes,
            summary.timeouts,
            unstable,
            flake_rate_pct,
        },
    );

    var emitted: usize = 0;
    for (summary.cases) |c| {
        switch (c.verdict) {
            .flake, .crash, .timeout => {},
            else => continue,
        }
        if (emitted > 0) try w.writeByte(',');
        emitted += 1;
        try w.writeAll("\n    {\"id\":");
        try writeJsonString(w, c.id);
        try w.writeAll(",\"app\":");
        try writeJsonString(w, c.app);
        try w.writeAll(",\"board\":");
        try writeJsonString(w, c.board);
        try w.print(",\"verdict\":\"{s}\",\"failure_class\":", .{c.verdict.name()});
        try writeJsonString(w, c.failure_class);
        try w.writeAll(",\"detail\":");
        try writeJsonString(w, c.detail);
        try w.print(",\"duration_ms\":{d},\"bundle_path\":", .{c.duration_ms});
        try writeJsonString(w, c.bundle_path);
        try w.writeByte('}');
    }
    try w.writeAll("\n  ]\n}\n");
    return aw.toOwnedSlice();
}

pub fn writeFileCreatingParents(io: std.Io, path: []const u8, data: []const u8) !void {
    if (std.fs.path.dirname(path)) |parent| {
        if (parent.len > 0) try std.Io.Dir.cwd().createDirPath(io, parent);
    }
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}
