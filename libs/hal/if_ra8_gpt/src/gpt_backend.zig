//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Injectable GPT backend DI seam for `if_ra8_gpt`.
//!
//! Production firmware routes calls to `ra8_hal.abi.ra8_gpt_*` (or an
//! `MmioBus`-backed GPT32 register controller). Host unit tests inject a
//! fake `GptBackend` or `MmioGptBackend`, eliminating `.linkage = .weak` test
//! stubs and `ra8_fake_mmap.o` dependencies.

const std = @import("std");
const Err = @import("err").Err;
const hal = @import("ra8_hal");
pub const MmioBus = hal.mmio.MmioBus;

pub const GptBackend = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        init: *const fn (ptr: *anyopaque, channel: u8, cfg: *const hal.gpt.Cfg) u16,
        deinit: *const fn (ptr: *anyopaque, channel: u8) u16,
        start: *const fn (ptr: *anyopaque, channel: u8) u16,
        stop: *const fn (ptr: *anyopaque, channel: u8) u16,
        read: *const fn (ptr: *anyopaque, channel: u8, out_counts: ?*u32) u16,
        period_set: *const fn (ptr: *anyopaque, channel: u8, period: u32) u16,
        duty_cycle_set: *const fn (ptr: *anyopaque, channel: u8, pin: u8, compare: u32) u16,
        set_duty: *const fn (ptr: *anyopaque, channel: u8, ccr: u8, compare: u32) u16,
        pwm_pin_configure: *const fn (ptr: *anyopaque, channel: u8, pin: u8, cfg: *const hal.gpt.PinCfg) u16,
        capture_configure: *const fn (ptr: *anyopaque, channel: u8, ccr: u8, source_mask: u32) u16,
        capture_read: *const fn (ptr: *anyopaque, channel: u8, ccr: u8, out_counts: ?*u32) u16,
        get_status: *const fn (ptr: *anyopaque, channel: u8, out_status: *u32) u16,
        clear_status: *const fn (ptr: *anyopaque, channel: u8, mask: u32) u16,
    };

    pub fn init(self: GptBackend, channel: u8, cfg: *const hal.gpt.Cfg) u16 {
        return self.vtable.init(self.ptr, channel, cfg);
    }
    pub fn deinit(self: GptBackend, channel: u8) u16 {
        return self.vtable.deinit(self.ptr, channel);
    }
    pub fn start(self: GptBackend, channel: u8) u16 {
        return self.vtable.start(self.ptr, channel);
    }
    pub fn stop(self: GptBackend, channel: u8) u16 {
        return self.vtable.stop(self.ptr, channel);
    }
    pub fn read(self: GptBackend, channel: u8, out_counts: ?*u32) u16 {
        return self.vtable.read(self.ptr, channel, out_counts);
    }
    pub fn periodSet(self: GptBackend, channel: u8, period: u32) u16 {
        return self.vtable.period_set(self.ptr, channel, period);
    }
    pub fn dutyCycleSet(self: GptBackend, channel: u8, pin: u8, compare: u32) u16 {
        return self.vtable.duty_cycle_set(self.ptr, channel, pin, compare);
    }
    pub fn setDuty(self: GptBackend, channel: u8, ccr: u8, compare: u32) u16 {
        return self.vtable.set_duty(self.ptr, channel, ccr, compare);
    }
    pub fn pwmPinConfigure(self: GptBackend, channel: u8, pin: u8, cfg: *const hal.gpt.PinCfg) u16 {
        return self.vtable.pwm_pin_configure(self.ptr, channel, pin, cfg);
    }
    pub fn captureConfigure(self: GptBackend, channel: u8, ccr: u8, source_mask: u32) u16 {
        return self.vtable.capture_configure(self.ptr, channel, ccr, source_mask);
    }
    pub fn captureRead(self: GptBackend, channel: u8, ccr: u8, out_counts: ?*u32) u16 {
        return self.vtable.capture_read(self.ptr, channel, ccr, out_counts);
    }
    pub fn getStatus(self: GptBackend, channel: u8, out_status: *u32) u16 {
        return self.vtable.get_status(self.ptr, channel, out_status);
    }
    pub fn clearStatus(self: GptBackend, channel: u8, mask: u32) u16 {
        return self.vtable.clear_status(self.ptr, channel, mask);
    }

    const hal_vtable: VTable = .{
        .init = struct {
            fn f(_: *anyopaque, ch: u8, cfg: *const hal.gpt.Cfg) u16 {
                return hal.abi.ra8_gpt_init(ch, cfg);
            }
        }.f,
        .deinit = struct {
            fn f(_: *anyopaque, ch: u8) u16 {
                return hal.abi.ra8_gpt_deinit(ch);
            }
        }.f,
        .start = struct {
            fn f(_: *anyopaque, ch: u8) u16 {
                return hal.abi.ra8_gpt_start(ch);
            }
        }.f,
        .stop = struct {
            fn f(_: *anyopaque, ch: u8) u16 {
                return hal.abi.ra8_gpt_stop(ch);
            }
        }.f,
        .read = struct {
            fn f(_: *anyopaque, ch: u8, out_counts: ?*u32) u16 {
                return hal.abi.ra8_gpt_read(ch, out_counts);
            }
        }.f,
        .period_set = struct {
            fn f(_: *anyopaque, ch: u8, period: u32) u16 {
                return hal.abi.ra8_gpt_period_set(ch, period);
            }
        }.f,
        .duty_cycle_set = struct {
            fn f(_: *anyopaque, ch: u8, pin: u8, compare: u32) u16 {
                return hal.abi.ra8_gpt_duty_cycle_set(ch, pin, compare);
            }
        }.f,
        .set_duty = struct {
            fn f(_: *anyopaque, ch: u8, ccr: u8, compare: u32) u16 {
                return hal.abi.ra8_gpt_set_duty(ch, ccr, compare);
            }
        }.f,
        .pwm_pin_configure = struct {
            fn f(_: *anyopaque, ch: u8, pin: u8, cfg: *const hal.gpt.PinCfg) u16 {
                return hal.abi.ra8_gpt_pwm_pin_configure(ch, pin, cfg);
            }
        }.f,
        .capture_configure = struct {
            fn f(_: *anyopaque, ch: u8, ccr: u8, source_mask: u32) u16 {
                return hal.abi.ra8_gpt_capture_configure(ch, ccr, source_mask);
            }
        }.f,
        .capture_read = struct {
            fn f(_: *anyopaque, ch: u8, ccr: u8, out_counts: ?*u32) u16 {
                return hal.abi.ra8_gpt_capture_read(ch, ccr, out_counts);
            }
        }.f,
        .get_status = struct {
            fn f(_: *anyopaque, ch: u8, out_status: *u32) u16 {
                return hal.abi.ra8_gpt_get_status(ch, out_status);
            }
        }.f,
        .clear_status = struct {
            fn f(_: *anyopaque, ch: u8, mask: u32) u16 {
                return hal.abi.ra8_gpt_clear_status(ch, mask);
            }
        }.f,
    };

    const hal_token: u8 = 0;

    /// Default hardware backend forwarding to `ra8_hal` GPT exports.
    pub fn hardware() GptBackend {
        return .{
            .ptr = @ptrCast(@constCast(&hal_token)),
            .vtable = &hal_vtable,
        };
    }
};

/// Injectable `MmioBus`-backed GPT32 register model for standalone host tests.
pub const MmioGptBackend = struct {
    bus: MmioBus,
    base: usize = 0x4032_2000,
    stride: usize = 0x100,

    const off_gtcr: usize = 0x2C;
    const off_gtst: usize = 0x34;
    const off_gtcnt: usize = 0x48;
    const off_gtccra: usize = 0x4C;
    const off_gtccrb: usize = 0x50;
    const off_gtccrc: usize = 0x54;
    const off_gtpr: usize = 0x64;
    const off_gticasr: usize = 0x20;
    const off_gticbsr: usize = 0x28;

    fn addr(self: *const MmioGptBackend, ch: u8, off: usize) usize {
        return self.base + @as(usize, ch) * self.stride + off;
    }

    pub fn backend(self: *MmioGptBackend) GptBackend {
        return .{ .ptr = @ptrCast(self), .vtable = &vtable };
    }

    const vtable: GptBackend.VTable = .{
        .init = struct {
            fn f(p: *anyopaque, ch: u8, cfg: *const hal.gpt.Cfg) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.write32(s.addr(ch, off_gtpr), cfg.period);
                const md: u32 = @as(u32, cfg.mode) << 16;
                s.bus.write32(s.addr(ch, off_gtcr), md | (if (cfg.auto_start) @as(u32, 1) else 0));
                return Err.ok;
            }
        }.f,
        .deinit = struct {
            fn f(p: *anyopaque, ch: u8) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.write32(s.addr(ch, off_gtcr), 0);
                return Err.ok;
            }
        }.f,
        .start = struct {
            fn f(p: *anyopaque, ch: u8) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.rmw32(s.addr(ch, off_gtcr), 0, 1);
                return Err.ok;
            }
        }.f,
        .stop = struct {
            fn f(p: *anyopaque, ch: u8) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.rmw32(s.addr(ch, off_gtcr), 1, 0);
                return Err.ok;
            }
        }.f,
        .read = struct {
            fn f(p: *anyopaque, ch: u8, out_counts: ?*u32) u16 {
                const out = out_counts orelse return Err.invalid_arg;
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                out.* = s.bus.read32(s.addr(ch, off_gtcnt));
                return Err.ok;
            }
        }.f,
        .period_set = struct {
            fn f(p: *anyopaque, ch: u8, period: u32) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.write32(s.addr(ch, off_gtpr), period);
                return Err.ok;
            }
        }.f,
        .duty_cycle_set = struct {
            fn f(p: *anyopaque, ch: u8, _: u8, compare: u32) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.write32(s.addr(ch, off_gtccrc), compare);
                return Err.ok;
            }
        }.f,
        .set_duty = struct {
            fn f(p: *anyopaque, ch: u8, _: u8, compare: u32) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.write32(s.addr(ch, off_gtccra), compare);
                return Err.ok;
            }
        }.f,
        .pwm_pin_configure = struct {
            fn f(_: *anyopaque, _: u8, _: u8, _: *const hal.gpt.PinCfg) u16 {
                return Err.ok;
            }
        }.f,
        .capture_configure = struct {
            fn f(p: *anyopaque, ch: u8, ccr: u8, source_mask: u32) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                const off: usize = if (ccr == 1) off_gticbsr else off_gticasr;
                s.bus.write32(s.addr(ch, off), source_mask);
                return Err.ok;
            }
        }.f,
        .capture_read = struct {
            fn f(p: *anyopaque, ch: u8, ccr: u8, out_counts: ?*u32) u16 {
                const out = out_counts orelse return Err.invalid_arg;
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                const off: usize = if (ccr == 1) off_gtccrb else off_gtccra;
                out.* = s.bus.read32(s.addr(ch, off));
                return Err.ok;
            }
        }.f,
        .get_status = struct {
            fn f(p: *anyopaque, ch: u8, out_status: *u32) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                out_status.* = s.bus.read32(s.addr(ch, off_gtst));
                return Err.ok;
            }
        }.f,
        .clear_status = struct {
            fn f(p: *anyopaque, ch: u8, mask: u32) u16 {
                const s: *MmioGptBackend = @ptrCast(@alignCast(p));
                s.bus.rmw32(s.addr(ch, off_gtst), mask, 0);
                return Err.ok;
            }
        }.f,
    };
};
