//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `.npub` Vela blob loader over `ra8_npu` (RA8P1).
//! Delegates wire-format header, FNV-1a checksum, and region descriptor
//! parsing to the single authoritative `NPU1` parser in `fw_npu/src/vela.zig`
//! (`npu_vela`), adding RA8P1 arena planning, OSPI XIP window checks, and
//! `NpuJob` pointer wiring.

const mmio_bus = @import("mmio_bus.zig");
const npu = @import("npu.zig");
const npub = @import("npu_vela");
const NpuJob = npu.NpuJob;

pub const ok: u16 = 0;
pub const no_mem: u16 = 0x102;
pub const invalid_arg: u16 = 0x103;
pub const invalid_size: u16 = 0x105;
pub const out_of_range: u16 = 0x208;
pub const checksum_mismatch: u16 = 0x502;
pub const null_ptr: u16 = 0x504;

pub const word_bytes: u32 = 4;
pub const header_bytes: u32 = npub.npub_header_bytes;
pub const region_desc_bytes: u32 = npub.npub_region_desc_bytes;
pub const arena_align: u32 = 16;
pub const align_mask: u32 = arena_align - 1;
pub const rflag_alias: u32 = npub.npub_flag_alias;
pub const fnv_prime: u32 = npub.npub_fnv_prime;

pub const max_models: u32 = 16;
const xip_ospi_cs0_min: u32 = 0x8000_0000;
pub const xip_ospi_cs1_min: u32 = 0x9000_0000;
pub const xip_ospi_cs_size: u32 = 0x1000_0000;

pub const NpuArena = extern struct {
    base: ?[*]u8 = null,
    bytes: u32 = 0,
};

pub const NpuFlashWindow = extern struct {
    mapped_base: ?[*]const u8 = null,
    xip_base: u32 = 0,
    window_bytes: u32 = 0,
};

pub const NpuModelEntry = extern struct {
    blob: ?*const anyopaque = null,
    blob_bytes: u32 = 0,
    xip_addr: u32 = 0,
};

pub const NpuModelTable = extern struct {
    models: ?[*]const NpuModelEntry = null,
    count: u32 = 0,
};

fn alignUp(cursor: u32) u32 {
    return (cursor + align_mask) & ~align_mask;
}

fn mapNpubError(ops: anytype, err: npub.Error) u16 {
    return switch (err) {
        error.TruncatedPayload => blk: {
            ops.err("load: buffer smaller than header");
            break :blk invalid_size;
        },
        error.EmptyCommandStream => blk: {
            ops.err("load: empty command stream");
            break :blk invalid_size;
        },
        error.BadNpubMagic => blk: {
            ops.err("load: bad magic");
            break :blk invalid_arg;
        },
        error.UnsupportedNpubVersion => blk: {
            ops.err("load: unsupported version");
            break :blk invalid_arg;
        },
        error.InvalidRegionIndex, error.InvalidMetadata, error.UnalignedPayload => blk: {
            ops.err("load: invalid region or metadata");
            break :blk invalid_arg;
        },
        error.NpubChecksumMismatch => blk: {
            ops.err("load: checksum mismatch");
            break :blk checksum_mismatch;
        },
        error.NpubOutOfBounds => blk: {
            ops.err("load: container span outside blob");
            break :blk out_of_range;
        },
        else => invalid_arg,
    };
}

fn planArena(ops: anytype, view: *const npub.NpubView, out_bytes: *u32) u16 {
    var used: u32 = 0;
    for (view.regions[0..view.region_count]) |region| {
        if (region.baked == null and region.alias_target == null) {
            if (used > (0xFFFF_FFFF - align_mask)) {
                ops.err("plan: arena cursor alignment overflows");
                return invalid_size;
            }
            const aligned = alignUp(used);
            if (region.size_bytes > (0xFFFF_FFFF - aligned)) {
                ops.err("plan: arena requirement exceeds 32 bits");
                return invalid_size;
            }
            used = aligned + region.size_bytes;
        }
    }
    out_bytes.* = used;
    return ok;
}

pub fn load(ops: anytype, blob_opt: ?*const anyopaque, blob_bytes: u32, arena_opt: ?*const NpuArena, out_job_opt: ?*NpuJob) u16 {
    const blob = blob_opt orelse {
        ops.err("blob must not be nullptr");
        return null_ptr;
    };
    const arena = arena_opt orelse {
        ops.err("arena must not be nullptr");
        return null_ptr;
    };
    const out_job = out_job_opt orelse {
        ops.err("out_job must not be nullptr");
        return null_ptr;
    };
    const p: [*]const u8 = @ptrCast(blob);
    const view = npub.parseNpub(p[0..blob_bytes]) catch |e| return mapNpubError(ops, e);

    var needed: u32 = 0;
    const plan = planArena(ops, &view, &needed);
    if (plan != ok) return plan;
    if (needed > arena.bytes) {
        ops.err("load: runtime arena smaller than the blob requires");
        return no_mem;
    }

    var job = NpuJob{};
    var used: u32 = 0;
    for (view.regions[0..view.region_count], 0..) |region, r| {
        if (region.baked) |baked| {
            job.region_base[r] = @intFromPtr(baked.ptr);
        } else if (region.alias_target) |target| {
            job.region_base[r] = job.region_base[target];
        } else {
            const base_ptr = arena.base orelse return null_ptr;
            const aligned = alignUp(used);
            job.region_base[r] = @intFromPtr(base_ptr + aligned);
            used = aligned + region.size_bytes;
        }
    }
    job.cmd_stream = view.cmd_stream.ptr;
    job.cmd_stream_bytes = @intCast(view.cmd_stream.len);
    job.region_count = view.region_count;
    out_job.* = job;
    return ok;
}

pub fn arenaBytes(ops: anytype, blob_opt: ?*const anyopaque, blob_bytes: u32, out_bytes_opt: ?*u32) u16 {
    const blob = blob_opt orelse {
        ops.err("blob must not be nullptr");
        return null_ptr;
    };
    const out_bytes = out_bytes_opt orelse {
        ops.err("out_bytes must not be nullptr");
        return null_ptr;
    };
    const p: [*]const u8 = @ptrCast(blob);
    const view = npub.parseNpub(p[0..blob_bytes]) catch |e| return mapNpubError(ops, e);
    return planArena(ops, &view, out_bytes);
}

fn validateTable(ops: anytype, table_opt: ?*const NpuModelTable) u16 {
    const table = table_opt orelse {
        ops.err("table must not be nullptr");
        return null_ptr;
    };
    if (table.models == null) {
        ops.err("table->models must not be nullptr");
        return null_ptr;
    }
    if (table.count == 0) {
        ops.err("model table: count must be > 0");
        return invalid_arg;
    }
    if (table.count > max_models) {
        ops.err("model table: count exceeds max models");
        return invalid_arg;
    }
    return ok;
}

pub fn modelFromFlash(ops: anytype, win_opt: ?*const NpuFlashWindow, xip_offset: u32, blob_bytes: u32, out_opt: ?*NpuModelEntry) u16 {
    const win = win_opt orelse {
        ops.err("window must not be nullptr");
        return null_ptr;
    };
    const mapped = win.mapped_base orelse {
        ops.err("window->mapped_base must not be nullptr");
        return null_ptr;
    };
    const out = out_opt orelse {
        ops.err("out_entry must not be nullptr");
        return null_ptr;
    };
    if (win.xip_base != xip_ospi_cs0_min and win.xip_base != xip_ospi_cs1_min) {
        ops.err("flash bind: xip_base outside OSPI0 CS0/CS1");
        return invalid_arg;
    }
    if (win.window_bytes == 0) {
        ops.err("flash bind: empty window");
        return invalid_size;
    }
    if (win.window_bytes > xip_ospi_cs_size) {
        ops.err("flash bind: window exceeds 256 MiB OSPI decode space");
        return out_of_range;
    }
    if (blob_bytes < header_bytes) {
        ops.err("flash bind: blob shorter than header");
        return invalid_size;
    }
    if (xip_offset > win.window_bytes) {
        ops.err("flash bind: offset outside window");
        return out_of_range;
    }
    if (blob_bytes > (win.window_bytes - xip_offset)) {
        ops.err("flash bind: blob span exceeds window");
        return out_of_range;
    }
    const p = mapped + xip_offset;
    var scratch: u32 = 0;
    const err = arenaBytes(ops, p, blob_bytes, &scratch);
    if (err != ok) return err;
    out.* = .{
        .blob = p,
        .blob_bytes = blob_bytes,
        .xip_addr = win.xip_base + xip_offset,
    };
    return ok;
}

pub fn sharedArenaBytes(ops: anytype, table_opt: ?*const NpuModelTable, out_opt: ?*u32) u16 {
    const tbl = validateTable(ops, table_opt);
    if (tbl != ok) return tbl;
    const out_bytes = out_opt orelse {
        ops.err("out_bytes must not be nullptr");
        return null_ptr;
    };
    const table = table_opt orelse return null_ptr;
    const models = table.models orelse return null_ptr;
    var max_bytes: u32 = 0;
    var i: u32 = 0;
    while (i < table.count) : (i += 1) {
        const blob = models[i].blob orelse {
            ops.err("table model blob must not be nullptr");
            return null_ptr;
        };
        var need: u32 = 0;
        const err = arenaBytes(ops, blob, models[i].blob_bytes, &need);
        if (err != ok) return err;
        if (need > max_bytes) max_bytes = need;
    }
    out_bytes.* = max_bytes;
    return ok;
}

pub fn tableLoad(ops: anytype, table_opt: ?*const NpuModelTable, model_index: u32, arena_opt: ?*const NpuArena, out_job_opt: ?*NpuJob) u16 {
    const tbl = validateTable(ops, table_opt);
    if (tbl != ok) return tbl;
    const arena = arena_opt orelse {
        ops.err("shared_arena must not be nullptr");
        return null_ptr;
    };
    const out_job = out_job_opt orelse {
        ops.err("out_job must not be nullptr");
        return null_ptr;
    };
    const table = table_opt orelse return null_ptr;
    if (model_index >= table.count) {
        ops.err("table_load: model index out of range");
        return out_of_range;
    }
    if (arena.bytes > 0) {
        const base = arena.base orelse {
            ops.err("shared_arena->base must not be nullptr");
            return null_ptr;
        };
        if ((@intFromPtr(base) & align_mask) != 0) {
            ops.err("table_load: shared_arena->base must be 16-byte aligned");
            return invalid_arg;
        }
    }
    const entry = table.models.?[model_index];
    return load(ops, entry.blob, entry.blob_bytes, arena, out_job);
}

const std = @import("std");
const l = @This();

const Ops = struct {
    pub const err = mmio_bus.NoopOps.err;
};

fn writeWord(buf: []u8, word_idx: u32, val: u32) void {
    std.mem.writeInt(u32, buf[word_idx * 4 ..][0..4], val, .little);
}

fn buildBlob(buf: []u8) u32 {
    @memset(buf, 0);
    const total: u32 = 88;
    writeWord(buf, 0, npub.npub_magic);
    writeWord(buf, 1, npub.npub_version);
    writeWord(buf, 2, total);
    writeWord(buf, 3, 2);
    writeWord(buf, 4, 80);
    writeWord(buf, 5, 8);
    writeWord(buf[32..], 1, npub.npub_flag_baked);
    writeWord(buf[32..], 2, 16);
    writeWord(buf[32..], 3, 64);
    writeWord(buf[48..], 1, 0);
    writeWord(buf[48..], 2, 20);
    writeWord(buf, 7, npub.fnv1a32(buf[32..total]));
    return total;
}

test "npu_loader validates blob, plans arena, and resolves flash/table" {
    var blob: [128]u8 = undefined;
    const total = buildBlob(&blob);
    var need: u32 = 0;
    try std.testing.expectEqual(l.ok, l.arenaBytes(Ops{}, &blob, total, &need));
    try std.testing.expectEqual(@as(u32, 20), need);

    var arena_buf: [32]u8 align(16) = undefined;
    var job = l.NpuJob{};
    const small = l.NpuArena{ .base = &arena_buf, .bytes = 19 };
    try std.testing.expectEqual(l.no_mem, l.load(Ops{}, &blob, total, &small, &job));

    const exact = l.NpuArena{ .base = &arena_buf, .bytes = 20 };
    try std.testing.expectEqual(l.ok, l.load(Ops{}, &blob, total, &exact, &job));
    try std.testing.expectEqual(@as(u32, 8), job.cmd_stream_bytes);
    try std.testing.expectEqual(@as(u8, 2), job.region_count);

    const win = l.NpuFlashWindow{ .mapped_base = &blob, .xip_base = l.xip_ospi_cs0_min, .window_bytes = 256 };
    var entry = l.NpuModelEntry{};
    try std.testing.expectEqual(l.ok, l.modelFromFlash(Ops{}, &win, 0, total, &entry));
    const entries = [_]l.NpuModelEntry{entry};
    const tbl = l.NpuModelTable{ .models = &entries, .count = 1 };
    var shared_need: u32 = 0;
    try std.testing.expectEqual(l.ok, l.sharedArenaBytes(Ops{}, &tbl, &shared_need));
    try std.testing.expectEqual(@as(u32, 20), shared_need);
    try std.testing.expectEqual(l.ok, l.tableLoad(Ops{}, &tbl, 0, &exact, &job));
}
