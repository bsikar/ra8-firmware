//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility export table for `fw_core` symbols still
//! linked by external C-ABI callers (`tests/support/zig/*`, `examples/*`).
//! Scheduled for deletion in W5C once all callers use `@import("fw_core")`.

const builtin = @import("builtin");

const runtime = @import("core_runtime.zig");
const err_names = @import("internal/log/err_names.zig");
const decomp_unit = @import("decomp_unit");
const crashlog_unit = @import("crashlog_unit");
const secure_unit = @import("secure_unit");

const on_target = builtin.target.os.tag == .freestanding;

export fn ra8_log_set_byte_sink(sink: ?runtime.log.ByteSink, ctx: ?*anyopaque) callconv(.c) void {
    runtime.log.setByteSink(sink, ctx);
}

export fn ra8_log_init() callconv(.c) void {
    runtime.log.init();
}

export fn ra8_err_to_str(err_code: c_int) callconv(.c) [*:0]const u8 {
    return err_names.lookup(err_code).ptr;
}

fn emitError(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void {
    runtime.log.emitError(tag, message);
}
fn emitWarn(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void {
    runtime.log.emitWarn(tag, message);
}
fn emitInfo(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void {
    runtime.log.emitInfo(tag, message);
}
fn emitDebug(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void {
    runtime.log.emitDebug(tag, message);
}
fn emitErrorVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void {
    runtime.log.emitErrorVal(tag, message, value);
}
fn emitWarnVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void {
    runtime.log.emitWarnVal(tag, message, value);
}
fn emitInfoVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void {
    runtime.log.emitInfoVal(tag, message, value);
}
fn emitDebugVal(tag: [*:0]const u8, message: [*:0]const u8, value: i32) callconv(.c) void {
    runtime.log.emitDebugVal(tag, message, value);
}

fn timeInit(cpu_hz: u32) callconv(.c) u16 {
    return runtime.time.init(cpu_hz);
}
fn timeMs() callconv(.c) u32 {
    return runtime.time.ms();
}
fn delayMs(ms: u32) callconv(.c) void {
    runtime.time.delayMs(ms);
}
fn timeOnTick() callconv(.c) void {
    runtime.time.onTick();
}
fn systickHandler() callconv(.c) void {
    runtime.time.systickHandler();
}
fn fatalError(tag: [*:0]const u8, message: [*:0]const u8, code: u32) callconv(.c) noreturn {
    runtime.fatal.fatalError(tag, message, code);
}

pub export const g_ra8_error_sink_log: runtime.error_sink.Interface = runtime.error_sink.log_sink;
pub export const g_ra8_time_interface_systick: runtime.time_interface.TimeInterface = runtime.time_interface.systick;

const weak_surface = .{
    .{ "ra8_log_emit_error", &emitError },
    .{ "ra8_log_emit_warn", &emitWarn },
    .{ "ra8_log_emit_info", &emitInfo },
    .{ "ra8_log_emit_debug", &emitDebug },
    .{ "ra8_log_emit_error_val", &emitErrorVal },
    .{ "ra8_log_emit_warn_val", &emitWarnVal },
    .{ "ra8_log_emit_info_val", &emitInfoVal },
    .{ "ra8_log_emit_debug_val", &emitDebugVal },
    .{ "ra8_time_init", &timeInit },
    .{ "ra8_time_ms", &timeMs },
    .{ "ra8_delay_ms", &delayMs },
    .{ "ra8_now_ms", &timeMs },
    .{ "ra8_sleep_ms", &delayMs },
    .{ "ra8_time_on_tick", &timeOnTick },
    .{ "SysTick_Handler", &systickHandler },
    .{ "ra8_fatal_error", &fatalError },
};

export fn ra8_pin_validator_claim(pin: u16, owner: ?*const anyopaque) callconv(.c) u16 {
    return runtime.pin_validator.claim(pin, owner);
}
export fn ra8_pin_validator_release(pin: u16) callconv(.c) u16 {
    return runtime.pin_validator.release(pin);
}
export fn ra8_pin_validator_reset() callconv(.c) void {
    runtime.pin_validator.reset();
}
export fn ra8_boot_zero_sdram_bss() callconv(.c) u16 {
    return runtime.boot_region.zeroSdramBss();
}
fn testSdramWindow(out_bytes: ?*usize) callconv(.c) [*]u8 {
    return runtime.boot_region.testSdramWindow(out_bytes);
}
export fn ra8_infrastructure_init() callconv(.c) void {
    runtime.infrastructure.init();
}
export fn ra8_stack_canary_check() callconv(.c) u16 {
    return runtime.infrastructure.stackCanaryCheck();
}
fn sbrkTrap(incr: isize) callconv(.c) ?*anyopaque {
    return runtime.sbrk.trap(incr);
}
export fn fw_ct_equal(a: ?*const anyopaque, b: ?*const anyopaque, len: usize) callconv(.c) bool {
    return secure_unit.ctEqual(a, b, len);
}
export fn ra8_secure_memzero(ptr: ?*anyopaque, len: usize) callconv(.c) void {
    secure_unit.memzero(ptr, len);
}

export fn ra8_decomp_limits_default() callconv(.c) decomp_unit.policy.Limits {
    return decomp_unit.limitsDefault();
}
export fn ra8_decomp_budget_init(b: ?*decomp_unit.budget.Budget, limits: ?*const decomp_unit.policy.Limits) callconv(.c) u16 {
    return decomp_unit.budgetInit(b, limits);
}
export fn ra8_decomp_budget_charge_output(b: ?*decomp_unit.budget.Budget, in_total: u64, out_delta: u64) callconv(.c) u16 {
    return decomp_unit.budgetChargeOutput(b, in_total, out_delta);
}
export fn ra8_decomp_budget_charge_entry(b: ?*decomp_unit.budget.Budget) callconv(.c) u16 {
    return decomp_unit.budgetChargeEntry(b);
}
export fn ra8_decomp_budget_charge_iter(b: ?*decomp_unit.budget.Budget) callconv(.c) u16 {
    return decomp_unit.budgetChargeIter(b);
}
export fn ra8_decomp_budget_enter(b: ?*decomp_unit.budget.Budget) callconv(.c) u16 {
    return decomp_unit.budgetEnter(b);
}
export fn ra8_decomp_budget_leave(b: ?*decomp_unit.budget.Budget) callconv(.c) void {
    decomp_unit.budgetLeave(b);
}
export fn ra8_decomp_check_declared(limits: ?*const decomp_unit.policy.Limits, comp_size: u64, out_size: u64) callconv(.c) u16 {
    return decomp_unit.checkDeclared(limits, comp_size, out_size);
}

fn crashlogTestRecord() callconv(.c) *volatile crashlog_unit.crashlog.Record {
    return crashlog_unit.testRecord();
}
fn crashlogTestWipe() callconv(.c) void {
    crashlog_unit.testWipe();
}

comptime {
    @export(&sbrkTrap, .{ .name = "_sbrk", .linkage = .strong });
    if (!on_target) {
        @export(&testSdramWindow, .{ .name = "ra8_boot_test_sdram_window", .linkage = .strong });
        @export(&crashlogTestRecord, .{ .name = "ra8_crashlog_test_record" });
        @export(&crashlogTestWipe, .{ .name = "ra8_crashlog_test_wipe" });
    }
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
