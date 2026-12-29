//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig core runtime backing `fw_core` (log, time, fatal/error_sink,
//! pin_validator, boot_region, infrastructure, sbrk) with zero `export fn`
//! and zero `extern fn` emissions.

const builtin = @import("builtin");
const std = @import("std");

const itm = @import("internal/log/itm.zig");
const log_fmt = @import("internal/log/format.zig");
const time_reload = @import("internal/time/reload.zig");
const time_tick = @import("internal/time/tick.zig");
const time_cpu = @import("internal/time/cpu.zig");
const err_fatal = @import("internal/error/fatal.zig");
const err_sink_policy = @import("internal/error/sink.zig");
const pin_registry = @import("internal/pin_validator/registry.zig");
const boot_internal = @import("internal/boot/region.zig");
const canary_internal = @import("internal/infrastructure/canary.zig");
const heap_sbrk = @import("internal/heap/sbrk.zig");

const err_code = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const gpio_conflict: u16 = 0x205;
    pub const gpio_invalid_port: u16 = 0x206;
    pub const gpio_invalid_pin: u16 = 0x207;
    pub const validation_failed: u32 = 0x501;
    pub const null_ptr: u16 = 0x504;
    pub const canary_corrupt: u16 = 0x506;
};

pub const log = struct {
    pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) void;

    var byte_sink: ?ByteSink = null;
    var byte_sink_ctx: ?*anyopaque = null;

    pub const level = struct {
        pub const err: []const u8 = "ERROR";
        pub const warn: []const u8 = "WARN";
        pub const info: []const u8 = "INFO";
        pub const debug: []const u8 = "DEBUG";
    };

    pub fn setByteSink(sink: ?ByteSink, ctx: ?*anyopaque) void {
        byte_sink = sink;
        byte_sink_ctx = ctx;
    }

    pub fn init() void {}

    fn ready() bool {
        if (byte_sink != null) return true;
        return itm.ready();
    }

    fn put(byte: u8) void {
        if (byte_sink) |sink| {
            sink(byte_sink_ctx, byte);
            return;
        }
        itm.put(byte);
    }

    fn writeSlice(text: []const u8) void {
        for (text) |b| put(b);
    }

    fn writeHeader(lvl: []const u8, tag: []const u8, message: []const u8) void {
        put('[');
        writeSlice(tag);
        writeSlice("] ");
        writeSlice(lvl);
        writeSlice(": ");
        writeSlice(message);
    }

    pub fn emitPlainSlice(lvl: []const u8, tag: []const u8, message: []const u8) void {
        if (!ready()) return;
        writeHeader(lvl, tag, message);
        writeSlice("\r\n");
    }

    pub fn emitUnsignedSlice(lvl: []const u8, tag: []const u8, message: []const u8, value: u32) void {
        if (!ready()) return;
        writeHeader(lvl, tag, message);
        put('=');
        var digits: [log_fmt.limits.u32_digits]u8 = undefined;
        writeSlice(log_fmt.unsigned(&digits, value));
        writeSlice("\r\n");
    }

    pub fn emitSignedSlice(lvl: []const u8, tag: []const u8, message: []const u8, value: i32) void {
        if (!ready()) return;
        writeHeader(lvl, tag, message);
        put('=');
        var digits: [log_fmt.limits.i32_chars]u8 = undefined;
        writeSlice(log_fmt.signed(&digits, value));
        writeSlice("\r\n");
    }

    pub fn logError(tag: []const u8, message: []const u8) void {
        emitPlainSlice(level.err, tag, message);
    }

    pub fn logWarn(tag: []const u8, message: []const u8) void {
        emitPlainSlice(level.warn, tag, message);
    }

    pub fn logInfo(tag: []const u8, message: []const u8) void {
        emitPlainSlice(level.info, tag, message);
    }

    pub fn logDebug(tag: []const u8, message: []const u8) void {
        emitPlainSlice(level.debug, tag, message);
    }

    pub fn logErrorVal(tag: []const u8, message: []const u8, value: u32) void {
        emitUnsignedSlice(level.err, tag, message, value);
    }

    pub fn logWarnVal(tag: []const u8, message: []const u8, value: u32) void {
        emitUnsignedSlice(level.warn, tag, message, value);
    }

    pub fn logInfoVal(tag: []const u8, message: []const u8, value: u32) void {
        emitUnsignedSlice(level.info, tag, message, value);
    }

    pub fn logDebugVal(tag: []const u8, message: []const u8, value: i32) void {
        emitSignedSlice(level.debug, tag, message, value);
    }

    pub fn emitError(tag: [*:0]const u8, message: [*:0]const u8) void {
        logError(std.mem.span(tag), std.mem.span(message));
    }

    pub fn emitWarn(tag: [*:0]const u8, message: [*:0]const u8) void {
        logWarn(std.mem.span(tag), std.mem.span(message));
    }

    pub fn emitInfo(tag: [*:0]const u8, message: [*:0]const u8) void {
        logInfo(std.mem.span(tag), std.mem.span(message));
    }

    pub fn emitDebug(tag: [*:0]const u8, message: [*:0]const u8) void {
        logDebug(std.mem.span(tag), std.mem.span(message));
    }

    pub fn emitErrorVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        logErrorVal(std.mem.span(tag), std.mem.span(message), value);
    }

    pub fn emitWarnVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        logWarnVal(std.mem.span(tag), std.mem.span(message), value);
    }

    pub fn emitInfoVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        logInfoVal(std.mem.span(tag), std.mem.span(message), value);
    }

    pub fn emitDebugVal(tag: [*:0]const u8, message: [*:0]const u8, value: i32) void {
        logDebugVal(std.mem.span(tag), std.mem.span(message), value);
    }
};

pub const time = struct {
    pub const TickHookFn = *const fn () void;

    pub const HwHooks = struct {
        systickConfigure: *const fn (reload: u32, src: u8, tick_irq: bool) i32 = defaultSystickConfigure,
        dwtEnable: *const fn () void = defaultDwtEnable,
        dwtRead: *const fn () u32 = defaultDwtRead,
    };

    const on_arm_target = builtin.target.os.tag == .freestanding and builtin.cpu.arch == .thumb;

    const syst_csr: usize = 0xE000_E010;
    const syst_rvr: usize = 0xE000_E014;
    const syst_cvr: usize = 0xE000_E018;
    const demcr: usize = 0xE000_EDFC;
    const dwt_ctrl: usize = 0xE000_1000;
    const dwt_cyccnt: usize = 0xE000_1004;

    const csr_enable: u32 = 1 << 0;
    const csr_tickint: u32 = 1 << 1;
    const csr_clksource: u32 = 1 << 2;
    const demcr_trcena: u32 = 1 << 24;
    const dwt_cyccntena: u32 = 1 << 0;

    const systick_ok: i32 = 0;
    const systick_invalid_reload: i32 = -1;
    const clock_source_cpu: u8 = 1;
    const max_reload: u32 = 0x00FF_FFFF;

    const tag: []const u8 = "time";

    var hw_hooks: HwHooks = .{};
    var rtos_tick_hook: ?TickHookFn = null;
    var usb_hook: ?TickHookFn = null;

    pub fn setHwHooks(next: HwHooks) void {
        hw_hooks = next;
    }

    pub fn resetHwHooks() void {
        hw_hooks = .{};
    }

    pub fn setRtosTickHook(hook: ?TickHookFn) void {
        rtos_tick_hook = hook;
    }

    pub fn setUsbHook(hook: ?TickHookFn) void {
        usb_hook = hook;
    }

    fn mmio(comptime addr: usize) *volatile u32 {
        return @ptrFromInt(addr);
    }

    fn defaultSystickConfigure(reload: u32, src: u8, tick_irq: bool) i32 {
        if (reload == 0 or reload > max_reload) return systick_invalid_reload;
        if (!on_arm_target) return systick_ok;
        mmio(syst_csr).* = 0;
        mmio(syst_rvr).* = reload;
        mmio(syst_cvr).* = 0;
        var csr: u32 = csr_enable;
        if (tick_irq) csr |= csr_tickint;
        if (src == clock_source_cpu) csr |= csr_clksource;
        mmio(syst_csr).* = csr;
        return systick_ok;
    }

    fn defaultDwtEnable() void {
        if (!on_arm_target) return;
        mmio(demcr).* |= demcr_trcena;
        mmio(dwt_ctrl).* |= dwt_cyccntena;
    }

    fn defaultDwtRead() u32 {
        if (!on_arm_target) return 0;
        return mmio(dwt_cyccnt).*;
    }

    fn arm(reload: u32) ?u16 {
        if (!time_cpu.on_target) return null;
        const code = hw_hooks.systickConfigure(reload, clock_source_cpu, true);
        if (code != systick_ok) {
            log.logError(tag, "systick configure failed");
            return if (code > 0 and code <= 0xFFFF) @intCast(code) else err_code.invalid_arg;
        }
        hw_hooks.dwtEnable();
        return null;
    }

    pub fn init(cpu_hz: u32) u16 {
        const reload = time_reload.reloadFor(cpu_hz) catch |e| switch (e) {
            error.ZeroClock => {
                log.logError(tag, "cpu_hz must be non-zero");
                return err_code.invalid_arg;
            },
            error.ClockTooLow => {
                log.logError(tag, "cpu_hz too low for 1kHz tick");
                return err_code.invalid_arg;
            },
        };
        if (arm(reload)) |code| return code;
        time_tick.setCyclesPerMs(time_reload.cyclesPerMs(cpu_hz));
        time_tick.reset();
        log.logInfoVal(tag, "systick reload", reload);
        return err_code.ok;
    }

    pub fn ms() u32 {
        return time_tick.now();
    }

    pub fn delayMs(duration_ms: u32) void {
        if (duration_ms == 0) return;
        if (!time_cpu.on_target) return;
        if (time_cpu.interruptsMasked()) {
            const cpm = time_tick.cyclesPerMs();
            if (cpm == 0) return;
            var rem = duration_ms;
            while (rem > 0) : (rem -= 1) {
                const start = hw_hooks.dwtRead();
                while ((hw_hooks.dwtRead() -% start) < cpm) {
                    time_cpu.spin();
                }
            }
            return;
        }
        const start = time_tick.now();
        while ((time_tick.now() -% start) < duration_ms) {
            time_cpu.waitForInterrupt();
        }
    }

    pub fn onTick() void {
        time_tick.advance();
    }

    pub fn systickHandler() void {
        time_tick.advance();
        if (rtos_tick_hook) |cb| cb();
        if (usb_hook) |cb| cb();
    }
};

pub const fatal = struct {
    pub const HookFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8, code: u32) noreturn;

    const err_label: []const u8 = "err=";
    var fatal_hook: ?HookFn = null;

    pub fn setHook(hook: ?HookFn) void {
        fatal_hook = hook;
    }

    fn copyToZBuf(buf: []u8, text: []const u8) [*:0]const u8 {
        const cap = buf.len - 1;
        const n = @min(text.len, cap);
        @memcpy(buf[0..n], text[0..n]);
        buf[n] = 0;
        return @ptrCast(buf.ptr);
    }

    fn haltWithLog(tag: []const u8, message: []const u8, code: u32) noreturn {
        err_fatal.maskInterrupts();
        log.logError(tag, message);
        log.logErrorVal(tag, err_label, code);
        err_fatal.breakpoint();
        err_fatal.park();
    }

    pub fn fatalErrorSlice(tag: []const u8, message: []const u8, code: u32) noreturn {
        if (fatal_hook) |cb| {
            var tag_buf: [64]u8 = undefined;
            var msg_buf: [192]u8 = undefined;
            cb(copyToZBuf(&tag_buf, tag), copyToZBuf(&msg_buf, message), code);
        }
        haltWithLog(tag, message, code);
    }

    pub fn fatalError(tag: [*:0]const u8, message: [*:0]const u8, code: u32) noreturn {
        if (fatal_hook) |cb| cb(tag, message, code);
        haltWithLog(std.mem.span(tag), std.mem.span(message), code);
    }
};

pub const error_sink = struct {
    pub const Interface = extern struct {
        report: ?*const fn (ctx: ?*anyopaque, tag: ?[*:0]const u8, msg: ?[*:0]const u8, err: u16) void,
        ctx: ?*anyopaque,
    };

    fn reportCallback(ctx: ?*anyopaque, tag: ?[*:0]const u8, msg: ?[*:0]const u8, code: u16) void {
        _ = ctx;
        log.logErrorVal(
            std.mem.span(err_sink_policy.tagOr(tag)),
            std.mem.span(err_sink_policy.messageOr(msg)),
            code,
        );
    }

    pub const log_sink: Interface = .{
        .report = &reportCallback,
        .ctx = null,
    };
};

pub const time_interface = struct {
    pub const TimeInterface = extern struct {
        now_ms: ?*const fn (ctx: ?*anyopaque) u32,
        delay_ms: ?*const fn (ctx: ?*anyopaque, ms: u32) void,
        ctx: ?*anyopaque,
    };

    fn nowMs(ctx: ?*anyopaque) u32 {
        _ = ctx;
        return time.ms();
    }

    fn delayMs(ctx: ?*anyopaque, duration_ms: u32) void {
        _ = ctx;
        time.delayMs(duration_ms);
    }

    pub const systick: TimeInterface = .{
        .now_ms = &nowMs,
        .delay_ms = &delayMs,
        .ctx = null,
    };
};

pub const pin_validator = struct {
    const tag: []const u8 = "PINVAL";
    var state: pin_registry.Registry = .{};

    fn errorFor(e: pin_registry.IndexError) u16 {
        return switch (e) {
            error.InvalidPort => err_code.gpio_invalid_port,
            error.InvalidPin => err_code.gpio_invalid_pin,
        };
    }

    pub fn claim(pin: u16, owner: ?*const anyopaque) u16 {
        const held = owner orelse {
            log.logError(tag, "owner must not be nullptr");
            return err_code.null_ptr;
        };
        const slot = pin_registry.slotOf(pin) catch |e| return errorFor(e);
        state.claim(slot, held) catch {
            log.logError(tag, "pin already claimed");
            return err_code.gpio_conflict;
        };
        return err_code.ok;
    }

    pub fn release(pin: u16) u16 {
        const slot = pin_registry.slotOf(pin) catch |e| return errorFor(e);
        state.release(slot);
        return err_code.ok;
    }

    pub fn isClaimed(pin: u16) bool {
        const slot = pin_registry.slotOf(pin) catch return false;
        return state.isClaimed(slot);
    }

    pub fn reset() void {
        state.reset();
    }
};

pub const boot_region = struct {
    const tag: []const u8 = "boot_region";

    pub fn zeroRegion(start: ?*anyopaque, end: ?*const anyopaque) u16 {
        const first = start orelse {
            log.logError(tag, "start must not be nullptr");
            return err_code.null_ptr;
        };
        const last = end orelse {
            log.logError(tag, "end must not be nullptr");
            return err_code.null_ptr;
        };
        const bytes = boot_internal.spanLength(@intFromPtr(first), @intFromPtr(last)) orelse {
            log.logError(tag, "zero_region: end precedes start");
            return err_code.invalid_arg;
        };
        const base: [*]u8 = @ptrCast(first);
        boot_internal.zero(base[0..bytes]);
        return err_code.ok;
    }

    pub fn zeroSdramBss() u16 {
        const section = boot_internal.sdramSection();
        boot_internal.zero(section);
        return err_code.ok;
    }

    pub fn testSdramWindow(out_bytes: ?*usize) [*]u8 {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("boot_region.testSdramWindow is off-target only");
        }
        const out = out_bytes orelse
            fatal.fatalError("ASSERT", "out_bytes must not be nullptr", err_code.validation_failed);
        const window = boot_internal.sdramSection();
        out.* = window.len;
        return window.ptr;
    }
};

pub const infrastructure = struct {
    const tag: []const u8 = "INFRA";

    pub fn init() void {
        log.init();
        pin_validator.reset();
        canary_internal.seed();
        log.logInfo(tag, "infrastructure initialized");
    }

    pub fn stackCanaryCheck() u16 {
        return if (canary_internal.intact()) err_code.ok else err_code.canary_corrupt;
    }
};

pub const sbrk = struct {
    pub fn trap(incr: isize) ?*anyopaque {
        _ = incr;
        fatal.fatalError(heap_sbrk.policy.tag.ptr, heap_sbrk.policy.message.ptr, heap_sbrk.policy.err);
    }
};
