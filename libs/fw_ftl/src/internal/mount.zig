//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure decision core of the FTL mount lifecycle: the config rules, the split
//! of a device into an FTL span and a reserved checkpoint tail, the blank-tail
//! scan, and the self-consistency check a mounted handle has to still pass.
//!
//! Everything here is arithmetic over values the membrane has already read.
//! `../fw_ftl_abi.zig` owns pointer nullability and every call down into
//! `ra8_io_blockdev_*`.

const std = @import("std");
pub const core = @import("root.zig");

/// `fw_ftl_mount_const_t` and `fw_ftl_mount_state_t`.
pub const mount = struct {
    /// Smallest reserved checkpoint tail, in blocks.
    pub const reserved_tail_min: u32 = 1;
    /// Reserved tail was blank, so the tables cold-started.
    pub const state_cold: State = 0;
    /// A checkpoint was found and loaded, so the mapping resumed.
    pub const state_resumed: State = 1;
    /// `fw_ftl_mount_state_t` is `enum : uint8_t`, so a caller's state is one
    /// byte; a wider store through its pointer overwrites whatever follows it.
    pub const State = u8;
};

/// The fields of a `fw_ftl_cfg_t` the rules judge, lifted out of the pointer
/// so the decision is testable without one.
pub const CfgView = struct {
    has_raw: bool,
    has_map: bool,
    has_pblocks: bool,
    has_scratch: bool,
    has_checkpoint: bool,
    checkpoint_bytes: u32,
    logical_blocks: u32,
    reserved_tail_blocks: u32,
};

/// The fields of a mounted `fw_ftl_t` the sync guard judges.
pub const HandleView = struct {
    has_raw: bool,
    has_checkpoint: bool,
    ck_bytes: u32,
    physical_blocks: u32,
    reserved_lba: u32,
    reserved_blocks: u32,
};

/// How a device splits into an FTL span and a reserved tail.
pub const Split = struct {
    /// Physical blocks handed to the FTL, below the tail.
    physical_blocks: u32,
    /// Reserved tail size in bytes.
    tail_bytes: u32,
};

/// `internal_validate_cfg`: single-condition checks only. Geometry against the
/// real device is judged separately, once its capabilities are known.
pub fn validateCfg(cfg: CfgView) core.Err {
    if (!cfg.has_raw) return core.err_null_ptr;
    if (!cfg.has_map) return core.err_null_ptr;
    if (!cfg.has_pblocks) return core.err_null_ptr;
    if (!cfg.has_scratch) return core.err_null_ptr;
    if (!cfg.has_checkpoint) return core.err_null_ptr;
    if (cfg.logical_blocks == 0) return core.err_invalid_size;
    if (cfg.reserved_tail_blocks < mount.reserved_tail_min) return core.err_invalid_size;
    if (cfg.checkpoint_bytes == 0) return core.err_invalid_size;
    return core.ok;
}

/// Bytes a reserved tail of `blocks` occupies. Widened to 64 bits so a tail no
/// `uint32_t` byte count could describe is rejected below rather than wrapping
/// into one that looks satisfiable.
fn tailBytes(blocks: u32, logical_block_bytes: u16) u64 {
    return @as(u64, blocks) * @as(u64, logical_block_bytes);
}

/// `internal_split`: the tail sits at the top of the medium, so the FTL span is
/// everything below it and the first reserved block index equals that span.
pub fn splitFor(caps: core.Caps, cfg: CfgView) core.Outcome(Split) {
    if (caps.logical_block_bytes == 0) {
        return .{ .fault = core.err_invalid_arg };
    }
    if (caps.block_count <= cfg.reserved_tail_blocks) {
        return .{ .fault = core.err_invalid_arg };
    }
    const phys = caps.block_count - cfg.reserved_tail_blocks;
    if (cfg.logical_blocks >= phys or phys - cfg.logical_blocks < core.min_spare) {
        return .{ .fault = core.err_invalid_arg };
    }
    const tail = tailBytes(cfg.reserved_tail_blocks, caps.logical_block_bytes);
    if (@as(u64, cfg.checkpoint_bytes) < tail) {
        return .{ .fault = core.err_invalid_size };
    }
    return .{ .value = .{ .physical_blocks = phys, .tail_bytes = @intCast(tail) } };
}

/// `internal_all_erased`: a reserved tail that reads back wholly blank has
/// never been programmed, the one condition under which a mount may cold-start
/// without discarding anything.
pub fn allErased(buf: []const u8, erase: u8) bool {
    for (buf) |byte| {
        if (byte != erase) return false;
    }
    return true;
}

/// The half of `internal_mounted` that judges the handle alone: was it ever
/// mounted, and does its recorded tail still start where the FTL span ends.
pub fn mountedShape(handle: HandleView) core.Err {
    if (!handle.has_raw) return core.err_not_initialized;
    if (!handle.has_checkpoint) return core.err_invalid_state;
    if (handle.reserved_blocks == 0) return core.err_invalid_state;
    if (handle.reserved_lba != handle.physical_blocks) return core.err_invalid_state;
    return core.ok;
}

/// The half of `internal_mounted` that needs the device: the recorded tail must
/// still lie inside it, and the staging buffer must still cover a whole tail.
pub fn mountedAgainstDevice(handle: HandleView, caps: core.Caps) core.Outcome(u32) {
    if (caps.logical_block_bytes == 0) {
        return .{ .fault = core.err_invalid_arg };
    }
    if (@as(u64, handle.reserved_lba) + @as(u64, handle.reserved_blocks) > caps.block_count) {
        return .{ .fault = core.err_invalid_state };
    }
    const tail = tailBytes(handle.reserved_blocks, caps.logical_block_bytes);
    if (@as(u64, handle.ck_bytes) < tail) {
        return .{ .fault = core.err_invalid_size };
    }
    return .{ .value = @intCast(tail) };
}

/// The gate both `internal_resolve` and `fw_ftl_sync` apply to the checkpoint
/// length the FTL reports: it has to fit the tail it is going to live in.
pub fn checkpointFits(need: u32, tail_bytes: u32) core.Err {
    return if (need > tail_bytes) core.err_invalid_size else core.ok;
}

fn goodCfg() CfgView {
    return .{
        .has_raw = true,
        .has_map = true,
        .has_pblocks = true,
        .has_scratch = true,
        .has_checkpoint = true,
        .checkpoint_bytes = 512,
        .logical_blocks = 8,
        .reserved_tail_blocks = 1,
    };
}

fn makeCaps(block_count: u32, block_bytes: u16) core.Caps {
    return .{
        .block_count = block_count,
        .erase_unit_blocks = 1,
        .program_size_bytes = 512,
        .logical_block_bytes = block_bytes,
        .erase_value = 0xFF,
        .must_erase_before_write = true,
        .read_only = false,
    };
}

fn mountedHandle() HandleView {
    return .{
        .has_raw = true,
        .has_checkpoint = true,
        .ck_bytes = 512,
        .physical_blocks = 15,
        .reserved_lba = 15,
        .reserved_blocks = 1,
    };
}

test "a good cfg is accepted" {
    try std.testing.expectEqual(core.ok, validateCfg(goodCfg()));
}

test "each null storage pointer is refused on its own" {
    const fields = [_][]const u8{ "has_raw", "has_map", "has_pblocks", "has_scratch", "has_checkpoint" };
    inline for (fields) |field| {
        var cfg = goodCfg();
        @field(cfg, field) = false;
        try std.testing.expectEqual(core.err_null_ptr, validateCfg(cfg));
    }
}

test "zero logical blocks is a sizing fault, not a null one" {
    var cfg = goodCfg();
    cfg.logical_blocks = 0;
    try std.testing.expectEqual(core.err_invalid_size, validateCfg(cfg));
}

test "a tail below the floor is refused" {
    var cfg = goodCfg();
    cfg.reserved_tail_blocks = mount.reserved_tail_min - 1;
    try std.testing.expectEqual(core.err_invalid_size, validateCfg(cfg));
    cfg.reserved_tail_blocks = mount.reserved_tail_min;
    try std.testing.expectEqual(core.ok, validateCfg(cfg));
}

test "zero staging capacity is refused" {
    var cfg = goodCfg();
    cfg.checkpoint_bytes = 0;
    try std.testing.expectEqual(core.err_invalid_size, validateCfg(cfg));
}

test "the split puts the tail at the top and the FTL below it" {
    const split = switch (splitFor(makeCaps(16, 512), goodCfg())) {
        .value => |v| v,
        .fault => return error.TestUnexpectedResult,
    };
    try std.testing.expectEqual(@as(u32, 15), split.physical_blocks);
    try std.testing.expectEqual(@as(u32, 512), split.tail_bytes);
}

test "a device no larger than its tail cannot host the FTL" {
    switch (splitFor(makeCaps(1, 512), goodCfg())) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_arg, f),
        .value => return error.TestUnexpectedResult,
    }
}

test "the span must leave at least one spare block above the logical count" {
    var cfg = goodCfg();
    cfg.logical_blocks = 15;
    // 16 blocks less a 1-block tail is exactly 15, so there is no spare.
    switch (splitFor(makeCaps(16, 512), cfg)) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_arg, f),
        .value => return error.TestUnexpectedResult,
    }
    cfg.logical_blocks = 15 - core.min_spare;
    try std.testing.expect(splitFor(makeCaps(16, 512), cfg) == .value);
}

test "a staging buffer smaller than the tail is refused" {
    var cfg = goodCfg();
    cfg.checkpoint_bytes = 511;
    switch (splitFor(makeCaps(16, 512), cfg)) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_size, f),
        .value => return error.TestUnexpectedResult,
    }
}

test "tail bytes are computed wide, so a huge tail cannot wrap into range" {
    // 0x800000 blocks of 512 B is 4 GiB exactly, which no u32 byte count can
    // cover; in 32-bit arithmetic it would wrap to 0 and look satisfiable.
    try std.testing.expectEqual(@as(u64, 0x1_0000_0000), tailBytes(0x80_0000, 512));
    var cfg = goodCfg();
    cfg.reserved_tail_blocks = 0x80_0000;
    cfg.checkpoint_bytes = 0xFFFF_FFFF;
    switch (splitFor(makeCaps(0x90_0000, 512), cfg)) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_size, f),
        .value => return error.TestUnexpectedResult,
    }
}

test "a blank tail reads as erased" {
    const blank: [8]u8 = @splat(0xFF);
    try std.testing.expect(allErased(&blank, 0xFF));
    try std.testing.expect(!allErased(&blank, 0x00));
}

test "one programmed byte anywhere means the tail is not blank" {
    var buf: [8]u8 = @splat(0xFF);
    buf[7] = 0xFE;
    try std.testing.expect(!allErased(&buf, 0xFF));
    try std.testing.expect(allErased(buf[0..7], 0xFF));
}

test "an empty span is vacuously erased" {
    const empty: []const u8 = &.{};
    try std.testing.expect(allErased(empty, 0xFF));
}

test "a mounted handle passes its own shape check" {
    try std.testing.expectEqual(core.ok, mountedShape(mountedHandle()));
}

test "an unbound device is not initialized, an unmounted one is invalid_state" {
    var h = mountedHandle();
    h.has_raw = false;
    try std.testing.expectEqual(core.err_not_initialized, mountedShape(h));

    var never = mountedHandle();
    never.has_checkpoint = false;
    try std.testing.expectEqual(core.err_invalid_state, mountedShape(never));

    var zero = mountedHandle();
    zero.reserved_blocks = 0;
    try std.testing.expectEqual(core.err_invalid_state, mountedShape(zero));
}

test "a handle re-bound with a different geometry is caught" {
    // fw_ftl_init over a different span leaves reserved_lba pointing into it.
    var rebound = mountedHandle();
    rebound.physical_blocks = 20;
    try std.testing.expectEqual(core.err_invalid_state, mountedShape(rebound));
}

test "the recorded tail must still lie inside the device" {
    const h = mountedHandle();
    switch (mountedAgainstDevice(h, makeCaps(16, 512))) {
        .value => |tail| try std.testing.expectEqual(@as(u32, 512), tail),
        .fault => return error.TestUnexpectedResult,
    }
    switch (mountedAgainstDevice(h, makeCaps(15, 512))) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_state, f),
        .value => return error.TestUnexpectedResult,
    }
}

test "a staging buffer that no longer covers the tail is refused" {
    var h = mountedHandle();
    h.ck_bytes = 511;
    switch (mountedAgainstDevice(h, makeCaps(16, 512))) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_size, f),
        .value => return error.TestUnexpectedResult,
    }
}

test "a checkpoint longer than its tail is refused" {
    try std.testing.expectEqual(core.ok, checkpointFits(512, 512));
    try std.testing.expectEqual(core.err_invalid_size, checkpointFits(513, 512));
}

test "the mount states keep the C's numbering" {
    // fw_ftl_mount_state_t is `enum : uint8_t`: fw_ftl_mount stores through
    // the caller's one-byte state, so the type must stay one byte wide.
    try std.testing.expectEqual(u8, mount.State);
    try std.testing.expectEqual(@as(mount.State, 0), mount.state_cold);
    try std.testing.expectEqual(@as(mount.State, 1), mount.state_resumed);
    try std.testing.expectEqual(@as(u32, 1), mount.reserved_tail_min);
}

test "zero logical block size is rejected before tail geometry arithmetic" {
    switch (splitFor(makeCaps(16, 0), goodCfg())) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_arg, f),
        .value => return error.TestUnexpectedResult,
    }
    switch (mountedAgainstDevice(mountedHandle(), makeCaps(16, 0))) {
        .fault => |f| try std.testing.expectEqual(core.err_invalid_arg, f),
        .value => return error.TestUnexpectedResult,
    }
}
