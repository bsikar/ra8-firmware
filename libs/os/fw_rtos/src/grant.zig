//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Capability grant table, W^X enforcement, PMSAv8 hardware table compiler,
//! and syscall pointer-bounds validator for TXM-equivalent module isolation
//! (`RA8FW-1620`).

const std = @import("std");
const cfg_mod = @import("config.zig");
const mpu = @import("mpu.zig");
const tz = @import("tz.zig");

const ModuleId = cfg_mod.ModuleId;
/// Capability flags granted to a loaded module.
pub const Capabilities = packed struct(u32) {
    /// May invoke kernel thread/sleep/yield syscalls.
    sys_thread: bool = false,
    /// May invoke kernel mutex/semaphore/event-flag syscalls.
    sys_sync: bool = false,
    /// May invoke kernel bounded-queue IPC syscalls.
    sys_queue: bool = false,
    /// May invoke kernel software timer syscalls.
    sys_timer: bool = false,
    /// May request shared-memory grants from the kernel.
    mem_grant: bool = false,
    /// May invoke Non-Secure Callable (NSC) TrustZone veneers.
    tz_nsc_call: bool = false,
    /// May access granted DMA-coherent (non-cacheable) buffers.
    dma_coherent: bool = false,
    /// Reserved capability bits (must be zero).
    _reserved: u25 = 0,

    pub const none: Capabilities = .{};
    pub const all_standard: Capabilities = .{
        .sys_thread = true,
        .sys_sync = true,
        .sys_queue = true,
        .sys_timer = true,
        .mem_grant = true,
        .tz_nsc_call = true,
        .dma_coherent = true,
    };

    pub fn permits(self: Capabilities, required: Capabilities) bool {
        const have: u32 = @bitCast(self);
        const need: u32 = @bitCast(required);
        return (have & need) == need;
    }
};

/// Syscall categories authorized through `SVC_Handler`.
pub const SyscallKind = enum(u8) {
    yield = 0,
    sleep = 1,
    mutex_lock = 2,
    mutex_unlock = 3,
    sem_acquire = 4,
    sem_release = 5,
    queue_send = 6,
    queue_recv = 7,
    timer_start = 8,
    nsc_gateway = 9,
    ticks = 10,
    exit = 11,
    app_request = 12,
    queue_info = 13,
    queue_create = 14,
};

/// Required capability bit for each syscall category.
pub fn requiredCapability(kind: SyscallKind) Capabilities {
    return switch (kind) {
        .yield, .sleep, .ticks, .exit => .{ .sys_thread = true },
        .app_request => .{},
        .mutex_lock, .mutex_unlock, .sem_acquire, .sem_release => .{ .sys_sync = true },
        .queue_send, .queue_recv, .queue_info, .queue_create => .{ .sys_queue = true },
        .timer_start => .{ .sys_timer = true },
        .nsc_gateway => .{ .tz_nsc_call = true },
    };
}

/// Access mode for a memory grant.
pub const GrantAccess = enum(u8) {
    read_only = 0,
    read_write = 1,
};

/// Memory caching class for a grant.
pub const GrantMemoryClass = enum(u8) {
    normal_cacheable = 0,
    normal_non_cacheable = 1,
    device_mmio = 2,
};

/// One dynamic memory/peripheral grant issued to a module.
pub const MemoryGrant = struct {
    base: u32,
    size: u32,
    access: GrantAccess = .read_only,
    mem_class: GrantMemoryClass = .normal_cacheable,
    /// Grants are strictly XN by default (W^X / data-only isolation).
    executable: bool = false,
};

pub const GrantError = error{
    CapabilityDenied,
    GrantTableFull,
    GrantNotFound,
    InvalidGrant,
    OverlapsReserved,
    OverlapsExistingRegion,
    CrossesTrustZoneBoundary,
    WriteExecuteViolation,
    PointerOutOfBounds,
    PointerNotWritable,
    MpuCompilationFailed,
};

/// Static per-module memory layout + dynamic capability grant table +
/// pre-compiled PMSAv8 hardware register table.
pub fn ModuleGrantTable(comptime cfg: cfg_mod.KernelConfig) type {
    comptime cfg.validate();

    // Base module regions: code (RX) + data/bss (RW-XN) + stack (RW-XN) = 3 slots.
    const fixed_region_count: usize = 3;
    if (fixed_region_count + cfg.max_grants_per_module > cfg.max_mpu_regions) {
        @compileError("3 fixed regions + max_grants_per_module exceeds max_mpu_regions");
    }

    return struct {
        const Self = @This();

        module_id: ModuleId = cfg_mod.kernel_module_id,
        capabilities: Capabilities = Capabilities.none,

        /// Fixed module regions: [0]=code(RX), [1]=data+bss(RW-XN), [2]=stack(RW-XN).
        code_region: mpu.Region = .{ .base = 0, .size = 0 },
        data_region: mpu.Region = .{ .base = 0, .size = 0 },
        stack_region: mpu.Region = .{ .base = 0, .size = 0 },

        grants: [cfg.max_grants_per_module]MemoryGrant = undefined,
        grant_count: usize = 0,

        /// Pre-encoded PMSAv8 hardware table ready for `PendSV` direct loading.
        encoded_mpu: [cfg.max_mpu_regions]mpu.EncodedRegion =
            @splat(.{}),
        encoded_count: u32 = 0,

        /// Default board reserved windows (EK-RA8D2 M85<->M33 shared SRAM).
        pub const default_reserved = [_]mpu.ReservedRange{
            .{
                .base = mpu.ek_ra8d2_shared_sram_base,
                .end_exclusive = mpu.ek_ra8d2_shared_sram_end,
            },
        };

        /// Initialize a module's static isolation table from its code, data, and
        /// stack regions, validating W^X, non-overlap, reserved ranges, and
        /// optional TrustZone NS boundary containment.
        pub fn init(
            module_id: ModuleId,
            caps: Capabilities,
            code_base: u32,
            code_size: u32,
            data_base: u32,
            data_size: u32,
            stack_base: u32,
            stack_size: u32,
            reserved: []const mpu.ReservedRange,
            tz_boundary: ?*const tz.TzBoundary,
        ) GrantError!Self {
            var self = Self{
                .module_id = module_id,
                .capabilities = caps,
                .code_region = .{
                    .base = code_base,
                    .size = code_size,
                    .priv = .ro,
                    .unpriv = .ro,
                    .executable = true,
                    .shareable = .non_shareable,
                    .attr_idx = @backingInt(mpu.MairIndex.normal_wb),
                },
                .data_region = .{
                    .base = data_base,
                    .size = data_size,
                    .priv = .rw,
                    .unpriv = .rw,
                    .executable = false,
                    .shareable = .non_shareable,
                    .attr_idx = @backingInt(mpu.MairIndex.normal_wb),
                },
                .stack_region = .{
                    .base = stack_base,
                    .size = stack_size,
                    .priv = .rw,
                    .unpriv = .rw,
                    .executable = false,
                    .shareable = .non_shareable,
                    .attr_idx = @backingInt(mpu.MairIndex.normal_wb),
                },
            };

            if (tz_boundary) |boundary| {
                boundary.validateNsBuffer(code_base, code_size) catch
                    return GrantError.CrossesTrustZoneBoundary;
                boundary.validateNsBuffer(data_base, data_size) catch
                    return GrantError.CrossesTrustZoneBoundary;
                boundary.validateNsBuffer(stack_base, stack_size) catch
                    return GrantError.CrossesTrustZoneBoundary;
            }

            try self.recompileMpu(reserved);
            return self;
        }

        /// Add a bounded memory/peripheral grant to this module and recompile
        /// its PMSAv8 table atomically (on error, state is left unchanged).
        pub fn addGrant(
            self: *Self,
            grant: MemoryGrant,
            reserved: []const mpu.ReservedRange,
            tz_boundary: ?*const tz.TzBoundary,
        ) GrantError!usize {
            if (!self.capabilities.mem_grant) return GrantError.CapabilityDenied;
            if (grant.mem_class == .normal_non_cacheable and !self.capabilities.dma_coherent) {
                return GrantError.CapabilityDenied;
            }
            if (grant.executable and grant.access == .read_write) {
                return GrantError.WriteExecuteViolation;
            }
            if (self.grant_count >= cfg.max_grants_per_module) {
                return GrantError.GrantTableFull;
            }

            const region = grantToMpuRegion(grant);
            mpu.validateRegion(region) catch |err| return mapMpuErr(err);

            if (tz_boundary) |boundary| {
                boundary.validateNsBuffer(grant.base, grant.size) catch
                    return GrantError.CrossesTrustZoneBoundary;
            }

            // Tentatively append and validate full PMSAv8 non-overlap + reserved set.
            self.grants[self.grant_count] = grant;
            self.grant_count += 1;
            self.recompileMpu(reserved) catch |err| {
                self.grant_count -= 1;
                return err;
            };
            return self.grant_count - 1;
        }

        /// Revoke an active grant by index and recompile the PMSAv8 hardware table.
        pub fn revokeGrant(
            self: *Self,
            index: usize,
            reserved: []const mpu.ReservedRange,
        ) GrantError!void {
            if (index >= self.grant_count) return GrantError.GrantNotFound;
            self.grant_count -= 1;
            if (index != self.grant_count) {
                self.grants[index] = self.grants[self.grant_count];
            }
            try self.recompileMpu(reserved);
        }

        /// Authorize a module syscall and validate any caller-supplied buffer
        /// `[ptr, ptr + len)` against the module's owned + granted regions
        /// (preventing confused-deputy writes into kernel or sibling-module memory).
        pub fn authorizeSyscall(
            self: *const Self,
            kind: SyscallKind,
            user_ptr: u32,
            user_len: u32,
            require_write: bool,
        ) GrantError!void {
            const need = requiredCapability(kind);
            if (!self.capabilities.permits(need)) {
                return GrantError.CapabilityDenied;
            }
            if (user_len > 0) {
                try self.checkUserSpan(user_ptr, user_len, require_write);
            }
        }

        /// Verify `[addr, addr + len)` is wholly contained within a single
        /// readable (and if `require_write`, writable) region belonging to this module.
        pub fn checkUserSpan(
            self: *const Self,
            addr: u32,
            len: u32,
            require_write: bool,
        ) GrantError!void {
            if (len == 0) return;
            const end_u64: u64 = @as(u64, addr) + @as(u64, len);
            if (end_u64 > (@as(u64, 1) << 32)) return GrantError.PointerOutOfBounds;

            // Check writable module data & stack regions.
            if (spanInsideRegion(addr, end_u64, self.data_region)) return;
            if (spanInsideRegion(addr, end_u64, self.stack_region)) return;

            // Check read-only code/rodata region.
            if (spanInsideRegion(addr, end_u64, self.code_region)) {
                if (require_write) return GrantError.PointerNotWritable;
                return;
            }

            // Check dynamic grants.
            for (self.grants[0..self.grant_count]) |g| {
                const grant_end: u64 = @as(u64, g.base) + @as(u64, g.size);
                if (@as(u64, addr) >= @as(u64, g.base) and end_u64 <= grant_end) {
                    if (require_write and g.access != .read_write) {
                        return GrantError.PointerNotWritable;
                    }
                    return;
                }
            }
            return GrantError.PointerOutOfBounds;
        }

        fn recompileMpu(self: *Self, reserved: []const mpu.ReservedRange) GrantError!void {
            var regions: [cfg.max_mpu_regions]mpu.Region = undefined;
            regions[0] = self.code_region;
            regions[1] = self.data_region;
            regions[2] = self.stack_region;
            var total: usize = fixed_region_count;

            for (self.grants[0..self.grant_count]) |g| {
                regions[total] = grantToMpuRegion(g);
                total += 1;
            }

            mpu.validateRegionSet(regions[0..total], cfg.max_mpu_regions, reserved) catch |err| {
                return mapMpuErr(err);
            };

            self.encoded_mpu = @splat(.{});
            for (regions[0..total], 0..) |r, i| {
                self.encoded_mpu[i] = mpu.encodeRegion(r) catch
                    return GrantError.MpuCompilationFailed;
            }
            self.encoded_count = @intCast(total);
        }

        fn spanInsideRegion(addr: u32, end_u64: u64, r: mpu.Region) bool {
            if (r.size == 0) return false;
            const r_end: u64 = @as(u64, r.base) + @as(u64, r.size);
            return @as(u64, addr) >= @as(u64, r.base) and end_u64 <= r_end;
        }

        fn grantToMpuRegion(g: MemoryGrant) mpu.Region {
            const perm: mpu.Perm = switch (g.access) {
                .read_only => .ro,
                .read_write => .rw,
            };
            const attr: mpu.MairIndex = switch (g.mem_class) {
                .normal_cacheable => .normal_wb,
                .normal_non_cacheable => .normal_nc,
                .device_mmio => .device_ngnrne,
            };
            const sh: mpu.Shareability = switch (g.mem_class) {
                .normal_cacheable => .non_shareable,
                .normal_non_cacheable => .inner_shareable,
                .device_mmio => .outer_shareable,
            };
            return .{
                .base = g.base,
                .size = g.size,
                .priv = perm,
                .unpriv = perm,
                .executable = g.executable,
                .shareable = sh,
                .attr_idx = @backingInt(attr),
            };
        }

        fn mapMpuErr(err: mpu.ValidationError) GrantError {
            return switch (err) {
                error.OverlapsReserved => GrantError.OverlapsReserved,
                error.OverlappingRegions => GrantError.OverlapsExistingRegion,
                error.WriteExecuteViolation => GrantError.WriteExecuteViolation,
                error.TooManyRegions => GrantError.GrantTableFull,
                else => GrantError.InvalidGrant,
            };
        }
    };
}
