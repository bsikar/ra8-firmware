//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Eviction benchmark front end: swept-capacity report, mode dispatch, main.

const std = @import("std");
const c = @import("c");

const k_cb_mid_cap: u32 = 256;
const s_cb_pct_scale_f: f64 = 100.0;

const s_cb_sizes = [_]u32{ 32, 64, 128, 256, 512, 1024, 2048 };

const k_cb_max_loaded: u32 = 8;
const k_cb_output_prefix = "--output=";
const k_cb_composition_workspace_bytes: usize = 131072;

var s_cb_composition_workspace: [k_cb_composition_workspace_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);

const CbSweepBacking = extern struct {
    before: u64 = 0,
    bytes: [1048576]u8 align(@alignOf(c.max_align_t)) = @splat(0),
    after: u64 = 0,
};

var s_cb_sweep_backing: CbSweepBacking = .{};

const k_cb_sweep_canary_before: u64 = 0x0CACEB00C0FFEE11;
const k_cb_sweep_canary_after: u64 = 0xA11CE55E0BADC0DE;

fn internalReportTraceHeader(tr: *const c.cb_trace_t, sink: *c.cb_sink_t) c_int {
    if (c.cb_sink_format(
        sink,
        "\n### %s  (%llu accesses, footprint %u pages)\n\n",
        tr.name,
        @as(c_ulonglong, tr.n),
        @as(c_uint, tr.footprint),
    ) != c.k_cb_io_ok or
        c.cb_sink_format(sink, "| policy |") != c.k_cb_io_ok)
    {
        return 1;
    }
    for (s_cb_sizes) |sz| {
        if (c.cb_sink_format(sink, " %u |", @as(c_uint, sz)) != c.k_cb_io_ok) {
            return 1;
        }
    }
    if (c.cb_sink_format(sink, "\n|--------|") != c.k_cb_io_ok) {
        return 1;
    }
    for (s_cb_sizes) |_| {
        if (c.cb_sink_format(sink, "------|") != c.k_cb_io_ok) {
            return 1;
        }
    }
    return if (c.cb_sink_format(sink, "\n") != c.k_cb_io_ok) 1 else 0;
}

fn internalReportTraceRow(
    policy: *const c.cache_policy_t,
    tr: *const c.cb_trace_t,
    workspace: *c.cb_workspace_t,
    sink: *c.cb_sink_t,
) c_int {
    if (c.cb_sink_format(sink, "| %-14s |", policy.name) != c.k_cb_io_ok) {
        return 1;
    }
    for (s_cb_sizes) |sz| {
        var r: c.cb_result_t = std.mem.zeroes(c.cb_result_t);
        if (c.cb_replay(policy, tr, sz, workspace, &r) != 0) {
            return 1;
        }
        const hit: f64 = if (r.accesses == 0)
            0.0
        else
            s_cb_pct_scale_f * @as(f64, @floatFromInt(r.hits)) / @as(f64, @floatFromInt(r.accesses));
        if (c.cb_sink_format(sink, " %5.1f |", hit) != c.k_cb_io_ok) {
            return 1;
        }
    }
    return if (c.cb_sink_format(sink, "\n") != c.k_cb_io_ok) 1 else 0;
}

fn internalReportTrace(
    tr: *const c.cb_trace_t,
    workspace: *c.cb_workspace_t,
    sink: *c.cb_sink_t,
) c_int {
    if (internalReportTraceHeader(tr, sink) != 0) {
        return 1;
    }
    var p: u32 = 0;
    while (p < c.g_cb_policy_count) : (p += 1) {
        if (internalReportTraceRow(c.g_cb_policies[p], tr, workspace, sink) != 0) {
            return 1;
        }
    }
    return 0;
}

fn internalReportSummary(
    traces: []const c.cb_trace_t,
    workspace: *c.cb_workspace_t,
    sink: *c.cb_sink_t,
) c_int {
    if (c.cb_sink_format(
        sink,
        "\n## Summary at %u frames (mean over all workloads)\n\n",
        @as(c_uint, k_cb_mid_cap),
    ) != c.k_cb_io_ok or
        c.cb_sink_format(sink, "| policy | mean hit %% | worst scan/evict | meta bytes/frame |\n") != c.k_cb_io_ok or
        c.cb_sink_format(sink, "|--------|-----------:|-----------------:|-----------------:|\n") != c.k_cb_io_ok)
    {
        return 1;
    }
    var p: u32 = 0;
    while (p < c.g_cb_policy_count) : (p += 1) {
        var sum_hit: f64 = 0.0;
        var worst: u32 = 0;
        for (traces) |*tr| {
            var r: c.cb_result_t = std.mem.zeroes(c.cb_result_t);
            if (c.cb_replay(c.g_cb_policies[p], tr, k_cb_mid_cap, workspace, &r) != 0) {
                return 1;
            }
            sum_hit += if (r.accesses == 0)
                0.0
            else
                s_cb_pct_scale_f * @as(f64, @floatFromInt(r.hits)) / @as(f64, @floatFromInt(r.accesses));
            if (r.worst_scan > worst) {
                worst = r.worst_scan;
            }
        }
        if (c.cb_sink_format(
            sink,
            "| %-14s | %10.2f | %16u | %16zu |\n",
            c.g_cb_policies[p].*.name,
            sum_hit / @as(f64, @floatFromInt(traces.len)),
            @as(c_uint, worst),
            c.g_cb_policies[p].*.meta_bytes,
        ) != c.k_cb_io_ok) {
            return 1;
        }
    }
    return 0;
}

fn internalLoadArgvTraces(
    args: []const [:0]const u8,
    loaded: []c.cb_trace_t,
    sources: []c.cb_host_source_t,
) u32 {
    var nloaded: u32 = 0;
    var a: usize = 1;
    while (a < args.len and nloaded < k_cb_max_loaded) : (a += 1) {
        const arg = args[a];
        const eq_idx = std.mem.indexOfScalar(u8, arg, '=') orelse continue;
        if (std.mem.startsWith(u8, arg, k_cb_output_prefix)) {
            continue;
        }
        const path_z: [*:0]const u8 = arg[eq_idx + 1 .. :0].ptr;
        var source: c.cb_source_t = std.mem.zeroes(c.cb_source_t);
        if (c.cb_host_source_open(path_z, &sources[nloaded], &source) == c.k_cb_io_ok and
            c.cb_trace_bind(&source, arg.ptr, eq_idx, &loaded[nloaded]) == c.k_cb_io_ok)
        {
            nloaded += 1;
        } else if (sources[nloaded].fd >= 0) {
            _ = c.cb_host_source_close(&sources[nloaded]);
        }
    }
    return nloaded;
}

fn internalOutputPath(args: []const [:0]const u8) [*c]const u8 {
    for (args[@min(args.len, 1)..]) |arg| {
        if (std.mem.startsWith(u8, arg, k_cb_output_prefix)) {
            return arg[k_cb_output_prefix.len.. :0].ptr;
        }
    }
    return null;
}

fn internalRunSweep(output: *c.cb_sink_t, err_sink: *c.cb_sink_t) c_int {
    var scratch_binding: c.cb_host_scratch_t = .{ .fd = -1 };
    var scratch: c.cb_scratch_t = std.mem.zeroes(c.cb_scratch_t);
    if (c.cb_host_scratch_open(&scratch_binding, &scratch) != c.k_cb_io_ok) {
        return 1;
    }
    s_cb_sweep_backing.before = k_cb_sweep_canary_before;
    s_cb_sweep_backing.after = k_cb_sweep_canary_after;
    var config: c.cb_sweep_config_t = .{
        .cache_backing = &s_cb_sweep_backing.bytes,
        .cache_capacity = s_cb_sweep_backing.bytes.len,
        .cache_required = 0,
        .workspace = &s_cb_composition_workspace,
        .workspace_capacity = s_cb_composition_workspace.len,
        .workspace_required = 0,
        .workspace_floor = 0,
        .workspace_used = 0,
        .scratch = &scratch,
        .output = output,
        .@"error" = err_sink,
    };
    var result = c.cb_sweep_block(&config);
    if (s_cb_sweep_backing.before != k_cb_sweep_canary_before or
        s_cb_sweep_backing.after != k_cb_sweep_canary_after or
        c.cb_host_scratch_close(&scratch_binding) != c.k_cb_io_ok)
    {
        result = 1;
    }
    return result;
}

fn internalCloseSources(sources: []c.cb_host_source_t) c_int {
    var result: c_int = 0;
    for (sources) |*src| {
        if (c.cb_host_source_close(src) != c.k_cb_io_ok) {
            result = 1;
        }
    }
    return result;
}

fn internalRunCapacity(
    args: []const [:0]const u8,
    output: *c.cb_sink_t,
    err_sink: *c.cb_sink_t,
) c_int {
    var traces: [c.k_cb_synthetic_trace_count]c.cb_trace_t = @splat(std.mem.zeroes(c.cb_trace_t));
    c.cb_traces_synthetic(&traces);
    var loaded: [k_cb_max_loaded]c.cb_trace_t = @splat(std.mem.zeroes(c.cb_trace_t));
    var sources: [k_cb_max_loaded]c.cb_host_source_t = @splat(.{ .fd = -1, .size = 0 });
    const nloaded = internalLoadArgvTraces(args, &loaded, &sources);
    var workspace: c.cb_workspace_t = .{
        .data = &s_cb_composition_workspace,
        .capacity = s_cb_composition_workspace.len,
        .required = 0,
        .high_water = 0,
    };
    const banner_ok =
        c.cb_sink_format(output, "# Eviction-policy benchmark\n") == c.k_cb_io_ok and
        c.cb_sink_format(output, "\nHit rate (%%) by cache size (frames). Higher is better.\n") == c.k_cb_io_ok;
    var result: c_int = if (banner_ok) 0 else 1;
    for (&traces) |*tr| {
        if (result != 0) break;
        result = internalReportTrace(tr, &workspace, output);
    }
    for (loaded[0..nloaded]) |*tr| {
        if (result != 0) break;
        result = internalReportTrace(tr, &workspace, output);
    }
    if (result == 0) {
        result = internalReportSummary(&traces, &workspace, output);
    }
    result |= internalCloseSources(sources[0..nloaded]);
    if (result != 0) {
        _ = c.cb_sink_format(
            err_sink,
            "cache_bench: run failed (workspace required=%zu supplied=%zu)\n",
            workspace.required,
            workspace.capacity,
        );
    }
    return result;
}

pub fn main(init: std.process.Init) u8 {
    const args = init.minimal.args.toSlice(init.arena.allocator()) catch return 1;
    var err_sink: c.cb_sink_t = std.mem.zeroes(c.cb_sink_t);
    c.cb_host_standard_sinks(null, &err_sink);
    var output_binding: c.cb_host_output_t = std.mem.zeroes(c.cb_host_output_t);
    var output: c.cb_sink_t = std.mem.zeroes(c.cb_sink_t);
    if (c.cb_host_output_open(internalOutputPath(args), &output_binding, &output) != c.k_cb_io_ok) {
        _ = c.cb_sink_format(&err_sink, "cache_bench: output open failed\n");
        return 1;
    }
    const is_sweep = args.len > 1 and std.mem.eql(u8, args[1], "--sweep-block");
    const result = if (is_sweep)
        internalRunSweep(&output, &err_sink)
    else
        internalRunCapacity(args, &output, &err_sink);
    if (result == 0 and c.cb_host_output_commit(&output_binding) == c.k_cb_io_ok) {
        return 0;
    }
    c.cb_host_output_abort(&output_binding);
    return 1;
}
