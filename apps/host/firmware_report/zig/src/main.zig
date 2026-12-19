//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig CLI entry point for firmware_report, delegating CLI argument policy
//! to `src/firmware_report_cli.zig` and report lifecycle to the report API provider.

const std = @import("std");
const abi = @import("api");

extern fn priv_firmware_report_parse_args(
    argc: c_int,
    argv: ?[*]?[*:0]u8,
    out_path: ?*?[*:0]const u8,
) callconv(.c) c_int;

extern fn firmware_report_create(
    data: ?[*]const u8,
    size: usize,
    out_handle: ?*?*abi.ReportHandle,
) callconv(.c) abi.ReportStatus;

extern fn firmware_report_query(
    handle: ?*const abi.ReportHandle,
    out_summary: ?*abi.ReportSummary,
) callconv(.c) abi.ReportStatus;

extern fn firmware_report_release(
    in_out_handle: ?*?*abi.ReportHandle,
) callconv(.c) abi.ReportStatus;

fn fail(stderr: *std.Io.Writer, message: []const u8) u8 {
    stderr.print("firmware_report: {s}\n", .{message}) catch {};
    stderr.flush() catch {};
    return 2;
}

fn parsePath(allocator: std.mem.Allocator, arguments: []const [:0]const u8) ?[:0]const u8 {
    if (arguments.len > std.math.maxInt(c_int)) return null;
    const ptrs = allocator.alloc(?[*:0]u8, arguments.len + 1) catch return null;
    defer allocator.free(ptrs);
    for (arguments, 0..) |arg, i| {
        ptrs[i] = @constCast(arg.ptr);
    }
    ptrs[arguments.len] = null;

    var path_ptr: ?[*:0]const u8 = null;
    if (priv_firmware_report_parse_args(@intCast(arguments.len), ptrs.ptr, &path_ptr) != 0) {
        return null;
    }
    const raw = path_ptr orelse return null;
    return std.mem.span(raw);
}

fn readBoundedImage(allocator: std.mem.Allocator, io: std.Io, path: []const u8) ![]u8 {
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    var buf: [4096]u8 = undefined;
    var reader = file.reader(io, &buf);
    const data = reader.interface.allocRemaining(allocator, .limited(abi.max_image_size + 1)) catch |err| switch (err) {
        error.StreamTooLong => return error.InputTooLarge,
        error.ReadFailed => return reader.err orelse error.ReadFailed,
        else => |other| return other,
    };
    if (data.len > abi.max_image_size) {
        allocator.free(data);
        return error.InputTooLarge;
    }
    return data;
}

pub fn execute(
    allocator: std.mem.Allocator,
    io: std.Io,
    arguments: []const [:0]const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) u8 {
    const path = parsePath(allocator, arguments) orelse {
        stderr.writeAll("usage: firmware_report <firmware-image>\n") catch {};
        stderr.flush() catch {};
        return 2;
    };

    const image = readBoundedImage(allocator, io, path) catch |err| {
        if (err == error.InputTooLarge) {
            return fail(stderr, "input exceeds the 16 MiB limit");
        }
        return fail(stderr, "cannot open input");
    };
    defer allocator.free(image);

    var handle: ?*abi.ReportHandle = null;
    const data_ptr: ?[*]const u8 = if (image.len == 0) null else image.ptr;
    if (firmware_report_create(data_ptr, image.len, &handle) != .ok) {
        return fail(stderr, "language pipeline failed");
    }
    var summary = std.mem.zeroes(abi.ReportSummary);
    const query_status = firmware_report_query(handle, &summary);
    const release_status = firmware_report_release(&handle);
    if (query_status != .ok or release_status != .ok) {
        return fail(stderr, "language pipeline failed");
    }

    stdout.print(
        "bytes={d}\nzero={d}\nerased={d}\nfnv1a64={x:0>16}\n",
        .{
            summary.byte_count,
            summary.zero_count,
            summary.erased_count,
            summary.fnv1a64,
        },
    ) catch return fail(stderr, "cannot write output");
    stdout.flush() catch return fail(stderr, "cannot write output");
    return 0;
}

pub fn main(init: std.process.Init) u8 {
    const arena = init.arena.allocator();
    var stdout_buf: [256]u8 = undefined;
    var stderr_buf: [256]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(init.io, &stderr_buf);

    const arguments = init.minimal.args.toSlice(arena) catch return fail(&stderr.interface, "cannot read arguments");
    return execute(init.gpa, init.io, arguments, &stdout.interface, &stderr.interface);
}
