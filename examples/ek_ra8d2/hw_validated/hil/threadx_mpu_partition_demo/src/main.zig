//! First-party Zig RTOS + Armv8-M MPU partition demo for RA8D2.

const rtos = @import("fw_rtos");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_mpu_perm_none: u8 = 0;
const k_ra8_mpu_perm_ro: u8 = 1;
const k_ra8_mpu_perm_rw: u8 = 2;
const k_ra8_mpu_share_non: u8 = 0;
const k_ra8_mpu_share_outer: u8 = 2;
const k_ra8_mpu_share_inner: u8 = 3;
const k_ra8_mpu_attr_idx_0: u8 = 0;
const k_ra8_mpu_attr_idx_1: u8 = 1;

const k_mpu_thread_stack_bytes: usize = 1024;
const k_mpu_thread_priority: rtos.Priority = 4;
const k_mpu_blink_ticks: u32 = 1000;
const k_mpu_region_mram_base: usize = 0x02000000;
const k_mpu_region_sram_base: usize = 0x22000000;
const k_mpu_region_peri_base: usize = 0x40000000;
const k_mpu_region_mram_size: u32 = 0x00100000;
const k_mpu_region_sram_size: u32 = 0x00100000;
const k_mpu_region_peri_size: u32 = 0x10000000;
const k_mpu_mair0_word: u32 = (@as(u32, 0x04) << 8) | 0xFF;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 4,
    .max_timers = 2,
    .timer_wheel_slots = 4,
    .max_mutexes = 2,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);

comptime {
    Port.exportHandlers();
}

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const MpuRegion = extern struct { base: usize = 0, size: u32 = 0, priv: u8 = 0, unpriv: u8 = 0, executable: bool = false, shareable: u8 = 0, attr_idx: u8 = 0 };
const MpuCfg = extern struct { regions: [*]const MpuRegion, region_count: u8 = 0, mair0: u32 = 0, mair1: u32 = 0, privdefena: bool = false, hfnmiena: bool = false };

comptime {
    if (@sizeOf(MpuRegion) != 16) @compileError("MpuRegion size mismatch");
    if (@sizeOf(MpuCfg) != 20) @compileError("MpuCfg size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_mpu_configure(cfg: *const MpuCfg) callconv(.c) u16;
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}

const s_mpu_regions = [3]MpuRegion{
    .{ .base = k_mpu_region_mram_base, .size = k_mpu_region_mram_size, .priv = k_ra8_mpu_perm_ro, .unpriv = k_ra8_mpu_perm_ro, .executable = true, .shareable = k_ra8_mpu_share_non, .attr_idx = k_ra8_mpu_attr_idx_0 },
    .{ .base = k_mpu_region_sram_base, .size = k_mpu_region_sram_size, .priv = k_ra8_mpu_perm_rw, .unpriv = k_ra8_mpu_perm_rw, .executable = false, .shareable = k_ra8_mpu_share_inner, .attr_idx = k_ra8_mpu_attr_idx_0 },
    .{ .base = k_mpu_region_peri_base, .size = k_mpu_region_peri_size, .priv = k_ra8_mpu_perm_rw, .unpriv = k_ra8_mpu_perm_none, .executable = false, .shareable = k_ra8_mpu_share_outer, .attr_idx = k_ra8_mpu_attr_idx_1 },
};

const s_mpu_cfg = MpuCfg{ .regions = &s_mpu_regions, .region_count = s_mpu_regions.len, .mair0 = k_mpu_mair0_word, .mair1 = 0, .privdefena = true, .hfnmiena = false };

var s_kernel: Kernel = undefined;
var s_thread_stack: [k_mpu_thread_stack_bytes]u8 align(8) = undefined;

export var g_threadx_mpu_partition_match: u32 = 0;

fn threadEntry(_: usize) void {
    const match_ptr: *volatile u32 = &g_threadx_mpu_partition_match;
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        match_ptr.* += 1;
        s_kernel.sleep(k_mpu_blink_ticks) catch {};
    }
}

pub fn main() void {
    const cfg = BringupCfg{};
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) while (true) asm volatile ("wfi");
    if (ra8_mpu_configure(&s_mpu_cfg) != k_ra8_ok) while (true) asm volatile ("wfi");
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) while (true) asm volatile ("wfi");

    s_kernel.initInPlace();
    Port.bind(&s_kernel);
    Port.initLowLevel(out.cpuclk0_hz, rtos_cfg.tick_hz) catch while (true) asm volatile ("wfi");
    _ = s_kernel.createThread(.{ .name = "mpu_blink", .entry = &threadEntry, .priority = k_mpu_thread_priority, .stack = &s_thread_stack }) catch while (true) asm volatile ("wfi");
    _ = s_kernel.start() catch while (true) asm volatile ("wfi");
    Port.startFirstThread();
}
