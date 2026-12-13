// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_tflm_op_subset.cc`.

const std = @import("std");
const c = @import("c");

test "tflm vendored builtins resolve with a live invoke" {
    const r = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(r);

    try std.testing.expectEqual(
        @as(u32, c.k_tflm_shim_vendored_builtin_cnt),
        c.tflm_shim_resolver_add_vendored_builtins(r),
    );

    const subset = [c.k_tflm_shim_vendored_builtin_cnt]i32{
        c.k_tflm_shim_op_conv_2d,
        c.k_tflm_shim_op_depthwise_conv_2d,
        c.k_tflm_shim_op_fully_connected,
        c.k_tflm_shim_op_add,
        c.k_tflm_shim_op_mul,
        c.k_tflm_shim_op_reshape,
        c.k_tflm_shim_op_softmax,
        c.k_tflm_shim_op_average_pool_2d,
        c.k_tflm_shim_op_max_pool_2d,
    };

    for (subset) |op| {
        const info = c.tflm_shim_resolver_find_builtin(r, op);
        try std.testing.expect(info.found);
        try std.testing.expect(info.has_invoke);
        try std.testing.expectEqual(op, info.builtin_code);
    }
}

test "tflm MAX_POOL_2D is registrable from the vendored pooling kernel" {
    var max_pool_invoke: ?*const anyopaque = null;
    var avg_pool_invoke: ?*const anyopaque = null;
    c.tflm_shim_get_pooling_invoke_ptrs(&max_pool_invoke, &avg_pool_invoke);

    try std.testing.expect(max_pool_invoke != null);
    try std.testing.expect(avg_pool_invoke != null);
    try std.testing.expect(max_pool_invoke != avg_pool_invoke);
}

test "tflm a builtin outside the vendored subset does not resolve" {
    const r = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(r);

    try std.testing.expectEqual(
        @as(u32, c.k_tflm_shim_vendored_builtin_cnt),
        c.tflm_shim_resolver_add_vendored_builtins(r),
    );

    try std.testing.expect(!c.tflm_shim_resolver_find_builtin(r, c.k_tflm_shim_op_logistic).found);
    try std.testing.expect(!c.tflm_shim_resolver_find_builtin(r, c.k_tflm_shim_op_concatenation).found);
    try std.testing.expect(!c.tflm_shim_resolver_find_builtin(r, c.k_tflm_shim_op_quantize).found);
}

test "tflm the ethos-u custom op registers under the published name" {
    const name = c.tflm_shim_ethosu_custom_name();
    try std.testing.expect(name != null);

    const r = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(r);

    try std.testing.expectEqual(
        @as(i32, c.k_tflm_shim_ok),
        c.tflm_shim_resolver_add_custom_fake_ethosu(r, name, false),
    );

    const info = c.tflm_shim_resolver_find_custom(r, name);
    try std.testing.expect(info.found);
    try std.testing.expect(info.is_fake_ethosu_invoke);
    try std.testing.expectEqual(@as(i32, c.k_tflm_shim_op_custom), info.builtin_code);
    try std.testing.expect(info.custom_name != null);
    try std.testing.expectEqual(@intFromPtr(name), @intFromPtr(info.custom_name));
}

test "tflm an unregistered custom name does not resolve" {
    const r = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(r);

    try std.testing.expectEqual(
        @as(i32, c.k_tflm_shim_ok),
        c.tflm_shim_resolver_add_custom_fake_ethosu(r, c.tflm_shim_ethosu_custom_name(), false),
    );
    try std.testing.expect(!c.tflm_shim_resolver_find_custom(r, "ethos-u-v2").found);
    try std.testing.expect(!c.tflm_shim_resolver_find_custom(r, "TFLite_Detection_PostProcess").found);
}

test "tflm registering the ethos-u op twice is refused" {
    const r = c.tflm_shim_resolver_create() orelse return error.OutOfMemory;
    defer c.tflm_shim_resolver_destroy(r);

    const name = c.tflm_shim_ethosu_custom_name();
    try std.testing.expectEqual(
        @as(i32, c.k_tflm_shim_ok),
        c.tflm_shim_resolver_add_custom_fake_ethosu(r, name, false),
    );
    try std.testing.expectEqual(
        @as(i32, c.k_tflm_shim_err),
        c.tflm_shim_resolver_add_custom_fake_ethosu(r, name, true),
    );

    const info = c.tflm_shim_resolver_find_custom(r, name);
    try std.testing.expect(info.found);
    try std.testing.expect(info.is_fake_ethosu_invoke);
}

test "tflm Register_ETHOSU yields nothing on a device with no NPU" {
    try std.testing.expectEqual(@as(?*const anyopaque, null), c.tflm_shim_register_ethosu_ptr());
    try std.testing.expect(c.tflm_shim_ethosu_custom_name() != null);
    try std.testing.expectEqual(@as(i32, 0), c.tflm_shim_fake_ethosu_invoke_calls());
}
