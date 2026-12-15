//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Raw-descriptor CLI composition for JOF and RBKC inspection using the
//! streaming contracts declared in `ra8_fmt_stream.h`.
//! Parses the inspect subset, resolves container magic, checks exact
//! workspace requirements, and binds explicit host-edge adapters.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");
const host_fd = @import("ra8_fmt_host_fd.zig");
const report_mod = @import("ra8_fmt_portable_report.zig");

const k_cli_exit_ok: c_int = 0;
const k_cli_exit_fail: c_int = 1;
const k_cli_exit_usage: c_int = 2;
const k_cli_input_cap: u64 = 268435456;

const CliFormat = enum {
    none,
    jof,
    rabook,
};

fn parseArgs(
    argc: c_int,
    argv: ?[*]?[*:0]u8,
    input: *?[*:0]const u8,
    format: *?[]const u8,
    verbose: *bool,
) bool {
    const count: usize = if (argc > 0) @intCast(argc) else 0;
    var i: usize = 2;
    while (i < count) : (i += 1) {
        const arg = report_mod.argSlice(argv, i) orelse return false;
        if (std.mem.eql(u8, arg, "--verbose") or std.mem.eql(u8, arg, "-v")) {
            verbose.* = true;
        } else if (std.mem.eql(u8, arg, "--format") and (i + 1) < count) {
            i += 1;
            format.* = report_mod.argSlice(argv, i);
        } else if (std.mem.eql(u8, arg, "--in") and (i + 1) < count) {
            i += 1;
            input.* = report_mod.argZ(argv, i);
        } else if (std.mem.eql(u8, arg, "--out") and (i + 1) < count) {
            i += 1;
        } else if (arg.len > 0 and arg[0] != '-' and input.* == null) {
            input.* = report_mod.argZ(argv, i);
        } else {
            return false;
        }
    }
    return true;
}

fn resolveFormat(
    source: *const c.ra8_fmt_source_t,
    explicit_name: ?[]const u8,
    format: *CliFormat,
) c.ra8_err_t {
    format.* = .none;
    if (explicit_name) |name| {
        if (std.mem.eql(u8, name, "jof")) {
            format.* = .jof;
        } else if (std.mem.eql(u8, name, "rabook")) {
            format.* = .rabook;
        }
        return c.k_ra8_ok;
    }
    var magic: [4]u8 = undefined;
    var got: usize = 0;
    const read_at = source.read_at orelse return c.k_ra8_err_null_ptr;
    const rc = read_at(source.ctx, 0, &magic, magic.len, &got);
    if (rc != c.k_ra8_ok) {
        return rc;
    }
    if (got == magic.len) {
        if (std.mem.eql(u8, &magic, "JOF1")) {
            format.* = .jof;
        } else if (std.mem.eql(u8, &magic, "RBKC")) {
            format.* = .rabook;
        }
    }
    return c.k_ra8_ok;
}

fn reportWorkspaceError(
    sink: *const c.ra8_fmt_sink_t,
    need: *const c.jof_audit_requirements_t,
) void {
    var rc = report_mod.writeText(sink, "ra8_fmt: JOF inspect workspace too small: records ");
    report_mod.writeField(sink, need.record_count, "/65536, tile ", &rc);
    report_mod.writeField(sink, need.tile_bytes, "/4194304, scratch ", &rc);
    report_mod.writeField(sink, need.scratch_bytes, "/4718848\n", &rc);
}

fn carveJof(
    workspace: *internal.ra8_fmt_cli_workspace_t,
    out_records: *?*anyopaque,
    out_tile: *?*anyopaque,
    out_scratch: *?*anyopaque,
) c.ra8_err_t {
    var arena: c.ra8_arena_t = std.mem.zeroes(c.ra8_arena_t);
    const bound = c.ra8_arena_init(&arena, @ptrCast(&workspace.bytes), @intCast(workspace.bytes.len));
    if (bound != c.k_ra8_ok) {
        return bound;
    }
    const slots = [_]c.ra8_arena_slot_t{
        .{
            .bytes = @intCast(@sizeOf(c.jof_audit_record_t) * internal.k_ra8_fmt_cli_record_cap),
            .@"align" = @alignOf(c.jof_audit_record_t),
            .out_ptr = @ptrCast(out_records),
        },
        .{
            .bytes = internal.k_ra8_fmt_cli_tile_cap,
            .@"align" = 1,
            .out_ptr = @ptrCast(out_tile),
        },
        .{
            .bytes = internal.k_ra8_fmt_cli_scratch_cap,
            .@"align" = 1,
            .out_ptr = @ptrCast(out_scratch),
        },
    };
    return c.ra8_arena_carve_all(&arena, &slots, slots.len);
}

fn carveRabook(
    workspace: *internal.ra8_fmt_cli_workspace_t,
    out_table: *?*anyopaque,
    out_compressed: *?*anyopaque,
    out_chunk: *?*anyopaque,
    out_scratch: *?*anyopaque,
) c.ra8_err_t {
    var arena: c.ra8_arena_t = std.mem.zeroes(c.ra8_arena_t);
    const bound = c.ra8_arena_init(&arena, @ptrCast(&workspace.bytes), @intCast(workspace.bytes.len));
    if (bound != c.k_ra8_ok) {
        return bound;
    }
    const slots = [_]c.ra8_arena_slot_t{
        .{
            .bytes = @intCast(internal.k_ra8_fmt_cli_rbkc_table_cap * @sizeOf(u64)),
            .@"align" = @alignOf(u64),
            .out_ptr = @ptrCast(out_table),
        },
        .{
            .bytes = internal.k_ra8_fmt_cli_rbkc_compressed_cap,
            .@"align" = 1,
            .out_ptr = @ptrCast(out_compressed),
        },
        .{
            .bytes = internal.k_ra8_fmt_cli_rbkc_chunk_cap,
            .@"align" = 1,
            .out_ptr = @ptrCast(out_chunk),
        },
        .{
            .bytes = internal.k_ra8_fmt_cli_rbkc_scratch_cap,
            .@"align" = 1,
            .out_ptr = @ptrCast(out_scratch),
        },
    };
    return c.ra8_arena_carve_all(&arena, &slots, slots.len);
}

fn runJof(
    source: *const c.ra8_fmt_source_t,
    verbose: bool,
    workspace: *internal.ra8_fmt_cli_workspace_t,
    output: *const c.ra8_fmt_sink_t,
    errors: *const c.ra8_fmt_sink_t,
) c_int {
    var need: c.jof_audit_requirements_t = std.mem.zeroes(c.jof_audit_requirements_t);
    var rc = c.jof_audit_requirements(source.read_at, source.ctx, source.size, &need);
    if (rc != c.k_ra8_ok) {
        report_mod.writeErrorStatus(errors, "JOF parse FAILED (rc=", rc);
        return k_cli_exit_fail;
    }
    if (need.record_count > internal.k_ra8_fmt_cli_record_cap or
        need.tile_bytes > internal.k_ra8_fmt_cli_tile_cap or
        need.scratch_bytes > internal.k_ra8_fmt_cli_scratch_cap)
    {
        reportWorkspaceError(errors, &need);
        return k_cli_exit_fail;
    }
    var records: ?*anyopaque = null;
    var tile: ?*anyopaque = null;
    var scratch: ?*anyopaque = null;
    const carve = carveJof(workspace, &records, &tile, &scratch);
    if (carve != c.k_ra8_ok) {
        report_mod.writeErrorStatus(errors, "ra8_fmt: JOF inspect workspace carve FAILED (rc=", carve);
        return k_cli_exit_fail;
    }
    const inspect_workspace: c.ra8_fmt_jof_inspect_workspace_t = .{
        .records = @ptrCast(@alignCast(records)),
        .record_cap = internal.k_ra8_fmt_cli_record_cap,
        .tile = @ptrCast(@alignCast(tile)),
        .tile_cap = internal.k_ra8_fmt_cli_tile_cap,
        .scratch = @ptrCast(@alignCast(scratch)),
        .scratch_cap = internal.k_ra8_fmt_cli_scratch_cap,
    };
    rc = c.ra8_fmt_jof_inspect_stream(source, verbose, &inspect_workspace, output);
    return if (rc == c.k_ra8_ok) k_cli_exit_ok else k_cli_exit_fail;
}

fn runRabook(
    source: *const c.ra8_fmt_source_t,
    verbose: bool,
    workspace: *internal.ra8_fmt_cli_workspace_t,
    output: *const c.ra8_fmt_sink_t,
    errors: *const c.ra8_fmt_sink_t,
) c_int {
    var table: ?*anyopaque = null;
    var compressed: ?*anyopaque = null;
    var chunk: ?*anyopaque = null;
    var scratch: ?*anyopaque = null;
    const carve = carveRabook(workspace, &table, &compressed, &chunk, &scratch);
    if (carve != c.k_ra8_ok) {
        report_mod.writeErrorStatus(errors, "ra8_fmt: RBKC inspect workspace carve FAILED (rc=", carve);
        return k_cli_exit_fail;
    }
    var inspect_workspace: c.ra8_fmt_rabook_inspect_workspace_t = .{
        .table = @ptrCast(@alignCast(table)),
        .table_cap = internal.k_ra8_fmt_cli_rbkc_table_cap,
        .compressed = @ptrCast(@alignCast(compressed)),
        .compressed_cap = internal.k_ra8_fmt_cli_rbkc_compressed_cap,
        .chunk = @ptrCast(@alignCast(chunk)),
        .chunk_cap = internal.k_ra8_fmt_cli_rbkc_chunk_cap,
        .scratch = @ptrCast(@alignCast(scratch)),
        .scratch_cap = internal.k_ra8_fmt_cli_rbkc_scratch_cap,
    };
    const rc = c.ra8_fmt_rabook_inspect_stream(source, verbose, &inspect_workspace, output);
    return if (rc == c.k_ra8_ok) k_cli_exit_ok else k_cli_exit_fail;
}

fn openAndInspect(
    input: [*:0]const u8,
    explicit_name: ?[]const u8,
    verbose: bool,
    workspace: *internal.ra8_fmt_cli_workspace_t,
    handled: *bool,
    errors: *const c.ra8_fmt_sink_t,
) c_int {
    var host_source: internal.ra8_fmt_host_source_t = std.mem.zeroes(internal.ra8_fmt_host_source_t);
    host_source.fd = -1;
    var rc = host_fd.priv_fmt_host_source_open(input, k_cli_input_cap, &host_source);
    var format: CliFormat = .none;
    if (rc == c.k_ra8_ok) {
        rc = resolveFormat(&host_source.source, explicit_name, &format);
    }
    if (rc != c.k_ra8_ok) {
        host_fd.priv_fmt_host_source_close(&host_source);
        report_mod.writeErrorStatus(errors, "ra8_fmt: cannot open inspect input (rc=", rc);
        return k_cli_exit_fail;
    }
    if (format == .none) {
        host_fd.priv_fmt_host_source_close(&host_source);
        handled.* = false;
        return k_cli_exit_ok;
    }
    var output_state: internal.ra8_fmt_host_fd_sink_t = .{ .fd = c.STDOUT_FILENO };
    const output = host_fd.priv_fmt_host_fd_sink(&output_state);
    const status = switch (format) {
        .jof => runJof(&host_source.source, verbose, workspace, &output, errors),
        .rabook => runRabook(&host_source.source, verbose, workspace, &output, errors),
        .none => unreachable,
    };
    host_fd.priv_fmt_host_source_close(&host_source);
    return status;
}

/// Try strict streamed JOF or RBKC inspection.
pub export fn priv_fmt_try_portable_inspect(
    argc: c_int,
    argv: ?[*]?[*:0]u8,
    workspace: ?*internal.ra8_fmt_cli_workspace_t,
    handled: ?*bool,
) callconv(.c) c_int {
    const handled_ptr = handled orelse return k_cli_exit_fail;
    const ws_ptr = workspace orelse return k_cli_exit_fail;
    handled_ptr.* = false;

    const verb = if (argc >= 2) (report_mod.argSlice(argv, 1) orelse return k_cli_exit_ok) else return k_cli_exit_ok;
    if (!std.mem.eql(u8, verb, "inspect")) {
        return k_cli_exit_ok;
    }
    var input: ?[*:0]const u8 = null;
    var format: ?[]const u8 = null;
    var verbose = false;
    var error_state: internal.ra8_fmt_host_fd_sink_t = .{ .fd = c.STDERR_FILENO };
    const errors = host_fd.priv_fmt_host_fd_sink(&error_state);
    if (!parseArgs(argc, argv, &input, &format, &verbose)) {
        handled_ptr.* = true;
        _ = report_mod.writeText(&errors, "ra8_fmt: invalid inspect arguments\n");
        return k_cli_exit_usage;
    }
    handled_ptr.* = true;
    const input_path = input orelse {
        _ = report_mod.writeText(&errors, "ra8_fmt: no input file given\n");
        return k_cli_exit_usage;
    };
    return openAndInspect(input_path, format, verbose, ws_ptr, handled_ptr, &errors);
}
