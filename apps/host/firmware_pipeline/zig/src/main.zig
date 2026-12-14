//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig entry point for the firmware pipeline.

const std = @import("std");
const c = @import("abi_types");
const io_types = @import("io_types");

extern fn priv_firmware_pipeline_host_io() callconv(.c) *const io_types.firmware_pipeline_io_ops_t;
extern fn priv_firmware_pipeline_read_image(
    ops: ?*const io_types.firmware_pipeline_io_ops_t,
    path: ?[*:0]const u8,
    out_image: ?*io_types.firmware_pipeline_image_t,
) callconv(.c) io_types.firmware_pipeline_io_status_t;
extern fn priv_firmware_pipeline_release_image(
    ops: ?*const io_types.firmware_pipeline_io_ops_t,
    image: ?*io_types.firmware_pipeline_image_t,
) callconv(.c) void;

extern fn firmware_pipeline_analyze(
    config: ?*const c.firmware_pipeline_config_t,
    data: ?[*]const u8,
    size: usize,
    out_result: ?*c.firmware_pipeline_result_t,
) callconv(.c) c.firmware_pipeline_status_t;

fn fail(message: []const u8) u8 {
    std.debug.print("firmware_pipeline: {s}\n", .{message});
    return 2;
}

pub fn main(init: std.process.Init) u8 {
    const arguments = init.minimal.args.toSlice(init.arena.allocator()) catch return fail("cannot read arguments");
    if (arguments.len != 2 or arguments[1].len == 0) {
        std.debug.print("usage: firmware_pipeline <firmware-image>\n", .{});
        return 2;
    }

    const ops = priv_firmware_pipeline_host_io();
    var image: io_types.firmware_pipeline_image_t = .{};
    if (priv_firmware_pipeline_read_image(ops, arguments[1].ptr, &image) != io_types.k_firmware_pipeline_io_ok) {
        return fail("cannot read bounded input");
    }
    defer priv_firmware_pipeline_release_image(ops, &image);

    const config = c.firmware_pipeline_config_t{
        .abi_version = c.k_firmware_pipeline_abi_version,
        .reserved0 = 0,
    };
    var placeholder: u8 = 0;
    const data: [*]const u8 = image.bytes orelse @ptrCast(&placeholder);
    var result = std.mem.zeroes(c.firmware_pipeline_result_t);
    const status = firmware_pipeline_analyze(&config, data, image.size, &result);
    if (status != c.k_firmware_pipeline_ok) {
        return fail(if (status == c.k_firmware_pipeline_empty_image)
            "empty image rejected"
        else
            "language pipeline failed");
    }
    var stdout_buffer: [256]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    stdout.interface.print(
        "bytes={d}\nzero={d}\nerased={d}\nfnv1a64={x:0>16}\nzig_xor8={x:0>2}\nzig_stage={x:0>2}\n",
        .{
            result.byte_count,
            result.zero_count,
            result.erased_count,
            result.fnv1a64,
            result.zig_xor8,
            result.zig_stage_marker,
        },
    ) catch return fail("cannot write output");
    stdout.interface.flush() catch return fail("cannot write output");
    return 0;
}
