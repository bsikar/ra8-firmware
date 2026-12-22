//! First-party Zig RTOS CANFD heartbeat / RX-logger demo for RA8D2.

const rtos = @import("fw_rtos");

const k_ra8_ok: u16 = 0;
const k_ra8_err_no_data: u16 = 266;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_board_bringup_led2: u32 = 1 << 1;
const k_ra8_ctms_self_test_1: u8 = 3;

const k_canfd_thread_stack_bytes: usize = 1024;
const k_canfd_thread_priority: rtos.Priority = 4;
const k_canfd_heartbeat_ticks: u32 = 500;
const k_canfd_rx_poll_ticks: u32 = 50;
const k_canfd_heartbeat_id: u32 = 0x123;
const k_canfd_heartbeat_dlc: u8 = 8;
const k_canfd_demo_channel: u8 = 0;
const k_canfd_demo_bitrate: u32 = 500000;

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
const CanfdFrame = extern struct { id: u32 = 0, dlc: u8 = 0, is_extended: u8 = 0, is_fd: u8 = 0, is_brs: u8 = 0, data: [64]u8 = @splat(0) };

comptime {
    if (@sizeOf(CanfdFrame) != 72) @compileError("CanfdFrame size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_canfd_init(channel: u8) callconv(.c) u16;
extern fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) callconv(.c) u16;
extern fn ra8_canfd_set_test_mode(channel: u8, mode: u8) callconv(.c) u16;
extern fn ra8_canfd_transmit(channel: u8, frame: *const CanfdFrame) callconv(.c) u16;
extern fn ra8_canfd_receive(channel: u8, out_frame: *CanfdFrame) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;

var s_kernel: Kernel = undefined;
var s_thread_tx_stack: [k_canfd_thread_stack_bytes]u8 align(8) = undefined;
var s_thread_rx_stack: [k_canfd_thread_stack_bytes]u8 align(8) = undefined;

export var g_threadx_canfd_match: u32 = 0;
export var g_threadx_canfd_mismatch: u32 = 0;

fn threadTxEntry(_: usize) void {
    const match_ptr: *volatile u32 = &g_threadx_canfd_match;
    const mis_ptr: *volatile u32 = &g_threadx_canfd_mismatch;
    var seq: u8 = 0;
    while (true) {
        var tx = CanfdFrame{ .id = k_canfd_heartbeat_id, .dlc = k_canfd_heartbeat_dlc };
        tx.data[0] = seq;
        tx.data[1] = 0xA5;
        tx.data[2] = 0x5A;
        tx.data[3] = 0x12;
        tx.data[4] = 0x34;
        tx.data[5] = 0x56;
        tx.data[6] = 0x78;
        tx.data[7] = 0x9A;
        if (ra8_canfd_transmit(k_canfd_demo_channel, &tx) == k_ra8_ok) {
            _ = ra8_board_led_toggle(k_ra8_board_led1);
            match_ptr.* += 1;
            seq +%= 1;
        } else {
            mis_ptr.* += 1;
        }
        s_kernel.sleep(k_canfd_heartbeat_ticks) catch {};
    }
}

fn threadRxEntry(_: usize) void {
    const match_ptr: *volatile u32 = &g_threadx_canfd_match;
    const mis_ptr: *volatile u32 = &g_threadx_canfd_mismatch;
    while (true) {
        var rx = CanfdFrame{};
        const err = ra8_canfd_receive(k_canfd_demo_channel, &rx);
        if (err == k_ra8_ok) {
            _ = ra8_board_led_toggle(k_ra8_board_led2);
            match_ptr.* += 1;
        } else if (err != k_ra8_err_no_data) {
            mis_ptr.* += 1;
        }
        s_kernel.sleep(k_canfd_rx_poll_ticks) catch {};
    }
}

pub fn main() void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) while (true) asm volatile ("wfi");
    if (ra8_canfd_init(k_canfd_demo_channel) != k_ra8_ok) while (true) asm volatile ("wfi");
    if (ra8_canfd_set_bitrate(k_canfd_demo_channel, k_canfd_demo_bitrate, k_canfd_demo_bitrate) != k_ra8_ok) while (true) asm volatile ("wfi");
    if (ra8_canfd_set_test_mode(k_canfd_demo_channel, k_ra8_ctms_self_test_1) != k_ra8_ok) while (true) asm volatile ("wfi");
    ra8_isr_globals_enable();

    s_kernel.initInPlace();
    Port.bind(&s_kernel);
    Port.initLowLevel(out.cpuclk0_hz, rtos_cfg.tick_hz) catch while (true) asm volatile ("wfi");
    _ = s_kernel.createThread(.{ .name = "canfd_tx", .entry = &threadTxEntry, .priority = k_canfd_thread_priority, .stack = &s_thread_tx_stack }) catch while (true) asm volatile ("wfi");
    _ = s_kernel.createThread(.{ .name = "canfd_rx", .entry = &threadRxEntry, .priority = k_canfd_thread_priority, .stack = &s_thread_rx_stack }) catch while (true) asm volatile ("wfi");
    _ = s_kernel.start() catch while (true) asm volatile ("wfi");
    Port.startFirstThread();
}
