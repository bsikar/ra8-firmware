//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Ethos-U55 NPU driver, loader, and quantizer.

const impl = @import("../internal/npu.zig");
const loader_impl = @import("../internal/npu_loader.zig");
const unit = @import("../npu.zig");
const loader_unit = @import("../npu_loader.zig");
const quant_unit = @import("../npu_quant.zig");
const ethosu_unit = @import("../ethosu.zig");

pub const IrqState = impl.IrqState;
pub const NpuJob = impl.NpuJob;
pub const NpuStatus = impl.NpuStatus;
pub const NpuArena = loader_impl.NpuArena;
pub const NpuFlashWindow = loader_impl.NpuFlashWindow;
pub const NpuModelEntry = loader_impl.NpuModelEntry;
pub const NpuModelTable = loader_impl.NpuModelTable;

pub const region_count = impl.region_count;
pub const max_models = loader_impl.max_models;

pub const init = unit.ra8_npu_init;
pub const deinit = unit.ra8_npu_deinit;
pub const reset = unit.ra8_npu_reset;
pub const readId = unit.ra8_npu_read_id;
pub const readConfig = unit.ra8_npu_read_config;
pub const readProt = unit.ra8_npu_read_prot;
pub const readQread = unit.ra8_npu_read_qread;
pub const submit = unit.ra8_npu_submit;
pub const run = unit.ra8_npu_run;
pub const readStatus = unit.ra8_npu_read_status;
pub const poll = unit.ra8_npu_poll;
pub const wait = unit.ra8_npu_wait;
pub const clearIrq = unit.ra8_npu_clear_irq;
pub const irqArm = unit.ra8_npu_irq_arm;
pub const irqHandler = unit.ra8_npu_irq_handler;
pub const waitIrq = unit.ra8_npu_wait_irq;
pub const configureMemory = unit.ra8_npu_configure_memory;
pub const pmuEnable = unit.ra8_npu_pmu_enable;
pub const pmuReadCycles = unit.ra8_npu_pmu_read_cycles;

pub const load = loader_unit.ra8_npu_load;
pub const arenaBytes = loader_unit.ra8_npu_arena_bytes;
pub const modelFromFlash = loader_unit.ra8_npu_model_from_flash;
pub const sharedArenaBytes = loader_unit.ra8_npu_shared_arena_bytes;
pub const tableLoad = loader_unit.ra8_npu_table_load;

pub const quantizeI8 = quant_unit.ra8_npu_quantize_i8;
pub const dequantizeI8 = quant_unit.ra8_npu_dequantize_i8;
pub const quantizeU8 = quant_unit.ra8_npu_quantize_u8;
pub const dequantizeU8 = quant_unit.ra8_npu_dequantize_u8;

pub const ethosu = struct {
    pub const Job = ethosu_unit.Job;
    pub const Driver = ethosu_unit.Driver;
    pub const Hooks = ethosu_unit.Hooks;
    pub const setHooks = ethosu_unit.setHooks;
    pub const resetForTest = ethosu_unit.resetForTest;
    pub const reserveDriver = ethosu_unit.ethosu_reserve_driver;
    pub const invokeV3 = ethosu_unit.ethosu_invoke_v3;
    pub const releaseDriver = ethosu_unit.ethosu_release_driver;
};
pub const EthosuDriver = @import("../internal/ethosu.zig").Driver;
