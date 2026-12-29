//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for SSIE, PDM audio, and Ethos-U NPU.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const root = @import("../ra8_hal.zig");
const pdm = root.pdm;
pub inline fn ra8_npu_init() Err {
    const target = @import("../npu.zig").ra8_npu_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_npu_deinit() Err {
    const target = @import("../npu.zig").ra8_npu_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_npu_reset() Err {
    const target = @import("../npu.zig").ra8_npu_reset;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_npu_read_id(_p0: ?*u32) Err {
    const target = @import("../npu.zig").ra8_npu_read_id;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_npu_submit(_p0: ?*const anyopaque) Err {
    const target = @import("../npu.zig").ra8_npu_submit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_npu_run() Err {
    const target = @import("../npu.zig").ra8_npu_run;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_npu_wait() Err {
    const target = @import("../npu.zig").ra8_npu_wait;
    return hal_common.coerceRet(Err, target());
}
pub inline fn fw_audio_source_pdm_init(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*const anyopaque) Err {
    const target = @import("../audio_source_pdm.zig").fw_audio_source_pdm_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_pdm_init() Err {
    const target = @import("../pdm.zig").ra8_pdm_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_pdm_deinit() Err {
    const target = @import("../pdm.zig").ra8_pdm_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_pdm_configure(_p0: u8, _p1: ?*const pdm.Config) Err {
    const target = @import("../pdm.zig").ra8_pdm_configure;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_pdm_start(_p0: u8) Err {
    const target = @import("../pdm.zig").ra8_pdm_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_pdm_read_enable(_p0: u8) Err {
    const target = @import("../pdm.zig").ra8_pdm_read_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_pdm_read(_p0: u8, _p1: ?[*]i32, _p2: u32, _p3: ?*u32) Err {
    const target = @import("../pdm.zig").ra8_pdm_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_pdm_stream_enable(_p0: u8, _p1: ?pdm.StreamFn, _p2: ?*anyopaque, _p3: u8) Err {
    const target = @import("../pdm.zig").ra8_pdm_stream_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_pdm_stop(_p0: u8) Err {
    const target = @import("../pdm.zig").ra8_pdm_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ethosu_reserve_driver() ?*anyopaque {
    return @ptrCast(@import("../ethosu.zig").ethosu_reserve_driver());
}
pub inline fn ethosu_invoke_v3(
    drv: ?*anyopaque,
    custom_data_ptr: ?*const anyopaque,
    custom_data_size: i32,
    base_addr: ?[*]const u64,
    base_addr_size: ?[*]const usize,
    num_base_addr: i32,
    pmu_events: ?*anyopaque,
) i32 {
    const target = @import("../ethosu.zig").ethosu_invoke_v3;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return target(
        hal_common.coerceArg(P[0].?, drv),
        hal_common.coerceArg(P[1].?, custom_data_ptr),
        custom_data_size,
        base_addr,
        base_addr_size,
        num_base_addr,
        pmu_events,
    );
}
pub inline fn ethosu_release_driver(drv: ?*anyopaque) void {
    const target = @import("../ethosu.zig").ethosu_release_driver;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, drv));
}
pub inline fn ra8_ssie_init(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../ssie.zig").ra8_ssie_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_write_buffer(_p0: u8, _p1: ?*const anyopaque, _p2: u16, _p3: ?*u16) Err {
    const target = @import("../ssie.zig").ra8_ssie_write_buffer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_npu_arena_bytes(_p0: ?*const anyopaque, _p1: u32, _p2: ?*anyopaque) Err {
    const target = @import("../npu_loader.zig").ra8_npu_arena_bytes;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_npu_clear_irq() Err {
    const target = @import("../npu.zig").ra8_npu_clear_irq;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_npu_dequantize_i8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
    const target = @import("../npu_quant.zig").ra8_npu_dequantize_i8;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_npu_dequantize_u8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
    const target = @import("../npu_quant.zig").ra8_npu_dequantize_u8;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_npu_irq_arm() Err {
    const target = @import("../npu.zig").ra8_npu_irq_arm;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_npu_irq_handler(_p0: ?*anyopaque) void {
    const target = @import("../npu.zig").ra8_npu_irq_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_npu_load(_p0: ?*const anyopaque, _p1: u32, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
    const target = @import("../npu_loader.zig").ra8_npu_load;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_npu_model_from_flash(_p0: ?*const anyopaque, _p1: u32, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../npu_loader.zig").ra8_npu_model_from_flash;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_npu_poll(_p0: ?*anyopaque) Err {
    const target = @import("../npu.zig").ra8_npu_poll;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_npu_quantize_i8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
    const target = @import("../npu_quant.zig").ra8_npu_quantize_i8;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_npu_quantize_u8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
    const target = @import("../npu_quant.zig").ra8_npu_quantize_u8;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_npu_read_config(_p0: ?*anyopaque) Err {
    const target = @import("../npu.zig").ra8_npu_read_config;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_npu_read_prot(_p0: ?*anyopaque) Err {
    const target = @import("../npu.zig").ra8_npu_read_prot;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_npu_read_qread(_p0: ?*anyopaque) Err {
    const target = @import("../npu.zig").ra8_npu_read_qread;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_npu_read_status(_p0: ?*anyopaque) Err {
    const target = @import("../npu.zig").ra8_npu_read_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_npu_shared_arena_bytes(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../npu_loader.zig").ra8_npu_shared_arena_bytes;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_npu_table_load(_p0: ?*const anyopaque, _p1: u32, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
    const target = @import("../npu_loader.zig").ra8_npu_table_load;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_npu_wait_irq() Err {
    const target = @import("../npu.zig").ra8_npu_wait_irq;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_pdm_stream_disable(_p0: u8) Err {
    const target = @import("../pdm.zig").ra8_pdm_stream_disable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ssie_attach_dma(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../ssie_stream.zig").ra8_ssie_attach_dma;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_attach_dma_pair(_p0: u8, _p1: u8, _p2: u8) Err {
    const target = @import("../ssie_stream.zig").ra8_ssie_attach_dma_pair;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ssie_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../ssie.zig").ra8_ssie_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_clear_status(_p0: u8, _p1: u32) Err {
    const target = @import("../ssie.zig").ra8_ssie_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_deinit(_p0: u8) Err {
    const target = @import("../ssie.zig").ra8_ssie_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ssie_detach_dma(_p0: u8) Err {
    const target = @import("../ssie_stream.zig").ra8_ssie_detach_dma;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ssie_dispatch(_p0: u8) void {
    const target = @import("../ssie.zig").ra8_ssie_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_ssie_enter_stop(_p0: u8) Err {
    const target = @import("../ssie.zig").ra8_ssie_enter_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ssie_exit_stop(_p0: u8) Err {
    const target = @import("../ssie.zig").ra8_ssie_exit_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ssie_get_status(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../ssie.zig").ra8_ssie_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_mute(_p0: u8, _p1: bool) Err {
    const target = @import("../ssie.zig").ra8_ssie_mute;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_read_buffer(_p0: u8, _p1: ?*anyopaque, _p2: u16, _p3: ?*anyopaque) Err {
    const target = @import("../ssie.zig").ra8_ssie_read_buffer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_ssie_read_sample(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../ssie.zig").ra8_ssie_read_sample;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_recv_iso(_p0: u8, _p1: ?*anyopaque, _p2: u16, _p3: ?*anyopaque) Err {
    const target = @import("../ssie_stream.zig").ra8_ssie_recv_iso;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_ssie_send_iso(_p0: u8, _p1: ?*const anyopaque, _p2: u16) Err {
    const target = @import("../ssie_stream.zig").ra8_ssie_send_iso;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ssie_set_fifo_threshold(_p0: u8, _p1: u8, _p2: u8) Err {
    const target = @import("../direct/forwarders.zig").ra8_ssie_set_fifo_threshold;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ssie_set_irq_enable(_p0: u8, _p1: u32, _p2: bool) Err {
    const target = @import("../ssie.zig").ra8_ssie_set_irq_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ssie_set_thresholds(_p0: u8, _p1: u8, _p2: u8) Err {
    const target = @import("../ssie.zig").ra8_ssie_set_thresholds;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ssie_start(_p0: u8, _p1: u8) Err {
    const target = @import("../ssie.zig").ra8_ssie_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ssie_start_recovery(_p0: u8) Err {
    const target = @import("../ssie.zig").ra8_ssie_start_recovery;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ssie_stop(_p0: u8) Err {
    const target = @import("../ssie.zig").ra8_ssie_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ssie_write_sample(_p0: u8, _p1: u32) Err {
    const target = @import("../ssie.zig").ra8_ssie_write_sample;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
