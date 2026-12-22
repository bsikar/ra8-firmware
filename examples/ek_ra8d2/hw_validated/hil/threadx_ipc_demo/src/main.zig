//! First-party Zig RTOS producer/consumer queue IPC demo over SCI8 for EK-RA8D2.

const rtos = @import("fw_rtos");

const k_ra8_ok: u16 = 0;
const k_ipc_demo_baud: u32 = 115200;
const k_ipc_demo_period_ticks: u32 = 1000;
const k_ipc_demo_thread_stack: usize = 2048;
const k_ipc_demo_producer_prio: rtos.Priority = 5;
const k_ipc_demo_consumer_prio: rtos.Priority = 4;
const k_ipc_demo_queue_capacity: usize = 8;
const k_ipc_demo_payload_ping: u32 = 0x676E6970;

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
const Queue = rtos.BoundedQueue(rtos_cfg, u32, k_ipc_demo_queue_capacity);

comptime {
    Port.exportHandlers();
}

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;

const k_banner = "[ipc_demo] M85 starting\r\n";
const k_send_msg = "[ipc_demo] -> ping\r\n";
const k_recv_msg = "[ipc_demo] <- pong\r\n";

export var g_ipc_demo_tick: u32 = 0;

var s_kernel: Kernel = undefined;
var s_ipc_queue: Queue = undefined;
var s_producer_stack: [k_ipc_demo_thread_stack]u8 align(8) = undefined;
var s_consumer_stack: [k_ipc_demo_thread_stack]u8 align(8) = undefined;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn logMsg(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn producerEntry(_: usize) void {
    logMsg(k_banner);
    while (true) {
        if (s_ipc_queue.send(k_ipc_demo_payload_ping, rtos.config.wait_forever)) {
            logMsg(k_send_msg);
        } else |_| {}
        s_kernel.sleep(k_ipc_demo_period_ticks) catch {};
    }
}

fn consumerEntry(_: usize) void {
    const tick: *volatile u32 = &g_ipc_demo_tick;
    while (true) {
        const msg = s_ipc_queue.recv(rtos.config.wait_forever) catch continue;
        if (msg != k_ipc_demo_payload_ping) continue;
        logMsg(k_recv_msg);
        tick.* += 1;
    }
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = k_ipc_demo_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    s_kernel.initInPlace();
    s_ipc_queue = Queue.init(&s_kernel);
    Port.bind(&s_kernel);
    Port.initLowLevel(out.cpuclk0_hz, rtos_cfg.tick_hz) catch panicHalt();
    _ = s_kernel.createThread(.{ .name = "consumer", .entry = &consumerEntry, .priority = k_ipc_demo_consumer_prio, .stack = &s_consumer_stack }) catch panicHalt();
    _ = s_kernel.createThread(.{ .name = "producer", .entry = &producerEntry, .priority = k_ipc_demo_producer_prio, .stack = &s_producer_stack }) catch panicHalt();
    _ = s_kernel.start() catch panicHalt();
    Port.startFirstThread();
}
