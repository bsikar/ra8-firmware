//! Eclipse ThreadX + Arm v8-M MPU partition demo for RA8D2.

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
const k_mpu_thread_priority: u32 = 4;
const k_mpu_blink_ticks: u32 = 1000;
const k_mpu_region_mram_base: usize = 0x02000000;
const k_mpu_region_sram_base: usize = 0x22000000;
const k_mpu_region_peri_base: usize = 0x40000000;
const k_mpu_region_mram_size: u32 = 0x00100000;
const k_mpu_region_sram_size: u32 = 0x00100000;
const k_mpu_region_peri_size: u32 = 0x10000000;
const k_mpu_mair0_word: u32 = (@as(u32, 0x04) << 8) | 0xFF;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const TxThread = extern struct { raw: [44]u32 = @splat(0) };
const MpuRegion = extern struct { base: usize = 0, size: u32 = 0, priv: u8 = 0, unpriv: u8 = 0, executable: bool = false, shareable: u8 = 0, attr_idx: u8 = 0 };
const MpuCfg = extern struct { regions: [*]const MpuRegion, region_count: u8 = 0, mair0: u32 = 0, mair1: u32 = 0, privdefena: bool = false, hfnmiena: bool = false };

comptime {
    if (@sizeOf(TxThread) != 176) @compileError("TxThread size mismatch");
    if (@sizeOf(MpuRegion) != 16) @compileError("MpuRegion size mismatch");
    if (@sizeOf(MpuCfg) != 20) @compileError("MpuCfg size mismatch");
}

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u16;
extern fn ra8_mpu_configure(cfg: *const MpuCfg) callconv(.c) u16;
extern fn ra8_board_led_init(led: u8) callconv(.c) u16;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u16;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(t: *TxThread, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, i: u32, s: ?*anyopaque, l: u32, p: u32, r: u32, c: u32, a: u32, sz: u32) callconv(.c) u32;

const s_mpu_regions = [3]MpuRegion{
    .{ .base = k_mpu_region_mram_base, .size = k_mpu_region_mram_size, .priv = k_ra8_mpu_perm_ro, .unpriv = k_ra8_mpu_perm_ro, .executable = true, .shareable = k_ra8_mpu_share_non, .attr_idx = k_ra8_mpu_attr_idx_0 },
    .{ .base = k_mpu_region_sram_base, .size = k_mpu_region_sram_size, .priv = k_ra8_mpu_perm_rw, .unpriv = k_ra8_mpu_perm_rw, .executable = false, .shareable = k_ra8_mpu_share_inner, .attr_idx = k_ra8_mpu_attr_idx_0 },
    .{ .base = k_mpu_region_peri_base, .size = k_mpu_region_peri_size, .priv = k_ra8_mpu_perm_rw, .unpriv = k_ra8_mpu_perm_none, .executable = false, .shareable = k_ra8_mpu_share_outer, .attr_idx = k_ra8_mpu_attr_idx_1 },
};

const s_mpu_cfg = MpuCfg{ .regions = &s_mpu_regions, .region_count = s_mpu_regions.len, .mair0 = k_mpu_mair0_word, .mair1 = 0, .privdefena = true, .hfnmiena = false };

var s_thread_stack: [k_mpu_thread_stack_bytes]u8 align(8) = undefined;
var s_thread: TxThread = .{};
var s_thread_name = "mpu_blink".*;

export var g_threadx_mpu_partition_match: u32 = 0;

fn threadEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    const match_ptr: *volatile u32 = &g_threadx_mpu_partition_match;
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        match_ptr.* += 1;
        _ = _tx_thread_sleep(k_mpu_blink_ticks);
    }
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    if (_txe_thread_create(&s_thread, &s_thread_name, &threadEntry, 0, @ptrCast(&s_thread_stack), k_mpu_thread_stack_bytes, k_mpu_thread_priority, k_mpu_thread_priority, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        while (true) asm volatile ("wfi");
    }
}

export fn main() callconv(.c) void {
    const cfg = BringupCfg{};
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        while (true) asm volatile ("wfi");
    }
    if (ra8_mpu_configure(&s_mpu_cfg) != k_ra8_ok) {
        while (true) asm volatile ("wfi");
    }
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) {
        while (true) asm volatile ("wfi");
    }
    _tx_initialize_kernel_enter();
    while (true) asm volatile ("wfi");
}
