//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared DCD bridge singleton, constants, volatile diagnostic probes,
//! JLink trace ring, and hardware/host MMIO helpers for `ux_dcd_ra8_usb`.

const builtin = @import("builtin");
const std = @import("std");
pub const fw_core = @import("fw_core");
pub const ra8_hal = @import("ra8_hal");
pub const soc = @import("ra8_regs");
pub const usb_pal = @import("ra8_usb_pal");
pub const ux = @import("usb_types");
pub const options = @import("usb_dcd_options");

pub const is_freestanding = builtin.os.tag == .freestanding;
pub const is_thumb = builtin.cpu.arch == .thumb;

/// Gate JLink-only diagnostic history/trace rings (~700 B SRAM) off on
/// freestanding firmware builds unless explicitly enabled via
/// `usb_dcd_options.enable_diag`, while keeping them active on host and tests.
pub const enable_diag: bool = if (@hasDecl(options, "enable_diag"))
    options.enable_diag
else
    !is_freestanding or builtin.is_test;

pub const ra8_usb_dcd_controller_id: u8 = 99;
pub const ra8_usb_dcd_isr_prio: u8 = 8;
pub const nvic_iser_base: usize = 0xE000E100;
pub const nvic_icer_base: usize = 0xE000E180;
pub const nvic_ispr_base: usize = 0xE000E200;
pub const nvic_irqs_per_reg: u32 = 32;
pub const nvic_reg_stride: usize = 4;
pub const dcd_dwt_cyccnt_addr: usize = 0xE0001004;

pub const ux_dcd_ra8_usb_max_pipes: usize = 10;
pub const ux_dcd_ra8_usb_state_uninit: u8 = 0;
pub const ux_dcd_ra8_usb_state_ready: u8 = 1;
pub const ux_dcd_ra8_usb_state_active: u8 = 2;

pub const ra8_int0_dvsq_shift: u4 = 4;
pub const ra8_usb_orphan_bytes: u16 = 64;
pub const ux_dcd_ra8_usb_auto_echo_max: usize = 512;
pub const ra8_usb_storm_mask_run: u32 = 8;
pub const ra8_usb_setup_dir_mask: u8 = 0x80;
pub const ra8_usb_breq_set_address: u8 = 0x05;
pub const ra8_usb_dcp_brdy_bit: u16 = 0x0001;
pub const ra8_usb_usbreq_breq_mask: u16 = 0xFF00;
pub const ra8_usb_usbreq_bmrt_mask: u16 = 0x00FF;
pub const ra8_usb_usbreq_set_addr: u16 = 0x0500;
pub const ra8_usb_fp_shift_usbleng: u6 = 48;
pub const ra8_usb_dcd_rhst_hist_n: usize = 16;
pub const ra8_usb_dcd_intsts0_hist_n: usize = 8;
pub const ra8_usb_rhst_fs: u8 = 2;
pub const ra8_usb_rhst_hs: u8 = 3;
pub const ra8_dcpctr_mask_sqmon: u16 = 1 << 6;

pub const dcd_trace_entries: usize = 64;
pub const dcd_trace_kind_out: u8 = 1;
pub const dcd_trace_kind_in: u8 = 2;
pub const dcd_trace_kind_setup: u8 = 3;
pub const dcd_trace_kind_shift: u5 = 24;
pub const dcd_trace_code_shift: u5 = 16;
pub const dcd_trace_no_code: u8 = 0xFF;
pub const dcd_trace_cbw_len: u16 = 31;
pub const dcd_trace_cbw_op_off: usize = 15;
pub const dcd_trace_byte_shift: u4 = 8;
pub const dcd_trace_op_read10: u8 = 0x28;
pub const dcd_trace_op_write10: u8 = 0x2A;
pub const dcd_trace_cdb_lba_hi: usize = 4;
pub const dcd_trace_cdb_lba_lo: usize = 5;
pub const dcd_trace_kind_ocap: u8 = 5;
pub const dcd_trace_kind_ouse: u8 = 6;
pub const dcd_trace_kind_ccpl: u8 = 7;
pub const dcd_trace_kind_dvst: u8 = 9;
pub const dcd_trace_nibble: u16 = 0x0F;
pub const dcd_trace_nib_shift: u3 = 4;
pub const dcd_out_drain_max: u32 = 4;

pub const setup_idx_bmrt: usize = 0;
pub const setup_idx_brq: usize = 1;
pub const setup_idx_val_lo: usize = 2;
pub const setup_idx_val_hi: usize = 3;
pub const setup_idx_idx_lo: usize = 4;
pub const setup_idx_idx_hi: usize = 5;
pub const setup_idx_len_lo: usize = 6;
pub const setup_idx_len_hi: usize = 7;
pub const setup_byte_shift: u4 = 8;
pub const setup_byte_mask: u16 = 0xFF;

pub const ra8_usb_ep_addr_dir_in_bit: u8 = 0x80;
pub const ra8_usb_ep_addr_num_mask: u8 = 0x0F;
pub const ra8_usb_dvsq_field_mask: u16 = 0x07;
pub const ra8_usb_state_unknown: u8 = 0xFF;
pub const ra8_usb_skip_usbreq_unchanged: u32 = 0x40;
pub const ra8_usb_skip_process_ok: u32 = 0x80;

pub const tag = "ux_dcd_ra8_usb";

pub const DcdPipeSlot = extern struct {
    xfer: ?*ux.UxSlaveTransfer = null,
    ep_addr: u8 = 0,
    dir_in: u8 = 0,
    max_pkt: u16 = 0,
};

pub const DcdState = extern struct {
    state: u8 = ux_dcd_ra8_usb_state_uninit,
    speed: u8 = ra8_hal.usb.speed_fs,
    owner: ?*ux.UxSlaveDcd = null,
    pipes: [ux_dcd_ra8_usb_max_pipes]DcdPipeSlot = @splat(.{}),
};

pub const DcdDiag = extern struct {
    xfer_req_total: u32 = 0,
    xfer_req_null_arg: u32 = 0,
    xfer_req_bad_pipe: u32 = 0,
    xfer_req_pipe2_in: u32 = 0,
    xfer_req_pipe2_out_dir: u32 = 0,
    xfer_req_pipe2_stashed: u32 = 0,
    xfer_req_pipe2_block: u32 = 0,
    xfer_req_pipe2_woken: u32 = 0,
    irq_walk_total: u32 = 0,
    irq_walk_pipe2_seen: u32 = 0,
    irq_walk_pipe2_complete: u32 = 0,
    irq_walk_pipe2_no_data: u32 = 0,
    in_rearm_nak: u32 = 0,
    in_restage_nak: u32 = 0,
    in_stage_fail: u32 = 0,
    ep_create_calls: u32 = 0,
    ep_create_fail: u32 = 0,
    chg_state_attached: u32 = 0,
    chg_state_configured: u32 = 0,
};

// Exported bridge singleton and JLink diagnostic state

pub var syscfg_after_dcd_init: u16 = 0;
pub var lpsts_after_dcd_init: u16 = 0;

pub var dcd: DcdState = .{};
pub var diag: DcdDiag = .{};

pub var dcd_auto_echo_enable: bool = false;
pub var dcd_auto_echo_out_pipe: u8 = 0;
pub var dcd_auto_echo_in_pipe: u8 = 0;
pub var isr_spurious_run: u32 = 0;

pub var orphan_buf: [ra8_usb_orphan_bytes]u8 = @splat(0);
pub var orphan_len: u16 = 0;
pub var orphan_pipe: u8 = 0;

pub var isr_invocations: u32 = 0;
pub var isr_intsts0_or: u16 = 0;
pub var isr_dvst_count: u32 = 0;
pub var isr_ctrt_count: u32 = 0;
pub var isr_valid_count: u32 = 0;
pub var isr_brdy_count: u32 = 0;
pub var isr_bemp_count: u32 = 0;
pub var isr_nrdy_count: u32 = 0;
pub var isr_sofr_count: u32 = 0;
pub var dcd_irq_spurious_mask_count: u32 = 0;

pub var setup_dispatch_count: u32 = 0;
pub var setup_packet_buffer: [8]u8 = @splat(0);
pub var setup_packet_count: u32 = 0;
pub var dispatch_skip_reason: u32 = 0;
pub var ctrl_out_pending: bool = false;
pub var ctrl_out_tr: ?*ux.UxSlaveTransfer = null;
pub var ctrl_out_wlen: u16 = 0;
pub var ctrl_out_rx: u32 = 0;
pub var ctrl_out_done: bool = false;
pub var last_dispatched_setup_fp: u64 = 0;
pub var dispatched_fp_ring: [if (enable_diag) 4 else 0]u64 = @splat(0);
pub var dispatched_fp_ring_idx: if (enable_diag) u8 else void = if (enable_diag) 0 else {};
pub var state_at_dispatch: u8 = 0;

pub var busreset_rearm_count: u32 = 0;
pub var dcpctr_after_rearm: u16 = 0;
pub var intenb0_after_rearm: u16 = 0;
pub var cfifosel_after_rearm: u16 = 0;
pub var dcpctr_pre_rearm: u16 = 0;
pub var setup_token_observed: u32 = 0;
pub var dispatch_attempts: u32 = 0;
pub var intsts0_at_sqmon_edge: u16 = 0;
pub var intsts0_observed_or_recent: u16 = 0;
pub var dcpctr_bit_map_observed: u16 = 0;
pub var usbreq_first_nonzero: u16 = 0;
pub var unconditional_dispatch_count: u32 = 0;
pub var last_dispatched_usbreq: u16 = 0;

pub var dvst_irq_count: u32 = 0;
pub var dvstctr0_at_first_dvst: ?u16 = null;
pub var rhst_history: [if (enable_diag) ra8_usb_dcd_rhst_hist_n else 0]u8 = @splat(0);
pub var rhst_history_count: if (enable_diag) u32 else void = if (enable_diag) 0 else {};
pub var dvstctr0_history: [if (enable_diag) ra8_usb_dcd_rhst_hist_n else 0]u16 = @splat(0);
pub var dvstctr0_history_count: if (enable_diag) u32 else void = if (enable_diag) 0 else {};
pub var intsts1_history: [if (enable_diag) ra8_usb_dcd_rhst_hist_n else 0]u16 = @splat(0);
pub var dvst_state_history: [if (enable_diag) ra8_usb_dcd_rhst_hist_n else 0]u8 = @splat(0);
pub var dvst_state_history_count: if (enable_diag) u32 else void = if (enable_diag) 0 else {};

pub var ctrt_irq_count: u32 = 0;
pub var intsts0_last_dispatch: u16 = 0;
pub var intsts0_valid_count: u32 = 0;
pub var intsts0_ctrt_count: u32 = 0;
pub var intsts0_snapshot: [if (enable_diag) ra8_usb_dcd_intsts0_hist_n else 0]u16 = @splat(0);
pub var intsts0_snapshot_count: if (enable_diag) u32 else void = if (enable_diag) 0 else {};
pub var ctsq_history: [if (enable_diag) ra8_usb_dcd_intsts0_hist_n else 0]u8 = @splat(0);
pub var intsts0_observed_or: u16 = 0;
pub var dvsq_history: [if (enable_diag) ra8_usb_dcd_intsts0_hist_n else 0]u8 = @splat(0);
pub var dcd_auto_echo_drain_ok: u32 = 0;
pub var dcd_auto_echo_drain_skip: u32 = 0;
pub var dcd_auto_echo_tx_ok: u32 = 0;
pub var dcd_auto_echo_tx_err: u32 = 0;
pub var dcd_auto_echo_last_len: u16 = 0;

pub var usb_irq_slot: u16 = 0;
var trace_buf: [if (enable_diag) dcd_trace_entries else 0]u32 = @splat(0);
var trace_ts: [if (enable_diag) dcd_trace_entries else 0]u32 = @splat(0);
var trace_seq: if (enable_diag) u32 else void = if (enable_diag) 0 else {};

// Host-test mock registers & NVIC state (dead-stripped on freestanding ARM).
pub var host_regs_fs: soc.usb.RUsbRegs = .{};
pub var host_regs_hs: soc.usb.RUsbRegs = .{};
pub var host_null_regs: bool = false;
pub var host_lpsts: u16 = 0;
pub var host_dwt_cyccnt: u32 = 0;
pub var host_nvic_enabled: bool = false;
pub var host_nvic_pend_count: u32 = 0;

pub inline fn volRead(comptime T: type, ptr: anytype) T {
    return @as(*const volatile T, @ptrCast(@volatileCast(ptr))).*;
}

pub inline fn volWrite(comptime T: type, ptr: anytype, val: T) void {
    @as(*volatile T, @ptrCast(@volatileCast(ptr))).* = val;
}

pub inline fn volInc(comptime T: type, ptr: anytype) void {
    const v = volRead(T, ptr);
    volWrite(T, ptr, v +% 1);
}

pub inline fn volOr(comptime T: type, ptr: anytype, bits: T) void {
    const v = volRead(T, ptr);
    volWrite(T, ptr, v | bits);
}

pub inline fn regBlock(speed: u8) ?*volatile soc.usb.RUsbRegs {
    if (comptime is_freestanding) {
        if (comptime options.ns_alias) {
            const addr = if (speed == ra8_hal.usb.speed_hs)
                soc.usb.ra8_usb_hs0_ns_base_addr
            else
                soc.usb.ra8_usb_fs0_ns_base_addr;
            return @ptrFromInt(addr);
        }
        return if (speed == ra8_hal.usb.speed_hs) soc.usb.ra8_usb_hs() else soc.usb.ra8_usb_fs();
    }
    if (host_null_regs) return null;
    return if (speed == ra8_hal.usb.speed_hs) @ptrCast(&host_regs_hs) else @ptrCast(&host_regs_fs);
}

pub inline fn readLpsts() u16 {
    if (comptime is_freestanding) {
        if (comptime options.ns_alias) {
            const ptr: *const volatile u16 = @ptrFromInt(soc.usb.ra8_usb_hs0_ns_base_addr + soc.usb.ra8_usbhs_off_lpsts);
            return ptr.*;
        }
        return soc.usb.ra8_usbhs_lpsts().*;
    }
    return host_lpsts;
}

pub inline fn readDwtCyccnt() u32 {
    if (comptime is_freestanding) {
        return @as(*const volatile u32, @ptrFromInt(dcd_dwt_cyccnt_addr)).*;
    }
    return host_dwt_cyccnt;
}

pub inline fn nvicSetEnabled(slot: u16, enabled: bool) void {
    if (comptime is_freestanding) {
        const word: usize = @as(usize, slot) / nvic_irqs_per_reg;
        const bit: u32 = @as(u32, 1) << @as(u5, @intCast(@as(u32, slot) % nvic_irqs_per_reg));
        const base = if (enabled) nvic_iser_base else nvic_icer_base;
        @as(*volatile u32, @ptrFromInt(base + word * nvic_reg_stride)).* = bit;
        return;
    }
    host_nvic_enabled = enabled;
}

pub inline fn nvicPend(slot: u16) void {
    if (comptime is_freestanding) {
        const word: usize = @as(usize, slot) / nvic_irqs_per_reg;
        const bit: u32 = @as(u32, 1) << @as(u5, @intCast(@as(u32, slot) % nvic_irqs_per_reg));
        @as(*volatile u32, @ptrFromInt(nvic_ispr_base + word * nvic_reg_stride)).* = bit;
        return;
    }
    host_nvic_pend_count += 1;
}

/// Append one packed event into the JLink-readable event trace ring.
pub fn traceEvent(kind: u8, code: u8, length: u16) void {
    if (comptime !enable_diag) return;
    const seq = volRead(u32, &trace_seq);
    const slot: usize = @intCast(seq % dcd_trace_entries);
    const packed_word: u32 = (@as(u32, kind) << dcd_trace_kind_shift) |
        (@as(u32, code) << dcd_trace_code_shift) |
        @as(u32, length);
    volWrite(u32, &trace_buf[slot], packed_word);
    volWrite(u32, &trace_ts[slot], readDwtCyccnt());
    volWrite(u32, &trace_seq, seq +% 1);
}

pub fn traceLen() u32 {
    if (comptime !enable_diag) return 0;
    return volRead(u32, &trace_seq);
}

pub fn traceAt(slot: usize) u32 {
    if (comptime !enable_diag) return 0;
    return volRead(u32, &trace_buf[slot]);
}

/// Map a USB endpoint address (0..9, bit 7 = direction) to our pipe index.
pub fn epToPipe(ep_addr: u8) u8 {
    const ep: u8 = ep_addr & ra8_usb_ep_addr_num_mask;
    if (ep == 0) return 0;
    if (ep < ux_dcd_ra8_usb_max_pipes) return ep;
    return ux_dcd_ra8_usb_max_pipes;
}

pub fn logInfo(message: [:0]const u8) void {
    if (comptime options.log_info) {
        fw_core.log.emitInfo(tag, message);
    }
}

fn exportDcdAndSetup() void {
    _ = &syscfg_after_dcd_init;
    _ = &lpsts_after_dcd_init;
    _ = &dcd;
    _ = &diag;
    _ = &dcd_auto_echo_enable;
    _ = &dcd_auto_echo_out_pipe;
    _ = &dcd_auto_echo_in_pipe;
    _ = &isr_spurious_run;
    _ = &orphan_buf;
    _ = &orphan_len;
    _ = &orphan_pipe;
    _ = &isr_invocations;
    _ = &isr_intsts0_or;
    _ = &isr_dvst_count;
    _ = &isr_ctrt_count;
    _ = &isr_valid_count;
    _ = &isr_brdy_count;
    _ = &isr_bemp_count;
    _ = &isr_nrdy_count;
    _ = &isr_sofr_count;
    _ = &dcd_irq_spurious_mask_count;
    _ = &setup_dispatch_count;
    _ = &setup_packet_buffer;
    _ = &setup_packet_count;
    _ = &dispatch_skip_reason;
    _ = &ctrl_out_pending;
    _ = &ctrl_out_tr;
    _ = &ctrl_out_wlen;
    _ = &ctrl_out_rx;
    _ = &ctrl_out_done;
    _ = &last_dispatched_setup_fp;
    if (comptime enable_diag) {
        _ = &dispatched_fp_ring;
        _ = &dispatched_fp_ring_idx;
    }
    _ = &state_at_dispatch;
    _ = &busreset_rearm_count;
    _ = &dcpctr_after_rearm;
    _ = &intenb0_after_rearm;
    _ = &cfifosel_after_rearm;
    _ = &dcpctr_pre_rearm;
    _ = &setup_token_observed;
    _ = &dispatch_attempts;
    _ = &intsts0_at_sqmon_edge;
    _ = &intsts0_observed_or_recent;
    _ = &dcpctr_bit_map_observed;
    _ = &usbreq_first_nonzero;
    _ = &unconditional_dispatch_count;
}

fn exportHistoryAndEcho() void {
    _ = &last_dispatched_usbreq;
    _ = &dvst_irq_count;
    _ = &dvstctr0_at_first_dvst;
    if (comptime enable_diag) {
        _ = &rhst_history;
        _ = &rhst_history_count;
        _ = &dvstctr0_history;
        _ = &dvstctr0_history_count;
        _ = &intsts1_history;
        _ = &dvst_state_history;
        _ = &dvst_state_history_count;
    }
    _ = &ctrt_irq_count;
    _ = &intsts0_last_dispatch;
    _ = &intsts0_valid_count;
    _ = &intsts0_ctrt_count;
    _ = &intsts0_observed_or;
    if (comptime enable_diag) {
        _ = &intsts0_snapshot;
        _ = &intsts0_snapshot_count;
        _ = &ctsq_history;
        _ = &dvsq_history;
    }
    _ = &dcd_auto_echo_drain_ok;
    _ = &dcd_auto_echo_drain_skip;
    _ = &dcd_auto_echo_tx_ok;
    _ = &dcd_auto_echo_tx_err;
    _ = &dcd_auto_echo_last_len;
}

pub fn exportAll() void {
    exportDcdAndSetup();
    exportHistoryAndEcho();
}

/// Return pointer to the DCD bridge state.
pub fn dcdState() *DcdState {
    return &dcd;
}

/// Return pointer to the DCD diagnostic counters.
pub fn diagState() *DcdDiag {
    return &diag;
}
