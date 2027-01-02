//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Capture Engine Unit (CEU).

const impl = @import("../internal/ceu.zig");
const regs_impl = @import("../internal/ceu_init_regs.zig");
const unit = @import("../ceu.zig");

pub const Config = regs_impl.Config;
pub const ByteSwap = regs_impl.ByteSwap;
pub const Edge = regs_impl.Edge;
pub const Scale = regs_impl.Scale;
pub const EventFn = impl.EventFn;
pub const Status = impl.Status;
pub const Buffers = impl.Buffers;

pub const fmt_data_enable = regs_impl.fmt_data_enable;
pub const capture_continuous = regs_impl.capture_continuous;
pub const minStrideBytes = regs_impl.minStrideBytes;

pub const init = unit.ra8_ceu_init;
pub const deinit = unit.ra8_ceu_deinit;
pub const reset = unit.ra8_ceu_reset;
pub const getStatus = unit.ra8_ceu_get_status;
pub const clearStatus = unit.ra8_ceu_clear_status;
pub const statusSnapshot = unit.ra8_ceu_status_snapshot;
pub const dataSizeGet = unit.ra8_ceu_data_size_get;
pub const interruptsSet = unit.ra8_ceu_interrupts_set;
pub const attachHandler = unit.ra8_ceu_attach_handler;
pub const dispatch = unit.ra8_ceu_dispatch;
pub const enterStop = unit.ra8_ceu_enter_stop;
pub const captureArm = unit.ra8_ceu_capture_arm;
pub const captureStartEx = unit.ra8_ceu_capture_start_ex;
pub const captureDisarm = unit.ra8_ceu_capture_disarm;
pub const planeBProgram = unit.ra8_ceu_plane_b_program;
pub const planeSwapForce = unit.ra8_ceu_plane_swap_force;
pub const firewallSet = unit.ra8_ceu_firewall_set;
pub const byteSwapSet = unit.ra8_ceu_byte_swap_set;
pub const bundleSizeSet = unit.ra8_ceu_bundle_size_set;
pub const lowPassSet = unit.ra8_ceu_low_pass_set;
pub const captureModeSet = unit.ra8_ceu_capture_mode_set;
pub const frameDropSet = unit.ra8_ceu_frame_drop_set;
pub const dmaPump = unit.ra8_ceu_dma_pump;
pub const setDmaBuffer = unit.ra8_ceu_set_dma_buffer;
pub const captureStart = unit.ra8_ceu_capture_start;

pub const exitStop = @import("../direct/exit_stop.zig").ra8_ceu_exit_stop;

pub const captureStop = @import("../ceu.zig").ra8_ceu_capture_disarm;
