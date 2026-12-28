//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for CEU capture lifecycle, Plane B shadow control, status, DMA pump,
//! and IRQ dispatch. Init reg helpers live in ceu_init_regs.zig.

const common = @import("hal_common.zig");
const ceu = @import("internal/ceu.zig");
const ceu_regs = @import("internal/ceu_init_regs.zig");
const dma = @import("internal/dma.zig");

const tag = "CEU";
pub const state_slot = common.SharedVar(ceu.State, "__ra8_hal_ceu_state", .{});

inline fn ra8_dmac_start(_p0: u8, _p1: *const dma.Config) u16 {
    const target = @import("dmac.zig").ra8_dmac_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
const ceu_init_regs = @import("ceu_init_regs.zig");
const ceu_min_stride_bytes = ceu_init_regs.minStrideBytes;
const ceu_program_format = ceu_init_regs.programFormat;
const ceu_program_geometry = ceu_init_regs.programGeometry;
const ceu_program_destination = ceu_init_regs.programDestination;

const Hw = struct {
    pub const read32 = common.FixedMmio(ceu.base_addr).read32;
    pub const write32 = common.FixedMmio(ceu.base_addr).write32;
    pub fn waitEval(_: Hw, off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(@as(*const volatile anyopaque, @ptrFromInt(ceu.base_addr + off)), iter, cond);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn dmacStart(_: Hw, channel: u8, cfg: *const dma.Config) u16 {
        return ra8_dmac_start(channel, cfg);
    }
    pub fn minStrideBytes(_: Hw, cfg: *const ceu_regs.Config) u32 {
        return ceu_min_stride_bytes(cfg);
    }
    pub fn programFormat(_: Hw, cfg: *const ceu_regs.Config) void {
        ceu_program_format(cfg);
    }
    pub fn programGeometry(_: Hw, cfg: *const ceu_regs.Config) void {
        ceu_program_geometry(cfg);
    }
    pub fn programDestination(_: Hw, cfg: *const ceu_regs.Config) void {
        ceu_program_destination(cfg);
    }
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
    pub const infoVal = common.Log(tag).infoVal;
};

pub fn ra8_ceu_init(cfg: ?*const ceu_regs.Config) u16 {
    return ceu.init(Hw{}, &state_slot.ptr().*, cfg);
}

pub fn ra8_ceu_deinit() u16 {
    return ceu.deinit(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_ceu_reset() u16 {
    return ceu.reset(Hw{});
}

pub fn ra8_ceu_get_status(out_mask: ?*u32) u16 {
    return ceu.getStatus(Hw{}, out_mask);
}

pub fn ra8_ceu_clear_status(mask: u32) u16 {
    return ceu.clearStatus(Hw{}, mask);
}

pub fn ra8_ceu_status_snapshot(out: ?*ceu.Status) u16 {
    return ceu.statusSnapshot(Hw{}, out);
}

pub fn ra8_ceu_data_size_get(out_bytes: ?*u32) u16 {
    return ceu.dataSizeGet(Hw{}, out_bytes);
}

pub fn ra8_ceu_interrupts_set(mask: u32) u16 {
    return ceu.interruptsSet(Hw{}, &state_slot.ptr().*, mask);
}

pub fn ra8_ceu_attach_handler(func: ?ceu.EventFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.func = func;
    state_slot.ptr().*.ctx = ctx;
    return ceu.ok;
}

pub fn ra8_ceu_dispatch() void {
    ceu.dispatch(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_ceu_enter_stop() u16 {
    Hw.write32(Hw{}, ceu.off_capsr, ceu.capsr_cpkil);
    return common.ra8_mstp_disable(ceu.mstp_ceu);
}

pub fn ra8_ceu_capture_arm(buffer: ?[*]u8) u16 {
    return ceu.captureArm(Hw{}, &state_slot.ptr().*, buffer);
}

pub fn ra8_ceu_capture_start_ex(bufs: ?*const ceu.Buffers) u16 {
    return ceu.captureStartEx(Hw{}, &state_slot.ptr().*, bufs);
}

pub fn ra8_ceu_capture_disarm() u16 {
    Hw.write32(Hw{}, ceu.off_capsr, Hw.read32(Hw{}, ceu.off_capsr) & ~ceu.capsr_ce);
    return ceu.ok;
}

pub fn ra8_ceu_plane_b_program(bufs: ?*const ceu.Buffers) u16 {
    return ceu.planeBProgram(Hw{}, bufs);
}

pub fn ra8_ceu_plane_swap_force() u16 {
    Hw.write32(Hw{}, ceu.off_crcmpr, ceu.crcmpr_ra);
    return ceu.ok;
}

pub fn ra8_ceu_firewall_set(enable: bool, upper_bound: u32) u16 {
    return ceu.firewallSet(Hw{}, enable, upper_bound);
}

pub fn ra8_ceu_byte_swap_set(swap: ?*const ceu_regs.ByteSwap) u16 {
    return ceu.byteSwapSet(Hw{}, swap);
}

pub fn ra8_ceu_bundle_size_set(size_bytes: u32) u16 {
    Hw.write32(Hw{}, ceu.off_cbdsr, size_bytes & ~@as(u32, ceu.align_mask));
    return ceu.ok;
}

pub fn ra8_ceu_low_pass_set(enable: bool) u16 {
    Hw.write32(Hw{}, ceu.off_clfcr, if (enable) ceu.clfcr_lpf else 0);
    return ceu.ok;
}

pub fn ra8_ceu_capture_mode_set(mode: u8) u16 {
    var v = Hw.read32(Hw{}, ceu.off_capcr) & ~ceu.capcr_ctncp;
    if (mode == 1) v |= ceu.capcr_ctncp;
    Hw.write32(Hw{}, ceu.off_capcr, v);
    return ceu.ok;
}

pub fn ra8_ceu_frame_drop_set(count: u8) u16 {
    var v = Hw.read32(Hw{}, ceu.off_capcr) & ~ceu.capcr_fdrp_mask;
    v |= @as(u32, count) << ceu.capcr_fdrp_shift;
    Hw.write32(Hw{}, ceu.off_capcr, v);
    return ceu.ok;
}

pub fn ra8_ceu_dma_pump(channel: u8, src: ?[*]const u8, dst: ?[*]u8, bytes: u32) u16 {
    return ceu.dmaPump(Hw{}, channel, src, dst, bytes);
}

pub fn ra8_ceu_set_dma_buffer(buf: ?[*]u8, len: u32) u16 {
    return ceu.setDmaBuffer(Hw{}, &state_slot.ptr().*, buf, len);
}

pub fn ra8_ceu_capture_start(num_frames: u32) u16 {
    return ceu.captureStart(Hw{}, &state_slot.ptr().*, num_frames);
}
