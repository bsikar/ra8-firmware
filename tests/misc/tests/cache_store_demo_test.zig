// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_cache_store_demo.c`.

const std = @import("std");
const c = @import("special_host_test_compat");
const demo = @import("cache_store_demo");

const k_t_demo_index_cap: u16 = 16;
const k_t_demo_staging_bytes: u32 = 512;
const k_t_demo_scratch_bytes: u32 = 1536;
const k_t_demo_logical: u32 = 128;
const k_t_demo_survivors: u32 = 4;

var s_flash: c.LX_NOR_FLASH = std.mem.zeroes(c.LX_NOR_FLASH);
var s_index: [k_t_demo_index_cap]c.fw_cache_store_entry_t =
    @splat(std.mem.zeroes(c.fw_cache_store_entry_t));
var s_staging: [k_t_demo_staging_bytes]u8 = @splat(0);
var s_scratch: [k_t_demo_scratch_bytes]u8 = @splat(0);

fn tDemoCfg() demo.cache_store_demo_cfg_t {
    return .{
        .nor_flash = @ptrCast(&s_flash),
        .nor_driver_init = &demo.lx.lx_nor_ram_init,
        .index = @ptrCast(&s_index),
        .staging = &s_staging,
        .scratch = &s_scratch,
        .staging_bytes = k_t_demo_staging_bytes,
        .scratch_bytes = k_t_demo_scratch_bytes,
        .logical_sectors = k_t_demo_logical,
        .index_cap = k_t_demo_index_cap,
    };
}

fn internalHostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "cache_store demo end to end" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    demo.lx.lx_nor_ram_wipe();
    const cfg = tDemoCfg();
    var res = std.mem.zeroes(demo.cache_store_demo_result_t);
    try std.testing.expectEqual(c.k_ra8_ok, demo.cache_store_demo_run(&cfg, &res));
    try std.testing.expectEqual(demo.k_cache_store_demo_ok, res.status);
    try std.testing.expectEqual(demo.k_cache_store_demo_stage_persisted, res.last_stage);
    try std.testing.expectEqual(k_t_demo_survivors, res.survivors);
    try std.testing.expect(res.evicted_stayed_gone);
    try std.testing.expect(res.pin_survived);
    try std.testing.expect(res.evicted_key != 0);
}

test "cache_store demo re-runnable" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    demo.lx.lx_nor_ram_wipe();
    const cfg = tDemoCfg();
    var res = std.mem.zeroes(demo.cache_store_demo_result_t);
    try std.testing.expectEqual(c.k_ra8_ok, demo.cache_store_demo_run(&cfg, &res));
    try std.testing.expectEqual(demo.k_cache_store_demo_ok, res.status);
    try std.testing.expectEqual(k_t_demo_survivors, res.survivors);
}

test "cache_store demo arg guards" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    const cfg = tDemoCfg();
    var res = std.mem.zeroes(demo.cache_store_demo_result_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, demo.cache_store_demo_run(null, &res));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, demo.cache_store_demo_run(&cfg, null));
}
