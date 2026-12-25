//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_helium_m85: MVE/Helium Q0-Q7 & VPR.P0 context preservation across
//! `fw_rtos` kernel <-> RMOD module switches (`RA8FW-1621`).

const std = @import("std");
const rtos = @import("fw_rtos");

pub const panic = std.debug.no_panic;

pub const baud: u32 = 115_200;
pub const switches: u32 = 10;
pub const tick_limit: u32 = 1000;
pub const pass_line = std.fmt.comptimePrint("mod_helium_m85: Q0-Q7 and VPR kept across {d} switches PASS\r\n", .{switches});
pub const fail_load = "mod_helium_m85: FAIL load\r\n";
pub const fail_kernel = "mod_helium_m85: FAIL kernel Q4-Q7\r\n";
pub const fail_module = "mod_helium_m85: FAIL module\r\n";
pub const fail_timeout = "mod_helium_m85: FAIL timeout\r\n";

pub const kernel_base: u32 = 0x4B52_0000;
pub const kernel_p0: u32 = 0xA5A5;
pub const lanes = 32;
pub const first_saved_lane = 16;

pub const stack_bytes = 2048;
pub const module_ram_bytes = 16 * 1024;

const cfg = rtos.KernelConfig{ .max_threads = 8, .max_modules = 2, .tick_hz = 1000 };
const Kernel = rtos.Kernel(cfg);
const Mgr = rtos.ModuleManager(cfg);
const Port = rtos.Armv8mPort(cfg);
const Binding = rtos.module.ModulePortBinding(cfg);

var kernel: Kernel = undefined;
var mgr: Mgr = undefined;
var mod_id: ?rtos.ModuleId = null;

var stack: [stack_bytes]u8 align(8) = undefined;
var module_ram: [module_ram_bytes]u8 align(32) = undefined;

extern const g_ra8_ls_txm_module_start: u8;

extern fn ra8_cgc_init() u16;
extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) callconv(.c) u16;
extern fn ra8_board_uart_console_init(baud: u32) u16;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16;
extern fn ra8_board_uart_console_flush() u16;

export fn rtos_sleep_one_tick(ticks: u32) callconv(.c) void {
    kernel.sleep(ticks) catch {};
}

const set_base = std.fmt.comptimePrint("movw r1, #{d}\nmovt r1, #{d}\n", .{ kernel_base & 0xFFFF, kernel_base >> 16 });
const vmsr_p0_r1 = ".inst.w 0xEEED1A10\n";
const features = ".fpu fpv5-sp-d16\n";

const load_lanes = blk: {
    var text: []const u8 = set_base;
    for (0..lanes) |n| text = text ++ std.fmt.comptimePrint("vmov s{d}, r1\nadds r1, r1, #1\n", .{n});
    break :blk text ++ std.fmt.comptimePrint("movw r1, #{d}\n", .{kernel_p0}) ++ vmsr_p0_r1;
};

const check_saved = blk: {
    var text: []const u8 = std.fmt.comptimePrint("movw r1, #{d}\nmovt r1, #{d}\n", .{ (kernel_base + first_saved_lane) & 0xFFFF, (kernel_base + first_saved_lane) >> 16 });
    for (first_saved_lane..lanes) |n| text = text ++ std.fmt.comptimePrint("vmov r2, s{d}\ncmp r2, r1\nbne 2f\nadds r1, r1, #1\n", .{n});
    break :blk text;
};

const switch_once = features ++ load_lanes ++ "movs r0, #1\nbl rtos_sleep_one_tick\n" ++ check_saved ++
    "movs %[bad], #0\nb 3f\n2:\nmovs %[bad], #1\n3:\n";

fn kernelKeeps() bool {
    const bad = asm volatile (switch_once
        : [bad] "=&r" (-> u32),
        :
        : .{ .r0 = true, .r1 = true, .r2 = true, .r3 = true, .r12 = true, .lr = true, .d0 = true, .d1 = true, .d2 = true, .d3 = true, .d4 = true, .d5 = true, .d6 = true, .d7 = true, .d8 = true, .d9 = true, .d10 = true, .d11 = true, .d12 = true, .d13 = true, .d14 = true, .d15 = true, .cpsr = true, .memory = true });
    return bad == 0;
}

fn say(line: []const u8) void {
    _ = ra8_board_uart_console_write(line.ptr, line.len);
    _ = ra8_board_uart_console_flush();
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

fn moduleSlice(base: *const anyopaque) []const u8 {
    const ptr: [*]const u8 = @ptrCast(base);
    const hdr_size = @sizeOf(rtos.module.ModuleHeader);
    const hdr = std.mem.bytesToValue(rtos.module.ModuleHeader, ptr[0..hdr_size]);
    const reloc_bytes = std.math.mul(usize, @as(usize, hdr.reloc_count), @sizeOf(rtos.module.RelocEntry)) catch return ptr[0..hdr_size];
    const with_relocs = std.math.add(usize, hdr_size, reloc_bytes) catch return ptr[0..hdr_size];
    const with_code = std.math.add(usize, with_relocs, @as(usize, hdr.code_size)) catch return ptr[0..hdr_size];
    const total = std.math.add(usize, with_code, @as(usize, hdr.data_size)) catch return ptr[0..hdr_size];
    return ptr[0..total];
}

fn loadAndStart() bool {
    const blob = moduleSlice(&g_ra8_ls_txm_module_start);
    mod_id = mgr.loadModuleInPlace(
        blob,
        @intFromPtr(&g_ra8_ls_txm_module_start),
        &module_ram,
        @intFromPtr(&module_ram),
        rtos.grant.Capabilities.all_standard,
        true,
    ) catch return false;
    return true;
}

fn moduleStats() struct { runs: u64, ready: bool } {
    const mid = mod_id orelse return .{ .runs = 0, .ready = false };
    const tid = mgr.modules[mid].entry_thread;
    const tcb = kernel.tcbConst(tid) catch return .{ .runs = 0, .ready = false };
    return .{ .runs = tcb.dispatch_count, .ready = (tcb.state == .ready or tcb.state == .running) };
}

fn verifyHelium() []const u8 {
    if (!loadAndStart()) return fail_load;

    var ticks: u32 = 0;
    while (ticks < tick_limit) : (ticks += 1) {
        if (moduleStats().runs > 0) break;
        kernel.sleep(1) catch {};
    } else return fail_timeout;

    var good: u32 = 0;
    var prev_runs = moduleStats().runs;
    ticks = 0;
    while (ticks < tick_limit and good < switches) : (ticks += 1) {
        if (!kernelKeeps()) return fail_kernel;
        const st = moduleStats();
        if (!st.ready) return fail_module;
        if (st.runs > prev_runs) {
            good += 1;
            prev_runs = st.runs;
        }
    }
    return if (good >= switches) pass_line else fail_timeout;
}

fn manager(_: usize) void {
    say(verifyHelium());
    while (true) kernel.sleep(tick_limit) catch {};
}

pub fn main() void {
    if (ra8_cgc_init() != 0) park();
    var cpu_hz: u32 = 1_000_000_000;
    if (ra8_cgc_get_clock_hz(0, &cpu_hz) != 0 or cpu_hz == 0) cpu_hz = 1_000_000_000;
    _ = ra8_board_uart_console_init(baud);

    Port.exportHandlers();
    Port.exportModuleFaultHandlers();
    kernel.initInPlace();
    mgr = Mgr.init(&kernel, null);
    Binding.bind(&mgr);

    _ = kernel.createThread(.{
        .name = "module manager",
        .entry = &manager,
        .priority = rtos.config.prio_high,
        .stack = &stack,
        .use_fp = true,
        .auto_start = true,
    }) catch {
        say(fail_load);
        park();
    };
    Port.initLowLevel(cpu_hz, cfg.tick_hz) catch park();
    _ = kernel.start() catch park();
    Port.startFirstThread();
}
