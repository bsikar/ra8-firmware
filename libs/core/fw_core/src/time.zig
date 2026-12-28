//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig time unit (zero `export fn`, zero `extern fn`, zero `@export`).

const reload_math = @import("time_reload");
const tick = @import("time_tick");
const cpu = @import("time_cpu");
const delay = @import("time_delay");
const hooks = @import("time_hooks");

pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
};

pub var dwt_read_hook: ?*const fn () u32 = null;

fn readDwtCycles() u32 {
    if (dwt_read_hook) |cb| return cb();
    return 0;
}

pub fn init(cpu_hz: u32) u16 {
    _ = reload_math.reloadFor(cpu_hz) catch return err.invalid_arg;
    tick.setCyclesPerMs(reload_math.cyclesPerMs(cpu_hz));
    tick.reset();
    return err.ok;
}

pub fn ms() u32 {
    return tick.now();
}

pub fn delayMs(duration_ms: u32) void {
    delay.wait(&readDwtCycles, duration_ms);
}

pub fn onTick() void {
    tick.advance();
}

pub fn systickHandler() void {
    tick.advance();
    if (cpu.on_target) hooks.dispatchLinked();
}
