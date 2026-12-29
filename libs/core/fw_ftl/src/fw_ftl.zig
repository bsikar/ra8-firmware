//! C ABI surface of the Flash Translation Layer (`libs/core/fw_ftl`).
//!
//! `fw_ftl` is unchanged: this file exports the same four public
//! `ra8_ftl_*` symbols `fw_ftl.zig` did, with the same guard order, the same
//! codes, the same log lines and the same presented `ra8_io_blockdev_iface`
//! vtable. Every decision lives in `internal/root.zig`; what stays here is
//! pointer nullability, the calls down into the underlying device, and the
//! writes into caller-owned storage.
//!
//! External symbols: `ra8_log_emit_error` plus the five `ra8_io_blockdev_*`
//! front-door helpers, all of which live in `ra8_io` (pure Zig).

const std = @import("std");
pub const core = @import("internal/root.zig");
pub const mount_core = @import("internal/mount.zig");

const Err = core.Err;

const fw_core = @import("fw_core");

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var error_log_hook: ?ErrorLogFn = null;

pub fn setErrorLogHook(hook: ?ErrorLogFn) void {
    error_log_hook = hook;
}

fn ra8_log_emit_error(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    fw_core.log.emitError(tag_str, message);
}

const tag: [*:0]const u8 = "fw_ftl";

// The underlying device (ra8_io block device interface).

const bd_if = @import("fw_if").blockdev;

pub const Caps = bd_if.Caps;
pub const BlockdevIface = bd_if.Iface;
pub const Blockdev = bd_if.Device;

/// fw_ftl_t -- the caller-allocated handle. All eleven fields, in the order
/// `fw_ftl` declares them.
pub const Ftl = extern struct {
    raw: ?*const Blockdev = null,
    map: ?[*]u16 = null,
    pblocks: ?[*]core.Pblock = null,
    scratch: ?[*]u8 = null,
    checkpoint: ?[*]u8 = null,
    ck_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    physical_blocks: u32 = 0,
    reserved_lba: u32 = 0,
    reserved_blocks: u32 = 0,
    erase_value: u8 = 0,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@offsetOf(Blockdev, "ctx") == ptr);
    std.debug.assert(@sizeOf(Blockdev) == ptr * 2);
    // Asserted against the C header's field order, not against this struct's
    // own: five pointers, then the six trailing scalars.
    std.debug.assert(@offsetOf(Ftl, "checkpoint") == ptr * 4);
    std.debug.assert(@offsetOf(Ftl, "ck_bytes") == ptr * 5);
    std.debug.assert(@offsetOf(Ftl, "logical_blocks") == ptr * 5 + 4);
    std.debug.assert(@offsetOf(Ftl, "physical_blocks") == ptr * 5 + 8);
    std.debug.assert(@offsetOf(Ftl, "reserved_lba") == ptr * 5 + 12);
    std.debug.assert(@offsetOf(Ftl, "reserved_blocks") == ptr * 5 + 16);
    std.debug.assert(@offsetOf(Ftl, "erase_value") == ptr * 5 + 20);
    std.debug.assert(@sizeOf(Ftl) == std.mem.alignForward(usize, ptr * 5 + 21, @alignOf(Ftl)));
}

/// fw_ftl_cfg_t -- what a caller declares to `fw_ftl_mount`.
pub const Cfg = extern struct {
    raw: ?*const Blockdev = null,
    map: ?[*]u16 = null,
    pblocks: ?[*]core.Pblock = null,
    scratch: ?[*]u8 = null,
    checkpoint: ?[*]u8 = null,
    checkpoint_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    reserved_tail_blocks: u32 = 0,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@offsetOf(Cfg, "checkpoint") == ptr * 4);
    std.debug.assert(@offsetOf(Cfg, "checkpoint_bytes") == ptr * 5);
    std.debug.assert(@offsetOf(Cfg, "logical_blocks") == ptr * 5 + 4);
    std.debug.assert(@offsetOf(Cfg, "reserved_tail_blocks") == ptr * 5 + 8);
}

fn bdRead(bd: *const Blockdev, lba: u32, count: u32, buf: [*]u8) Err {
    return bd_if.read(bd, lba, count, buf);
}
fn bdWrite(bd: *const Blockdev, lba: u32, count: u32, buf: [*]const u8) Err {
    return bd_if.write(bd, lba, count, buf);
}
fn bdErase(bd: *const Blockdev, lba: u32, count: u32) Err {
    return bd_if.erase(bd, lba, count);
}
fn bdSync(bd: *const Blockdev) Err {
    return bd_if.sync(bd);
}
fn bdGetCaps(bd: *const Blockdev, out: *core.Caps) Err {
    comptime {
        std.debug.assert(@sizeOf(core.Caps) == @sizeOf(bd_if.Caps));
    }
    return bd_if.getCaps(bd, @ptrCast(out));
}

// Physical-block allocation (wear-levelling + reclamation).

fn mapSlice(ftl: *const Ftl) ?[]u16 {
    const ptr = ftl.map orelse return null;
    return ptr[0..ftl.logical_blocks];
}

fn pblockSlice(ftl: *const Ftl) ?[]core.Pblock {
    const ptr = ftl.pblocks orelse return null;
    return ptr[0..ftl.physical_blocks];
}

/// internal_reclaim_stale: erase every STALE block back to FREE.
fn reclaimStale(ftl: *Ftl) Err {
    const raw = ftl.raw orelse {
        ra8_log_emit_error(tag, "raw must not be nullptr");
        return core.err_null_ptr;
    };
    const pblocks = pblockSlice(ftl) orelse return core.err_not_initialized;
    for (pblocks, 0..) |*pb, i| {
        if (pb.state != core.pstate_stale) {
            continue;
        }
        const e = bdErase(raw, @intCast(i), core.one_block);
        if (e != core.ok) {
            return e;
        }
        pb.erase_count +|= 1;
        pb.state = core.pstate_free;
    }
    return core.ok;
}

/// internal_alloc_blank: pick the least-erased FREE block, reclaiming once if
/// none is free, then erase it so the caller programs a blank block.
fn allocBlank(ftl: *Ftl, out: *u32) Err {
    const pblocks = pblockSlice(ftl) orelse return core.err_not_initialized;
    var phys = core.pickFree(pblocks);
    if (phys == null) {
        const rec = reclaimStale(ftl);
        if (rec != core.ok) {
            return rec;
        }
        phys = core.pickFree(pblocks);
    }
    const chosen = phys orelse return core.err_no_mem;

    const raw = ftl.raw orelse {
        ra8_log_emit_error(tag, "raw must not be nullptr");
        return core.err_null_ptr;
    };
    const e = bdErase(raw, chosen, core.one_block);
    if (e != core.ok) {
        return e;
    }
    pblocks[chosen].erase_count +|= 1;
    out.* = chosen;
    return core.ok;
}

/// internal_read_one: unmapped blocks synthesise the erase value.
fn readOne(ftl: *const Ftl, lbn: u32, dst: *[core.block_size_bytes]u8) Err {
    const map = mapSlice(ftl) orelse return core.err_not_initialized;
    const phys = map[lbn];
    if (phys == core.unmapped) {
        @memset(dst, ftl.erase_value);
        return core.ok;
    }
    const raw = ftl.raw orelse {
        ra8_log_emit_error(tag, "raw must not be nullptr");
        return core.err_null_ptr;
    };
    return bdRead(raw, phys, core.one_block, dst);
}

/// internal_write_one: copy-on-write relocation.
fn writeOne(ftl: *Ftl, lbn: u32, src: *const [core.block_size_bytes]u8) Err {
    const map = mapSlice(ftl) orelse return core.err_not_initialized;
    const pblocks = pblockSlice(ftl) orelse return core.err_not_initialized;
    var phys: u32 = 0;
    const alloc = allocBlank(ftl, &phys);
    if (alloc != core.ok) {
        return alloc;
    }
    const raw = ftl.raw orelse {
        ra8_log_emit_error(tag, "raw must not be nullptr");
        return core.err_null_ptr;
    };
    const prog = bdWrite(raw, phys, core.one_block, src);
    if (prog != core.ok) {
        return prog;
    }
    core.commitWrite(map, pblocks, lbn, phys);
    return core.ok;
}

// The presented vtable.

fn devRead(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) Err {
    const raw_ctx = ctx orelse {
        ra8_log_emit_error(tag, "ctx must not be nullptr");
        return core.err_null_ptr;
    };
    const output = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return core.err_null_ptr;
    };
    const ftl: *const Ftl = @ptrCast(@alignCast(raw_ctx));
    const b = core.boundsStatus(ftl.logical_blocks, lba, count);
    if (b != core.ok) {
        return b;
    }
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const e = readOne(ftl, lba + i, output[core.blockOffset(i)..][0..core.block_size_bytes]);
        if (e != core.ok) {
            return e;
        }
    }
    return core.ok;
}

fn devWrite(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) Err {
    const raw_ctx = ctx orelse {
        ra8_log_emit_error(tag, "ctx must not be nullptr");
        return core.err_null_ptr;
    };
    const input = buf orelse {
        ra8_log_emit_error(tag, "buf must not be nullptr");
        return core.err_null_ptr;
    };
    const ftl: *Ftl = @ptrCast(@alignCast(raw_ctx));
    const b = core.boundsStatus(ftl.logical_blocks, lba, count);
    if (b != core.ok) {
        return b;
    }
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const e = writeOne(ftl, lba + i, input[core.blockOffset(i)..][0..core.block_size_bytes]);
        if (e != core.ok) {
            return e;
        }
    }
    return core.ok;
}

fn devErase(ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) Err {
    const raw_ctx = ctx orelse {
        ra8_log_emit_error(tag, "ctx must not be nullptr");
        return core.err_null_ptr;
    };
    const ftl: *Ftl = @ptrCast(@alignCast(raw_ctx));
    const b = core.boundsStatus(ftl.logical_blocks, lba, count);
    if (b != core.ok) {
        return b;
    }
    const map = mapSlice(ftl) orelse return core.err_not_initialized;
    const pblocks = pblockSlice(ftl) orelse return core.err_not_initialized;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        core.unmapOne(map, pblocks, lba + i);
    }
    return core.ok;
}

fn devGetCaps(ctx: ?*const anyopaque, out: ?*Caps) callconv(.c) Err {
    const raw_ctx = ctx orelse {
        ra8_log_emit_error(tag, "ctx must not be nullptr");
        return core.err_null_ptr;
    };
    const output = out orelse {
        ra8_log_emit_error(tag, "out must not be nullptr");
        return core.err_null_ptr;
    };
    const ftl: *const Ftl = @ptrCast(@alignCast(raw_ctx));
    const c = core.presentedCaps(ftl.logical_blocks, ftl.erase_value);
    output.* = .{
        .block_count = c.block_count,
        .erase_unit_blocks = c.erase_unit_blocks,
        .program_size_bytes = c.program_size_bytes,
        .logical_block_bytes = c.logical_block_bytes,
        .erase_value = c.erase_value,
        .must_erase_before_write = c.must_erase_before_write,
        .read_only = c.read_only,
    };
    return core.ok;
}

fn devSync(ctx: ?*anyopaque) callconv(.c) Err {
    const raw_ctx = ctx orelse {
        ra8_log_emit_error(tag, "ctx must not be nullptr");
        return core.err_null_ptr;
    };
    const ftl: *Ftl = @ptrCast(@alignCast(raw_ctx));
    const raw = ftl.raw orelse {
        ra8_log_emit_error(tag, "raw must not be nullptr");
        return core.err_null_ptr;
    };
    if (ftl.checkpoint != null) return fw_ftl_sync(ftl);
    return bdSync(raw);
}

/// The presented FTL vtable -- a clean free-overwrite block device.
pub const ftl_iface: BlockdevIface = .{
    .read = devRead,
    .write = devWrite,
    .erase = devErase,
    .get_caps = devGetCaps,
    .sync = devSync,
};

// Public API.

pub fn fw_ftl_init(
    bd: ?*Ftl,
    raw: ?*const Blockdev,
    map: ?[*]u16,
    logical_blocks: u32,
    pblocks: ?[*]core.Pblock,
    physical_blocks: u32,
    scratch: ?[*]u8,
) Err {
    // internal_validate_init_args: five NULL guards in declaration order,
    // then the two sizing rejections.
    const handle = bd orelse {
        ra8_log_emit_error(tag, "bd must not be nullptr");
        return core.err_null_ptr;
    };
    const device = raw orelse {
        ra8_log_emit_error(tag, "raw must not be nullptr");
        return core.err_null_ptr;
    };
    const map_ptr = map orelse {
        ra8_log_emit_error(tag, "map must not be nullptr");
        return core.err_null_ptr;
    };
    const pblock_ptr = pblocks orelse {
        ra8_log_emit_error(tag, "pblocks must not be nullptr");
        return core.err_null_ptr;
    };
    const scratch_ptr = scratch orelse {
        ra8_log_emit_error(tag, "scratch must not be nullptr");
        return core.err_null_ptr;
    };
    const sizing = core.initSizingStatus(logical_blocks, physical_blocks);
    if (sizing != core.ok) {
        return sizing;
    }

    var caps: core.Caps = .{};
    const cq = bdGetCaps(device, &caps);
    if (cq != core.ok) {
        return cq;
    }
    const checked = core.checkCaps(caps, logical_blocks, physical_blocks);
    const erase_value = switch (checked) {
        .fault => |f| return f,
        .value => |v| v,
    };

    handle.raw = device;
    handle.map = map_ptr;
    handle.pblocks = pblock_ptr;
    handle.scratch = scratch_ptr;
    handle.logical_blocks = logical_blocks;
    handle.physical_blocks = physical_blocks;
    handle.erase_value = erase_value;

    core.resetTables(map_ptr[0..logical_blocks], pblock_ptr[0..physical_blocks]);
    return core.ok;
}

pub fn fw_ftl_as_blockdev(ftl: ?*Ftl, out: ?*Blockdev) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const target = out orelse {
        ra8_log_emit_error(tag, "out must not be nullptr");
        return core.err_null_ptr;
    };
    if (handle.raw == null) {
        return core.err_not_initialized;
    }
    target.iface = &ftl_iface;
    target.ctx = handle;
    return core.ok;
}

pub fn fw_ftl_wear_stats(ftl: ?*const Ftl, max_out: ?*u32, min_out: ?*u32) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const hi_out = max_out orelse {
        ra8_log_emit_error(tag, "max_out must not be nullptr");
        return core.err_null_ptr;
    };
    const lo_out = min_out orelse {
        ra8_log_emit_error(tag, "min_out must not be nullptr");
        return core.err_null_ptr;
    };
    const pblocks = pblockSlice(handle) orelse return core.err_not_initialized;
    const wear = core.wearStats(pblocks);
    hi_out.* = wear.max;
    lo_out.* = wear.min;
    return core.ok;
}

pub fn fw_ftl_phys_of(ftl: ?*const Ftl, lbn: u32, phys_out: ?*u16) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const out = phys_out orelse {
        ra8_log_emit_error(tag, "phys_out must not be nullptr");
        return core.err_null_ptr;
    };
    const map = mapSlice(handle) orelse return core.err_not_initialized;
    if (lbn >= handle.logical_blocks) {
        return core.err_out_of_range;
    }
    out.* = map[lbn];
    return core.ok;
}

// Checkpoint persistence (checkpoint logic).
//
// Note the DIFFERENT log tag: the checkpoint translation unit logs under
// "fw_ftl_checkpoint", not "fw_ftl", and every message below is verbatim.

const checkpoint_tag: [*:0]const u8 = "fw_ftl_checkpoint";

fn scratchSlice(ftl: *const Ftl) ?[]u8 {
    const ptr = ftl.scratch orelse return null;
    return ptr[0..core.ck_scratch_bytes];
}

/// `internal_ready`: all four caller-owned spans must be bound.
fn checkpointReady(ftl: *const Ftl) Err {
    if (ftl.raw == null) {
        return core.err_not_initialized;
    }
    if (ftl.map == null) {
        return core.err_not_initialized;
    }
    if (ftl.pblocks == null) {
        return core.err_not_initialized;
    }
    return if (ftl.scratch == null) core.err_not_initialized else core.ok;
}

/// `internal_disjoint`: scratch against both live tables (an FTL fault), then
/// the caller's checkpoint span against all three (a caller fault).
///
/// The two byte counts use the C's wrapping `uint32_t` arithmetic; both are
/// bounded anyway because the geometry was sized before this runs.
fn checkpointDisjoint(ftl: *const Ftl, buffer: usize, buffer_bytes: u32) Err {
    const map_bytes = ftl.logical_blocks *% @as(u32, @sizeOf(u16));
    const pb_bytes = ftl.physical_blocks *% @as(u32, @sizeOf(core.Pblock));
    const scratch_ptr = ftl.scratch orelse return core.err_not_initialized;
    const map_ptr = ftl.map orelse return core.err_not_initialized;
    const pblocks_ptr = ftl.pblocks orelse return core.err_not_initialized;
    const scratch = @intFromPtr(scratch_ptr);
    const map = @intFromPtr(map_ptr);
    const pblocks = @intFromPtr(pblocks_ptr);

    if (core.rangesOverlap(scratch, core.ck_scratch_bytes, map, map_bytes)) {
        return core.err_invalid_state;
    }
    if (core.rangesOverlap(scratch, core.ck_scratch_bytes, pblocks, pb_bytes)) {
        return core.err_invalid_state;
    }
    if (core.rangesOverlap(buffer, buffer_bytes, map, map_bytes)) {
        return core.err_invalid_arg;
    }
    if (core.rangesOverlap(buffer, buffer_bytes, pblocks, pb_bytes)) {
        return core.err_invalid_arg;
    }
    return if (core.rangesOverlap(buffer, buffer_bytes, scratch, core.ck_scratch_bytes))
        core.err_invalid_arg
    else
        core.ok;
}

pub fn fw_ftl_checkpoint_size(ftl: ?*const Ftl, size_out: ?*u32) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(checkpoint_tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const out = size_out orelse {
        ra8_log_emit_error(checkpoint_tag, "size_out must not be nullptr");
        return core.err_null_ptr;
    };
    const ready = checkpointReady(handle);
    if (ready != core.ok) {
        return ready;
    }
    switch (core.sizeValues(handle.logical_blocks, handle.physical_blocks)) {
        .fault => |f| return f,
        .value => |v| {
            out.* = v;
            return core.ok;
        },
    }
}

pub fn fw_ftl_checkpoint_save(ftl: ?*const Ftl, buf: ?[*]u8, buf_len: u32) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(checkpoint_tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const dst = buf orelse {
        ra8_log_emit_error(checkpoint_tag, "buf must not be nullptr");
        return core.err_null_ptr;
    };
    // The C calls the public sizing entry point, so an unbound handle answers
    // not_initialized here and nothing is logged a second time.
    var need: u32 = 0;
    const sized = fw_ftl_checkpoint_size(handle, &need);
    if (sized != core.ok) {
        return sized;
    }
    if (buf_len < need) {
        return core.err_invalid_size;
    }
    // Save judges aliasing over the bytes it will WRITE, which is `need`.
    const disjoint = checkpointDisjoint(handle, @intFromPtr(dst), need);
    if (disjoint != core.ok) {
        return disjoint;
    }
    const map = mapSlice(handle) orelse return core.err_not_initialized;
    const pblocks = pblockSlice(handle) orelse return core.err_not_initialized;
    const scratch = scratchSlice(handle) orelse return core.err_not_initialized;
    const valid = core.validateNative(map, pblocks, scratch);
    if (valid != core.ok) {
        return valid;
    }
    core.encode(map, pblocks, dst[0..need], need);
    return core.ok;
}

pub fn fw_ftl_checkpoint_load(ftl: ?*Ftl, buf: ?[*]const u8, buf_len: u32) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(checkpoint_tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const src = buf orelse {
        ra8_log_emit_error(checkpoint_tag, "buf must not be nullptr");
        return core.err_null_ptr;
    };
    var need: u32 = 0;
    const sized = fw_ftl_checkpoint_size(handle, &need);
    if (sized != core.ok) {
        return sized;
    }
    // Load judges aliasing over the bytes it will READ, which is the caller's
    // `buf_len`, before the header has proven that length is the right one.
    const disjoint = checkpointDisjoint(handle, @intFromPtr(src), buf_len);
    if (disjoint != core.ok) {
        return disjoint;
    }
    const bytes = src[0..buf_len];
    const header = core.validateHeader(
        bytes,
        buf_len,
        need,
        handle.logical_blocks,
        handle.physical_blocks,
    );
    if (header != core.ok) {
        return header;
    }
    const map = mapSlice(handle) orelse return core.err_not_initialized;
    const pblocks = pblockSlice(handle) orelse return core.err_not_initialized;
    const scratch = scratchSlice(handle) orelse return core.err_not_initialized;
    const valid = core.validateWire(
        bytes,
        handle.logical_blocks,
        handle.physical_blocks,
        scratch,
    );
    if (valid != core.ok) {
        return valid;
    }
    // Transactional: both live tables are touched only now.
    core.decodeCommit(map, pblocks, bytes);
    return core.ok;
}

// Mount lifecycle (mount logic).
//
// Note the DIFFERENT log tag again: this translation unit logged under
// "fw_ftl_mount", and every message below is verbatim.

const mount_tag: [*:0]const u8 = "fw_ftl_mount";

fn cfgView(cfg: *const Cfg) mount_core.CfgView {
    return .{
        .has_raw = cfg.raw != null,
        .has_map = cfg.map != null,
        .has_pblocks = cfg.pblocks != null,
        .has_scratch = cfg.scratch != null,
        .has_checkpoint = cfg.checkpoint != null,
        .checkpoint_bytes = cfg.checkpoint_bytes,
        .logical_blocks = cfg.logical_blocks,
        .reserved_tail_blocks = cfg.reserved_tail_blocks,
    };
}

fn handleView(ftl: *const Ftl) mount_core.HandleView {
    return .{
        .has_raw = ftl.raw != null,
        .has_checkpoint = ftl.checkpoint != null,
        .ck_bytes = ftl.ck_bytes,
        .physical_blocks = ftl.physical_blocks,
        .reserved_lba = ftl.reserved_lba,
        .reserved_blocks = ftl.reserved_blocks,
    };
}

/// `internal_mounted`: re-derive and check the reserved tail a mounted handle
/// recorded, guarding sync against a handle re-bound by `fw_ftl_init` with a
/// different geometry. Returns the tail size and the medium erase value.
fn mountedTail(ftl: *const Ftl, erase_out: *u8) core.Outcome(u32) {
    const shape = mount_core.mountedShape(handleView(ftl));
    if (shape != core.ok) {
        return .{ .fault = shape };
    }
    const raw = ftl.raw orelse return .{ .fault = core.err_not_initialized };
    var caps: core.Caps = .{};
    const cq = bdGetCaps(raw, &caps);
    if (cq != core.ok) {
        return .{ .fault = cq };
    }
    switch (mount_core.mountedAgainstDevice(handleView(ftl), caps)) {
        .fault => |f| return .{ .fault = f },
        .value => |tail| {
            erase_out.* = caps.erase_value;
            return .{ .value = tail };
        },
    }
}

/// `internal_resolve`: read the tail, cold-start on a blank one, otherwise
/// offer it to the checkpoint loader whose error is returned as-is. Presenting
/// a full medium as an empty one is worse than refusing to mount it.
const ab_magic: u32 = 0x4241_5446; // "FTAB"
const ab_header_bytes: u32 = 8;

fn abSlotGeometry(ftl: *const Ftl, tail_bytes: u32, need: u32) ?struct { blocks: u32, bytes: u32 } {
    if (ftl.reserved_blocks < 2) return null;
    const slot_blocks = ftl.reserved_blocks / 2;
    const slot_bytes = (tail_bytes / ftl.reserved_blocks) * slot_blocks;
    const required = std.math.add(u32, ab_header_bytes, need) catch return null;
    if (slot_bytes < required) return null;
    return .{ .blocks = slot_blocks, .bytes = slot_bytes };
}

fn readAbSlot(ftl: *Ftl, lba: u32, blocks: u32, need: u32, staging: []u8, erase: u8) struct { valid: bool, erased: bool, gen: u32, err: Err } {
    const raw = ftl.raw orelse return .{ .valid = false, .erased = false, .gen = 0, .err = core.err_not_initialized };
    if (ftl.ck_bytes < staging.len) return .{ .valid = false, .erased = false, .gen = 0, .err = core.err_invalid_size };
    const rd = bdRead(raw, lba, blocks, staging.ptr);
    if (rd != core.ok) return .{ .valid = false, .erased = false, .gen = 0, .err = rd };
    if (mount_core.allErased(staging, erase)) {
        return .{ .valid = false, .erased = true, .gen = 0, .err = core.ok };
    }
    const magic = std.mem.readInt(u32, staging[0..4], .little);
    const gen = std.mem.readInt(u32, staging[4..8], .little);
    if (magic != ab_magic) return .{ .valid = false, .erased = false, .gen = 0, .err = core.err_crc_mismatch };
    const ld = fw_ftl_checkpoint_load(ftl, staging[ab_header_bytes..].ptr, need);
    if (ld != core.ok) return .{ .valid = false, .erased = false, .gen = 0, .err = ld };
    return .{ .valid = true, .erased = false, .gen = gen, .err = core.ok };
}

fn resolveTail(ftl: *Ftl, tail_bytes: u32, erase: u8, state_out: *mount_core.mount.State) Err {
    const raw = ftl.raw orelse return core.err_not_initialized;
    const staging = ftl.checkpoint orelse return core.err_invalid_state;
    if (ftl.ck_bytes < tail_bytes) return core.err_invalid_size;
    var need: u32 = 0;
    const sz = fw_ftl_checkpoint_size(ftl, &need);
    if (sz != core.ok) return sz;
    if (abSlotGeometry(ftl, tail_bytes, need)) |g| {
        const slot_b_lba = std.math.add(u32, ftl.reserved_lba, g.blocks) catch return core.err_invalid_state;
        const a = readAbSlot(ftl, ftl.reserved_lba, g.blocks, need, staging[0..g.bytes], erase);
        const b = readAbSlot(ftl, slot_b_lba, g.blocks, need, staging[0..g.bytes], erase);
        if (a.erased and b.erased) {
            state_out.* = mount_core.mount.state_cold;
            return core.ok;
        }
        if (a.valid and (!b.valid or a.gen >= b.gen)) {
            const reload = readAbSlot(ftl, ftl.reserved_lba, g.blocks, need, staging[0..g.bytes], erase);
            if (reload.err != core.ok) return reload.err;
            if (!reload.valid) return core.err_invalid_state;
            state_out.* = mount_core.mount.state_resumed;
            return core.ok;
        }
        if (b.valid) {
            state_out.* = mount_core.mount.state_resumed;
            return core.ok;
        }
        return if (a.err != core.ok) a.err else b.err;
    }
    const rd = bdRead(raw, ftl.reserved_lba, ftl.reserved_blocks, staging);
    if (rd != core.ok) return rd;
    if (mount_core.allErased(staging[0..tail_bytes], erase)) {
        state_out.* = mount_core.mount.state_cold;
        return core.ok;
    }
    const fits = mount_core.checkpointFits(need, tail_bytes);
    if (fits != core.ok) return fits;
    const ld = fw_ftl_checkpoint_load(ftl, staging, need);
    if (ld != core.ok) return ld;
    state_out.* = mount_core.mount.state_resumed;
    return core.ok;
}

pub fn fw_ftl_mount(
    ftl: ?*Ftl,
    cfg: ?*const Cfg,
    state_out: ?*mount_core.mount.State,
) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(mount_tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const config = cfg orelse {
        ra8_log_emit_error(mount_tag, "cfg must not be nullptr");
        return core.err_null_ptr;
    };
    const valid = mount_core.validateCfg(cfgView(config));
    if (valid != core.ok) {
        return valid;
    }
    const raw = config.raw orelse return core.err_null_ptr;
    var caps: core.Caps = .{};
    const cq = bdGetCaps(raw, &caps);
    if (cq != core.ok) {
        return cq;
    }
    const split = switch (mount_core.splitFor(caps, cfgView(config))) {
        .fault => |f| return f,
        .value => |v| v,
    };
    const initialised = fw_ftl_init(
        handle,
        config.raw,
        config.map,
        config.logical_blocks,
        config.pblocks,
        split.physical_blocks,
        config.scratch,
    );
    if (initialised != core.ok) {
        return initialised;
    }
    handle.checkpoint = config.checkpoint;
    handle.ck_bytes = config.checkpoint_bytes;
    handle.reserved_lba = split.physical_blocks;
    handle.reserved_blocks = config.reserved_tail_blocks;

    var state: mount_core.mount.State = mount_core.mount.state_cold;
    const resolved = resolveTail(handle, split.tail_bytes, caps.erase_value, &state);
    if (resolved != core.ok) {
        handle.* = .{};
        return resolved;
    }
    if (state_out) |out| {
        out.* = state;
    }
    return core.ok;
}

pub fn fw_ftl_sync(ftl: ?*Ftl) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(mount_tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    var erase: u8 = 0;
    const tail_bytes = switch (mountedTail(handle, &erase)) {
        .fault => |f| return f,
        .value => |v| v,
    };
    var need: u32 = 0;
    const sz = fw_ftl_checkpoint_size(handle, &need);
    if (sz != core.ok) {
        return sz;
    }
    const fits = mount_core.checkpointFits(need, tail_bytes);
    if (fits != core.ok) {
        return fits;
    }
    const raw = handle.raw orelse return core.err_not_initialized;
    const staging = handle.checkpoint orelse return core.err_invalid_state;
    if (abSlotGeometry(handle, tail_bytes, need)) |g| {
        const slot_b_lba = std.math.add(u32, handle.reserved_lba, g.blocks) catch return core.err_invalid_state;
        var next_gen: u32 = 1;
        var target_slot: u32 = 0;
        var valid_a = false;
        var valid_b = false;
        var gen_a: u32 = 0;
        var gen_b: u32 = 0;
        if (bdRead(raw, handle.reserved_lba, g.blocks, staging) == core.ok and
            std.mem.readInt(u32, staging[0..4], .little) == ab_magic and
            core.validateHeader(staging[ab_header_bytes..g.bytes], g.bytes - ab_header_bytes, need, handle.logical_blocks, handle.physical_blocks) == core.ok)
        {
            valid_a = true;
            gen_a = std.mem.readInt(u32, staging[4..8], .little);
        }
        if (bdRead(raw, slot_b_lba, g.blocks, staging) == core.ok and
            std.mem.readInt(u32, staging[0..4], .little) == ab_magic and
            core.validateHeader(staging[ab_header_bytes..g.bytes], g.bytes - ab_header_bytes, need, handle.logical_blocks, handle.physical_blocks) == core.ok)
        {
            valid_b = true;
            gen_b = std.mem.readInt(u32, staging[4..8], .little);
        }
        if (valid_a and valid_b) {
            if (gen_a >= gen_b) {
                target_slot = 1;
                next_gen = gen_a +| 1;
            } else {
                target_slot = 0;
                next_gen = gen_b +| 1;
            }
        } else if (valid_a) {
            target_slot = 1;
            next_gen = gen_a +| 1;
        } else if (valid_b) {
            target_slot = 0;
            next_gen = gen_b +| 1;
        }
        @memset(staging[0..g.bytes], erase);
        std.mem.writeInt(u32, staging[0..4], ab_magic, .little);
        std.mem.writeInt(u32, staging[4..8], next_gen, .little);
        const saved = fw_ftl_checkpoint_save(handle, staging + ab_header_bytes, g.bytes - ab_header_bytes);
        if (saved != core.ok) return saved;
        const lba = if (target_slot == 0) handle.reserved_lba else slot_b_lba;
        const erased = bdErase(raw, lba, g.blocks);
        if (erased != core.ok) return erased;
        const written = bdWrite(raw, lba, g.blocks, staging);
        if (written != core.ok) return written;
        return bdSync(raw);
    }
    @memset(staging[0..tail_bytes], erase);
    const saved = fw_ftl_checkpoint_save(handle, staging, tail_bytes);
    if (saved != core.ok) return saved;
    const erased = bdErase(raw, handle.reserved_lba, handle.reserved_blocks);
    if (erased != core.ok) return erased;
    const written = bdWrite(raw, handle.reserved_lba, handle.reserved_blocks, staging);
    if (written != core.ok) return written;
    return bdSync(raw);
}

pub fn fw_ftl_unmount(ftl: ?*Ftl) Err {
    const handle = ftl orelse {
        ra8_log_emit_error(mount_tag, "ftl must not be nullptr");
        return core.err_null_ptr;
    };
    const synced = fw_ftl_sync(handle);
    if (synced != core.ok) {
        return synced;
    }
    handle.* = .{};
    return core.ok;
}
