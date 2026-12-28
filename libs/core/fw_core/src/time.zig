//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI exports for `ra8_time`.
//!
//! The millisecond timebase sits on the SysTick and DWT primitive ported in
//! This file owns the tick counter, the delay policy and the SysTick
//! IRQ body, and every raw register access stays behind
//! `ra8_systick_configure` / `ra8_dwt_cyccnt_*`.
//!
//! EVERY ENTRY POINT HERE IS WEAK, and only one of them was weak in the C.
//!
//! `SysTick_Handler` was: sixteen example apps publish a strong handler of
//! their own and must keep winning over this default, and the board's vector
//! table carries a weak alias to `Default_Handler` for an image that links
//! neither.
//!
//! The other three are weak because a composed archive has no way to decline
//! a TU. Historically the build excluded this file from an image by not
//! compiling it, as `tz_nsc_cgc_usb`'s NS half needs: its `ra8_time_init`
//! would reprogram the SysTick `fw_rtos` owns, and its delay would wait on
//! a tick the `fw_rtos` handler never advances, so non-secure `fw_rtos` apps
//! define an `fw_rtos`-backed `ra8_delay_ms` and `ra8_time_ms` instead. Since the archive fix a freestanding image
//! links ONE fw_core archive, so that image now receives this TU whether it
//! wants it or not, and a strong export here would make its own definitions
//! duplicate symbols. Weak linkage is the same override by another spelling:
//! an image that defines one wins, an image that does not gets this default.
//!
//! The log lines go through `ra8_log_emit_*`, and the DEMCR unlock behind
//! `ra8_dwt_cyccnt_enable` reaches ra8_scb, Zig as of the fault block.

const builtin = @import("builtin");

const reload_math = @import("time_reload");
const tick = @import("time_tick");
const delay = @import("time_delay");
const hooks = @import("time_hooks");
const cpu = @import("time_cpu");

/// `ra8_err_t` values this module returns.
const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
};

/// `ra8_systick_clock_source_t` values.
const clock_source = struct {
    pub const cpu: u8 = 1;
};

const tag: [*:0]const u8 = "TIME";

// COMPAT(@fw-final-integrator): legacy weak log and arch externs kept until
// callers migrate onto `fw_core.Clock` and `fw_core.Logger` DI seams.
extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;
extern fn ra8_systick_configure(reload: u32, src: u8, tick_irq: bool) i32;
extern fn ra8_dwt_cyccnt_enable() void;
extern fn ra8_dwt_cyccnt_read() u32;

fn readDwtCycles() u32 {
    return ra8_dwt_cyccnt_read();
}

/// Arm the timebase: SysTick at 1 kHz off the CPU clock, and the cycle counter
/// the masked-interrupt delay falls back on.
fn arm(reload: u32) ?u16 {
    if (!cpu.on_target) return null;

    const code = ra8_systick_configure(reload, clock_source.cpu, true);
    if (code != err.ok) {
        ra8_log_emit_error(tag, "systick configure failed");
        return if (code > 0 and code <= 0xFFFF) @intCast(code) else err.invalid_arg;
    }
    ra8_dwt_cyccnt_enable();
    return null;
}

fn timeInit(cpu_hz: u32) callconv(.c) u16 {
    const reload = reload_math.reloadFor(cpu_hz) catch |e| switch (e) {
        error.ZeroClock => {
            ra8_log_emit_error(tag, "cpu_hz must be non-zero");
            return err.invalid_arg;
        },
        error.ClockTooLow => {
            ra8_log_emit_error(tag, "cpu_hz too low for 1kHz tick");
            return err.invalid_arg;
        },
    };

    if (arm(reload)) |code| return code;

    tick.setCyclesPerMs(reload_math.cyclesPerMs(cpu_hz));
    tick.reset();
    ra8_log_emit_info_val(tag, "systick reload", reload);
    return err.ok;
}

fn timeMs() callconv(.c) u32 {
    return tick.now();
}

fn delayMs(ms: u32) callconv(.c) void {
    delay.wait(&readDwtCycles, ms);
}

fn timeOnTick() callconv(.c) void {
    tick.advance();
}

/// The default SysTick IRQ body: advance the counter, then hand the tick to
/// whichever subsystems the image linked.
fn systickHandler() callconv(.c) void {
    tick.advance();
    if (cpu.on_target) hooks.dispatchLinked();
}

/// Every entry point, paired with the name the header publishes.
const weak_surface = .{
    .{ "ra8_time_init", &timeInit },
    .{ "ra8_time_ms", &timeMs },
    .{ "ra8_delay_ms", &delayMs },
    // COMPAT(@fw-final-integrator): short-form legacy timer aliases sharing
    // the default bodies until all callers use `fw_core.Clock`. (`SysTick_Handler`
    // below is a permanent ARM Cortex-M vector-table entry point.)
    .{ "ra8_now_ms", &timeMs },
    .{ "ra8_sleep_ms", &delayMs },
    .{ "ra8_time_on_tick", &timeOnTick },
    .{ "SysTick_Handler", &systickHandler },
};

comptime {
    for (weak_surface) |entry| {
        const name = entry[0];
        if (builtin.object_format == .macho) {
            const target_name = "__ra8_weak_default_" ++ name;
            @export(entry[1], .{ .name = target_name });
            const jmp = switch (builtin.target.cpu.arch) {
                .aarch64 => "b",
                .x86_64 => "jmp",
                else => @compileError("unsupported Mach-O arch for weak export"),
            };
            asm (".text\n" ++
                    ".p2align 2\n" ++
                    ".globl _" ++ name ++ "\n" ++
                    ".weak_definition _" ++ name ++ "\n" ++
                    "_" ++ name ++ ":\n" ++
                    "  " ++ jmp ++ " _" ++ target_name ++ "\n");
        } else {
            @export(entry[1], .{ .name = name, .linkage = .weak });
        }
    }
}
