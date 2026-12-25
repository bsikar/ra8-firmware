//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PMSAv8 hardware MPU access evaluator, Armv8-M `PSPLIM` stack-overflow
//! checker, and user-module fault containment/quarantine controller
//! (`RA8FW-1752`).

const cfg_mod = @import("config.zig");
const mpu = @import("mpu.zig");
const tz = @import("tz.zig");
const loader_mod = @import("module_loader.zig");

const KernelConfig = cfg_mod.KernelConfig;
const ThreadId = cfg_mod.ThreadId;
const ModuleId = cfg_mod.ModuleId;

/// Memory access category evaluated against compiled PMSAv8 descriptors.
pub const AccessKind = enum(u8) {
    read = 0,
    write = 1,
    execute = 2,
};

/// Architectural Armv8-M fault classification returned by the evaluator.
pub const FaultKind = enum(u8) {
    none = 0,
    /// Data access violation (MemManage DACCVIOL).
    mem_manage_dac = 1,
    /// Instruction fetch violation / XN execution (MemManage IACCVIOL).
    mem_manage_iac = 2,
    /// Overlapping PMSAv8 regions matched simultaneously (MemManage).
    mem_manage_overlap = 3,
    /// Stack pointer crossed `PSPLIM` or stack top (UsageFault STKOF).
    usage_fault_stkof = 4,
    /// Unprivileged access to PPB/SCB/MPU/NVIC or ungranted MMIO peripheral.
    bus_fault_mmio = 5,
    /// Cross-world access into Secure memory or non-NSC gateway (SecureFault).
    tz_secure_fault = 6,
};

/// Telemetry record captured when a faulting user module is contained.
pub const FaultReport = struct {
    module_id: ModuleId = cfg_mod.kernel_module_id,
    thread_id: ThreadId = cfg_mod.invalid_tid,
    fault_addr: u32 = 0,
    access_size: u32 = 0,
    access: AccessKind = .read,
    kind: FaultKind = .none,
    contained: bool = false,
};

/// Armv8-M Private Peripheral Bus (SCB, NVIC, SysTick, MPU, SAU, FPU).
pub const ppb_base: u32 = 0xE000_0000;
pub const ppb_end_exclusive: u32 = 0xE010_0000;

/// Renesas RA8 Secure/Non-Secure peripheral MMIO address windows.
pub const periph_s_base: u32 = 0x4000_0000;
pub const periph_s_end: u32 = 0x5000_0000;
pub const periph_ns_base: u32 = 0x5000_0000;
pub const periph_ns_end: u32 = 0x6000_0000;

fn isInPeripheralSpace(addr: u32, size: u32) bool {
    if (mpu.rangesOverlap(addr, size, ppb_base, ppb_end_exclusive - ppb_base)) return true;
    if (mpu.rangesOverlap(addr, size, periph_s_base, periph_s_end - periph_s_base)) return true;
    if (mpu.rangesOverlap(addr, size, periph_ns_base, periph_ns_end - periph_ns_base)) return true;
    return false;
}

/// Evaluate a memory access `[addr, addr + size)` against hardware-encoded
/// PMSAv8 `RBAR`/`RLAR` regions and an optional TrustZone `TzBoundary`.
pub fn evaluateMpuAccess(
    regions: []const mpu.EncodedRegion,
    addr: u32,
    size: u32,
    access: AccessKind,
    is_unprivileged: bool,
    tz_boundary: ?*const tz.TzBoundary,
) FaultKind {
    if (size == 0) return .mem_manage_dac;
    const end_u64: u64 = @as(u64, addr) + @as(u64, size);
    if (end_u64 > (@as(u64, 1) << 32)) {
        return if (access == .execute) .mem_manage_iac else .mem_manage_dac;
    }

    if (is_unprivileged and mpu.rangesOverlap(addr, size, ppb_base, ppb_end_exclusive - ppb_base)) {
        return .bus_fault_mmio;
    }

    if (is_unprivileged) {
        if (tz_boundary) |boundary| {
            const attr = boundary.classifyRange(addr, size) catch return .tz_secure_fault;
            if (attr != .non_secure) return .tz_secure_fault;
        }
    }

    const last_byte: u64 = end_u64 - 1;
    var match_count: usize = 0;
    var matched_region: mpu.EncodedRegion = .{};

    for (regions) |reg| {
        if ((reg.rlar & mpu.regs.rlar_en_mask) == 0) continue;
        const r_base: u64 = (reg.rbar & mpu.regs.rbar_base_mask);
        const r_limit: u64 = reg.limitInclusive();
        if (@as(u64, addr) <= r_limit and last_byte >= r_base) {
            if (@as(u64, addr) < r_base or last_byte > r_limit) {
                return if (access == .execute) .mem_manage_iac else .mem_manage_dac;
            }
            match_count += 1;
            matched_region = reg;
        }
    }

    if (match_count > 1) return .mem_manage_overlap;
    if (match_count == 0) {
        if (is_unprivileged and isInPeripheralSpace(addr, size)) {
            return .bus_fault_mmio;
        }
        return if (access == .execute) .mem_manage_iac else .mem_manage_dac;
    }

    const xn = (matched_region.rbar & mpu.regs.rbar_xn_mask) != 0;
    if (access == .execute and xn) return .mem_manage_iac;

    const ap: u2 = @truncate((matched_region.rbar & mpu.regs.rbar_ap_mask) >> mpu.regs.rbar_ap_shift);
    const allowed: bool = if (is_unprivileged) switch (ap) {
        0b00, 0b10 => false,
        0b01 => true,
        0b11 => access != .write,
    } else switch (ap) {
        0b00, 0b01 => true,
        0b10, 0b11 => access != .write,
    };

    if (!allowed) {
        return if (access == .execute) .mem_manage_iac else .mem_manage_dac;
    }
    return .none;
}

/// Check a thread's PSP against Armv8-M `PSPLIM` stack guard and top bounds.
pub fn checkStackBounds(stack_base: u32, stack_size: u32, guard_bytes: u32, sp: u32) FaultKind {
    if (stack_size == 0 or guard_bytes >= stack_size) return .usage_fault_stkof;
    const stack_top: u64 = @as(u64, stack_base) + @as(u64, stack_size);
    const psplim: u64 = @as(u64, stack_base) + @as(u64, guard_bytes);
    if (@as(u64, sp) < psplim or @as(u64, sp) > stack_top) {
        return .usage_fault_stkof;
    }
    return .none;
}

/// Fault-containment coordinator that traps unprivileged module faults,
/// terminates & unloads the offending module (releasing any held mutexes),
/// and preserves kernel + sibling module liveness.
pub fn FaultContainment(comptime cfg: KernelConfig) type {
    const LoaderType = loader_mod.ModuleManager(cfg);
    return struct {
        const Self = @This();

        total_faults: u64 = 0,
        quarantined_modules: u64 = 0,
        stack_overflow_faults: u64 = 0,
        mmio_faults: u64 = 0,
        mpu_access_faults: u64 = 0,
        tz_faults: u64 = 0,
        last_report: FaultReport = .{},

        pub fn init() Self {
            return .{};
        }

        /// Evaluate a user-module memory access and quarantine on fault.
        pub fn enforceModuleAccess(
            self: *Self,
            mgr: *LoaderType,
            tid: ThreadId,
            addr: u32,
            size: u32,
            access: AccessKind,
        ) FaultReport {
            const tcb = mgr.kernel.tcbConst(tid) catch {
                return .{ .thread_id = tid, .fault_addr = addr, .access_size = size, .access = access, .kind = .mem_manage_dac };
            };
            if (tcb.privilege == .privileged) {
                return .{ .module_id = tcb.module_id, .thread_id = tid, .fault_addr = addr, .access_size = size, .access = access, .kind = .none };
            }
            if (tcb.module_id >= cfg.max_modules or !mgr.modules[tcb.module_id].active) {
                return .{ .module_id = tcb.module_id, .thread_id = tid, .fault_addr = addr, .access_size = size, .access = access, .kind = .mem_manage_dac };
            }
            const mod = &mgr.modules[tcb.module_id];
            const tz_ptr: ?*const tz.TzBoundary = if (mgr.tz_boundary) |*b| b else null;
            const kind = evaluateMpuAccess(
                mod.grants.encoded_mpu[0..mod.grants.encoded_count],
                addr,
                size,
                access,
                true,
                tz_ptr,
            );
            if (kind == .none) {
                return .{ .module_id = tcb.module_id, .thread_id = tid, .fault_addr = addr, .access_size = size, .access = access, .kind = .none };
            }
            return self.quarantineModule(mgr, tid, addr, size, access, kind);
        }

        /// Evaluate a module thread's stack pointer against `PSPLIM` and quarantine on overflow.
        pub fn enforceModuleStack(
            self: *Self,
            mgr: *LoaderType,
            tid: ThreadId,
            guard_bytes: u32,
            sp: u32,
        ) FaultReport {
            const tcb = mgr.kernel.tcbConst(tid) catch {
                return .{ .thread_id = tid, .fault_addr = sp, .kind = .usage_fault_stkof };
            };
            if (tcb.module_id >= cfg.max_modules or !mgr.modules[tcb.module_id].active) {
                return .{ .module_id = tcb.module_id, .thread_id = tid, .fault_addr = sp, .kind = .usage_fault_stkof };
            }
            const mod = &mgr.modules[tcb.module_id];
            const kind = checkStackBounds(mod.stack_base, mod.stack_size, guard_bytes, sp);
            if (kind == .none) {
                return .{ .module_id = tcb.module_id, .thread_id = tid, .fault_addr = sp, .kind = .none };
            }
            return self.quarantineModule(mgr, tid, sp, 4, .write, kind);
        }

        /// Quarantine a faulting module: terminate its thread (auto-releasing
        /// held mutexes), unload its MPU grants, and record fault telemetry.
        pub fn quarantineModule(
            self: *Self,
            mgr: *LoaderType,
            tid: ThreadId,
            fault_addr: u32,
            size: u32,
            access: AccessKind,
            kind: FaultKind,
        ) FaultReport {
            self.total_faults += 1;
            switch (kind) {
                .usage_fault_stkof => self.stack_overflow_faults += 1,
                .bus_fault_mmio => self.mmio_faults += 1,
                .tz_secure_fault => self.tz_faults += 1,
                .mem_manage_dac, .mem_manage_iac, .mem_manage_overlap => self.mpu_access_faults += 1,
                .none => {},
            }

            const tcb = mgr.kernel.tcbConst(tid) catch {
                const rep = FaultReport{
                    .thread_id = tid,
                    .fault_addr = fault_addr,
                    .access_size = size,
                    .access = access,
                    .kind = kind,
                    .contained = false,
                };
                self.last_report = rep;
                return rep;
            };

            const mid = tcb.module_id;
            var contained = false;
            if (tcb.privilege == .unprivileged and mid < cfg.max_modules and mgr.modules[mid].active) {
                mgr.unloadModule(mid) catch {};
                self.quarantined_modules += 1;
                contained = true;
            }

            const rep = FaultReport{
                .module_id = mid,
                .thread_id = tid,
                .fault_addr = fault_addr,
                .access_size = size,
                .access = access,
                .kind = kind,
                .contained = contained,
            };
            self.last_report = rep;
            return rep;
        }
    };
}
