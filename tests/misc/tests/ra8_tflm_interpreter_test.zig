// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_tflm_interpreter.cc`.

const std = @import("std");
const c = @import("c");

const k_conv_vals: usize = 8;
const k_in_scale: f32 = 0.5;
const k_out_scale: f32 = 0.25;
const k_arena_bytes: usize = 16384;
const k_tiny_arena_bytes: usize = 512;

const k_input = [k_conv_vals]i8{ 1, 2, 3, 4, 5, 6, -7, 8 };
const k_expect_conv = [k_conv_vals]i8{ 9, -4, 15, 0, 21, 4, 13, -34 };

var g_arena: [k_arena_bytes]u8 align(16) = @splat(0);
var g_tiny_arena: [k_tiny_arena_bytes]u8 align(16) = @splat(0);
var g_conv_arena_used: usize = 0;

fn registerCpuOps(r: *c.tflm_resolver_t) !void {
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_resolver_add_conv2d(r));
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_resolver_add_reshape(r));
}

test "tflm interpreter runs an int8 conv model end to end" {
    const model = c.tflm_shim_build_conv_model(false) orelse return error.OutOfMemory;
    defer c.tflm_shim_model_destroy(model);
    try std.testing.expectEqual(@as(u32, c.k_tflm_shim_schema_version), c.tflm_shim_model_version(model));

    const resolver = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(resolver);
    try registerCpuOps(resolver);

    const interp = c.tflm_shim_interpreter_create(model, resolver, &g_arena, k_arena_bytes) orelse
        return error.OutOfMemory;
    defer c.tflm_shim_interpreter_destroy(interp);

    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_allocate_tensors(interp));
    try std.testing.expectEqual(@as(usize, 1), c.tflm_shim_interpreter_inputs_size(interp));
    try std.testing.expectEqual(@as(usize, 1), c.tflm_shim_interpreter_outputs_size(interp));

    const in_info = c.tflm_shim_interpreter_input_info(interp, 0);
    try std.testing.expect(in_info.present);
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_type_int8), in_info.type);
    try std.testing.expectEqual(@as(i32, 4), in_info.dims_size);
    try std.testing.expectEqual(k_conv_vals, in_info.bytes);
    try std.testing.expect(in_info.scale == k_in_scale);
    try std.testing.expectEqual(@as(i32, 0), in_info.zero_point);

    const in_slice: [*]i8 = @ptrCast(in_info.data_int8);
    @memcpy(in_slice[0..k_conv_vals], &k_input);

    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_invoke(interp));

    const out_info = c.tflm_shim_interpreter_output_info(interp, 0);
    try std.testing.expect(out_info.present);
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_type_int8), out_info.type);
    try std.testing.expectEqual(k_conv_vals, out_info.bytes);
    try std.testing.expect(out_info.scale == k_out_scale);
    for (0..k_conv_vals) |i| {
        try std.testing.expectEqual(k_expect_conv[i], out_info.data_int8[i]);
    }

    g_conv_arena_used = c.tflm_shim_interpreter_arena_used_bytes(interp);
    try std.testing.expect(g_conv_arena_used > 0);
    try std.testing.expect(g_conv_arena_used <= k_arena_bytes);
}

test "tflm interpreter recomputes on a second invoke" {
    const model = c.tflm_shim_build_conv_model(false) orelse return error.OutOfMemory;
    defer c.tflm_shim_model_destroy(model);

    const resolver = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(resolver);
    try registerCpuOps(resolver);

    const interp = c.tflm_shim_interpreter_create(model, resolver, &g_arena, k_arena_bytes) orelse
        return error.OutOfMemory;
    defer c.tflm_shim_interpreter_destroy(interp);

    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_allocate_tensors(interp));

    const in_info = c.tflm_shim_interpreter_input_info(interp, 0);
    const in_slice: [*]i8 = @ptrCast(in_info.data_int8);
    @memset(in_slice[0..k_conv_vals], 0);
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_invoke(interp));

    var out_info = c.tflm_shim_interpreter_output_info(interp, 0);
    try std.testing.expectEqual(@as(i8, 4), out_info.data_int8[0]);
    try std.testing.expectEqual(@as(i8, -5), out_info.data_int8[1]);

    @memcpy(in_slice[0..k_conv_vals], &k_input);
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_invoke(interp));
    out_info = c.tflm_shim_interpreter_output_info(interp, 0);
    try std.testing.expectEqual(k_expect_conv[0], out_info.data_int8[0]);
    try std.testing.expectEqual(k_expect_conv[7], out_info.data_int8[7]);
}

test "tflm interpreter walks a two-node conv plus reshape graph" {
    const model = c.tflm_shim_build_conv_model(true) orelse return error.OutOfMemory;
    defer c.tflm_shim_model_destroy(model);

    const resolver = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(resolver);
    try registerCpuOps(resolver);

    const interp = c.tflm_shim_interpreter_create(model, resolver, &g_arena, k_arena_bytes) orelse
        return error.OutOfMemory;
    defer c.tflm_shim_interpreter_destroy(interp);

    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_allocate_tensors(interp));

    const in_info = c.tflm_shim_interpreter_input_info(interp, 0);
    const in_slice: [*]i8 = @ptrCast(in_info.data_int8);
    @memcpy(in_slice[0..k_conv_vals], &k_input);
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_invoke(interp));

    const out_info = c.tflm_shim_interpreter_output_info(interp, 0);
    try std.testing.expect(out_info.present);
    try std.testing.expectEqual(@as(i32, 2), out_info.dims_size);
    try std.testing.expectEqual(@as(i32, 1), out_info.dims[0]);
    try std.testing.expectEqual(@as(i32, k_conv_vals), out_info.dims[1]);
    for (0..k_conv_vals) |i| {
        try std.testing.expectEqual(k_expect_conv[i], out_info.data_int8[i]);
    }
}

test "tflm interpreter refuses an arena smaller than the graph needs" {
    const model = c.tflm_shim_build_conv_model(false) orelse return error.OutOfMemory;
    defer c.tflm_shim_model_destroy(model);

    const resolver = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(resolver);
    try registerCpuOps(resolver);

    if (g_conv_arena_used == 0) {
        const probe = c.tflm_shim_interpreter_create(model, resolver, &g_arena, k_arena_bytes) orelse
            return error.OutOfMemory;
        defer c.tflm_shim_interpreter_destroy(probe);
        try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_interpreter_allocate_tensors(probe));
        g_conv_arena_used = c.tflm_shim_interpreter_arena_used_bytes(probe);
    }
    try std.testing.expect(g_conv_arena_used > k_tiny_arena_bytes);

    const interp = c.tflm_shim_interpreter_create(model, resolver, &g_tiny_arena, k_tiny_arena_bytes) orelse
        return error.OutOfMemory;
    defer c.tflm_shim_interpreter_destroy(interp);

    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_err), c.tflm_shim_interpreter_allocate_tensors(interp));
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_err), c.tflm_shim_interpreter_invoke(interp));
}

test "tflm interpreter refuses a graph whose operator is unregistered" {
    const model = c.tflm_shim_build_conv_model(true) orelse return error.OutOfMemory;
    defer c.tflm_shim_model_destroy(model);

    const resolver = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(resolver);
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_ok), c.tflm_shim_resolver_add_conv2d(resolver));

    const interp = c.tflm_shim_interpreter_create(model, resolver, &g_arena, k_arena_bytes) orelse
        return error.OutOfMemory;
    defer c.tflm_shim_interpreter_destroy(interp);

    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_err), c.tflm_shim_interpreter_allocate_tensors(interp));
}

test "tflm interpreter refuses a Vela ethos-u graph off target" {
    try std.testing.expectEqual(@as(?*const anyopaque, null), c.tflm_shim_register_ethosu_ptr());
    try std.testing.expect(c.tflm_shim_ethosu_custom_name() != null);

    const model = c.tflm_shim_build_ethosu_model() orelse return error.OutOfMemory;
    defer c.tflm_shim_model_destroy(model);

    const resolver = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(resolver);
    try registerCpuOps(resolver);

    const interp = c.tflm_shim_interpreter_create(model, resolver, &g_arena, k_arena_bytes) orelse
        return error.OutOfMemory;
    defer c.tflm_shim_interpreter_destroy(interp);

    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_err), c.tflm_shim_interpreter_allocate_tensors(interp));
}
