//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed `fw_rtos` byte-pool allocator and message queues.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");
const rtos_ops = @import("esp_hosted_rtos_ops.zig");

const mem_tag: [:0]const u8 = "ESPH_MEM";
const hdr_bytes: usize = 16;
const hdr_magic: u32 = 0x52384D42;
const align_none: usize = 1;
const align_max: usize = 64;
const alloc_max: usize = 8192;
const queue_words_max: u32 = 16;
const queue_word_bytes: u32 = 4;
const queue_elems_max: u32 = 64;
const max_queues: usize = abi.ra8_esp_hosted_max_queues;
const pool_bytes: usize = abi.ra8_esp_hosted_pool_bytes;
const queue_pool_bytes: usize = abi.ra8_esp_hosted_queue_pool_bytes;

const AllocHdr = extern struct {
    base: ?*anyopaque,
    magic: u32,
    size: u32,
};

comptime {
    std.debug.assert(@sizeOf(AllocHdr) <= hdr_bytes);
}

const QueueSlot = struct {
    cb: rtos_ops.RtosQueue = .{},
    storage: ?*anyopaque = null,
    enqueued: u32 = 0,
    used: bool = false,
};

const PoolState = struct {
    transport: rtos_ops.RtosBytePool = .{},
    queue_pool: rtos_ops.RtosBytePool = .{},
    queues: [max_queues]QueueSlot = @splat(.{}),
    ready: bool = false,
};

var pool_state: PoolState = .{};
var transport_mem: [pool_bytes]u8 align(align_max) = @splat(0);
var queue_mem: [queue_pool_bytes]u8 align(align_max) = @splat(0);

pub fn rtosPoolInit() abi.Ra8Err {
    if (pool_state.ready) {
        abi.ra8_log_emit_error(mem_tag, "pool already initialised");
        return abi.invalid_state;
    }
    pool_state = .{};
    if (rtos_ops.bytePoolCreate(
        &pool_state.transport,
        &transport_mem,
        @intCast(transport_mem.len),
    ) != rtos_ops.status_ok) {
        abi.ra8_log_emit_error(mem_tag, "transport byte pool refused");
        return abi.rtos_error;
    }
    if (rtos_ops.bytePoolCreate(
        &pool_state.queue_pool,
        &queue_mem,
        @intCast(queue_mem.len),
    ) != rtos_ops.status_ok) {
        _ = rtos_ops.bytePoolDelete(&pool_state.transport);
        pool_state = .{};
        abi.ra8_log_emit_error(mem_tag, "queue byte pool refused");
        return abi.rtos_error;
    }
    pool_state.ready = true;
    return abi.ok;
}

pub fn rtosPoolDeinit() abi.Ra8Err {
    if (!pool_state.ready) {
        abi.ra8_log_emit_error(mem_tag, "pool not initialised");
        return abi.not_initialized;
    }
    var worst: abi.Ra8Err = abi.ok;
    for (&pool_state.queues) |*q| {
        if (!q.used) continue;
        if (rtos_ops.queueDelete(&q.cb) != rtos_ops.status_ok) worst = abi.rtos_error;
        if (rtos_ops.byteRelease(q.storage) != rtos_ops.status_ok) worst = abi.rtos_error;
        q.used = false;
    }
    if (rtos_ops.bytePoolDelete(&pool_state.queue_pool) != rtos_ops.status_ok) worst = abi.rtos_error;
    if (rtos_ops.bytePoolDelete(&pool_state.transport) != rtos_ops.status_ok) worst = abi.rtos_error;
    pool_state = .{};
    return worst;
}

pub fn rtosPoolStats(
    out_available: ?*u32,
    out_fragments: ?*u32,
) void {
    var available: rtos_ops.Word = 0;
    var fragments: rtos_ops.Word = 0;
    if (pool_state.ready) {
        _ = rtos_ops.bytePoolInfoGet(&pool_state.transport, &available, &fragments);
    }
    if (out_available) |ptr| ptr.* = @intCast(available);
    if (out_fragments) |ptr| ptr.* = @intCast(fragments);
}

pub fn rtosAlloc(size: usize, align_val: usize) ?*anyopaque {
    if (!pool_state.ready) return null;
    if (size == 0 or size > alloc_max) return null;
    if (align_val == 0 or align_val > align_max or (align_val & (align_val - 1)) != 0) return null;

    var base_opt: ?*anyopaque = null;
    const total: rtos_ops.Word = @intCast(size + hdr_bytes + align_val - 1);
    if (rtos_ops.byteAllocate(&pool_state.transport, &base_opt, total, rtos_ops.wait_none) != rtos_ops.status_ok or base_opt == null) {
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

pub fn rtosRelease(ptr_opt: ?*anyopaque) abi.Ra8Err {
    const ptr = ptr_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "release of a null pointer");
        return abi.null_ptr;
    };
    const addr = @intFromPtr(ptr);
    if (addr < hdr_bytes) {
        abi.ra8_log_emit_error(mem_tag, "release of a pointer this port never handed out");
        return abi.invalid_arg;
    }
    var hdr: AllocHdr = undefined;
    const hdr_ptr: [*]u8 = @ptrFromInt(addr - hdr_bytes);
    @memcpy(std.mem.asBytes(&hdr), hdr_ptr[0..@sizeOf(AllocHdr)]);
    if (hdr.magic != hdr_magic) {
        abi.ra8_log_emit_error(mem_tag, "release of a pointer this port never handed out");
        return abi.invalid_arg;
    }
    var cleared = hdr;
    cleared.magic = 0;
    @memcpy(hdr_ptr[0..@sizeOf(AllocHdr)], std.mem.asBytes(&cleared));
    if (rtos_ops.byteRelease(hdr.base) != rtos_ops.status_ok) return abi.rtos_error;
    return abi.ok;
}

pub fn rtosBlockSize(
    ptr_opt: ?*const anyopaque,
    out_size_opt: ?*usize,
) abi.Ra8Err {
    const ptr = ptr_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "block_size of a null pointer");
        return abi.null_ptr;
    };
    const out_size = out_size_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "out_size is NULL");
        return abi.null_ptr;
    };
    const addr = @intFromPtr(ptr);
    if (addr < hdr_bytes) return abi.invalid_arg;
    var hdr: AllocHdr = undefined;
    const src: [*]const u8 = @ptrFromInt(addr - hdr_bytes);
    @memcpy(std.mem.asBytes(&hdr), src[0..@sizeOf(AllocHdr)]);
    if (hdr.magic != hdr_magic) return abi.invalid_arg;
    out_size.* = hdr.size;
    return abi.ok;
}

pub fn rtosQueueWords(item_bytes: u32) u32 {
    if (item_bytes == 0 or item_bytes > queue_words_max * queue_word_bytes) return 0;
    return (item_bytes + (queue_word_bytes - 1)) / queue_word_bytes;
}

fn hMemcpy(dest_opt: ?*anyopaque, src_opt: ?*const anyopaque, size: u32) ?*anyopaque {
    const dest = dest_opt orelse return null;
    const src = src_opt orelse return null;
    const d: [*]u8 = @ptrCast(dest);
    const s: [*]const u8 = @ptrCast(src);
    @memcpy(d[0..size], s[0..size]);
    return dest;
}

fn hMemset(buf_opt: ?*anyopaque, val: i32, len: usize) ?*anyopaque {
    const buf = buf_opt orelse return null;
    const b: [*]u8 = @ptrCast(buf);
    @memset(b[0..len], @truncate(@as(u32, @bitCast(val))));
    return buf;
}

fn hMalloc(size: usize) ?*anyopaque {
    return rtosAlloc(size, align_none);
}

fn hCalloc(blk_no: usize, size: usize) ?*anyopaque {
    if (blk_no == 0 or size == 0) return null;
    if (blk_no > alloc_max / size) return null;
    const total = blk_no * size;
    const p = rtosAlloc(total, align_none) orelse return null;
    const bytes: [*]u8 = @ptrCast(p);
    @memset(bytes[0..total], 0);
    return p;
}

fn hFree(ptr: ?*anyopaque) void {
    _ = rtosRelease(ptr);
}

fn hRealloc(mem_opt: ?*anyopaque, newsize: usize) ?*anyopaque {
    const mem = mem_opt orelse return rtosAlloc(newsize, align_none);
    if (newsize == 0) {
        _ = rtosRelease(mem);
        return null;
    }
    var oldsize: usize = 0;
    if (rtosBlockSize(mem, &oldsize) != abi.ok) return null;
    const fresh = rtosAlloc(newsize, align_none) orelse return null;
    const dst: [*]u8 = @ptrCast(fresh);
    const src: [*]const u8 = @ptrCast(mem);
    const n = @min(oldsize, newsize);
    @memcpy(dst[0..n], src[0..n]);
    _ = rtosRelease(mem);
    return fresh;
}

fn hMallocAlign(size: usize, align_val: usize) ?*anyopaque {
    return rtosAlloc(size, align_val);
}

fn hFreeAlign(ptr: ?*anyopaque) void {
    _ = rtosRelease(ptr);
}

fn findQueueSlot(handle_opt: ?*const anyopaque) ?*QueueSlot {
    const handle = handle_opt orelse return null;
    if (!pool_state.ready) return null;
    for (&pool_state.queues) |*q| {
        if (handle == @as(?*const anyopaque, @ptrCast(q)) and q.used) return q;
    }
    return null;
}

fn hCreateQueue(qnum_elem: u32, qitem_size: u32) ?*anyopaque {
    const words = rtosQueueWords(qitem_size);
    if (!pool_state.ready or words == 0) return null;
    if (qnum_elem == 0 or qnum_elem > queue_elems_max) return null;

    for (&pool_state.queues) |*q| {
        if (q.used) continue;
        var ring: ?*anyopaque = null;
        const bytes: rtos_ops.Word = @intCast(qnum_elem * words * queue_word_bytes);
        if (rtos_ops.byteAllocate(&pool_state.queue_pool, &ring, bytes, rtos_ops.wait_none) != rtos_ops.status_ok) {
            return null;
        }
        if (rtos_ops.queueCreate(&q.cb, words, ring, bytes) != rtos_ops.status_ok) {
            _ = rtos_ops.byteRelease(ring);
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

fn queueItemImpl(queue_handle: ?*anyopaque, item_opt: ?*anyopaque, timeout: i32) abi.OsiError!void {
    const slot = findQueueSlot(queue_handle) orelse return error.InvalidArg;
    const item = item_opt orelse return error.InvalidArg;
    const ticks: rtos_ops.Word = @intCast(abi.rtosMsToTicks(timeout));
    rtos_ops.checkStatus(rtos_ops.queueSend(&slot.cb, item, ticks)) catch |err| switch (err) {
        error.QueueFull => return error.Timeout,
        else => return error.Failed,
    };
    slot.enqueued += 1;
}

fn hQueueItem(queue_handle: ?*anyopaque, item_opt: ?*anyopaque, timeout: i32) i32 {
    return abi.osiResult(queueItemImpl(queue_handle, item_opt, timeout));
}

fn dequeueItemImpl(queue_handle: ?*anyopaque, item_opt: ?*anyopaque, timeout: i32) abi.OsiError!void {
    const slot = findQueueSlot(queue_handle) orelse return error.InvalidArg;
    const item = item_opt orelse return error.InvalidArg;
    const ticks: rtos_ops.Word = @intCast(abi.rtosMsToTicks(timeout));
    rtos_ops.checkStatus(rtos_ops.queueReceive(&slot.cb, item, ticks)) catch |err| switch (err) {
        error.QueueEmpty => return error.Timeout,
        else => return error.Failed,
    };
    if (slot.enqueued > 0) slot.enqueued -= 1;
}

fn hDequeueItem(queue_handle: ?*anyopaque, item_opt: ?*anyopaque, timeout: i32) i32 {
    return abi.osiResult(dequeueItemImpl(queue_handle, item_opt, timeout));
}

fn queueMsgWaitingImpl(queue_handle: ?*anyopaque) abi.OsiError!i32 {
    const slot = findQueueSlot(queue_handle) orelse return error.InvalidArg;
    return @intCast(slot.enqueued);
}

fn hQueueMsgWaiting(queue_handle: ?*anyopaque) i32 {
    return abi.osiValue(queueMsgWaitingImpl(queue_handle));
}

fn resetQueueImpl(queue_handle: ?*anyopaque) abi.OsiError!void {
    const slot = findQueueSlot(queue_handle) orelse return error.InvalidArg;
    rtos_ops.checkStatus(rtos_ops.queueFlush(&slot.cb)) catch return error.Failed;
    slot.enqueued = 0;
}

fn hResetQueue(queue_handle: ?*anyopaque) i32 {
    return abi.osiResult(resetQueueImpl(queue_handle));
}

fn destroyQueueImpl(queue_handle: ?*anyopaque) abi.OsiError!void {
    const slot = findQueueSlot(queue_handle) orelse return error.InvalidArg;
    var failed = false;
    rtos_ops.checkStatus(rtos_ops.queueDelete(&slot.cb)) catch {
        failed = true;
    };
    rtos_ops.checkStatus(rtos_ops.byteRelease(slot.storage)) catch {
        failed = true;
    };
    slot.storage = null;
    slot.enqueued = 0;
    slot.used = false;
    if (failed) return error.Failed;
}

fn hDestroyQueue(queue_handle: ?*anyopaque) i32 {
    return abi.osiResult(destroyQueueImpl(queue_handle));
}

pub fn rtosBindPool(out_opt: ?*abi.HostedOsiFuncs) abi.Ra8Err {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(mem_tag, "vtable is NULL");
        return abi.null_ptr;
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
    return abi.ok;
}

test "adversarial rtos_pool: queue_words resists u32 overflow and block_size rejects sub-header pointers" {
    try std.testing.expectEqual(@as(u32, 0), rtosQueueWords(0));
    try std.testing.expectEqual(@as(u32, 1), rtosQueueWords(1));
    try std.testing.expectEqual(@as(u32, 16), rtosQueueWords(64));
    try std.testing.expectEqual(@as(u32, 0), rtosQueueWords(65));
    try std.testing.expectEqual(@as(u32, 0), rtosQueueWords(0xFFFF_FFFD));
    try std.testing.expectEqual(@as(u32, 0), rtosQueueWords(0xFFFF_FFFF));

    var sz: usize = 999;
    try std.testing.expectEqual(
        abi.invalid_arg,
        rtosBlockSize(@ptrFromInt(4), &sz),
    );
    try std.testing.expectEqual(@as(usize, 999), sz);
}
