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
var s_state: ceu.State = .{};

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;
extern fn ra8_dmac_start(channel: u8, cfg: *const dma.Config) u16;
const ceu_init_regs = @import("ceu_init_regs.zig");
const priv_ra8_ceu_min_stride_bytes = ceu_init_regs.priv_ra8_ceu_min_stride_bytes;
const priv_ra8_ceu_program_format = ceu_init_regs.priv_ra8_ceu_program_format;
const priv_ra8_ceu_program_geometry = ceu_init_regs.priv_ra8_ceu_program_geometry;
const priv_ra8_ceu_program_destination = ceu_init_regs.priv_ra8_ceu_program_destination;

const Hw = struct {
    pub fn read32(_: Hw, off: usize) u32 {
        return @as(*const volatile u32, @ptrFromInt(ceu.base_addr + off)).*;
    }
    pub fn write32(_: Hw, off: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(ceu.base_addr + off)).* = val;
    }
    pub fn waitEval(_: Hw, off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(@as(*const volatile anyopaque, @ptrFromInt(ceu.base_addr + off)), iter, cond);
    }
    pub fn mstpEnable(_: Hw, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Hw, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn dmacStart(_: Hw, channel: u8, cfg: *const dma.Config) u16 {
        return ra8_dmac_start(channel, cfg);
    }
    pub fn minStrideBytes(_: Hw, cfg: *const ceu_regs.Config) u32 {
        return priv_ra8_ceu_min_stride_bytes(cfg);
    }
    pub fn programFormat(_: Hw, cfg: *const ceu_regs.Config) void {
        priv_ra8_ceu_program_format(cfg);
    }
    pub fn programGeometry(_: Hw, cfg: *const ceu_regs.Config) void {
        priv_ra8_ceu_program_geometry(cfg);
    }
    pub fn programDestination(_: Hw, cfg: *const ceu_regs.Config) void {
        priv_ra8_ceu_program_destination(cfg);
    }
    pub fn err(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
    pub fn infoVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
};

export fn ra8_ceu_init(cfg: ?*const ceu_regs.Config) u16 {
    return ceu.init(Hw{}, &s_state, cfg);
}

export fn ra8_ceu_deinit() u16 {
    return ceu.deinit(Hw{}, &s_state);
}

export fn ra8_ceu_reset() u16 {
    return ceu.reset(Hw{});
}

export fn ra8_ceu_get_status(out_mask: ?*u32) u16 {
    return ceu.getStatus(Hw{}, out_mask);
}

export fn ra8_ceu_clear_status(mask: u32) u16 {
    return ceu.clearStatus(Hw{}, mask);
}

export fn ra8_ceu_status_snapshot(out: ?*ceu.Status) u16 {
    return ceu.statusSnapshot(Hw{}, out);
}

export fn ra8_ceu_data_size_get(out_bytes: ?*u32) u16 {
    return ceu.dataSizeGet(Hw{}, out_bytes);
}

export fn ra8_ceu_interrupts_set(mask: u32) u16 {
    return ceu.interruptsSet(Hw{}, &s_state, mask);
}

export fn ra8_ceu_attach_handler(func: ?ceu.EventFn, ctx: ?*anyopaque) u16 {
    s_state.func = func;
    s_state.ctx = ctx;
    return ceu.ok;
}

export fn ra8_ceu_dispatch() void {
    ceu.dispatch(Hw{}, &s_state);
}

export fn ra8_ceu_enter_stop() u16 {
    Hw.write32(Hw{}, ceu.off_capsr, ceu.capsr_cpkil);
    return ra8_mstp_disable(ceu.mstp_ceu);
}

export fn ra8_ceu_capture_arm(buffer: ?[*]u8) u16 {
    return ceu.captureArm(Hw{}, &s_state, buffer);
}

export fn ra8_ceu_capture_start_ex(bufs: ?*const ceu.Buffers) u16 {
    return ceu.captureStartEx(Hw{}, &s_state, bufs);
}

export fn ra8_ceu_capture_disarm() u16 {
    Hw.write32(Hw{}, ceu.off_capsr, Hw.read32(Hw{}, ceu.off_capsr) & ~ceu.capsr_ce);
    return ceu.ok;
}

export fn ra8_ceu_plane_b_program(bufs: ?*const ceu.Buffers) u16 {
    return ceu.planeBProgram(Hw{}, bufs);
}

export fn ra8_ceu_plane_swap_force() u16 {
    Hw.write32(Hw{}, ceu.off_crcmpr, ceu.crcmpr_ra);
    return ceu.ok;
}

export fn ra8_ceu_firewall_set(enable: bool, upper_bound: u32) u16 {
    return ceu.firewallSet(Hw{}, enable, upper_bound);
}

export fn ra8_ceu_byte_swap_set(swap: ?*const ceu_regs.ByteSwap) u16 {
    return ceu.byteSwapSet(Hw{}, swap);
}

export fn ra8_ceu_bundle_size_set(size_bytes: u32) u16 {
    Hw.write32(Hw{}, ceu.off_cbdsr, size_bytes & ~@as(u32, ceu.align_mask));
    return ceu.ok;
}

export fn ra8_ceu_low_pass_set(enable: bool) u16 {
    Hw.write32(Hw{}, ceu.off_clfcr, if (enable) ceu.clfcr_lpf else 0);
    return ceu.ok;
}

export fn ra8_ceu_capture_mode_set(mode: u8) u16 {
    var v = Hw.read32(Hw{}, ceu.off_capcr) & ~ceu.capcr_ctncp;
    if (mode == 1) v |= ceu.capcr_ctncp;
    Hw.write32(Hw{}, ceu.off_capcr, v);
    return ceu.ok;
}

export fn ra8_ceu_frame_drop_set(count: u8) u16 {
    var v = Hw.read32(Hw{}, ceu.off_capcr) & ~ceu.capcr_fdrp_mask;
    v |= @as(u32, count) << ceu.capcr_fdrp_shift;
    Hw.write32(Hw{}, ceu.off_capcr, v);
    return ceu.ok;
}

export fn ra8_ceu_dma_pump(channel: u8, src: ?[*]const u8, dst: ?[*]u8, bytes: u32) u16 {
    return ceu.dmaPump(Hw{}, channel, src, dst, bytes);
}

export fn ra8_ceu_set_dma_buffer(buf: ?[*]u8, len: u32) u16 {
    return ceu.setDmaBuffer(Hw{}, &s_state, buf, len);
}

export fn ra8_ceu_capture_start(num_frames: u32) u16 {
    return ceu.captureStart(Hw{}, &s_state, num_frames);
}
