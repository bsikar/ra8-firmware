//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core of the block/frame-size sweep (--sweep-block).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const err = fw_core.err;
extern fn fw_vmem_get(handle: ?*fw_mem.vmem.State, object_id: u32, offset: u64, out_frame: ?*?*anyopaque) callconv(.c) u16;
extern fn fw_vmem_put(handle: ?*fw_mem.vmem.State, page: ?*anyopaque) callconv(.c) u16;
extern fn fw_vmem_stats(handle: ?*const fw_mem.vmem.State, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) callconv(.c) u16;
const internal = @import("internal_types.zig");

const k_cbs_block_512b: u32 = 512;
const k_cbs_block_1kib: u32 = 1024;
const k_cbs_block_4kib: u32 = 4096;
const k_cbs_block_16kib: u32 = 16384;
const k_cbs_block_64kib: u32 = 65536;
const k_cbs_block_256kib: u32 = 262144;
const k_cbs_zlib_level: i32 = 9;

const k_cbs_leg_seq: u8 = 0;
const k_cbs_leg_hot: u8 = 1;
const k_cbs_leg_count: u8 = 2;

const s_cbs_leg_names = [k_cbs_leg_count][*:0]const u8{ "seq", "hot" };

const s_cbs_blocks = [_]u32{
    k_cbs_block_512b,
    k_cbs_block_1kib,
    k_cbs_block_4kib,
    k_cbs_block_16kib,
    k_cbs_block_64kib,
    k_cbs_block_256kib,
};

pub export fn ra8_log_emit_error(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) void {
    _ = tag;
    _ = message;
}

pub export fn ra8_log_emit_error_val(
    tag: ?[*:0]const u8,
    message: ?[*:0]const u8,
    value: u32,
) callconv(.c) void {
    _ = tag;
    _ = message;
    _ = value;
}

fn internalPow2Ceil(v: u32) u32 {
    var p: u32 = 1;
    while (p < v and p < (@as(u32, 1) << 31)) {
        p <<= 1;
    }
    return p;
}

const CbsCache = struct {
    vm: fw_mem.vmem.State = std.mem.zeroes(fw_mem.vmem.State),
    vs: fw_mem.vsource.Registry = std.mem.zeroes(fw_mem.vsource.Registry),
    objs: [1]fw_mem.vsource.Obj = .{std.mem.zeroes(fw_mem.vsource.Obj)},
    meter: internal.cbs_meter_t = std.mem.zeroes(internal.cbs_meter_t),
    frame_mem: [*]u8 = undefined,
    meta: [*]fw_mem.keycache.Cell = undefined,
    keys: [*]fw_mem.vmem.Key = undefined,
    buckets: [*]i32 = undefined,
    frames: u32 = 0,
    object_id: u32 = 0,
};

fn internalCacheClose(cache: *CbsCache) void {
    cache.* = .{};
}

fn internalAlignSize(value: usize) usize {
    const alignment: usize = @alignOf(std.c.max_align_t);
    if (value > std.math.maxInt(usize) - (alignment - 1)) {
        return 0;
    }
    return (value + alignment - 1) & ~(alignment - 1);
}

fn internalWorkspaceTake(config: *internal.cb_sweep_config_t, used: *usize, bytes: usize) ?[*]u8 {
    const ws = config.workspace orelse return null;
    const span = internalAlignSize(bytes);
    if (span == 0 and bytes != 0) {
        return null;
    }
    if (used.* > config.workspace_capacity or span > (config.workspace_capacity - used.*)) {
        return null;
    }
    const result = ws + used.*;
    used.* += span;
    return result;
}

fn internalCacheStorage(
    cache: *CbsCache,
    block_bytes: u32,
    config: *internal.cb_sweep_config_t,
    out_buckets: *u32,
) i32 {
    const backing = config.cache_backing orelse return 1;
    cache.frames = internal.k_cbs_cache_bytes / block_bytes;
    if (cache.frames == 0) {
        cache.frames = 1;
    }
    var buckets = internalPow2Ceil(cache.frames * 2);
    if (buckets < internal.k_cbs_bucket_min) {
        buckets = internal.k_cbs_bucket_min;
    }
    var used = config.workspace_used;
    cache.frame_mem = backing;
    const meta_mem = internalWorkspaceTake(config, &used, @as(usize, cache.frames) * @sizeOf(fw_mem.keycache.Cell));
    const keys_mem = internalWorkspaceTake(config, &used, @as(usize, cache.frames) * @sizeOf(fw_mem.vmem.Key));
    const bucket_mem = internalWorkspaceTake(config, &used, @as(usize, buckets) * @sizeOf(i32));
    config.workspace_required = used;
    const meta_ptr = meta_mem orelse return 1;
    const keys_ptr = keys_mem orelse return 1;
    const bucket_ptr = bucket_mem orelse return 1;
    cache.meta = @ptrCast(@alignCast(meta_ptr));
    cache.keys = @ptrCast(@alignCast(keys_ptr));
    cache.buckets = @ptrCast(@alignCast(bucket_ptr));
    @memset(backing[0..config.cache_capacity], 0);
    @memset(meta_ptr[0 .. @as(usize, cache.frames) * @sizeOf(fw_mem.keycache.Cell)], 0);
    @memset(keys_ptr[0 .. @as(usize, cache.frames) * @sizeOf(fw_mem.vmem.Key)], 0);
    out_buckets.* = buckets;
    return 0;
}

fn internalCacheOpen(
    cache: *CbsCache,
    be: *const internal.cbs_backend_t,
    blob_bytes: u32,
    block_bytes: u32,
    config: *internal.cb_sweep_config_t,
) i32 {
    if (be.read == null or block_bytes == 0 or
        config.cache_backing == null or config.cache_capacity != internal.k_cbs_cache_bytes)
    {
        return 1;
    }
    cache.* = .{};
    var nbuckets: u32 = 0;
    if (internalCacheStorage(cache, block_bytes, config, &nbuckets) != 0) {
        internalCacheClose(cache);
        return 1;
    }
    cache.meter = .{
        .inner = be.read,
        .inner_ctx = be.read_ctx,
        .calls = 0,
        .bytes = 0,
    };
    if (fw_mem.abi.ra8_vsource_init(&cache.vs, &cache.objs, 1) != err.k_ra8_ok) {
        internalCacheClose(cache);
        return 1;
    }
    if (fw_mem.abi.ra8_vsource_add_paged(
        &cache.vs,
        internal.priv_meter_read,
        &cache.meter,
        0,
        blob_bytes,
        &cache.object_id,
    ) != err.k_ra8_ok) {
        internalCacheClose(cache);
        return 1;
    }
    var cfg: fw_mem.vmem.Cfg = std.mem.zeroes(fw_mem.vmem.Cfg);
    cfg.frame_mem = cache.frame_mem;
    cfg.frame_bytes = block_bytes;
    cfg.frame_count = cache.frames;
    cfg.meta = cache.meta;
    cfg.keys = cache.keys;
    cfg.buckets = cache.buckets;
    cfg.bucket_count = nbuckets;
    cfg.loader = fw_mem.vsourceLoader;
    cfg.loader_ctx = &cache.vs;
    if (fw_mem.abi.fw_vmem_init(&cache.vm, &cfg) != err.k_ra8_ok) {
        internalCacheClose(cache);
        return 1;
    }
    return 0;
}

fn internalDrive(
    cache: *CbsCache,
    payload_read: ?fw_mem.vsource.ReadFn,
    payload_ctx: ?*anyopaque,
    n_reads: u64,
    wrap_bytes: u64,
    row: *internal.cbs_row_t,
) i32 {
    const read_fn = payload_read orelse return 1;
    const block: u64 = cache.vm.cfg.frame_bytes;
    if (wrap_bytes == 0 or block == 0) {
        return 1;
    }
    const req: u64 = internal.k_cbs_req_bytes;
    var bad: u64 = 0;
    const t0 = internal.priv_now_ns();
    var i: u64 = 0;
    while (i < n_reads) : (i += 1) {
        const off = (i * req) % wrap_bytes;
        var page: ?*anyopaque = null;
        if (fw_vmem_get(&cache.vm, cache.object_id, off, &page) != err.k_ra8_ok) {
            bad += 1;
            continue;
        }
        const page_ptr = page orelse {
            bad += 1;
            continue;
        };
        const page_bytes: [*]const u8 = @ptrCast(page_ptr);
        const piece = page_bytes + @as(usize, @intCast(off % block));
        var expected: [internal.k_cbs_req_bytes]u8 = undefined;
        if (read_fn(payload_ctx, off, &expected, internal.k_cbs_req_bytes) != err.k_ra8_ok or
            !std.mem.eql(u8, piece[0..internal.k_cbs_req_bytes], &expected))
        {
            bad += 1;
        }
        if (fw_vmem_put(&cache.vm, page) != err.k_ra8_ok) {
            bad += 1;
        }
    }
    row.wall_ns = internal.priv_now_ns() -| t0;
    row.reads = n_reads;
    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    if (fw_vmem_stats(&cache.vm, &hits, &miss, &evic) != err.k_ra8_ok) {
        return 1;
    }
    row.hits = hits;
    row.misses = miss;
    row.evictions = evic;
    return if (bad != 0) 1 else 0;
}

fn internalRunBlock(
    be: *internal.cbs_backend_t,
    payload_read: ?fw_mem.vsource.ReadFn,
    payload_ctx: ?*anyopaque,
    block_bytes: u32,
    rows: [*]internal.cbs_row_t,
    nrows: *u32,
    config: *internal.cb_sweep_config_t,
) i32 {
    if (payload_read == null) {
        return 1;
    }
    const setup_fn = be.setup orelse return 1;
    config.workspace_used = config.workspace_floor;
    if (setup_fn(be, payload_read, payload_ctx, internal.k_cbs_blob_bytes, block_bytes, config) != 0) {
        return 1;
    }
    var rc: i32 = 0;
    var leg: u8 = 0;
    while (leg < k_cbs_leg_count) : (leg += 1) {
        var cache: CbsCache = .{};
        if (internalCacheOpen(&cache, be, internal.k_cbs_blob_bytes, block_bytes, config) != 0) {
            rc = 1;
            break;
        }
        const src0: u64 = if (be.src_bytes) |p| p.* else 0;
        const seq = leg == k_cbs_leg_seq;
        const n: u64 = if (seq)
            (@as(u64, internal.k_cbs_seq_passes) * @as(u64, internal.k_cbs_blob_bytes) / @as(u64, internal.k_cbs_req_bytes))
        else
            internal.k_cbs_hot_reads;
        const wrap: u64 = if (seq) internal.k_cbs_blob_bytes else block_bytes;
        if (nrows.* >= internal.k_cbs_max_rows) {
            internalCacheClose(&cache);
            rc = 1;
            break;
        }
        const row = &rows[nrows.*];
        row.* = std.mem.zeroes(internal.cbs_row_t);
        row.backend = be.name;
        row.leg = s_cbs_leg_names[leg];
        row.block_bytes = block_bytes;
        row.frames = cache.frames;
        row.backing_bytes = be.backing_bytes;
        const drc = internalDrive(&cache, payload_read, payload_ctx, n, wrap, row);
        row.be_calls = cache.meter.calls;
        row.be_bytes = cache.meter.bytes;
        row.src_bytes = if (be.src_bytes) |p| (p.* - src0) else cache.meter.bytes;
        internalCacheClose(&cache);
        if (drc != 0) {
            rc = 1;
            break;
        }
        nrows.* += 1;
        if (internal.priv_print_row(config.output, row) != 0) {
            rc = 1;
            break;
        }
    }
    if (be.teardown) |teardown_fn| {
        teardown_fn(be);
    }
    return rc;
}

fn internalExecute(
    config: *internal.cb_sweep_config_t,
    payload: *internal.cbs_payload_t,
    backends: [*]internal.cbs_backend_t,
    backend_count: u32,
    rows: [*]internal.cbs_row_t,
    row_count: *u32,
) i32 {
    var result: i32 = 0;
    var backend: u32 = 0;
    while (backend < backend_count and result == 0) : (backend += 1) {
        var size: usize = 0;
        while (size < s_cbs_blocks.len and result == 0) : (size += 1) {
            result = internalRunBlock(
                &backends[backend],
                internal.priv_payload_read,
                payload,
                s_cbs_blocks[size],
                rows,
                row_count,
                config,
            );
        }
    }
    return result;
}

fn internalSummary(
    config: *internal.cb_sweep_config_t,
    backends: [*]const internal.cbs_backend_t,
    backend_count: u32,
    rows: [*]const internal.cbs_row_t,
    row_count: u32,
) i32 {
    if (internal.sinkFormat(
        config.output,
        "\n## Summary (payload 8 MiB, cache budget 1 MiB, {d} B reader requests)\n",
        .{internal.k_cbs_req_bytes},
    ) != internal.k_cb_io_ok) {
        return 1;
    }
    var backend: u32 = 0;
    while (backend < backend_count) : (backend += 1) {
        if (internal.priv_print_seq_table(
            config.output,
            rows,
            row_count,
            backends[backend].name,
            &s_cbs_blocks,
            s_cbs_blocks.len,
        ) != 0 or
            internal.priv_print_hot_table(
                config.output,
                rows,
                row_count,
                backends[backend].name,
                &s_cbs_blocks,
                s_cbs_blocks.len,
            ) != 0)
        {
            return 1;
        }
    }
    return internal.priv_print_crossover(config.output, rows, row_count, &s_cbs_blocks, s_cbs_blocks.len);
}

pub fn cb_sweep_block(config_in: ?*internal.cb_sweep_config_t) i32 {
    const config = config_in orelse return 1;
    if (config.workspace == null or
        config.output == null or config.@"error" == null or config.scratch == null)
    {
        return 1;
    }
    config.cache_required = internal.k_cbs_cache_bytes;
    const payload_bytes = internal.priv_payload_workspace_required();
    config.workspace_required = payload_bytes;
    var payload: internal.cbs_payload_t = std.mem.zeroes(internal.cbs_payload_t);
    if (payload_bytes > config.workspace_capacity or
        internal.priv_payload_init(&payload, config.workspace, config.workspace_capacity) != 0)
    {
        return 1;
    }
    config.workspace_floor = internalAlignSize(payload_bytes);
    config.workspace_used = config.workspace_floor;
    if (internal.sinkFormat(config.output, "# Block/frame-size sweep\n\n", .{}) != internal.k_cb_io_ok or
        internal.sinkFormat(
            config.output,
            "payload={d} cache_budget={d} req={d} seq_passes={d} hot_reads={d} zlib_level={d} " ++
                "cache=fw_vmem(SLRU)\n\n",
            .{ internal.k_cbs_blob_bytes, internal.k_cbs_cache_bytes, internal.k_cbs_req_bytes, internal.k_cbs_seq_passes, internal.k_cbs_hot_reads, k_cbs_zlib_level },
        ) != internal.k_cb_io_ok)
    {
        return 1;
    }

    var rows: [internal.k_cbs_max_rows]internal.cbs_row_t = @splat(std.mem.zeroes(internal.cbs_row_t));
    var row_count: u32 = 0;
    var backend_count: u32 = 0;
    const backends = internal.priv_backends(&backend_count);
    var rc = internalExecute(config, &payload, backends, backend_count, &rows, &row_count);
    if (rc == 0) {
        rc = internalSummary(config, backends, backend_count, &rows, row_count);
    }
    if (rc != 0) {
        _ = internal.sinkFormat(
            config.@"error",
            "sweep-block: sweep aborted (cache required={d} supplied={d}; " ++
                "workspace required={d} supplied={d})\n",
            .{ config.cache_required, config.cache_capacity, config.workspace_required, config.workspace_capacity },
        );
    }
    return rc;
}
