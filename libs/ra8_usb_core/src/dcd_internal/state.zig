//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared DCD bridge singleton, constants, volatile diagnostic probes,
//! JLink trace ring, and hardware/host MMIO helpers for `ux_dcd_ra8_usb`.

const builtin = @import("builtin");
const std = @import("std");
pub const fw_core = @import("fw_core");
pub const ra8_hal = @import("ra8_hal");
pub const soc = @import("soc_ra8");
pub const usb_pal = @import("ra8_usb_pal");
pub const ux = @import("ux_compat_types");
pub const options = @import("usb_dcd_options");

pub const is_freestanding = builtin.os.tag == .freestanding;
pub const is_thumb = builtin.cpu.arch == .thumb;

pub const k_ra8_usb_dcd_controller_id: u8 = 99;
pub const k_ra8_usb_dcd_isr_prio: u8 = 8;
pub const k_nvic_iser_base: usize = 0xE000E100;
pub const k_nvic_icer_base: usize = 0xE000E180;
pub const k_nvic_ispr_base: usize = 0xE000E200;
pub const k_nvic_irqs_per_reg: u32 = 32;
pub const k_nvic_reg_stride: usize = 4;
pub const k_dcd_dwt_cyccnt_addr: usize = 0xE0001004;

pub const k_ux_dcd_ra8_usb_max_pipes: usize = 10;
pub const k_ux_dcd_ra8_usb_state_uninit: u8 = 0;
pub const k_ux_dcd_ra8_usb_state_ready: u8 = 1;
pub const k_ux_dcd_ra8_usb_state_active: u8 = 2;

pub const k_ra8_int0_dvsq_shift: u4 = 4;
pub const k_ra8_usb_orphan_bytes: u16 = 64;
pub const k_ux_dcd_ra8_usb_auto_echo_max: usize = 512;
pub const k_ra8_usb_storm_mask_run: u32 = 8;
pub const k_ra8_usb_setup_dir_mask: u8 = 0x80;
pub const k_ra8_usb_breq_set_address: u8 = 0x05;
pub const k_ra8_usb_dcp_brdy_bit: u16 = 0x0001;
pub const k_ra8_usb_usbreq_breq_mask: u16 = 0xFF00;
pub const k_ra8_usb_usbreq_bmrt_mask: u16 = 0x00FF;
pub const k_ra8_usb_usbreq_set_addr: u16 = 0x0500;
pub const k_ra8_usb_fp_shift_usbleng: u6 = 48;
pub const k_ra8_usb_u16_unset: u16 = 0xFFFF;
pub const k_ra8_usb_dcd_rhst_hist_n: usize = 16;
pub const k_ra8_usb_dcd_intsts0_hist_n: usize = 8;
pub const k_ra8_usb_rhst_fs: u8 = 2;
pub const k_ra8_usb_rhst_hs: u8 = 3;
pub const k_ra8_dcpctr_mask_sqmon: u16 = 1 << 6;

pub const k_dcd_trace_entries: usize = 64;
pub const k_dcd_trace_kind_out: u8 = 1;
pub const k_dcd_trace_kind_in: u8 = 2;
pub const k_dcd_trace_kind_setup: u8 = 3;
pub const k_dcd_trace_kind_shift: u5 = 24;
pub const k_dcd_trace_code_shift: u5 = 16;
pub const k_dcd_trace_no_code: u8 = 0xFF;
pub const k_dcd_trace_cbw_len: u16 = 31;
pub const k_dcd_trace_cbw_op_off: usize = 15;
pub const k_dcd_trace_byte_shift: u4 = 8;
pub const k_dcd_trace_op_read10: u8 = 0x28;
pub const k_dcd_trace_op_write10: u8 = 0x2A;
pub const k_dcd_trace_cdb_lba_hi: usize = 4;
pub const k_dcd_trace_cdb_lba_lo: usize = 5;
pub const k_dcd_trace_kind_ocap: u8 = 5;
pub const k_dcd_trace_kind_ouse: u8 = 6;
pub const k_dcd_trace_kind_ccpl: u8 = 7;
pub const k_dcd_trace_kind_dvst: u8 = 9;
pub const k_dcd_trace_nibble: u16 = 0x0F;
pub const k_dcd_trace_nib_shift: u3 = 4;
pub const k_dcd_out_drain_max: u32 = 4;

pub const k_setup_idx_bmrt: usize = 0;
pub const k_setup_idx_brq: usize = 1;
pub const k_setup_idx_val_lo: usize = 2;
pub const k_setup_idx_val_hi: usize = 3;
pub const k_setup_idx_idx_lo: usize = 4;
pub const k_setup_idx_idx_hi: usize = 5;
pub const k_setup_idx_len_lo: usize = 6;
pub const k_setup_idx_len_hi: usize = 7;
pub const k_setup_byte_shift: u4 = 8;
pub const k_setup_byte_mask: u16 = 0xFF;

pub const k_ra8_usb_ep_addr_dir_in_bit: u8 = 0x80;
pub const k_ra8_usb_ep_addr_num_mask: u8 = 0x0F;
pub const k_ra8_usb_dvsq_field_mask: u16 = 0x07;
pub const k_ra8_usb_state_unknown: u8 = 0xFF;
pub const k_ra8_usb_skip_usbreq_unchanged: u32 = 0x40;
pub const k_ra8_usb_skip_process_ok: u32 = 0x80;

pub const s_tag: [*:0]const u8 = "ux_dcd_ra8_usb";

pub const DcdPipeSlot = extern struct {
    xfer: ?*ux.UxSlaveTransfer = null,
    ep_addr: u8 = 0,
    dir_in: u8 = 0,
    max_pkt: u16 = 0,
};

pub const DcdState = extern struct {
    state: u8 = k_ux_dcd_ra8_usb_state_uninit,
    speed: u8 = ra8_hal.usb.speed_fs,
    owner: ?*ux.UxSlaveDcd = null,
    pipes: [k_ux_dcd_ra8_usb_max_pipes]DcdPipeSlot = @splat(.{}),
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

// ---------------------------------------------------------------------------
// Exported bridge singleton and JLink diagnostic state
// ---------------------------------------------------------------------------

pub export var g_syscfg_after_dcd_init: u16 = 0;
pub export var g_lpsts_after_dcd_init: u16 = 0;

pub export var g_dcd: DcdState = .{};
pub export var g_diag: DcdDiag = .{};

pub export var g_dcd_auto_echo_enable: u32 = 0;
pub export var g_dcd_auto_echo_out_pipe: u8 = 0;
pub export var g_dcd_auto_echo_in_pipe: u8 = 0;
pub export var g_isr_spurious_run: u32 = 0;

pub export var g_orphan_buf: [k_ra8_usb_orphan_bytes]u8 = @splat(0);
pub export var g_orphan_len: u16 = 0;
pub export var g_orphan_pipe: u8 = 0;

pub export var g_isr_invocations: u32 = 0;
pub export var g_isr_intsts0_or: u16 = 0;
pub export var g_isr_dvst_count: u32 = 0;
pub export var g_isr_ctrt_count: u32 = 0;
pub export var g_isr_valid_count: u32 = 0;
pub export var g_isr_brdy_count: u32 = 0;
pub export var g_isr_bemp_count: u32 = 0;
pub export var g_isr_nrdy_count: u32 = 0;
pub export var g_isr_sofr_count: u32 = 0;
pub export var g_dcd_irq_spurious_mask_count: u32 = 0;

pub export var g_setup_dispatch_count: u32 = 0;
pub export var g_setup_packet_buffer: [8]u8 = @splat(0);
pub export var g_setup_packet_count: u32 = 0;
pub export var g_dispatch_skip_reason: u32 = 0;
pub export var g_ctrl_out_pending: bool = false;
pub export var g_ctrl_out_tr: ?*ux.UxSlaveTransfer = null;
pub export var g_ctrl_out_wlen: u16 = 0;
pub export var g_ctrl_out_rx: u32 = 0;
pub export var g_ctrl_out_done: u32 = 0;
pub export var g_last_dispatched_setup_fp: u64 = 0;
pub export var g_dispatched_fp_ring: [4]u64 = @splat(0);
pub export var g_dispatched_fp_ring_idx: u8 = 0;
pub export var g_state_at_dispatch: u8 = 0;

pub export var g_busreset_rearm_count: u32 = 0;
pub export var g_dcpctr_after_rearm: u16 = 0;
pub export var g_intenb0_after_rearm: u16 = 0;
pub export var g_cfifosel_after_rearm: u16 = 0;
pub export var g_dcpctr_pre_rearm: u16 = 0;
pub export var g_setup_token_observed: u32 = 0;
pub export var g_dispatch_attempts: u32 = 0;
pub export var g_intsts0_at_sqmon_edge: u16 = 0;
pub export var g_intsts0_observed_or_recent: u16 = 0;
pub export var g_dcpctr_bit_map_observed: u16 = 0;
pub export var g_usbreq_first_nonzero: u16 = 0;
pub export var g_unconditional_dispatch_count: u32 = 0;
pub export var g_last_dispatched_usbreq: u16 = 0;

pub export var g_dvst_irq_count: u32 = 0;
pub export var g_dvstctr0_at_first_dvst: u16 = k_ra8_usb_u16_unset;
pub export var g_rhst_history: [k_ra8_usb_dcd_rhst_hist_n]u8 = @splat(0);
pub export var g_rhst_history_count: u32 = 0;
pub export var g_dvstctr0_history: [k_ra8_usb_dcd_rhst_hist_n]u16 = @splat(0);
pub export var g_dvstctr0_history_count: u32 = 0;
pub export var g_intsts1_history: [k_ra8_usb_dcd_rhst_hist_n]u16 = @splat(0);
pub export var g_dvst_state_history: [k_ra8_usb_dcd_rhst_hist_n]u8 = @splat(0);
pub export var g_dvst_state_history_count: u32 = 0;

pub export var g_ctrt_irq_count: u32 = 0;
pub export var g_intsts0_last_dispatch: u16 = 0;
pub export var g_intsts0_valid_count: u32 = 0;
pub export var g_intsts0_ctrt_count: u32 = 0;
pub export var g_intsts0_snapshot: [k_ra8_usb_dcd_intsts0_hist_n]u16 = @splat(0);
pub export var g_intsts0_snapshot_count: u32 = 0;
pub export var g_ctsq_history: [k_ra8_usb_dcd_intsts0_hist_n]u8 = @splat(0);
pub export var g_intsts0_observed_or: u16 = 0;
pub export var g_dvsq_history: [k_ra8_usb_dcd_intsts0_hist_n]u8 = @splat(0);
pub export var g_dcd_auto_echo_drain_ok: u32 = 0;
pub export var g_dcd_auto_echo_drain_skip: u32 = 0;
pub export var g_dcd_auto_echo_tx_ok: u32 = 0;
pub export var g_dcd_auto_echo_tx_err: u32 = 0;
pub export var g_dcd_auto_echo_last_len: u16 = 0;

pub var s_usb_irq_slot: u16 = 0;
var s_trace: [k_dcd_trace_entries]u32 = @splat(0);
var s_trace_ts: [k_dcd_trace_entries]u32 = @splat(0);
var s_trace_seq: u32 = 0;

// Host-test mock registers & NVIC state (dead-stripped on freestanding ARM).
pub var host_regs_fs: soc.usb.r_usb_regs_t = std.mem.zeroes(soc.usb.r_usb_regs_t);
pub var host_regs_hs: soc.usb.r_usb_regs_t = std.mem.zeroes(soc.usb.r_usb_regs_t);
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

pub inline fn regBlock(speed: u8) ?*volatile soc.usb.r_usb_regs_t {
    if (comptime is_freestanding) {
        if (comptime options.ns_alias) {
            const addr = if (speed == ra8_hal.usb.speed_hs)
                soc.usb.k_ra8_usb_hs0_ns_base_addr
            else
                soc.usb.k_ra8_usb_fs0_ns_base_addr;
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
            const ptr: *const volatile u16 = @ptrFromInt(soc.usb.k_ra8_usb_hs0_ns_base_addr + soc.usb.k_ra8_usbhs_off_lpsts);
            return ptr.*;
        }
        return soc.usb.ra8_usbhs_lpsts().*;
    }
    return host_lpsts;
}

pub inline fn readDwtCyccnt() u32 {
    if (comptime is_freestanding) {
        return @as(*const volatile u32, @ptrFromInt(k_dcd_dwt_cyccnt_addr)).*;
    }
    return host_dwt_cyccnt;
}

pub inline fn nvicSetEnabled(slot: u16, enabled: bool) void {
    if (comptime is_freestanding) {
        const word: usize = @as(usize, slot) / k_nvic_irqs_per_reg;
        const bit: u32 = @as(u32, 1) << @as(u5, @intCast(@as(u32, slot) % k_nvic_irqs_per_reg));
        const base = if (enabled) k_nvic_iser_base else k_nvic_icer_base;
        @as(*volatile u32, @ptrFromInt(base + word * k_nvic_reg_stride)).* = bit;
        return;
    }
    host_nvic_enabled = enabled;
}

pub inline fn nvicPend(slot: u16) void {
    if (comptime is_freestanding) {
        const word: usize = @as(usize, slot) / k_nvic_irqs_per_reg;
        const bit: u32 = @as(u32, 1) << @as(u5, @intCast(@as(u32, slot) % k_nvic_irqs_per_reg));
        @as(*volatile u32, @ptrFromInt(k_nvic_ispr_base + word * k_nvic_reg_stride)).* = bit;
        return;
    }
    host_nvic_pend_count += 1;
}

/// Append one packed event into the JLink-readable event trace ring.
pub fn traceEvent(kind: u8, code: u8, length: u16) void {
    const seq = volRead(u32, &s_trace_seq);
    const slot: usize = @intCast(seq % k_dcd_trace_entries);
    const packed_word: u32 = (@as(u32, kind) << k_dcd_trace_kind_shift) |
        (@as(u32, code) << k_dcd_trace_code_shift) |
        @as(u32, length);
    volWrite(u32, &s_trace[slot], packed_word);
    volWrite(u32, &s_trace_ts[slot], readDwtCyccnt());
    volWrite(u32, &s_trace_seq, seq +% 1);
}

pub fn traceLen() u32 {
    return volRead(u32, &s_trace_seq);
}

pub fn traceAt(slot: usize) u32 {
    return volRead(u32, &s_trace[slot]);
}

/// Map a USB endpoint address (0..9, bit 7 = direction) to our pipe index.
pub fn epToPipe(ep_addr: u8) u8 {
    const ep: u8 = ep_addr & k_ra8_usb_ep_addr_num_mask;
    if (ep == 0) return 0;
    if (ep < k_ux_dcd_ra8_usb_max_pipes) return ep;
    return k_ux_dcd_ra8_usb_max_pipes;
}

pub fn logInfo(message: [*:0]const u8) void {
    if (comptime options.log_info) {
        fw_core.log.emitInfo(s_tag, message);
    }
}

fn exportDcdAndSetup() void {
    _ = &g_syscfg_after_dcd_init;
    _ = &g_lpsts_after_dcd_init;
    _ = &g_dcd;
    _ = &g_diag;
    _ = &g_dcd_auto_echo_enable;
    _ = &g_dcd_auto_echo_out_pipe;
    _ = &g_dcd_auto_echo_in_pipe;
    _ = &g_isr_spurious_run;
    _ = &g_orphan_buf;
    _ = &g_orphan_len;
    _ = &g_orphan_pipe;
    _ = &g_isr_invocations;
    _ = &g_isr_intsts0_or;
    _ = &g_isr_dvst_count;
    _ = &g_isr_ctrt_count;
    _ = &g_isr_valid_count;
    _ = &g_isr_brdy_count;
    _ = &g_isr_bemp_count;
    _ = &g_isr_nrdy_count;
    _ = &g_isr_sofr_count;
    _ = &g_dcd_irq_spurious_mask_count;
    _ = &g_setup_dispatch_count;
    _ = &g_setup_packet_buffer;
    _ = &g_setup_packet_count;
    _ = &g_dispatch_skip_reason;
    _ = &g_ctrl_out_pending;
    _ = &g_ctrl_out_tr;
    _ = &g_ctrl_out_wlen;
    _ = &g_ctrl_out_rx;
    _ = &g_ctrl_out_done;
    _ = &g_last_dispatched_setup_fp;
    _ = &g_dispatched_fp_ring;
    _ = &g_dispatched_fp_ring_idx;
    _ = &g_state_at_dispatch;
    _ = &g_busreset_rearm_count;
    _ = &g_dcpctr_after_rearm;
    _ = &g_intenb0_after_rearm;
    _ = &g_cfifosel_after_rearm;
    _ = &g_dcpctr_pre_rearm;
    _ = &g_setup_token_observed;
    _ = &g_dispatch_attempts;
    _ = &g_intsts0_at_sqmon_edge;
    _ = &g_intsts0_observed_or_recent;
    _ = &g_dcpctr_bit_map_observed;
    _ = &g_usbreq_first_nonzero;
    _ = &g_unconditional_dispatch_count;
}

fn exportHistoryAndEcho() void {
    _ = &g_last_dispatched_usbreq;
    _ = &g_dvst_irq_count;
    _ = &g_dvstctr0_at_first_dvst;
    _ = &g_rhst_history;
    _ = &g_rhst_history_count;
    _ = &g_dvstctr0_history;
    _ = &g_dvstctr0_history_count;
    _ = &g_intsts1_history;
    _ = &g_dvst_state_history;
    _ = &g_dvst_state_history_count;
    _ = &g_ctrt_irq_count;
    _ = &g_intsts0_last_dispatch;
    _ = &g_intsts0_valid_count;
    _ = &g_intsts0_ctrt_count;
    _ = &g_intsts0_snapshot;
    _ = &g_intsts0_snapshot_count;
    _ = &g_ctsq_history;
    _ = &g_intsts0_observed_or;
    _ = &g_dvsq_history;
    _ = &g_dcd_auto_echo_drain_ok;
    _ = &g_dcd_auto_echo_drain_skip;
    _ = &g_dcd_auto_echo_tx_ok;
    _ = &g_dcd_auto_echo_tx_err;
    _ = &g_dcd_auto_echo_last_len;
}

pub fn exportAll() void {
    exportDcdAndSetup();
    exportHistoryAndEcho();
}
