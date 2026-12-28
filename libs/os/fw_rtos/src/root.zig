//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_rtos`: Standalone freestanding static Zig 0.17.0 RTOS kernel and
//! Armv8-M MPU/TrustZone module isolation package (`RA8FW-1619` / `RA8FW-1620`).
//!
//! Zero heap allocation. Designed to retire Eclipse ThreadX and TXM on
//! Cortex-M85 and Cortex-M33 targets while remaining 100% deterministic and
//! unit-testable on host.

pub const config = @import("config.zig");
pub const tcb = @import("tcb.zig");
pub const timer = @import("timer.zig");
pub const scheduler = @import("scheduler.zig");
pub const sync = @import("sync.zig");
pub const mpu = @import("mpu.zig");
pub const tz = @import("tz.zig");
pub const grant = @import("grant.zig");
pub const module_loader = @import("module_loader.zig");
pub const arch_armv8m = @import("arch_armv8m.zig");
pub const module = @import("module_runtime.zig");
pub const fw_os_rtos = @import("fw_os_rtos.zig");
pub const fault_contain = @import("fault_contain.zig");
pub const ipc_ring = @import("ipc_ring.zig");
pub const perf_harness = @import("perf_harness.zig");
pub const hooks = @import("hooks.zig");

pub const KernelConfig = config.KernelConfig;
pub const RtosError = config.RtosError;
pub const ThreadId = config.ThreadId;
pub const ModuleId = config.ModuleId;
pub const Priority = config.Priority;
pub const Kernel = scheduler.Kernel;
pub const TimerWheel = timer.TimerWheel;
pub const Mutex = sync.Mutex;
pub const Semaphore = sync.Semaphore;
pub const EventFlags = sync.EventFlags;
pub const BoundedQueue = sync.BoundedQueue;
pub const ModuleGrantTable = grant.ModuleGrantTable;
pub const ModuleManager = module_loader.ModuleManager;
pub const TzBoundary = tz.TzBoundary;
pub const Armv8mPort = arch_armv8m.Armv8mPort;
pub const ModulePortBinding = module.ModulePortBinding;
pub const FwOsRuntime = fw_os_rtos.FwOsRuntime;
pub const FaultContainment = fault_contain.FaultContainment;
pub const SpscRing = ipc_ring.SpscRing;
pub const DualCoreChannel = ipc_ring.DualCoreChannel;
pub const RtosHooks = hooks.RtosHooks;
