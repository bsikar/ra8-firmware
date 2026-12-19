//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable command entry for JOF and RBKC content tooling.
//! Dispatches the three JOF verbs and strict RBKC inspection through
//! raw descriptors, injected callbacks, and one named caller workspace.

const std = @import("std");
const abi = @import("fmt_stream");
const internal = @import("internal_types");
const host_fd = @import("ra8_fmt_host_fd.zig");
const host_spool = @import("ra8_fmt_host_spool.zig");
const portable_convert = @import("ra8_fmt_portable_convert.zig");
const portable_main = @import("ra8_fmt_portable_main.zig");
const portable_verify = @import("ra8_fmt_portable_verify.zig");
const report_mod = @import("ra8_fmt_portable_report.zig");

fn rawPanic(msg: []const u8, ra: ?usize) noreturn {
    @branchHint(.cold);
    _ = ra;
    if (msg.len != 0) {
        _ = std.c.write(std.c.STDERR_FILENO, @ptrCast(msg.ptr), msg.len);
        _ = std.c.write(std.c.STDERR_FILENO, "\n", 1);
    }
    @trap();
}

pub const panic = std.debug.FullPanic(rawPanic);

const k_main_exit_usage: c_int = 2;

var s_cli_workspace: internal.fw_fmt_cli_workspace_t = std.mem.zeroes(internal.fw_fmt_cli_workspace_t);

const s_usage: []const u8 =
    "usage:\n" ++
    "  fw_fmt convert --format <fmt> --in <file> --out <file>\n" ++
    "  fw_fmt inspect <container> [--verbose]\n" ++
    "  fw_fmt verify  --format <fmt> --in <file> [--out <dump.ppm>]\n" ++
    "\nformats:\n" ++
    "  jof      .jof      [convert] [inspect] [verify] band-tile atlas (JOF): " ++
    "display-native, O(1) random access per tile\n" ++
    "  rabook   .rabook   [inspect] chunked book container (RBKC): compiled " ++
    "book, " ++
    "one unit = one book\n";

comptime {
    _ = &host_fd.priv_fmt_host_sources_same;
    _ = &host_spool.priv_fmt_host_spool_open;
}

fn dispatch(argc: c_int, argv: ?[*]?[*:0]u8, handled: *bool) c_int {
    var status = portable_convert.priv_fmt_try_portable_convert(
        argc,
        argv,
        &s_cli_workspace.bytes,
        internal.k_ra8_fmt_cli_convert_arena_bytes,
        handled,
    );
    if (!handled.*) {
        status = portable_verify.priv_fmt_try_portable_verify(
            argc,
            argv,
            &s_cli_workspace,
            handled,
        );
    }
    if (!handled.*) {
        status = portable_main.priv_fmt_try_portable_inspect(
            argc,
            argv,
            &s_cli_workspace,
            handled,
        );
    }
    return status;
}

pub export fn main(argc: c_int, argv: ?[*]?[*:0]u8) callconv(.c) c_int {
    var error_state: internal.fw_fmt_host_fd_sink_t = .{ .fd = std.c.STDERR_FILENO };
    const errors = host_fd.priv_fmt_host_fd_sink(&error_state);
    abi.ra8_log_set_byte_sink(host_fd.priv_fmt_host_log_byte, &error_state);
    var handled = false;
    const status = dispatch(argc, argv, &handled);
    if (handled) {
        return status;
    }
    _ = report_mod.writeText(&errors, s_usage);
    return k_main_exit_usage;
}
