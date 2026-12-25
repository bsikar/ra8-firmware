//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed ThreadX byte-pool allocator, message queues, and host ThreadX shim owner.

const std = @import("std");
const abi = @import("esp_hosted_types");
const tx = @import("esp_hosted_tx");

// On host tests, this translation unit owns the single fake-kernel state object.
const host_shim_owner = if (!tx.is_freestanding) struct {
    pub export var g_ra8_esp_hosted_tx_shim: tx.TxShimState = .{};
} else struct {};
comptime {
    _ = host_shim_owner;
}

const mem_tag: [*:0]const u8 = "ESPH_MEM";
const hdr_bytes: usize = 16;
const hdr_magic: u32 = 0x52384D42;
const align_none: usize = 1;
const align_max: usize = 64;
const alloc_max: usize = 8192;
const queue_words_max: u32 = 16;
const queue_word_bytes: u32 = 4;
const queue_elems_max: u32 = 64;
const max_queues: usize = abi.k_ra8_esp_hosted_max_queues;
const pool_bytes: usize = abi.k_ra8_esp_hosted_pool_bytes;
const queue_pool_bytes: usize = abi.k_ra8_esp_hosted_queue_pool_bytes;

const AllocHdr = extern struct {
    base: ?*anyopaque,
    magic: u32,
    size: u32,
};

comptime {
    std.debug.assert(@sizeOf(AllocHdr) <= hdr_bytes);
}

const QueueSlot = struct {
    cb: tx.TxQueue = .{},
    storage: ?*anyopaque = null,
    enqueued: u32 = 0,
    used: bool = false,
};

const PoolState = struct {
    transport: tx.TxBytePool = .{},
    queue_pool: tx.TxBytePool = .{},
    queues: [max_queues]QueueSlot = @splat(.{}),
    ready: bool = false,
};

var pool_state: PoolState = .{};
var transport_mem: [pool_bytes]u8 align(align_max) = @splat(0);
var queue_mem: [queue_pool_bytes]u8 align(align_max) = @splat(0);
var tx_name_esph_buf: [8:0]tx.CHAR = "esph_buf".*;
var tx_name_esph_q: [6:0]tx.CHAR = "esph_q".*;

pub export fn priv_ra8_esp_hosted_rtos_pool_init() callconv(.c) abi.ra8_err_t {
    if (pool_state.ready) {
        abi.ra8_log_emit_error(mem_tag, "pool already initialised");
        return abi.k_ra8_err_invalid_state;
    }
    pool_state = .{};
    if (tx.bytePoolCreate(
        &pool_state.transport,
        &tx_name_esph_buf,
        &transport_mem,
        @as(tx.ULONG, @intCast(transport_mem.len)),
    ) != tx.TX_SUCCESS) {
        abi.ra8_log_emit_error(mem_tag, "transport byte pool refused");
        return abi.k_ra8_err_rtos_error;
    }
    if (tx.bytePoolCreate(
        &pool_state.queue_pool,
        &tx_name_esph_q,
        &queue_mem,
        @as(tx.ULONG, @intCast(queue_mem.len)),
    ) != tx.TX_SUCCESS) {
        _ = tx.bytePoolDelete(&pool_state.transport);
        pool_state = .{};
        abi.ra8_log_emit_error(mem_tag, "queue byte pool refused");
        return abi.k_ra8_err_rtos_error;
    }
    pool_state.ready = true;
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_rtos_pool_deinit() callconv(.c) abi.ra8_err_t {
    if (!pool_state.ready) {
        abi.ra8_log_emit_error(mem_tag, "pool not initialised");
        return abi.k_ra8_err_not_initialized;
    }
    var worst: abi.ra8_err_t = abi.k_ra8_ok;
    for (&pool_state.queues) |*q| {
        if (!q.used) continue;
        if (tx.queueDelete(&q.cb) != tx.TX_SUCCESS) worst = abi.k_ra8_err_rtos_error;
        if (tx.byteRelease(q.storage) != tx.TX_SUCCESS) worst = abi.k_ra8_err_rtos_error;
        q.used = false;
    }
    if (tx.bytePoolDelete(&pool_state.queue_pool) != tx.TX_SUCCESS) worst = abi.k_ra8_err_rtos_error;
    if (tx.bytePoolDelete(&pool_state.transport) != tx.TX_SUCCESS) worst = abi.k_ra8_err_rtos_error;
    pool_state = .{};
    return worst;
}

pub export fn priv_ra8_esp_hosted_rtos_pool_stats(
    out_available: ?*u32,
    out_fragments: ?*u32,
) callconv(.c) void {
    var available: tx.ULONG = 0;
    var fragments: tx.ULONG = 0;
    if (pool_state.ready) {
        _ = tx.bytePoolInfoGet(&pool_state.transport, &available, &fragments);
    }
    if (out_available) |ptr| ptr.* = @intCast(available);
    if (out_fragments) |ptr| ptr.* = @intCast(fragments);
}

pub export fn priv_ra8_esp_hosted_rtos_alloc(size: usize, align_val: usize) callconv(.c) ?*anyopaque {
    if (!pool_state.ready) return null;
    if (size == 0 or size > alloc_max) return null;
    if (align_val == 0 or align_val > align_max or (align_val & (align_val - 1)) != 0) return null;

    var base_opt: ?*anyopaque = null;
    const total: tx.ULONG = @intCast(size + hdr_bytes + align_val - 1);
    if (tx.byteAllocate(&pool_state.transport, &base_opt, total, tx.TX_NO_WAIT) != tx.TX_SUCCESS or base_opt == null) {
        return null;
    }
    const raw: usize = @intFromPtr(base_opt.?) + hdr_bytes;
    const aligned: usize = (raw + align_val - 1) & ~(align_val - 1);
    const hdr = AllocHdr{
        .base = base_opt,
        .magic = hdr_magic,
        .size = @intCast(size),
    };
    const dst: [*]u8 = @ptrFromInt(aligned - hdr_bytes);
    @memcpy(dst[0..@sizeOf(AllocHdr)], std.mem.asBytes(&hdr));
    return @ptrFromInt(aligned);
}

pub export fn priv_ra8_esp_hosted_rtos_release(ptr_opt: ?*anyopaque) callconv(.c) abi.ra8_err_t {
    const ptr = ptr_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "release of a null pointer");
        return abi.k_ra8_err_null_ptr;
    };
    const addr = @intFromPtr(ptr);
    if (addr < hdr_bytes) {
        abi.ra8_log_emit_error(mem_tag, "release of a pointer this port never handed out");
        return abi.k_ra8_err_invalid_arg;
    }
    var hdr: AllocHdr = undefined;
    const hdr_ptr: [*]u8 = @ptrFromInt(addr - hdr_bytes);
    @memcpy(std.mem.asBytes(&hdr), hdr_ptr[0..@sizeOf(AllocHdr)]);
    if (hdr.magic != hdr_magic) {
        abi.ra8_log_emit_error(mem_tag, "release of a pointer this port never handed out");
        return abi.k_ra8_err_invalid_arg;
    }
    var cleared = hdr;
    cleared.magic = 0;
    @memcpy(hdr_ptr[0..@sizeOf(AllocHdr)], std.mem.asBytes(&cleared));
    if (tx.byteRelease(hdr.base) != tx.TX_SUCCESS) return abi.k_ra8_err_rtos_error;
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_rtos_block_size(
    ptr_opt: ?*const anyopaque,
    out_size_opt: ?*usize,
) callconv(.c) abi.ra8_err_t {
    const ptr = ptr_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "block_size of a null pointer");
        return abi.k_ra8_err_null_ptr;
    };
    const out_size = out_size_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "out_size is NULL");
        return abi.k_ra8_err_null_ptr;
    };
    const addr = @intFromPtr(ptr);
    if (addr < hdr_bytes) return abi.k_ra8_err_invalid_arg;
    var hdr: AllocHdr = undefined;
    const src: [*]const u8 = @ptrFromInt(addr - hdr_bytes);
    @memcpy(std.mem.asBytes(&hdr), src[0..@sizeOf(AllocHdr)]);
    if (hdr.magic != hdr_magic) return abi.k_ra8_err_invalid_arg;
    out_size.* = hdr.size;
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_rtos_queue_words(item_bytes: u32) callconv(.c) u32 {
    if (item_bytes == 0 or item_bytes > queue_words_max * queue_word_bytes) return 0;
    return (item_bytes + (queue_word_bytes - 1)) / queue_word_bytes;
}

fn hMemcpy(dest_opt: ?*anyopaque, src_opt: ?*const anyopaque, size: u32) callconv(.c) ?*anyopaque {
    const dest = dest_opt orelse return null;
    const src = src_opt orelse return null;
    const d: [*]u8 = @ptrCast(dest);
    const s: [*]const u8 = @ptrCast(src);
    @memcpy(d[0..size], s[0..size]);
    return dest;
}

fn hMemset(buf_opt: ?*anyopaque, val: i32, len: usize) callconv(.c) ?*anyopaque {
    const buf = buf_opt orelse return null;
    const b: [*]u8 = @ptrCast(buf);
    @memset(b[0..len], @truncate(@as(u32, @bitCast(val))));
    return buf;
}

fn hMalloc(size: usize) callconv(.c) ?*anyopaque {
    return priv_ra8_esp_hosted_rtos_alloc(size, align_none);
}

fn hCalloc(blk_no: usize, size: usize) callconv(.c) ?*anyopaque {
    if (blk_no == 0 or size == 0) return null;
    if (blk_no > alloc_max / size) return null;
    const total = blk_no * size;
    const p = priv_ra8_esp_hosted_rtos_alloc(total, align_none) orelse return null;
    const bytes: [*]u8 = @ptrCast(p);
    @memset(bytes[0..total], 0);
    return p;
}

fn hFree(ptr: ?*anyopaque) callconv(.c) void {
    _ = priv_ra8_esp_hosted_rtos_release(ptr);
}

fn hRealloc(mem_opt: ?*anyopaque, newsize: usize) callconv(.c) ?*anyopaque {
    const mem = mem_opt orelse return priv_ra8_esp_hosted_rtos_alloc(newsize, align_none);
    if (newsize == 0) {
        _ = priv_ra8_esp_hosted_rtos_release(mem);
        return null;
    }
    var oldsize: usize = 0;
    if (priv_ra8_esp_hosted_rtos_block_size(mem, &oldsize) != abi.k_ra8_ok) return null;
    const fresh = priv_ra8_esp_hosted_rtos_alloc(newsize, align_none) orelse return null;
    const dst: [*]u8 = @ptrCast(fresh);
    const src: [*]const u8 = @ptrCast(mem);
    const n = @min(oldsize, newsize);
    @memcpy(dst[0..n], src[0..n]);
    _ = priv_ra8_esp_hosted_rtos_release(mem);
    return fresh;
}

fn hMallocAlign(size: usize, align_val: usize) callconv(.c) ?*anyopaque {
    return priv_ra8_esp_hosted_rtos_alloc(size, align_val);
}

fn hFreeAlign(ptr: ?*anyopaque) callconv(.c) void {
    _ = priv_ra8_esp_hosted_rtos_release(ptr);
}

fn findQueueSlot(handle_opt: ?*const anyopaque) ?*QueueSlot {
    const handle = handle_opt orelse return null;
    if (!pool_state.ready) return null;
    for (&pool_state.queues) |*q| {
        if (handle == @as(?*const anyopaque, @ptrCast(q)) and q.used) return q;
    }
    return null;
}

fn hCreateQueue(qnum_elem: u32, qitem_size: u32) callconv(.c) ?*anyopaque {
    const words = priv_ra8_esp_hosted_rtos_queue_words(qitem_size);
    if (!pool_state.ready or words == 0) return null;
    if (qnum_elem == 0 or qnum_elem > queue_elems_max) return null;

    for (&pool_state.queues) |*q| {
        if (q.used) continue;
        var ring: ?*anyopaque = null;
        const bytes: tx.ULONG = @intCast(qnum_elem * words * queue_word_bytes);
        if (tx.byteAllocate(&pool_state.queue_pool, &ring, bytes, tx.TX_NO_WAIT) != tx.TX_SUCCESS) {
            return null;
        }
        if (tx.queueCreate(&q.cb, &tx_name_esph_q, @as(tx.UINT, @intCast(words)), ring, bytes) != tx.TX_SUCCESS) {
            _ = tx.byteRelease(ring);
            return null;
        }
        q.storage = ring;
        q.enqueued = 0;
        q.used = true;
        return q;
    }
    abi.ra8_log_emit_error(mem_tag, "queue table exhausted");
    return null;
}

fn hQueueItem(queue_handle: ?*anyopaque, item_opt: ?*anyopaque, timeout: i32) callconv(.c) i32 {
    const slot = findQueueSlot(queue_handle) orelse return abi.RET_INVALID;
    const item = item_opt orelse return abi.RET_INVALID;
    const ticks: tx.ULONG = @intCast(abi.priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout));
    const rc = tx.queueSend(&slot.cb, item, ticks);
    if (rc == tx.TX_SUCCESS) {
        slot.enqueued += 1;
        return abi.RET_OK;
    }
    return if (rc == tx.TX_QUEUE_FULL) abi.RET_FAIL_TIMEOUT else abi.RET_FAIL;
}

fn hDequeueItem(queue_handle: ?*anyopaque, item_opt: ?*anyopaque, timeout: i32) callconv(.c) i32 {
    const slot = findQueueSlot(queue_handle) orelse return abi.RET_INVALID;
    const item = item_opt orelse return abi.RET_INVALID;
    const ticks: tx.ULONG = @intCast(abi.priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout));
    const rc = tx.queueReceive(&slot.cb, item, ticks);
    if (rc == tx.TX_SUCCESS) {
        if (slot.enqueued > 0) slot.enqueued -= 1;
        return abi.RET_OK;
    }
    return if (rc == tx.TX_QUEUE_EMPTY) abi.RET_FAIL_TIMEOUT else abi.RET_FAIL;
}

fn hQueueMsgWaiting(queue_handle: ?*anyopaque) callconv(.c) i32 {
    const slot = findQueueSlot(queue_handle) orelse return abi.RET_INVALID;
    return @intCast(slot.enqueued);
}

fn hResetQueue(queue_handle: ?*anyopaque) callconv(.c) i32 {
    const slot = findQueueSlot(queue_handle) orelse return abi.RET_INVALID;
    if (tx.queueFlush(&slot.cb) != tx.TX_SUCCESS) return abi.RET_FAIL;
    slot.enqueued = 0;
    return abi.RET_OK;
}

fn hDestroyQueue(queue_handle: ?*anyopaque) callconv(.c) i32 {
    const slot = findQueueSlot(queue_handle) orelse return abi.RET_INVALID;
    var rc: i32 = abi.RET_OK;
    if (tx.queueDelete(&slot.cb) != tx.TX_SUCCESS) rc = abi.RET_FAIL;
    if (tx.byteRelease(slot.storage) != tx.TX_SUCCESS) rc = abi.RET_FAIL;
    slot.storage = null;
    slot.enqueued = 0;
    slot.used = false;
    return rc;
}

pub export fn priv_ra8_esp_hosted_rtos_bind_pool(out_opt: ?*abi.HostedOsiFuncs) callconv(.c) abi.ra8_err_t {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "vtable is NULL");
        return abi.k_ra8_err_null_ptr;
    };
    out._h_memcpy = hMemcpy;
    out._h_memset = hMemset;
    out._h_malloc = hMalloc;
    out._h_calloc = hCalloc;
    out._h_free = hFree;
    out._h_realloc = hRealloc;
    out._h_malloc_align = hMallocAlign;
    out._h_free_align = hFreeAlign;
    out._h_create_queue = hCreateQueue;
    out._h_queue_item = hQueueItem;
    out._h_dequeue_item = hDequeueItem;
    out._h_queue_msg_waiting = hQueueMsgWaiting;
    out._h_reset_queue = hResetQueue;
    out._h_destroy_queue = hDestroyQueue;
    return abi.k_ra8_ok;
}

const test_stubs = if (@import("builtin").is_test) struct {
    pub export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
    pub export fn priv_ra8_esp_hosted_rtos_ms_to_ticks(ms: i32) callconv(.c) u32 {
        return if (ms <= 0) 0 else @intCast(ms);
    }
} else struct {};
comptime {
    _ = test_stubs;
}

test "adversarial rtos_pool: queue_words resists u32 overflow and block_size rejects sub-header pointers" {
    try std.testing.expectEqual(@as(u32, 0), priv_ra8_esp_hosted_rtos_queue_words(0));
    try std.testing.expectEqual(@as(u32, 1), priv_ra8_esp_hosted_rtos_queue_words(1));
    try std.testing.expectEqual(@as(u32, 16), priv_ra8_esp_hosted_rtos_queue_words(64));
    try std.testing.expectEqual(@as(u32, 0), priv_ra8_esp_hosted_rtos_queue_words(65));
    try std.testing.expectEqual(@as(u32, 0), priv_ra8_esp_hosted_rtos_queue_words(0xFFFF_FFFD));
    try std.testing.expectEqual(@as(u32, 0), priv_ra8_esp_hosted_rtos_queue_words(0xFFFF_FFFF));

    var sz: usize = 999;
    try std.testing.expectEqual(
        abi.k_ra8_err_invalid_arg,
        priv_ra8_esp_hosted_rtos_block_size(@ptrFromInt(4), &sz),
    );
    try std.testing.expectEqual(@as(usize, 999), sz);
}
