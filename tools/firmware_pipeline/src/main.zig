//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig entry point for the firmware pipeline.

const std = @import("std");
const abi = @import("abi_types");
const adapter = @import("adapter");
const io = @import("io");
const io_types = io.types;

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

    const ops = io.hostIo();
    var image: io_types.Image = .{};
    if (io.readImage(ops, arguments[1], &image) != .ok) {
        return fail("cannot read bounded input");
    }
    defer io.releaseImage(ops, &image);

    const config: abi.Config = .{
        .abi_version = abi.abi_version,
        .reserved0 = 0,
    };
    var placeholder: u8 = 0;
    const data: [*]const u8 = image.bytes orelse @ptrCast(&placeholder);
    var result: abi.Result = .{};
    const status = adapter.analyze(&config, data, image.size, &result);
    if (status != .ok) {
        return fail(if (status == .empty_image)
            "empty image rejected"
        else
            "analysis failed");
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
