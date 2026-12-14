//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Raw-descriptor composition root for caller-workspace JOF conversion.
//! Parses the JOF-convert subset, derives exact producer requirements,
//! binds slices of an explicit caller arena, and publishes through a durable
//! same-directory transaction. Over-budget inputs fail before stage creation.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");
const host_fd = @import("ra8_fmt_host_fd.zig");
const report_mod = @import("ra8_fmt_portable_report.zig");

const k_convert_cli_ok: c_int = 0;
const k_convert_cli_fail: c_int = 1;
const k_convert_cli_usage: c_int = 2;
const k_convert_cli_input: u64 = 268435456;
const k_convert_cli_align: u32 = 16;
const k_convert_slot_cap: usize = 2;

const ConvertCliArgs = struct {
    input: ?[*:0]const u8 = null,
    output: ?[*:0]const u8 = null,
    format: ?[]const u8 = null,
};

fn parseArgs(argc: c_int, argv: ?[*]?[*:0]u8, args: *ConvertCliArgs) bool {
    const count: usize = if (argc > 0) @intCast(argc) else 0;
    var i: usize = 2;
    while (i < count) : (i += 1) {
        const arg = report_mod.argSlice(argv, i) orelse return false;
        if (std.mem.eql(u8, arg, "--format") and (i + 1) < count) {
            i += 1;
            args.format = report_mod.argSlice(argv, i);
        } else if (std.mem.eql(u8, arg, "--in") and (i + 1) < count) {
            i += 1;
            args.input = report_mod.argZ(argv, i);
        } else if (std.mem.eql(u8, arg, "--out") and (i + 1) < count) {
            i += 1;
            args.output = report_mod.argZ(argv, i);
        } else if (std.mem.eql(u8, arg, "--verbose") or std.mem.eql(u8, arg, "-v")) {
            continue;
        } else if (arg.len > 0 and arg[0] != '-' and args.input == null) {
            args.input = report_mod.argZ(argv, i);
        } else {
            return false;
        }
    }
    return true;
}

fn carveWorkspace(
    arena: [*]u8,
    arena_cap: usize,
    need: *const c.ra8_fmt_jof_convert_requirements_t,
    out: *c.ra8_fmt_jof_convert_workspace_t,
) c.ra8_err_t {
    out.* = .{
        .work = null,
        .work_cap = need.work_bytes,
        .webp_work = null,
        .webp_work_cap = need.webp_work_bytes,
    };
    if (arena_cap > std.math.maxInt(u32)) {
        return c.k_ra8_err_invalid_size;
    }
    var work: ?*anyopaque = null;
    var webp: ?*anyopaque = null;
    var slots: [k_convert_slot_cap]c.ra8_arena_slot_t = std.mem.zeroes([k_convert_slot_cap]c.ra8_arena_slot_t);
    var slot_count = report_mod.addArenaSlot(&slots, 0, need.work_bytes, k_convert_cli_align, &work);
    slot_count = report_mod.addArenaSlot(&slots, slot_count, need.webp_work_bytes, k_convert_cli_align, &webp);

    if (slot_count == 0) {
        return c.k_ra8_ok;
    }
    var arena_state: c.ra8_arena_t = std.mem.zeroes(c.ra8_arena_t);
    var rc = c.ra8_arena_init(&arena_state, @ptrCast(arena), @intCast(arena_cap));
    if (rc == c.k_ra8_ok) {
        rc = c.ra8_arena_carve_all(&arena_state, &slots, slot_count);
    }
    if (rc != c.k_ra8_ok) {
        return rc;
    }
    out.work = @ptrCast(@alignCast(work));
    out.webp_work = @ptrCast(@alignCast(webp));
    return c.k_ra8_ok;
}

fn reportCapacity(
    errors: *const c.ra8_fmt_sink_t,
    requirements: *const c.ra8_fmt_jof_convert_requirements_t,
    supplied: usize,
) void {
    var rc = report_mod.writeText(errors, "ra8_fmt: JOF convert workspace too small: supplied ");
    report_mod.writeField(errors, supplied, " (work ", &rc);
    report_mod.writeField(errors, requirements.work_bytes, ", webp ", &rc);
    report_mod.writeField(errors, requirements.webp_work_bytes, ")\n", &rc);
}

fn sizeInput(
    source: *const c.ra8_fmt_source_t,
    arena: [*]u8,
    arena_cap: usize,
    errors: *const c.ra8_fmt_sink_t,
    requirements: *c.ra8_fmt_jof_convert_requirements_t,
    workspace: *c.ra8_fmt_jof_convert_workspace_t,
    sized: *bool,
) c.ra8_err_t {
    var rc = c.ra8_fmt_jof_convert_requirements(source, requirements);
    sized.* = (rc == c.k_ra8_ok);
    if (rc == c.k_ra8_ok) {
        rc = carveWorkspace(arena, arena_cap, requirements, workspace);
        if (rc != c.k_ra8_ok) {
            reportCapacity(errors, requirements, arena_cap);
            rc = c.k_ra8_err_invalid_size;
        }
    }
    return rc;
}

fn runConvert(
    source: *const c.ra8_fmt_source_t,
    output: [*:0]const u8,
    requirements: *const c.ra8_fmt_jof_convert_requirements_t,
    workspace: *const c.ra8_fmt_jof_convert_workspace_t,
    report: *const c.ra8_fmt_sink_t,
) c.ra8_err_t {
    var host_transaction: internal.ra8_fmt_host_transaction_t = std.mem.zeroes(internal.ra8_fmt_host_transaction_t);
    var transaction: c.ra8_fmt_transaction_t = std.mem.zeroes(c.ra8_fmt_transaction_t);
    const rc = host_fd.priv_fmt_host_transaction_begin(output, &host_transaction, &transaction);
    if (rc != c.k_ra8_ok) {
        return rc;
    }
    var bound = workspace.*;
    return c.ra8_fmt_jof_convert_stream(source, requirements, &bound, &transaction, report, output);
}

fn reportRunFailure(
    errors: *const c.ra8_fmt_sink_t,
    rc: c.ra8_err_t,
    sized: bool,
    carved: bool,
) void {
    if (rc == c.k_ra8_ok) {
        return;
    }
    if (sized and carved) {
        report_mod.writeErrorStatus(errors, "ra8_fmt: JOF convert failed (rc=", rc);
    } else if (!sized) {
        report_mod.writeErrorStatus(errors, "ra8_fmt: cannot size JOF convert (rc=", rc);
    }
}

/// Try the caller-workspace JOF-convert command path.
pub export fn priv_fmt_try_portable_convert(
    argc: c_int,
    argv: ?[*]?[*:0]u8,
    arena: ?[*]u8,
    arena_cap: usize,
    handled: ?*bool,
) callconv(.c) c_int {
    const handled_ptr = handled orelse return k_convert_cli_fail;
    const arena_ptr = arena orelse return k_convert_cli_fail;
    handled_ptr.* = false;

    const verb = if (argc >= 2) (report_mod.argSlice(argv, 1) orelse return k_convert_cli_ok) else return k_convert_cli_ok;
    if (!std.mem.eql(u8, verb, "convert")) {
        return k_convert_cli_ok;
    }
    var args: ConvertCliArgs = .{};
    if (!parseArgs(argc, argv, &args)) {
        return k_convert_cli_ok;
    }
    const fmt = args.format orelse return k_convert_cli_ok;
    if (!std.mem.eql(u8, fmt, "jof")) {
        return k_convert_cli_ok;
    }

    handled_ptr.* = true;
    var error_state: internal.ra8_fmt_host_fd_sink_t = .{ .fd = c.STDERR_FILENO };
    const errors = host_fd.priv_fmt_host_fd_sink(&error_state);
    const input = args.input orelse {
        _ = report_mod.writeText(&errors, "ra8_fmt: JOF convert needs --in and --out\n");
        return k_convert_cli_usage;
    };
    const output = args.output orelse {
        _ = report_mod.writeText(&errors, "ra8_fmt: JOF convert needs --in and --out\n");
        return k_convert_cli_usage;
    };

    var source: internal.ra8_fmt_host_source_t = std.mem.zeroes(internal.ra8_fmt_host_source_t);
    source.fd = -1;
    var rc = host_fd.priv_fmt_host_source_open(input, k_convert_cli_input, &source);
    if (rc != c.k_ra8_ok) {
        report_mod.writeErrorStatus(&errors, "ra8_fmt: cannot open convert input (rc=", rc);
        return k_convert_cli_fail;
    }

    var requirements: c.ra8_fmt_jof_convert_requirements_t = std.mem.zeroes(c.ra8_fmt_jof_convert_requirements_t);
    var workspace: c.ra8_fmt_jof_convert_workspace_t = std.mem.zeroes(c.ra8_fmt_jof_convert_workspace_t);
    var sized = false;
    rc = sizeInput(&source.source, arena_ptr, arena_cap, &errors, &requirements, &workspace, &sized);
    const carved = (rc == c.k_ra8_ok);

    var output_state: internal.ra8_fmt_host_fd_sink_t = .{ .fd = c.STDOUT_FILENO };
    const report = host_fd.priv_fmt_host_fd_sink(&output_state);
    if (rc == c.k_ra8_ok) {
        rc = runConvert(&source.source, output, &requirements, &workspace, &report);
    }
    host_fd.priv_fmt_host_source_close(&source);
    reportRunFailure(&errors, rc, sized, carved);
    return if (rc == c.k_ra8_ok) k_convert_cli_ok else k_convert_cli_fail;
}
