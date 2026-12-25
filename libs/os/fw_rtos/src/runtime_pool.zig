//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ThreadX C-ABI compatibility byte/block pool primitives (`rtos_runtime`).

const root = @import("runtime.zig");
const ChunkHdr = root.ChunkHdr;
const RA8_MAGIC = root.RA8_MAGIC;
const TX_BLOCK_POOL_ID = root.TX_BLOCK_POOL_ID;
const TX_BYTE_POOL_ID = root.TX_BYTE_POOL_ID;
const TX_NO_MEMORY = root.TX_NO_MEMORY;
const TX_NO_WAIT = root.TX_NO_WAIT;
const TX_POOL_ERROR = root.TX_POOL_ERROR;
const TX_PTR_ERROR = root.TX_PTR_ERROR;
const TX_SIZE_ERROR = root.TX_SIZE_ERROR;
const TX_SUCCESS = root.TX_SUCCESS;
const TX_WAIT_FOREVER = root.TX_WAIT_FOREVER;
const TxBlockPool = root.TxBlockPool;
const TxBytePool = root.TxBytePool;
const TxThread = root.TxThread;
const UINT = root.UINT;
const ULONG = root.ULONG;
const _tx_thread_sleep = root._tx_thread_sleep;
const cfg_mod = root.cfg_mod;
const chunk_magic = root.chunk_magic;
const ensureInit = root.ensureInit;
const min_chunk_split = root.min_chunk_split;
const std = root.std;

// Byte Pools (free-list coalescing first-fit allocator)

fn bytePoolValid(bp: *TxBytePool) bool {
    return bp.tx_byte_pool_id == TX_BYTE_POOL_ID and
        bp.ra8_magic == RA8_MAGIC and
        bp.tx_byte_pool_start != null and
        bp.tx_byte_pool_size >= @sizeOf(ChunkHdr);
}

fn bytePoolCoalesceAndStats(bp: *TxBytePool) void {
    const start_addr = @intFromPtr(bp.tx_byte_pool_start.?);
    const end_addr = start_addr + @as(usize, @intCast(bp.tx_byte_pool_size));
    var cur = start_addr;
    var avail: usize = 0;
    var frags: UINT = 0;

    while (cur <= end_addr and end_addr - cur >= @sizeOf(ChunkHdr)) {
        const hdr: *ChunkHdr = @ptrFromInt(cur);
        if (hdr.magic != chunk_magic or hdr.size < @sizeOf(ChunkHdr) or hdr.size > end_addr - cur) break;
        if (hdr.used == 0) {
            while (end_addr - cur - hdr.size >= @sizeOf(ChunkHdr)) {
                const next_hdr: *ChunkHdr = @ptrFromInt(cur + hdr.size);
                if (next_hdr.magic != chunk_magic or next_hdr.size < @sizeOf(ChunkHdr) or next_hdr.size > end_addr - cur - hdr.size or next_hdr.used != 0) break;
                hdr.size += next_hdr.size;
                next_hdr.magic = 0;
            }
            avail += hdr.size - @sizeOf(ChunkHdr);
            frags += 1;
        }
        cur += hdr.size;
    }
    bp.tx_byte_pool_available = @intCast(avail);
    bp.tx_byte_pool_fragments = frags;
}

pub export fn _tx_byte_pool_create(
    pool_opt: ?*TxBytePool,
    name_ptr: ?[*:0]u8,
    pool_start: ?*anyopaque,
    pool_size: ULONG,
) callconv(.c) UINT {
    ensureInit();
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const raw_start = pool_start orelse return TX_PTR_ERROR;
    const align_sz = @alignOf(ChunkHdr);
    const raw_addr = @intFromPtr(raw_start);
    const aligned_addr = std.mem.alignForward(usize, raw_addr, align_sz);
    const delta = aligned_addr - raw_addr;
    if (pool_size <= delta + @sizeOf(ChunkHdr) + 8) return TX_SIZE_ERROR;

    const usable_size = std.mem.alignBackward(usize, @as(usize, @intCast(pool_size)) - delta, align_sz);
    const hdr: *ChunkHdr = @ptrFromInt(aligned_addr);
    hdr.* = .{
        .magic = chunk_magic,
        .size = usable_size,
        .pool = bp,
        .used = 0,
    };

    bp.* = .{};
    bp.tx_byte_pool_id = TX_BYTE_POOL_ID;
    bp.tx_byte_pool_name = name_ptr;
    bp.tx_byte_pool_start = @ptrFromInt(aligned_addr);
    bp.tx_byte_pool_size = @intCast(usable_size);
    bp.tx_byte_pool_available = @intCast(usable_size - @sizeOf(ChunkHdr));
    bp.tx_byte_pool_fragments = 1;
    bp.ra8_magic = RA8_MAGIC;
    return TX_SUCCESS;
}

pub export fn _txe_byte_pool_create(
    pool_opt: ?*TxBytePool,
    name_ptr: ?[*:0]u8,
    pool_start: ?*anyopaque,
    pool_size: ULONG,
    pool_cb_size: UINT,
) callconv(.c) UINT {
    if (pool_cb_size != @sizeOf(TxBytePool)) return TX_POOL_ERROR;
    return _tx_byte_pool_create(pool_opt, name_ptr, pool_start, pool_size);
}

pub export fn _tx_byte_pool_delete(pool_opt: ?*TxBytePool) callconv(.c) UINT {
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!bytePoolValid(bp)) return TX_POOL_ERROR;
    bp.tx_byte_pool_id = 0;
    bp.ra8_magic = 0;
    bp.tx_byte_pool_available = 0;
    return TX_SUCCESS;
}

pub fn _txe_byte_pool_delete(pool_opt: ?*TxBytePool) callconv(.c) UINT {
    return _tx_byte_pool_delete(pool_opt);
}

pub export fn _tx_byte_allocate(
    pool_opt: ?*TxBytePool,
    memory_opt: ?*?*anyopaque,
    memory_size: ULONG,
    wait_option: ULONG,
) callconv(.c) UINT {
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const out = memory_opt orelse return TX_PTR_ERROR;
    if (!bytePoolValid(bp)) return TX_POOL_ERROR;
    if (memory_size == 0) return TX_SIZE_ERROR;

    const mem_sz = std.math.cast(usize, memory_size) orelse return TX_SIZE_ERROR;
    const min_payload = @max(mem_sz, 8);
    if (min_payload > std.math.maxInt(usize) - (@alignOf(ChunkHdr) - 1)) return TX_SIZE_ERROR;
    const req_payload = std.mem.alignForward(usize, min_payload, @alignOf(ChunkHdr));
    const need_total = std.math.add(usize, @sizeOf(ChunkHdr), req_payload) catch return TX_SIZE_ERROR;
    var waited: u32 = 0;

    while (true) {
        const irq = cfg_mod.enterCritical();
        if (!bytePoolValid(bp)) {
            cfg_mod.exitCritical(irq);
            out.* = null;
            return TX_POOL_ERROR;
        }
        bytePoolCoalesceAndStats(bp);
        const start_addr = @intFromPtr(bp.tx_byte_pool_start.?);
        const end_addr = start_addr + @as(usize, @intCast(bp.tx_byte_pool_size));
        var cur = start_addr;
        while (cur <= end_addr and end_addr - cur >= @sizeOf(ChunkHdr)) {
            const hdr: *ChunkHdr = @ptrFromInt(cur);
            if (hdr.magic != chunk_magic or hdr.size < @sizeOf(ChunkHdr) or hdr.size > end_addr - cur) break;
            if (hdr.used == 0 and hdr.size >= need_total) {
                const rem = hdr.size - need_total;
                if (rem >= min_chunk_split) {
                    const next_hdr: *ChunkHdr = @ptrFromInt(cur + need_total);
                    next_hdr.* = .{
                        .magic = chunk_magic,
                        .size = rem,
                        .pool = bp,
                        .used = 0,
                    };
                    hdr.size = need_total;
                }
                hdr.used = 1;
                hdr.pool = bp;
                bytePoolCoalesceAndStats(bp);
                out.* = @ptrFromInt(cur + @sizeOf(ChunkHdr));
                cfg_mod.exitCritical(irq);
                return TX_SUCCESS;
            }
            cur += hdr.size;
        }
        cfg_mod.exitCritical(irq);

        if (wait_option == TX_NO_WAIT or !root.s_kernel.started or root.s_kernel.currentThread() == null) {
            out.* = null;
            return TX_NO_MEMORY;
        }
        if (wait_option != TX_WAIT_FOREVER and waited >= wait_option) {
            out.* = null;
            return TX_NO_MEMORY;
        }
        if (root.s_kernel.pend_switch_hook == null) {
            out.* = null;
            return TX_NO_MEMORY;
        }
        _ = _tx_thread_sleep(1);
        if (wait_option != TX_WAIT_FOREVER) waited +%= 1;
    }
}

pub export fn _txe_byte_allocate(
    pool_opt: ?*TxBytePool,
    memory_opt: ?*?*anyopaque,
    memory_size: ULONG,
    wait_option: ULONG,
) callconv(.c) UINT {
    return _tx_byte_allocate(pool_opt, memory_opt, memory_size, wait_option);
}

pub export fn _tx_byte_release(memory_opt: ?*anyopaque) callconv(.c) UINT {
    const ptr = memory_opt orelse return TX_PTR_ERROR;
    const addr = @intFromPtr(ptr);
    if (addr < @sizeOf(ChunkHdr)) return TX_PTR_ERROR;
    const hdr_addr = addr - @sizeOf(ChunkHdr);
    if ((hdr_addr % @alignOf(ChunkHdr)) != 0) return TX_PTR_ERROR;

    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    const hdr: *ChunkHdr = @ptrFromInt(hdr_addr);
    if (hdr.magic != chunk_magic or hdr.used != 1) return TX_PTR_ERROR;
    const bp = hdr.pool orelse return TX_PTR_ERROR;
    if (!bytePoolValid(bp)) return TX_PTR_ERROR;
    const start_addr = @intFromPtr(bp.tx_byte_pool_start.?);
    const pool_size: usize = @intCast(bp.tx_byte_pool_size);
    if (hdr_addr < start_addr or hdr_addr - start_addr >= pool_size) return TX_PTR_ERROR;
    if (hdr.size < @sizeOf(ChunkHdr) or hdr.size > pool_size - (hdr_addr - start_addr)) return TX_PTR_ERROR;

    hdr.used = 0;
    bytePoolCoalesceAndStats(bp);
    return TX_SUCCESS;
}

pub export fn _txe_byte_release(memory_opt: ?*anyopaque) callconv(.c) UINT {
    return _tx_byte_release(memory_opt);
}

pub export fn _tx_byte_pool_info_get(
    pool_opt: ?*TxBytePool,
    name: ?*?[*:0]u8,
    available_bytes: ?*ULONG,
    fragments: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_pool: ?*?*TxBytePool,
) callconv(.c) UINT {
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!bytePoolValid(bp)) return TX_POOL_ERROR;
    bytePoolCoalesceAndStats(bp);
    if (name) |p| p.* = bp.tx_byte_pool_name;
    if (available_bytes) |p| p.* = bp.tx_byte_pool_available;
    if (fragments) |p| p.* = bp.tx_byte_pool_fragments;
    if (first_suspended) |p| p.* = null;
    if (suspended_count) |p| p.* = 0;
    if (next_pool) |p| p.* = bp.tx_byte_pool_created_next;
    return TX_SUCCESS;
}

pub fn _tx_byte_pool_prioritize(pool_opt: ?*TxBytePool) callconv(.c) UINT {
    const bp = pool_opt orelse return TX_POOL_ERROR;
    return if (bytePoolValid(bp)) TX_SUCCESS else TX_POOL_ERROR;
}

// Block Pools

const BlockHdr = extern struct {
    magic: usize,
    pool: ?*TxBlockPool,
    next: ?[*]u8,
};

const block_magic_free: usize = 0x5A42_4C4B;
const block_magic_used: usize = 0x5A42_4C55;

fn blockPoolValid(bp: *TxBlockPool) bool {
    return bp.tx_block_pool_id == TX_BLOCK_POOL_ID and bp.ra8_magic == RA8_MAGIC;
}

pub fn _tx_block_pool_create(
    pool_opt: ?*TxBlockPool,
    name_ptr: ?[*:0]u8,
    block_size: ULONG,
    pool_start: ?*anyopaque,
    pool_size: ULONG,
) callconv(.c) UINT {
    ensureInit();
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const raw_start = pool_start orelse return TX_PTR_ERROR;
    if (block_size == 0) return TX_SIZE_ERROR;

    const align_sz = @alignOf(BlockHdr);
    const blk_sz = std.math.cast(usize, block_size) orelse return TX_SIZE_ERROR;
    const pool_sz = std.math.cast(usize, pool_size) orelse return TX_SIZE_ERROR;
    if (blk_sz > std.math.maxInt(usize) - (align_sz - 1)) return TX_SIZE_ERROR;
    const payload_aligned = std.mem.alignForward(usize, blk_sz, align_sz);
    const stride = std.math.add(usize, @sizeOf(BlockHdr), payload_aligned) catch return TX_SIZE_ERROR;
    const raw_addr = @intFromPtr(raw_start);
    if (raw_addr > std.math.maxInt(usize) - (align_sz - 1)) return TX_SIZE_ERROR;
    const aligned_addr = std.mem.alignForward(usize, raw_addr, align_sz);
    const delta = aligned_addr - raw_addr;
    if (pool_sz <= delta or pool_sz - delta < stride) return TX_SIZE_ERROR;

    const count = (pool_sz - delta) / stride;
    if (count == 0) return TX_SIZE_ERROR;

    bp.* = .{};
    bp.tx_block_pool_id = TX_BLOCK_POOL_ID;
    bp.tx_block_pool_name = name_ptr;
    bp.tx_block_pool_start = @ptrFromInt(aligned_addr);
    bp.tx_block_pool_size = @intCast(count * stride);
    bp.tx_block_pool_block_size = @intCast(block_size);
    bp.tx_block_pool_total = @intCast(count);
    bp.tx_block_pool_available = @intCast(count);
    bp.ra8_magic = RA8_MAGIC;

    var head: ?[*]u8 = null;
    var i: usize = count;
    while (i > 0) {
        i -= 1;
        const blk_addr = aligned_addr + i * stride;
        const hdr: *BlockHdr = @ptrFromInt(blk_addr);
        hdr.* = .{ .magic = block_magic_free, .pool = bp, .next = head };
        head = @ptrFromInt(blk_addr);
    }
    bp.tx_block_pool_available_list = head;
    return TX_SUCCESS;
}

pub fn _txe_block_pool_create(
    pool_opt: ?*TxBlockPool,
    name_ptr: ?[*:0]u8,
    block_size: ULONG,
    pool_start: ?*anyopaque,
    pool_size: ULONG,
    pool_cb_size: UINT,
) callconv(.c) UINT {
    if (pool_cb_size != @sizeOf(TxBlockPool)) return TX_POOL_ERROR;
    return _tx_block_pool_create(pool_opt, name_ptr, block_size, pool_start, pool_size);
}

pub fn _tx_block_pool_delete(pool_opt: ?*TxBlockPool) callconv(.c) UINT {
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!blockPoolValid(bp)) return TX_POOL_ERROR;
    bp.tx_block_pool_id = 0;
    bp.ra8_magic = 0;
    bp.tx_block_pool_available = 0;
    bp.tx_block_pool_available_list = null;
    return TX_SUCCESS;
}

pub fn _txe_block_pool_delete(pool_opt: ?*TxBlockPool) callconv(.c) UINT {
    return _tx_block_pool_delete(pool_opt);
}

pub fn _tx_block_allocate(
    pool_opt: ?*TxBlockPool,
    block_opt: ?*?*anyopaque,
    wait_option: ULONG,
) callconv(.c) UINT {
    _ = wait_option;
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const out = block_opt orelse return TX_PTR_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!blockPoolValid(bp)) return TX_POOL_ERROR;
    const head = bp.tx_block_pool_available_list orelse {
        out.* = null;
        return TX_NO_MEMORY;
    };
    const hdr: *BlockHdr = @ptrCast(@alignCast(head));
    if (hdr.magic != block_magic_free) return TX_POOL_ERROR;
    bp.tx_block_pool_available_list = hdr.next;
    hdr.magic = block_magic_used;
    hdr.next = null;
    bp.tx_block_pool_available -= 1;
    out.* = @ptrFromInt(@intFromPtr(head) + @sizeOf(BlockHdr));
    return TX_SUCCESS;
}

pub fn _txe_block_allocate(
    pool_opt: ?*TxBlockPool,
    block_opt: ?*?*anyopaque,
    wait_option: ULONG,
) callconv(.c) UINT {
    return _tx_block_allocate(pool_opt, block_opt, wait_option);
}

pub fn _tx_block_release(block_opt: ?*anyopaque) callconv(.c) UINT {
    const ptr = block_opt orelse return TX_PTR_ERROR;
    const addr = @intFromPtr(ptr);
    if (addr < @sizeOf(BlockHdr)) return TX_PTR_ERROR;
    const hdr_addr = addr - @sizeOf(BlockHdr);
    if ((hdr_addr % @alignOf(BlockHdr)) != 0) return TX_PTR_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    const hdr: *BlockHdr = @ptrFromInt(hdr_addr);
    if (hdr.magic != block_magic_used) return TX_PTR_ERROR;
    const bp = hdr.pool orelse return TX_PTR_ERROR;
    if (!blockPoolValid(bp)) return TX_PTR_ERROR;
    const start_ptr = bp.tx_block_pool_start orelse return TX_PTR_ERROR;
    const start_addr = @intFromPtr(start_ptr);
    const total_bytes = std.math.cast(usize, bp.tx_block_pool_size) orelse return TX_PTR_ERROR;
    if (hdr_addr < start_addr or hdr_addr - start_addr >= total_bytes) return TX_PTR_ERROR;
    const blk_sz = std.math.cast(usize, bp.tx_block_pool_block_size) orelse return TX_PTR_ERROR;
    const payload_aligned = std.mem.alignForward(usize, blk_sz, @alignOf(BlockHdr));
    const stride = std.math.add(usize, @sizeOf(BlockHdr), payload_aligned) catch return TX_PTR_ERROR;
    if (((hdr_addr - start_addr) % stride) != 0) return TX_PTR_ERROR;
    if (bp.tx_block_pool_available >= bp.tx_block_pool_total) return TX_PTR_ERROR;
    hdr.magic = block_magic_free;
    hdr.next = bp.tx_block_pool_available_list;
    bp.tx_block_pool_available_list = @ptrFromInt(hdr_addr);
    bp.tx_block_pool_available += 1;
    return TX_SUCCESS;
}

pub fn _txe_block_release(block_opt: ?*anyopaque) callconv(.c) UINT {
    return _tx_block_release(block_opt);
}

pub fn _tx_block_pool_info_get(
    pool_opt: ?*TxBlockPool,
    name: ?*?[*:0]u8,
    available_blocks: ?*ULONG,
    total_blocks: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_pool: ?*?*TxBlockPool,
) callconv(.c) UINT {
    const bp = pool_opt orelse return TX_POOL_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!blockPoolValid(bp)) return TX_POOL_ERROR;
    if (name) |p| p.* = bp.tx_block_pool_name;
    if (available_blocks) |p| p.* = bp.tx_block_pool_available;
    if (total_blocks) |p| p.* = bp.tx_block_pool_total;
    if (first_suspended) |p| p.* = null;
    if (suspended_count) |p| p.* = 0;
    if (next_pool) |p| p.* = bp.tx_block_pool_created_next;
    return TX_SUCCESS;
}
