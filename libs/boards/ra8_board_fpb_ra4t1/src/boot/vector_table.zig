//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Board boot vector-table adapter for `cross_sources.crossBootZigUnits`,
//! delegating to `startup.zig` so FPB-RA4T1 emits all 16 core + 96 ICU IRQ slots.

const startup = @import("startup.zig");

pub const irq_count = startup.irq_count;
pub const slot_count = startup.slot_count;
pub const VectorExc = startup.VectorExc;
pub const VectorHandler = startup.VectorHandler;
pub const StartupHandlers = startup.StartupHandlers;
pub const BindStartup = startup.BindStartup;
pub const BindStartupWith = startup.BindStartupWith;
pub const exportWeakHandlers = startup.exportWeakHandlers;
pub const exportWeakHandlersWith = startup.exportWeakHandlersWith;
pub const irqName = startup.irqName;
pub const vectorTableAsm = startup.vectorTableAsm;
