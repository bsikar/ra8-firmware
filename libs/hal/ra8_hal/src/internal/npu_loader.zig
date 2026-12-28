//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `.npub` Vela blob loader over `ra8_npu` (RA8P1).
//! Pure: parses caller-provided `.npub` buffers and outputs `NpuJob`.

const mmio_bus = @import("mmio_bus.zig");
const npu = @import("npu.zig");
const NpuJob = npu.NpuJob;

pub const ok: u16 = 0;
pub const no_mem: u16 = 0x102;
pub const invalid_arg: u16 = 0x103;
pub const invalid_size: u16 = 0x105;
pub const out_of_range: u16 = 0x208;
pub const checksum_mismatch: u16 = 0x502;
pub const null_ptr: u16 = 0x504;

const blob_magic: u32 = 0x3155_504E;
const blob_version: u32 = 1;
pub const word_bytes: u32 = 4;
pub const header_bytes: u32 = 32;
pub const region_desc_bytes: u32 = 16;
pub const arena_align: u32 = 16;
pub const align_mask: u32 = arena_align - 1;

const word_magic: u32 = 0;
const word_version: u32 = 1;
const word_total_bytes: u32 = 2;
const word_region_count: u32 = 3;
const word_cmd_offset: u32 = 4;
const word_cmd_bytes: u32 = 5;
const word_checksum: u32 = 7;

const rdesc_flags: u32 = 1;
const rdesc_size: u32 = 2;
const rdesc_data_offset: u32 = 3;
const rflag_baked: u32 = 0x1;
pub const rflag_alias: u32 = 0x2;

const fnv_offset: u32 = 0x811C_9DC5;
pub const fnv_prime: u32 = 0x0100_0193;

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

fn readWord(buf: [*]const u8, byte_off: u32) u32 {
    return @as(u32, buf[byte_off]) |
        (@as(u32, buf[byte_off + 1]) << 8) |
        (@as(u32, buf[byte_off + 2]) << 16) |
        (@as(u32, buf[byte_off + 3]) << 24);
}

fn spanOk(offset: u32, size: u32, limit: u32) bool {
    return size <= limit and offset <= (limit - size);
}

fn alignUp(cursor: u32) u32 {
    return (cursor + align_mask) & ~align_mask;
}

const HeaderInfo = struct {
    total: u32,
    rcount: u32,
    coff: u32,
    cbytes: u32,
};

fn validate(ops: anytype, p: [*]const u8, blob_bytes: u32, out: *HeaderInfo) u16 {
    if (blob_bytes < header_bytes) {
        ops.err("load: buffer smaller than header");
        return invalid_size;
    }
    if (readWord(p, word_magic * word_bytes) != blob_magic) {
        ops.err("load: bad magic");
        return invalid_arg;
    }
    if (readWord(p, word_version * word_bytes) != blob_version) {
        ops.err("load: unsupported version");
        return invalid_arg;
    }
    const total = readWord(p, word_total_bytes * word_bytes);
    if (!spanOk(0, total, blob_bytes)) {
        ops.err("load: total_bytes exceeds buffer");
        return out_of_range;
    }
    const rcount = readWord(p, word_region_count * word_bytes);
    if (rcount > npu.region_count) {
        ops.err("load: too many regions");
        return invalid_arg;
    }
    const coff = readWord(p, word_cmd_offset * word_bytes);
    const cbytes = readWord(p, word_cmd_bytes * word_bytes);
    if (cbytes == 0) {
        ops.err("load: empty command stream");
        return invalid_size;
    }
    if (!spanOk(coff, cbytes, total)) {
        ops.err("load: command stream outside blob");
        return out_of_range;
    }
    if (!spanOk(header_bytes, rcount * region_desc_bytes, total)) {
        ops.err("load: region table outside blob");
        return out_of_range;
    }
    var digest = fnv_offset;
    var i: u32 = header_bytes;
    while (i < total) : (i += 1) {
        digest = (digest ^ p[i]) *% fnv_prime;
    }
    if (digest != readWord(p, word_checksum * word_bytes)) {
        ops.err("load: checksum mismatch");
        return checksum_mismatch;
    }
    out.* = .{ .total = total, .rcount = rcount, .coff = coff, .cbytes = cbytes };
    return ok;
}

fn planArena(ops: anytype, p: [*]const u8, rcount: u32, out_bytes: *u32) u16 {
    var used: u32 = 0;
    var r: u32 = 0;
    while (r < rcount) : (r += 1) {
        const desc_off = header_bytes + r * region_desc_bytes;
        const flags = readWord(p, desc_off + rdesc_flags * word_bytes);
        if ((flags & (rflag_baked | rflag_alias)) == 0) {
            const size = readWord(p, desc_off + rdesc_size * word_bytes);
            if (used > (0xFFFF_FFFF - align_mask)) {
                ops.err("plan: arena cursor alignment overflows");
                return invalid_size;
            }
            const aligned = alignUp(used);
            if (size > (0xFFFF_FFFF - aligned)) {
                ops.err("plan: arena requirement exceeds 32 bits");
                return invalid_size;
            }
            used = aligned + size;
        }
    }
    out_bytes.* = used;
    return ok;
}

fn placeAlias(ops: anytype, p: [*]const u8, desc_off: u32, index: u32, flags: u32, job: *const NpuJob, out_base: *u64) u16 {
    if ((flags & rflag_baked) != 0) {
        ops.err("load: region is both baked and an alias");
        return invalid_arg;
    }
    const target = readWord(p, desc_off + rdesc_data_offset * word_bytes);
    if (target >= index) {
        ops.err("load: alias target is not an earlier region");
        return invalid_arg;
    }
    const size = readWord(p, desc_off + rdesc_size * word_bytes);
    const target_off = header_bytes + target * region_desc_bytes;
    const target_size = readWord(p, target_off + rdesc_size * word_bytes);
    if (size != target_size) {
        ops.err("load: alias size differs from its target");
        return invalid_arg;
    }
    out_base.* = job.region_base[target];
    return ok;
}

fn placeRegion(ops: anytype, p: [*]const u8, total: u32, desc_off: u32, arena: *const NpuArena, used: *u32, out_base: *u64) u16 {
    const flags = readWord(p, desc_off + rdesc_flags * word_bytes);
    const size = readWord(p, desc_off + rdesc_size * word_bytes);
    if ((flags & rflag_baked) != 0) {
        const data_off = readWord(p, desc_off + rdesc_data_offset * word_bytes);
        if (!spanOk(data_off, size, total)) {
            ops.err("load: baked region outside blob");
            return out_of_range;
        }
        out_base.* = @intFromPtr(p + data_off);
        return ok;
    }
    const base_ptr = arena.base orelse return null_ptr;
    const aligned = alignUp(used.*);
    out_base.* = @intFromPtr(base_ptr + aligned);
    used.* = aligned + size;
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
    var info: HeaderInfo = undefined;
    const val = validate(ops, p, blob_bytes, &info);
    if (val != ok) return val;

    var needed: u32 = 0;
    const plan = planArena(ops, p, info.rcount, &needed);
    if (plan != ok) return plan;
    if (needed > arena.bytes) {
        ops.err("load: runtime arena smaller than the blob requires");
        return no_mem;
    }

    var job = NpuJob{};
    var used: u32 = 0;
    var r: u32 = 0;
    while (r < info.rcount) : (r += 1) {
        const desc_off = header_bytes + r * region_desc_bytes;
        const flags = readWord(p, desc_off + rdesc_flags * word_bytes);
        const rgn = if ((flags & rflag_alias) != 0)
            placeAlias(ops, p, desc_off, r, flags, &job, &job.region_base[r])
        else
            placeRegion(ops, p, info.total, desc_off, arena, &used, &job.region_base[r]);
        if (rgn != ok) return rgn;
    }
    job.cmd_stream = p + info.coff;
    job.cmd_stream_bytes = info.cbytes;
    job.region_count = @truncate(info.rcount);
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
    var info: HeaderInfo = undefined;
    const val = validate(ops, p, blob_bytes, &info);
    if (val != ok) return val;
    return planArena(ops, p, info.rcount, out_bytes);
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

fn fnv1a(bytes: []const u8) u32 {
    var d = l.fnv_offset;
    for (bytes) |b| d = (d ^ b) *% l.fnv_prime;
    return d;
}

fn buildBlob(buf: []u8) u32 {
    @memset(buf, 0);
    const total: u32 = 88;
    writeWord(buf, l.word_magic, l.blob_magic);
    writeWord(buf, l.word_version, l.blob_version);
    writeWord(buf, l.word_total_bytes, total);
    writeWord(buf, l.word_region_count, 2);
    writeWord(buf, l.word_cmd_offset, 80);
    writeWord(buf, l.word_cmd_bytes, 8);
    writeWord(buf[32..], l.rdesc_flags, l.rflag_baked);
    writeWord(buf[32..], l.rdesc_size, 16);
    writeWord(buf[32..], l.rdesc_data_offset, 64);
    writeWord(buf[48..], l.rdesc_flags, 0);
    writeWord(buf[48..], l.rdesc_size, 20);
    writeWord(buf, l.word_checksum, fnv1a(buf[32..total]));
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
