//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Raw-fd composition root for bounded two-spool JOF verification.
//! Opens two immutable source contexts, plans exact phase-overlaid
//! workspace, creates anonymous sibling spools, and optionally binds a durable
//! PPM transaction. All owned descriptors are closed on every path.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");
const host_fd = @import("ra8_fmt_host_fd.zig");
const host_spool = @import("ra8_fmt_host_spool.zig");
const report_mod = @import("ra8_fmt_portable_report.zig");

const k_verify_cli_ok: c_int = 0;
const k_verify_cli_fail: c_int = 1;
const k_verify_cli_input: u64 = 268435456;
const k_verify_cli_align: u32 = 16;
const k_verify_producer_slots: usize = 2;
const k_verify_compare_slots: usize = 3;

const VerifyCliArgs = struct {
    input: ?[*:0]const u8 = null,
    output: ?[*:0]const u8 = null,
    format: ?[]const u8 = null,
};

fn parseArgs(argc: c_int, argv: ?[*]?[*:0]u8, args: *VerifyCliArgs) bool {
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
    root: *internal.ra8_fmt_cli_workspace_t,
    need: *const c.ra8_fmt_jof_verify_requirements_t,
    out: *c.ra8_fmt_jof_verify_workspace_t,
) c.ra8_err_t {
    const producer_bytes = @max(need.reference_work_bytes, need.banded_work_bytes);
    out.* = .{
        .work = null,
        .work_cap = producer_bytes,
        .webp_work = null,
        .webp_work_cap = need.webp_work_bytes,
        .band_tile = null,
        .band_tile_cap = need.band_tile_bytes,
        .scratch = null,
        .scratch_cap = need.scratch_bytes,
        .row = null,
        .row_cap = need.row_bytes,
    };

    var work: ?*anyopaque = null;
    var webp: ?*anyopaque = null;
    var band_tile: ?*anyopaque = null;
    var scratch: ?*anyopaque = null;
    var row: ?*anyopaque = null;

    var producer: [k_verify_producer_slots]c.ra8_arena_slot_t = std.mem.zeroes([k_verify_producer_slots]c.ra8_arena_slot_t);
    var producer_count = report_mod.addArenaSlot(&producer, 0, producer_bytes, k_verify_cli_align, &work);
    producer_count = report_mod.addArenaSlot(&producer, producer_count, need.webp_work_bytes, k_verify_cli_align, &webp);

    var compare: [k_verify_compare_slots]c.ra8_arena_slot_t = std.mem.zeroes([k_verify_compare_slots]c.ra8_arena_slot_t);
    var compare_count = report_mod.addArenaSlot(&compare, 0, need.band_tile_bytes, k_verify_cli_align, &band_tile);
    compare_count = report_mod.addArenaSlot(&compare, compare_count, need.scratch_bytes, k_verify_cli_align, &scratch);
    compare_count = report_mod.addArenaSlot(&compare, compare_count, need.row_bytes, k_verify_cli_align, &row);

    var arena: c.ra8_arena_t = std.mem.zeroes(c.ra8_arena_t);
    var rc = c.ra8_arena_init(&arena, @ptrCast(&root.bytes), @intCast(root.bytes.len));
    if (rc == c.k_ra8_ok and producer_count > 0) {
        rc = c.ra8_arena_carve_all(&arena, &producer, producer_count);
    }
    if (rc == c.k_ra8_ok) {
        rc = c.ra8_arena_reset(&arena);
    }
    if (rc == c.k_ra8_ok and compare_count > 0) {
        rc = c.ra8_arena_carve_all(&arena, &compare, compare_count);
    }
    if (rc != c.k_ra8_ok) {
        return rc;
    }
    out.work = @ptrCast(@alignCast(work));
    out.webp_work = @ptrCast(@alignCast(webp));
    out.band_tile = @ptrCast(@alignCast(band_tile));
    out.scratch = @ptrCast(@alignCast(scratch));
    out.row = @ptrCast(@alignCast(row));
    return c.k_ra8_ok;
}

fn reportCapacity(
    errors: *const c.ra8_fmt_sink_t,
    need: *const c.ra8_fmt_jof_verify_requirements_t,
    supplied: usize,
) void {
    const producer = @max(need.reference_work_bytes, need.banded_work_bytes);
    var rc = report_mod.writeText(errors, "ra8_fmt: JOF verify workspace too small: supplied ");
    report_mod.writeField(errors, supplied, " (producer ", &rc);
    report_mod.writeField(errors, producer, ", webp ", &rc);
    report_mod.writeField(errors, need.webp_work_bytes, ", band ", &rc);
    report_mod.writeField(errors, need.band_tile_bytes, ", scratch ", &rc);
    report_mod.writeField(errors, need.scratch_bytes, ", row ", &rc);
    report_mod.writeField(errors, need.row_bytes, ")\n", &rc);
}

fn failedAppend(ctx: ?*anyopaque, bytes: ?[*]const u8, len: usize) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = bytes;
    _ = len;
    return c.k_ra8_fail;
}

fn failedCommit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = ctx;
    return c.k_ra8_fail;
}

fn failedAbort(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

const s_failed_transaction_ops: c.ra8_fmt_transaction_ops_t = .{
    .append = failedAppend,
    .commit = failedCommit,
    .abort = failedAbort,
};

fn cleanupAll(
    ref_src: *internal.ra8_fmt_host_source_t,
    got_src: *internal.ra8_fmt_host_source_t,
    ref_spool: ?*internal.ra8_fmt_host_spool_t,
    got_spool: ?*internal.ra8_fmt_host_spool_t,
) void {
    host_spool.priv_fmt_host_spool_close(ref_spool);
    host_spool.priv_fmt_host_spool_close(got_spool);
    host_fd.priv_fmt_host_source_close(ref_src);
    host_fd.priv_fmt_host_source_close(got_src);
}

fn executeVerify(
    args: *const VerifyCliArgs,
    ref_source: *internal.ra8_fmt_host_source_t,
    got_source: *internal.ra8_fmt_host_source_t,
    need: *const c.ra8_fmt_jof_verify_requirements_t,
    work: *c.ra8_fmt_jof_verify_workspace_t,
    errors: *const c.ra8_fmt_sink_t,
    report: *const c.ra8_fmt_sink_t,
) c_int {
    var ref_host_spool: internal.ra8_fmt_host_spool_t = std.mem.zeroes(internal.ra8_fmt_host_spool_t);
    ref_host_spool.fd = -1;
    var got_host_spool: internal.ra8_fmt_host_spool_t = std.mem.zeroes(internal.ra8_fmt_host_spool_t);
    got_host_spool.fd = -1;
    var ref_spool: c.ra8_fmt_spool_t = std.mem.zeroes(c.ra8_fmt_spool_t);
    var got_spool: c.ra8_fmt_spool_t = std.mem.zeroes(c.ra8_fmt_spool_t);

    var rc = host_spool.priv_fmt_host_spool_open(args.input, &ref_host_spool, &ref_spool);
    if (rc == c.k_ra8_ok) {
        rc = host_spool.priv_fmt_host_spool_open(args.input, &got_host_spool, &got_spool);
    }
    if (rc != c.k_ra8_ok) {
        report_mod.writeErrorStatus(errors, "ra8_fmt: cannot create verify spool (rc=", rc);
        cleanupAll(ref_source, got_source, &ref_host_spool, &got_host_spool);
        return k_verify_cli_fail;
    }

    var host_dump: internal.ra8_fmt_host_transaction_t = std.mem.zeroes(internal.ra8_fmt_host_transaction_t);
    host_dump.parent_fd = -1;
    host_dump.stage_fd = -1;
    var dump: c.ra8_fmt_transaction_t = std.mem.zeroes(c.ra8_fmt_transaction_t);
    var dump_ptr: ?*c.ra8_fmt_transaction_t = null;
    if (args.output) |out_path| {
        rc = host_fd.priv_fmt_host_transaction_begin(out_path, &host_dump, &dump);
        if (rc != c.k_ra8_ok) {
            dump = .{ .ops = &s_failed_transaction_ops, .ctx = null };
        }
        dump_ptr = &dump;
    }

    rc = c.ra8_fmt_jof_verify_stream(
        &ref_source.source,
        &got_source.source,
        need,
        work,
        &ref_spool,
        &got_spool,
        dump_ptr,
        args.output,
        report,
    );
    if (host_dump.active) {
        if (dump.ops) |ops| {
            if (ops.*.abort) |abort_fn| {
                abort_fn(dump.ctx);
            }
        }
    }
    cleanupAll(ref_source, got_source, &ref_host_spool, &got_host_spool);
    return if (rc == c.k_ra8_ok) k_verify_cli_ok else k_verify_cli_fail;
}

fn openAndSize(
    args: *const VerifyCliArgs,
    workspace: *internal.ra8_fmt_cli_workspace_t,
    ref_source: *internal.ra8_fmt_host_source_t,
    got_source: *internal.ra8_fmt_host_source_t,
    need: *c.ra8_fmt_jof_verify_requirements_t,
    work: *c.ra8_fmt_jof_verify_workspace_t,
    errors: *const c.ra8_fmt_sink_t,
    report: *const c.ra8_fmt_sink_t,
) c.ra8_err_t {
    var rc = host_fd.priv_fmt_host_source_open(args.input, k_verify_cli_input, ref_source);
    if (rc == c.k_ra8_ok) {
        rc = host_fd.priv_fmt_host_source_open(args.input, k_verify_cli_input, got_source);
    }
    if (rc == c.k_ra8_ok and (!host_fd.priv_fmt_host_sources_same(ref_source, got_source) or
        host_fd.priv_fmt_host_source_unchanged(ref_source) != c.k_ra8_ok or
        host_fd.priv_fmt_host_source_unchanged(got_source) != c.k_ra8_ok))
    {
        rc = c.k_ra8_err_validation_failed;
    }
    if (rc != c.k_ra8_ok) {
        report_mod.writeErrorStatus(errors, "ra8_fmt: cannot open verify input (rc=", rc);
        cleanupAll(ref_source, got_source, null, null);
        return rc;
    }
    rc = c.ra8_fmt_jof_verify_requirements(&ref_source.source, need);
    if (rc == c.k_ra8_ok) {
        rc = carveWorkspace(workspace, need, work);
        if (rc != c.k_ra8_ok) {
            reportCapacity(errors, need, workspace.bytes.len);
            rc = c.k_ra8_err_invalid_size;
        }
    }
    if (rc != c.k_ra8_ok) {
        report_mod.writeErrorStatus(report, "verify: cannot read source dimensions (rc=", rc);
        cleanupAll(ref_source, got_source, null, null);
    }
    return rc;
}

/// Try the bounded two-spool JOF-verification command path.
pub export fn priv_fmt_try_portable_verify(
    argc: c_int,
    argv: ?[*]?[*:0]u8,
    workspace: ?*internal.ra8_fmt_cli_workspace_t,
    handled: ?*bool,
) callconv(.c) c_int {
    const handled_ptr = handled orelse return k_verify_cli_fail;
    const ws_ptr = workspace orelse return k_verify_cli_fail;
    handled_ptr.* = false;

    const verb = if (argc >= 2) (report_mod.argSlice(argv, 1) orelse return k_verify_cli_ok) else return k_verify_cli_ok;
    if (!std.mem.eql(u8, verb, "verify")) {
        return k_verify_cli_ok;
    }
    var args: VerifyCliArgs = .{};
    if (!parseArgs(argc, argv, &args) or args.input == null) {
        return k_verify_cli_ok;
    }
    const fmt = args.format orelse return k_verify_cli_ok;
    if (!std.mem.eql(u8, fmt, "jof")) {
        return k_verify_cli_ok;
    }

    handled_ptr.* = true;
    var error_state: internal.ra8_fmt_host_fd_sink_t = .{ .fd = c.STDERR_FILENO };
    var report_state: internal.ra8_fmt_host_fd_sink_t = .{ .fd = c.STDOUT_FILENO };
    const errors = host_fd.priv_fmt_host_fd_sink(&error_state);
    const report = host_fd.priv_fmt_host_fd_sink(&report_state);

    var ref_source: internal.ra8_fmt_host_source_t = std.mem.zeroes(internal.ra8_fmt_host_source_t);
    ref_source.fd = -1;
    var got_source: internal.ra8_fmt_host_source_t = std.mem.zeroes(internal.ra8_fmt_host_source_t);
    got_source.fd = -1;
    var need: c.ra8_fmt_jof_verify_requirements_t = std.mem.zeroes(c.ra8_fmt_jof_verify_requirements_t);
    var work: c.ra8_fmt_jof_verify_workspace_t = std.mem.zeroes(c.ra8_fmt_jof_verify_workspace_t);

    const rc = openAndSize(&args, ws_ptr, &ref_source, &got_source, &need, &work, &errors, &report);
    if (rc != c.k_ra8_ok) {
        return k_verify_cli_fail;
    }
    return executeVerify(&args, &ref_source, &got_source, &need, &work, &errors, &report);
}
