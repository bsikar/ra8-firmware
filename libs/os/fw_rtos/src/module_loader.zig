//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Relocatable TXM-equivalent static Zig module loader and SVC syscall
//! dispatcher for Cortex-M85 / Cortex-M33 (`RA8FW-1620`).
//!
//! Loads self-contained `RMOD` binary images into caller-owned static RAM
//! arenas with zero heap allocation:
//! - Validates header magic, ABI version, alignment, bounds, and CRC32.
//! - Enforces W^X separation (RX code/rodata vs RW-XN data/bss/stack).
//! - Applies bounded relative 32-bit word relocations strictly inside the module.
//! - Compiles the module's PMSAv8 MPU table + capability grant table.
//! - Spawns the module entry thread in unprivileged Thread mode (`nPRIV=1`).

const std = @import("std");
const cfg_mod = @import("config.zig");
const tcb_mod = @import("tcb.zig");
const sched_mod = @import("scheduler.zig");
const mpu = @import("mpu.zig");
const tz = @import("tz.zig");
const grant_mod = @import("grant.zig");

const ModuleId = cfg_mod.ModuleId;
const ThreadId = cfg_mod.ThreadId;
const Priority = cfg_mod.Priority;
const Capabilities = grant_mod.Capabilities;
const SyscallKind = grant_mod.SyscallKind;
/// 4-byte binary magic for relocatable Zig RTOS modules ("RMOD").
pub const module_magic: [4]u8 = .{ 'R', 'M', 'O', 'D' };
pub const module_abi_version: u16 = 1;

/// Module header flag: module uses hardware FPU / MVE context.
pub const flag_use_fp: u16 = 1 << 0;

/// Hardware fault context captured when an isolated module takes MemManage/BusFault.
pub const FaultInfo = extern struct {
    thread_id: u32 = 0,
    module_id: u32 = 0,
    pc: u32 = 0,
    shcsr: u32 = 0,
    cfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    control: u32 = 0,
};

pub const ModuleFaultCallback = *const fn (mid: ModuleId, tid: ThreadId, info: *const FaultInfo) void;
pub const ModuleExitCallback = *const fn (mid: ModuleId, code: u32) void;
pub const AppRequestHandler = *const fn (mid: ModuleId, req: u32, arg0: u32, arg1: u32, arg2: u32) i32;

/// Fixed 48-byte binary header at offset 0 of a relocatable module image.
/// Layout on disk / MRAM:
/// [0 .. 48): ModuleHeader
/// [48 .. 48 + reloc_count * 4): RelocEntry array (u32 offsets into data)
/// [code_offset .. code_offset + code): Code + rodata (32-byte aligned size)
/// [data_offset .. data_offset + data): Initialized .data payload
pub const ModuleHeader = extern struct {
    magic: [4]u8 = module_magic,
    abi_version: u16 = module_abi_version,
    flags: u16 = 0,
    code_size: u32 = 0,
    data_size: u32 = 0,
    bss_size: u32 = 0,
    entry_offset: u32 = 0,
    stack_size: u32 = 1024,
    reloc_count: u32 = 0,
    requested_caps: u32 = 0,
    priority: u8 = cfg_mod.prio_normal,
    time_slice_ticks: u8 = 0,
    _pad: u16 = 0,
    /// CRC-32 (IEEE 802.3) over everything after `ModuleHeader` (relocs + code + data).
    payload_crc32: u32 = 0,
    /// Reserved for future signature/manifest extension.
    _reserved: u32 = 0,
};

comptime {
    std.debug.assert(@sizeOf(ModuleHeader) == 48);
}

/// One relative 32-bit word relocation entry:
/// adds `base_delta` (`code_base` if `target_section == 0`, `data_base` if `1`)
/// to the little-endian `u32` at `data_base + offset`.
pub const RelocEntry = extern struct {
    offset_in_data: u32,
};

pub const LoaderError = error{
    ImageTooSmall,
    BadMagic,
    UnsupportedAbi,
    ChecksumMismatch,
    InvalidSegmentSize,
    EntryOutOfBounds,
    RelocationOutOfBounds,
    ArenaTooSmall,
    ArenaUnaligned,
    OutOfModuleSlots,
    ModuleNotLoaded,
    InvalidSyscall,
    GrantFailed,
    ThreadCreateFailed,
};

/// Architectural Armv8-M SCB cache-maintenance register addresses for I/D-cache
/// coherence when loading executable module code into write-back cached RAM.
const scb_ccr: usize = 0xE000_ED14;
const scb_ctr: usize = 0xE000_ED7C;
const scb_iciallu: usize = 0xE000_EF50;
const scb_dccmvac: usize = 0xE000_EF68;
const ccr_dc_mask: u32 = 1 << 16;
const ccr_ic_mask: u32 = 1 << 17;
const default_dcache_line_bytes: usize = 32;

/// Optional cache-coherence hooks for host verification or board-specific overrides.
pub const CodeCacheOps = struct {
    clean_dcache_range: *const fn (addr: usize, len: usize) void,
    invalidate_icache_all: *const fn () void,
    barrier: *const fn () void,
};

var s_code_cache_ops: ?CodeCacheOps = null;

/// Install or clear cache-coherence hooks used by `syncCodeCache`.
pub fn setCodeCacheOps(ops: ?CodeCacheOps) void {
    s_code_cache_ops = ops;
}

inline fn readScbReg32(addr: usize) u32 {
    const ptr: *const volatile u32 = @ptrFromInt(addr);
    return ptr.*;
}

inline fn writeScbReg32(addr: usize, val: u32) void {
    const ptr: *volatile u32 = @ptrFromInt(addr);
    ptr.* = val;
}

fn dcacheLineBytes() usize {
    if (comptime cfg_mod.is_armv8m_target) {
        const dmin: u5 = @intCast((readScbReg32(scb_ctr) >> 16) & 0xF);
        const bytes: usize = @as(usize, 4) << dmin;
        return if (bytes >= 4) bytes else default_dcache_line_bytes;
    }
    return default_dcache_line_bytes;
}

/// Clean D-cache over `[code_addr, code_addr + code_size)`, invalidate the
/// I-cache (`ICIALLU`), and execute `dsb sy; isb` so newly loaded module
/// instructions are visible to instruction fetch on Cortex-M85 / Armv8-M.
pub fn syncCodeCache(code_addr: usize, code_size: usize) void {
    if (s_code_cache_ops) |ops| {
        ops.clean_dcache_range(code_addr, code_size);
        ops.invalidate_icache_all();
        ops.barrier();
        return;
    }
    if (comptime cfg_mod.is_armv8m_target) {
        const ccr = readScbReg32(scb_ccr);
        if (code_size > 0 and (ccr & ccr_dc_mask) != 0) {
            const line = dcacheLineBytes();
            const mask = line - 1;
            const start = code_addr & ~mask;
            const end_ov = @addWithOverflow(code_addr, code_size - 1);
            const last_byte: usize = if (end_ov[1] != 0) ~@as(usize, 0) else end_ov[0];
            const last_line = last_byte & ~mask;
            asm volatile ("dsb sy" ::: .{ .memory = true });
            var cur = start;
            while (true) {
                writeScbReg32(scb_dccmvac, @truncate(cur));
                if (cur >= last_line) break;
                cur +%= line;
            }
            asm volatile ("dsb sy" ::: .{ .memory = true });
        }
        if ((ccr & ccr_ic_mask) != 0) {
            writeScbReg32(scb_iciallu, 0);
        }
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

/// Compute standard IEEE 802.3 CRC-32 without lookup table (tiny footprint).
pub fn crc32(bytes: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (bytes) |b| {
        crc ^= b;
        var bit: u4 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = @as(u32, 0) -% (crc & 1);
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    return ~crc;
}

/// Round `val` up to a multiple of PMSAv8's 32-byte granule.
pub fn alignUp32(val: u32) u32 {
    return (val + (mpu.granule_bytes - 1)) & ~(mpu.granule_bytes - 1);
}

/// Return value produced by the kernel syscall dispatcher.
pub const SyscallResult = struct {
    status: i32,
    value: u32 = 0,
};

/// Static TXM-equivalent module manager bound to a `Kernel(cfg)`.
pub fn ModuleManager(comptime cfg: cfg_mod.KernelConfig) type {
    comptime cfg.validate();
    const KernelType = sched_mod.Kernel(cfg);
    const GrantTableType = grant_mod.ModuleGrantTable(cfg);

    return struct {
        const Self = @This();

        pub const LoadedModule = struct {
            active: bool = false,
            id: ModuleId = cfg_mod.kernel_module_id,
            entry_thread: ThreadId = cfg_mod.invalid_tid,
            code_base: u32 = 0,
            code_size: u32 = 0,
            data_base: u32 = 0,
            data_size: u32 = 0,
            stack_base: u32 = 0,
            stack_size: u32 = 0,
            entry_addr: u32 = 0,
            relocs_applied: u32 = 0,
            grants: GrantTableType = .{},
        };

        kernel: *KernelType,
        modules: [cfg.max_modules]LoadedModule = @splat(.{}),
        reserved: [4]mpu.ReservedRange = .{
            .{
                .base = mpu.ek_ra8d2_shared_sram_base,
                .end_exclusive = mpu.ek_ra8d2_shared_sram_end,
            },
            .{ .base = 0, .end_exclusive = 0 },
            .{ .base = 0, .end_exclusive = 0 },
            .{ .base = 0, .end_exclusive = 0 },
        },
        reserved_count: usize = 1,
        tz_boundary: ?tz.TzBoundary = null,
        syscall_count: u64 = 0,
        denied_syscall_count: u64 = 0,
        fault_count: u64 = 0,
        fault_callback: ?ModuleFaultCallback = null,
        exit_callback: ?ModuleExitCallback = null,
        app_request_handler: ?AppRequestHandler = null,

        pub fn init(kernel: *KernelType, tz_boundary: ?tz.TzBoundary) Self {
            return .{
                .kernel = kernel,
                .tz_boundary = tz_boundary,
            };
        }

        /// Load a relocatable `RMOD` image into a caller-supplied static RAM arena
        /// (with an explicit 32-bit target virtual/physical base address `arena_base`
        /// so host tests can simulate real Cortex-M85/M33 SRAM/MRAM maps!).
        ///
        /// `allowed_caps` caps the maximum privileges the module may receive
        /// (`effective_caps = header.requested_caps & allowed_caps`).
        pub fn loadModule(
            self: *Self,
            image: []const u8,
            arena: []u8,
            arena_base: u32,
            allowed_caps: Capabilities,
            auto_start: bool,
        ) LoaderError!ModuleId {
            if (image.len < @sizeOf(ModuleHeader)) return LoaderError.ImageTooSmall;
            if ((arena_base % mpu.granule_bytes) != 0) return LoaderError.ArenaUnaligned;

            const hdr = std.mem.bytesToValue(ModuleHeader, image[0..@sizeOf(ModuleHeader)]);
            if (!std.mem.eql(u8, &hdr.magic, &module_magic)) return LoaderError.BadMagic;
            if (hdr.abi_version != module_abi_version) return LoaderError.UnsupportedAbi;
            if (hdr.code_size == 0) return LoaderError.InvalidSegmentSize;
            if (hdr.entry_offset >= hdr.code_size) return LoaderError.EntryOutOfBounds;
            if (hdr.stack_size < tcb_mod.min_stack_bytes) return LoaderError.InvalidSegmentSize;

            const reloc_bytes = std.math.mul(usize, hdr.reloc_count, @sizeOf(RelocEntry)) catch return LoaderError.InvalidSegmentSize;
            const payload_start: usize = @sizeOf(ModuleHeader);
            const code_start = std.math.add(usize, payload_start, reloc_bytes) catch return LoaderError.ImageTooSmall;
            const data_start = std.math.add(usize, code_start, hdr.code_size) catch return LoaderError.ImageTooSmall;
            const expected_len = std.math.add(usize, data_start, hdr.data_size) catch return LoaderError.ImageTooSmall;
            if (image.len < expected_len) return LoaderError.ImageTooSmall;

            const actual_crc = crc32(image[payload_start..expected_len]);
            if (actual_crc != hdr.payload_crc32) return LoaderError.ChecksumMismatch;

            // Compute 32-byte aligned PMSAv8 segment sizes (W^X separation).
            if (hdr.code_size > std.math.maxInt(u32) - mpu.granule_bytes or
                hdr.stack_size > std.math.maxInt(u32) - mpu.granule_bytes)
            {
                return LoaderError.InvalidSegmentSize;
            }
            const code_region_size = alignUp32(hdr.code_size);
            const raw_data_total = @as(u64, hdr.data_size) + @as(u64, hdr.bss_size);
            if (raw_data_total > std.math.maxInt(u32) - mpu.granule_bytes) {
                return LoaderError.InvalidSegmentSize;
            }
            const data_region_size = alignUp32(@max(@as(u32, @intCast(raw_data_total)), mpu.granule_bytes));
            const stack_region_size = alignUp32(hdr.stack_size);

            const total_arena_needed: u64 =
                @as(u64, code_region_size) +
                @as(u64, data_region_size) +
                @as(u64, stack_region_size);
            if (total_arena_needed > arena.len) return LoaderError.ArenaTooSmall;
            if (@as(u64, arena_base) + total_arena_needed > (@as(u64, 1) << 32)) {
                return LoaderError.ArenaTooSmall;
            }

            // Find free module slot.
            var free_slot: ?usize = null;
            for (self.modules, 0..) |m, i| {
                if (!m.active) {
                    free_slot = i;
                    break;
                }
            }
            const slot_idx = free_slot orelse return LoaderError.OutOfModuleSlots;
            const mid: ModuleId = @intCast(slot_idx);

            const code_off: usize = 0;
            const data_off: usize = code_region_size;
            const stack_off: usize = data_off + data_region_size;

            const code_base = arena_base;
            const data_base = arena_base + code_region_size;
            const stack_base = data_base + data_region_size;

            // Intersect requested capabilities with policy ceiling.
            const eff_caps_bits: u32 = hdr.requested_caps & @as(u32, @bitCast(allowed_caps));
            const eff_caps: Capabilities = @bitCast(eff_caps_bits);

            const tz_ptr: ?*const tz.TzBoundary = if (self.tz_boundary) |*b| b else null;
            const grant_table = GrantTableType.init(
                mid,
                eff_caps,
                code_base,
                code_region_size,
                data_base,
                data_region_size,
                stack_base,
                stack_region_size,
                self.reserved[0..self.reserved_count],
                tz_ptr,
            ) catch return LoaderError.GrantFailed;

            // Copy code + .data and zero padding/.bss/stack inside the static arena.
            @memset(arena[0..@intCast(total_arena_needed)], 0);
            @memcpy(arena[code_off .. code_off + hdr.code_size], image[code_start .. code_start + hdr.code_size]);
            if (hdr.data_size > 0) {
                @memcpy(arena[data_off .. data_off + hdr.data_size], image[data_start .. data_start + hdr.data_size]);
            }

            // Apply bounded relative 32-bit word relocations strictly inside .data.
            var relocs_applied: u32 = 0;
            var r_idx: u32 = 0;
            while (r_idx < hdr.reloc_count) : (r_idx += 1) {
                const entry_off = payload_start + @as(usize, r_idx) * @sizeOf(RelocEntry);
                const reloc = std.mem.bytesToValue(RelocEntry, image[entry_off .. entry_off + 4]);
                if (@as(u64, reloc.offset_in_data) + 4 > hdr.data_size or (reloc.offset_in_data % 4) != 0) {
                    return LoaderError.RelocationOutOfBounds;
                }
                const target_pos = data_off + @as(usize, reloc.offset_in_data);
                const raw_val = std.mem.readInt(u32, arena[target_pos..][0..4], .little);
                // High bit 31 clear => offset relative to code_base; set => offset relative to data_base.
                const is_data_ref = (raw_val & 0x8000_0000) != 0;
                const rel_off = raw_val & 0x7FFF_FFFF;
                const relocated: u32 = if (is_data_ref) blk: {
                    if (rel_off >= data_region_size) return LoaderError.RelocationOutOfBounds;
                    break :blk data_base + rel_off;
                } else blk: {
                    if (rel_off >= code_region_size) return LoaderError.RelocationOutOfBounds;
                    break :blk code_base + rel_off;
                };
                std.mem.writeInt(u32, arena[target_pos..][0..4], relocated, .little);
                relocs_applied += 1;
            }

            // Ensure newly copied executable code is cleaned from D-cache and
            // I-cache is invalidated with full synchronization before scheduling.
            syncCodeCache(@as(usize, code_base), @as(usize, code_region_size));

            self.modules[slot_idx] = .{
                .active = true,
                .id = mid,
                .code_base = code_base,
                .code_size = code_region_size,
                .data_base = data_base,
                .data_size = data_region_size,
                .stack_base = stack_base,
                .stack_size = stack_region_size,
                .entry_addr = code_base + hdr.entry_offset,
                .relocs_applied = relocs_applied,
                .grants = grant_table,
            };

            const prio: Priority = @truncate(@min(hdr.priority, @as(u8, cfg_mod.prio_idle - 1)));
            const tid = self.kernel.createThread(.{
                .name = "module",
                .entry_addr = code_base + hdr.entry_offset,
                .arg = mid,
                .priority = prio,
                .time_slice_ticks = hdr.time_slice_ticks,
                .stack = arena[stack_off .. stack_off + stack_region_size],
                .privilege = .unprivileged,
                .world = .non_secure,
                .module_id = mid,
                .mpu_table_ptr = @intFromPtr(&self.modules[slot_idx].grants.encoded_mpu),
                .mpu_region_count = self.modules[slot_idx].grants.encoded_count,
                .pic_base = data_base,
                .use_fp = (hdr.flags & flag_use_fp) != 0,
                .auto_start = false,
            }) catch {
                self.modules[slot_idx].active = false;
                return LoaderError.ThreadCreateFailed;
            };

            self.modules[slot_idx].entry_thread = tid;
            if (auto_start) {
                self.kernel.resumeThread(tid) catch return LoaderError.ThreadCreateFailed;
            }
            return mid;
        }

        /// Load a relocatable `RMOD` image executing code in-place from `image_base_addr`
        /// (typically MRAM/flash) while placing `.data`, `.bss`, and stack in `ram_arena`
        /// at `ram_arena_base`.
        pub fn loadModuleInPlace(
            self: *Self,
            image: []const u8,
            image_base_addr: u32,
            ram_arena: []u8,
            ram_arena_base: u32,
            allowed_caps: Capabilities,
            auto_start: bool,
        ) LoaderError!ModuleId {
            if (image.len < @sizeOf(ModuleHeader)) return LoaderError.ImageTooSmall;
            if ((ram_arena_base % mpu.granule_bytes) != 0) return LoaderError.ArenaUnaligned;

            const hdr = std.mem.bytesToValue(ModuleHeader, image[0..@sizeOf(ModuleHeader)]);
            if (!std.mem.eql(u8, &hdr.magic, &module_magic)) return LoaderError.BadMagic;
            if (hdr.abi_version != module_abi_version) return LoaderError.UnsupportedAbi;
            if (hdr.code_size == 0) return LoaderError.InvalidSegmentSize;
            if (hdr.entry_offset >= hdr.code_size) return LoaderError.EntryOutOfBounds;
            if (hdr.stack_size < tcb_mod.min_stack_bytes) return LoaderError.InvalidSegmentSize;

            const reloc_bytes = std.math.mul(usize, hdr.reloc_count, @sizeOf(RelocEntry)) catch return LoaderError.InvalidSegmentSize;
            const payload_start: usize = @sizeOf(ModuleHeader);
            const code_start = std.math.add(usize, payload_start, reloc_bytes) catch return LoaderError.ImageTooSmall;
            const data_start = std.math.add(usize, code_start, hdr.code_size) catch return LoaderError.ImageTooSmall;
            const expected_len = std.math.add(usize, data_start, hdr.data_size) catch return LoaderError.ImageTooSmall;
            if (image.len < expected_len) return LoaderError.ImageTooSmall;

            const actual_crc = crc32(image[payload_start..expected_len]);
            if (actual_crc != hdr.payload_crc32) return LoaderError.ChecksumMismatch;

            const code_start_u32 = std.math.cast(u32, code_start) orelse return LoaderError.InvalidSegmentSize;
            const code_base: u32 = std.math.add(u32, image_base_addr, code_start_u32) catch return LoaderError.InvalidSegmentSize;
            const code_region_base: u32 = code_base & ~(mpu.granule_bytes - 1);
            const code_span = std.math.add(u32, code_base - code_region_base, hdr.code_size) catch return LoaderError.InvalidSegmentSize;
            if (code_span > std.math.maxInt(u32) - mpu.granule_bytes or
                hdr.stack_size > std.math.maxInt(u32) - mpu.granule_bytes)
            {
                return LoaderError.InvalidSegmentSize;
            }
            const code_region_size: u32 = alignUp32(code_span);

            const raw_data_total = @as(u64, hdr.data_size) + @as(u64, hdr.bss_size);
            if (raw_data_total > std.math.maxInt(u32) - mpu.granule_bytes) {
                return LoaderError.InvalidSegmentSize;
            }
            const data_region_size = alignUp32(@max(@as(u32, @intCast(raw_data_total)), mpu.granule_bytes));
            const stack_region_size = alignUp32(hdr.stack_size);

            const total_ram_needed: u64 = @as(u64, data_region_size) + @as(u64, stack_region_size);
            if (total_ram_needed > ram_arena.len) return LoaderError.ArenaTooSmall;
            if (@as(u64, ram_arena_base) + total_ram_needed > (@as(u64, 1) << 32)) {
                return LoaderError.ArenaTooSmall;
            }

            var free_slot: ?usize = null;
            for (self.modules, 0..) |m, i| {
                if (!m.active) {
                    free_slot = i;
                    break;
                }
            }
            const slot_idx = free_slot orelse return LoaderError.OutOfModuleSlots;
            const mid: ModuleId = @intCast(slot_idx);

            const data_off: usize = 0;
            const stack_off: usize = data_region_size;
            const data_base = ram_arena_base;
            const stack_base = data_base + data_region_size;

            const eff_caps_bits: u32 = hdr.requested_caps & @as(u32, @bitCast(allowed_caps));
            const eff_caps: Capabilities = @bitCast(eff_caps_bits);

            const tz_ptr: ?*const tz.TzBoundary = if (self.tz_boundary) |*b| b else null;
            const grant_table = GrantTableType.init(
                mid,
                eff_caps,
                code_region_base,
                code_region_size,
                data_base,
                data_region_size,
                stack_base,
                stack_region_size,
                self.reserved[0..self.reserved_count],
                tz_ptr,
            ) catch return LoaderError.GrantFailed;

            @memset(ram_arena[0..@intCast(total_ram_needed)], 0);
            if (hdr.data_size > 0) {
                @memcpy(ram_arena[data_off .. data_off + hdr.data_size], image[data_start .. data_start + hdr.data_size]);
            }

            var relocs_applied: u32 = 0;
            var r_idx: u32 = 0;
            while (r_idx < hdr.reloc_count) : (r_idx += 1) {
                const entry_off = payload_start + @as(usize, r_idx) * @sizeOf(RelocEntry);
                const reloc = std.mem.bytesToValue(RelocEntry, image[entry_off .. entry_off + 4]);
                if (@as(u64, reloc.offset_in_data) + 4 > hdr.data_size or (reloc.offset_in_data % 4) != 0) {
                    return LoaderError.RelocationOutOfBounds;
                }
                const target_pos = data_off + @as(usize, reloc.offset_in_data);
                const raw_val = std.mem.readInt(u32, ram_arena[target_pos..][0..4], .little);
                const is_data_ref = (raw_val & 0x8000_0000) != 0;
                const rel_off = raw_val & 0x7FFF_FFFF;
                const relocated: u32 = if (is_data_ref) blk: {
                    if (rel_off >= data_region_size) return LoaderError.RelocationOutOfBounds;
                    break :blk data_base + rel_off;
                } else blk: {
                    if (rel_off >= hdr.code_size) return LoaderError.RelocationOutOfBounds;
                    break :blk code_base + rel_off;
                };
                std.mem.writeInt(u32, ram_arena[target_pos..][0..4], relocated, .little);
                relocs_applied += 1;
            }

            self.modules[slot_idx] = .{
                .active = true,
                .id = mid,
                .code_base = code_region_base,
                .code_size = code_region_size,
                .data_base = data_base,
                .data_size = data_region_size,
                .stack_base = stack_base,
                .stack_size = stack_region_size,
                .entry_addr = code_base + hdr.entry_offset,
                .relocs_applied = relocs_applied,
                .grants = grant_table,
            };

            const prio: Priority = @truncate(@min(hdr.priority, @as(u8, cfg_mod.prio_idle - 1)));
            const tid = self.kernel.createThread(.{
                .name = "module",
                .entry_addr = code_base + hdr.entry_offset,
                .arg = mid,
                .priority = prio,
                .time_slice_ticks = hdr.time_slice_ticks,
                .stack = ram_arena[stack_off .. stack_off + stack_region_size],
                .privilege = .unprivileged,
                .world = .non_secure,
                .module_id = mid,
                .mpu_table_ptr = @intFromPtr(&self.modules[slot_idx].grants.encoded_mpu),
                .mpu_region_count = self.modules[slot_idx].grants.encoded_count,
                .pic_base = data_base,
                .use_fp = (hdr.flags & flag_use_fp) != 0,
                .auto_start = false,
            }) catch {
                self.modules[slot_idx].active = false;
                return LoaderError.ThreadCreateFailed;
            };

            self.modules[slot_idx].entry_thread = tid;
            if (auto_start) {
                self.kernel.resumeThread(tid) catch return LoaderError.ThreadCreateFailed;
            }
            return mid;
        }

        pub fn startModule(self: *Self, mid: ModuleId) LoaderError!void {
            if (mid >= cfg.max_modules or !self.modules[mid].active) {
                return LoaderError.ModuleNotLoaded;
            }
            self.kernel.resumeThread(self.modules[mid].entry_thread) catch
                return LoaderError.ThreadCreateFailed;
        }

        pub fn stopModule(self: *Self, mid: ModuleId) LoaderError!void {
            if (mid >= cfg.max_modules or !self.modules[mid].active) {
                return LoaderError.ModuleNotLoaded;
            }
            const tid = self.modules[mid].entry_thread;
            if (tid != cfg_mod.invalid_tid) {
                self.kernel.terminateThread(tid) catch {};
                self.modules[mid].entry_thread = cfg_mod.invalid_tid;
            }
        }

        /// Handle a MemManage/BusFault raised while `tid` was executing.
        /// Terminates ONLY the faulting unprivileged module thread and invokes
        /// `fault_callback`; returns `false` for privileged kernel faults.
        pub fn handleMemoryFault(self: *Self, tid: ThreadId, info: *const FaultInfo) bool {
            const tcb = self.kernel.tcbConst(tid) catch return false;
            if (tcb.privilege != .unprivileged) return false;
            if (tcb.module_id >= cfg.max_modules or !self.modules[tcb.module_id].active) return false;

            const mid = tcb.module_id;
            self.fault_count += 1;
            self.kernel.terminateThread(tid) catch {};
            if (self.modules[mid].entry_thread == tid) {
                self.modules[mid].entry_thread = cfg_mod.invalid_tid;
            }
            if (self.fault_callback) |cb| {
                cb(mid, tid, info);
            }
            return true;
        }

        /// Issue a dynamic memory grant to a loaded module and refresh its TCB's MPU count.
        pub fn grantMemory(self: *Self, mid: ModuleId, grant: grant_mod.MemoryGrant) grant_mod.GrantError!usize {
            if (mid >= cfg.max_modules or !self.modules[mid].active) {
                return grant_mod.GrantError.InvalidGrant;
            }
            const tz_ptr: ?*const tz.TzBoundary = if (self.tz_boundary) |*b| b else null;
            const idx = try self.modules[mid].grants.addGrant(
                grant,
                self.reserved[0..self.reserved_count],
                tz_ptr,
            );
            const tid = self.modules[mid].entry_thread;
            if (tid != cfg_mod.invalid_tid) {
                self.kernel.tcbs[tid].arch.mpu_region_count = self.modules[mid].grants.encoded_count;
            }
            return idx;
        }

        /// Return the contiguous RAM window (data + bss + stack) owned by `mid`,
        /// or `null` if not active. Used by `app_request` handlers to validate user pointers.
        pub fn moduleRamSpan(self: *const Self, mid: ModuleId) ?struct { start: u32, end: u32 } {
            if (mid >= cfg.max_modules or !self.modules[mid].active) return null;
            const mod = &self.modules[mid];
            return .{ .start = mod.data_base, .end = mod.stack_base + mod.stack_size };
        }

        /// Unload a module, terminating its entry thread and clearing its MPU grants.
        pub fn unloadModule(self: *Self, mid: ModuleId) LoaderError!void {
            if (mid >= cfg.max_modules or !self.modules[mid].active) {
                return LoaderError.ModuleNotLoaded;
            }
            const tid = self.modules[mid].entry_thread;
            if (tid != cfg_mod.invalid_tid) {
                self.kernel.terminateThread(tid) catch {};
            }
            self.modules[mid] = .{};
        }

        /// Kernel-side SVC syscall dispatcher invoked from `SVC_Handler` (or host tests).
        /// Validates caller capability bits, pointer containment, and TrustZone NSC targets.
        pub fn dispatchSyscall(
            self: *Self,
            caller_tid: ThreadId,
            kind: SyscallKind,
            arg0: u32,
            arg1: u32,
            arg2: u32,
        ) SyscallResult {
            self.syscall_count += 1;
            const tcb = self.kernel.tcbConst(caller_tid) catch {
                self.denied_syscall_count += 1;
                return .{ .status = -1 };
            };

            // Unprivileged module threads must pass capability + span authorization.
            if (tcb.privilege == .unprivileged) {
                if (tcb.module_id >= cfg.max_modules or !self.modules[tcb.module_id].active) {
                    self.denied_syscall_count += 1;
                    return .{ .status = -2 };
                }
                const mod = &self.modules[tcb.module_id];
                const check_ptr: u32 = switch (kind) {
                    .queue_send, .queue_recv, .queue_info => arg1,
                    else => 0,
                };
                const check_len: u32 = switch (kind) {
                    .queue_send, .queue_recv => arg2,
                    .queue_info => 8,
                    else => 0,
                };
                const need_write: bool = (kind == .queue_recv or kind == .queue_info);

                mod.grants.authorizeSyscall(kind, check_ptr, check_len, need_write) catch {
                    self.denied_syscall_count += 1;
                    return .{ .status = -3 };
                };

                if (kind == .nsc_gateway) {
                    if (self.tz_boundary) |*boundary| {
                        boundary.validateNscEntry(arg0) catch {
                            self.denied_syscall_count += 1;
                            return .{ .status = -4 };
                        };
                    }
                }
            }

            return switch (kind) {
                .yield => blk: {
                    self.kernel.yield() catch break :blk .{ .status = -5 };
                    break :blk .{ .status = 0 };
                },
                .sleep => blk: {
                    self.kernel.sleep(arg0) catch break :blk .{ .status = -5 };
                    break :blk .{ .status = 0 };
                },
                .ticks => .{ .status = 0, .value = @truncate(self.kernel.ticks) },
                .exit => blk: {
                    const mid = tcb.module_id;
                    if (mid < cfg.max_modules and self.modules[mid].entry_thread == caller_tid) {
                        self.modules[mid].entry_thread = cfg_mod.invalid_tid;
                    }
                    if (self.exit_callback) |cb| cb(mid, arg0);
                    self.kernel.terminateThread(caller_tid) catch {};
                    break :blk .{ .status = 0, .value = arg0 };
                },
                .app_request => blk: {
                    const handler = self.app_request_handler orelse break :blk .{ .status = -6 };
                    const rc = handler(tcb.module_id, arg0, arg1, arg2, 0);
                    break :blk .{ .status = rc, .value = @bitCast(rc) };
                },
                .nsc_gateway => .{ .status = 0, .value = arg0 },
                else => .{ .status = 0, .value = arg0 },
            };
        }
    };
}

test "loadModule cleans D-cache, invalidates I-cache, and issues barrier before runnable" {
    const TestCfg = cfg_mod.KernelConfig{
        .max_threads = 8,
        .max_modules = 2,
        .max_grants_per_module = 4,
    };
    var kernel = sched_mod.Kernel(TestCfg).init();
    var loader = ModuleManager(TestCfg).init(&kernel, null);

    const Hooks = struct {
        var events: [8]u8 = @splat(0);
        var count: usize = 0;
        var cleaned_addr: usize = 0;
        var cleaned_len: usize = 0;
        var thread_was_runnable_during_sync: bool = false;
        var k_ptr: ?*sched_mod.Kernel(TestCfg) = null;

        fn reset(k: *sched_mod.Kernel(TestCfg)) void {
            events = @splat(0);
            count = 0;
            cleaned_addr = 0;
            cleaned_len = 0;
            thread_was_runnable_during_sync = false;
            k_ptr = k;
        }

        fn push(ev: u8) void {
            if (count < events.len) events[count] = ev;
            count += 1;
        }

        fn cleanDcache(addr: usize, len: usize) void {
            cleaned_addr = addr;
            cleaned_len = len;
            if (k_ptr) |k| {
                for (k.tcbs) |tcb| {
                    if (tcb.module_id != cfg_mod.kernel_module_id and (tcb.state == .ready or tcb.state == .running)) {
                        thread_was_runnable_during_sync = true;
                    }
                }
            }
            push('D');
        }

        fn invalidateIcache() void {
            push('I');
        }

        fn barrier() void {
            push('B');
        }
    };

    Hooks.reset(&kernel);
    setCodeCacheOps(.{
        .clean_dcache_range = Hooks.cleanDcache,
        .invalidate_icache_all = Hooks.invalidateIcache,
        .barrier = Hooks.barrier,
    });
    defer setCodeCacheOps(null);

    var code: [32]u8 = undefined;
    for (0..16) |i| {
        code[i * 2] = 0x00;
        code[i * 2 + 1] = 0xBF;
    }
    var hdr = ModuleHeader{
        .code_size = code.len,
        .data_size = 0,
        .bss_size = 0,
        .entry_offset = 0,
        .stack_size = 512,
        .reloc_count = 0,
        .requested_caps = 0,
    };
    hdr.payload_crc32 = crc32(&code);

    var image: [@sizeOf(ModuleHeader) + code.len]u8 = undefined;
    @memcpy(image[0..@sizeOf(ModuleHeader)], std.mem.asBytes(&hdr));
    @memcpy(image[@sizeOf(ModuleHeader)..], &code);

    var arena: [4096]u8 align(32) = @splat(0xAA);
    const arena_base: u32 = 0x2201_0000;
    const mid = try loader.loadModule(&image, &arena, arena_base, .{}, true);
    try std.testing.expectEqual(@as(ModuleId, 0), mid);
    try std.testing.expectEqual(@as(usize, 3), Hooks.count);
    try std.testing.expectEqualStrings("DIB", Hooks.events[0..3]);
    try std.testing.expectEqual(@as(usize, arena_base), Hooks.cleaned_addr);
    try std.testing.expectEqual(@as(usize, alignUp32(code.len)), Hooks.cleaned_len);
    try std.testing.expect(!Hooks.thread_was_runnable_during_sync);
}
