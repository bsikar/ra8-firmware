// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `cache_store_demo`.

const std = @import("std");
const c = @import("special_host_api");
const demo = @import("cache_store_demo");

const t_demo_index_cap: u16 = 16;
const t_demo_staging_bytes: u32 = 512;
const t_demo_scratch_bytes: u32 = 1536;
const t_demo_logical: u32 = 128;
const t_demo_survivors: u32 = 4;

var flash: c.LX_NOR_FLASH = .{};
var state_index: [t_demo_index_cap]c.FwCacheStoreEntry =
    @splat(.{});
var state_staging: [t_demo_staging_bytes]u8 = @splat(0);
var state_scratch: [t_demo_scratch_bytes]u8 = @splat(0);

fn tDemoCfg() demo.CacheStoreDemoCfg {
    return .{
        .nor_flash = @ptrCast(&flash),
        .nor_driver_init = &demo.lx.lx_nor_ram_init,
        .index = @ptrCast(&state_index),
        .staging = &state_staging,
        .scratch = &state_scratch,
        .staging_bytes = t_demo_staging_bytes,
        .scratch_bytes = t_demo_scratch_bytes,
        .logical_sectors = t_demo_logical,
        .index_cap = t_demo_index_cap,
    };
}

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "cache_store demo end to end" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    demo.lx.lx_nor_ram_wipe();
    const cfg = tDemoCfg();
    var res: demo.CacheStoreDemoResult = .{};
    try std.testing.expectEqual(c.k_ra8_ok, demo.cache_store_demo_run(&cfg, &res));
    try std.testing.expectEqual(demo.k_cache_store_demo_ok, res.status);
    try std.testing.expectEqual(demo.k_cache_store_demo_stage_persisted, res.last_stage);
    try std.testing.expectEqual(t_demo_survivors, res.survivors);
    try std.testing.expect(res.evicted_stayed_gone);
    try std.testing.expect(res.pin_survived);
    try std.testing.expect(res.evicted_key != 0);
}

test "cache_store demo re-runnable" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    demo.lx.lx_nor_ram_wipe();
    const cfg = tDemoCfg();
    var res: demo.CacheStoreDemoResult = .{};
    try std.testing.expectEqual(c.k_ra8_ok, demo.cache_store_demo_run(&cfg, &res));
    try std.testing.expectEqual(demo.k_cache_store_demo_ok, res.status);
    try std.testing.expectEqual(t_demo_survivors, res.survivors);
}

test "cache_store demo arg guards" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    const cfg = tDemoCfg();
    var res: demo.CacheStoreDemoResult = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, demo.cache_store_demo_run(null, &res));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, demo.cache_store_demo_run(&cfg, null));
}
