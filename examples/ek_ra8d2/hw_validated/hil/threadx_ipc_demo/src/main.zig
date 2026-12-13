//! ThreadX producer/consumer queue IPC demo over SCI8 for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ipc_demo_baud: u32 = 115200;
const k_ipc_demo_period_ticks: u32 = 1000;
const k_ipc_demo_thread_stack: usize = 2048;
const k_ipc_demo_producer_prio: u32 = 5;
const k_ipc_demo_consumer_prio: u32 = 4;
const k_ipc_demo_queue_capacity: usize = 8;
const k_ipc_demo_payload_ping: u32 = 0x676E6970;

const TX_SUCCESS: u32 = 0;
const TX_WAIT_FOREVER: u32 = 0xFFFFFFFF;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const TX_1_ULONG: u32 = 1;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const TxThread = extern struct { raw: [44]u32 = @splat(0) };
const TxQueue = extern struct { raw: [14]u32 = @splat(0) };

comptime {
    if (@sizeOf(TxThread) != 176) @compileError("TxThread size mismatch");
    if (@sizeOf(TxQueue) != 56) @compileError("TxQueue size mismatch");
}

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u16;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_queue_create(q: *TxQueue, n: [*:0]u8, msz: u32, start: ?*anyopaque, sz_bytes: u32, cb_sz: u32) callconv(.c) u32;
extern fn _txe_queue_send(q: *TxQueue, src: ?*anyopaque, wait_opt: u32) callconv(.c) u32;
extern fn _txe_queue_receive(q: *TxQueue, dst: ?*anyopaque, wait_opt: u32) callconv(.c) u32;
extern fn _txe_thread_create(t: *TxThread, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, i: u32, s: ?*anyopaque, l: u32, p: u32, r: u32, c: u32, a: u32, sz: u32) callconv(.c) u32;

const k_banner = "[ipc_demo] M85 starting\r\n";
const k_send_msg = "[ipc_demo] -> ping\r\n";
const k_recv_msg = "[ipc_demo] <- pong\r\n";

export var g_ipc_demo_tick: u32 = 0;

var s_ipc_queue: TxQueue = .{};
var s_ipc_queue_storage: [k_ipc_demo_queue_capacity]u32 = undefined;
var s_producer_thread: TxThread = .{};
var s_consumer_thread: TxThread = .{};
var s_producer_stack: [k_ipc_demo_thread_stack]u8 align(8) = undefined;
var s_consumer_stack: [k_ipc_demo_thread_stack]u8 align(8) = undefined;
var s_queue_name = "ipc_demo_q".*;
var s_producer_name = "producer".*;
var s_consumer_name = "consumer".*;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn logMsg(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn producerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    logMsg(k_banner);
    while (true) {
        var msg: u32 = k_ipc_demo_payload_ping;
        if (_txe_queue_send(&s_ipc_queue, @ptrCast(&msg), TX_WAIT_FOREVER) == TX_SUCCESS) {
            logMsg(k_send_msg);
        }
        _ = _tx_thread_sleep(k_ipc_demo_period_ticks);
    }
}

fn consumerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    const tick: *volatile u32 = &g_ipc_demo_tick;
    while (true) {
        var msg: u32 = 0;
        if (_txe_queue_receive(&s_ipc_queue, @ptrCast(&msg), TX_WAIT_FOREVER) != TX_SUCCESS) continue;
        if (msg != k_ipc_demo_payload_ping) continue;
        logMsg(k_recv_msg);
        tick.* += 1;
    }
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    if (_txe_queue_create(&s_ipc_queue, &s_queue_name, TX_1_ULONG, @ptrCast(&s_ipc_queue_storage), @sizeOf(@TypeOf(s_ipc_queue_storage)), @sizeOf(TxQueue)) != TX_SUCCESS) panicHalt();
    if (_txe_thread_create(&s_consumer_thread, &s_consumer_name, &consumerEntry, 0, @ptrCast(&s_consumer_stack), k_ipc_demo_thread_stack, k_ipc_demo_consumer_prio, k_ipc_demo_consumer_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) panicHalt();
    if (_txe_thread_create(&s_producer_thread, &s_producer_name, &producerEntry, 0, @ptrCast(&s_producer_stack), k_ipc_demo_thread_stack, k_ipc_demo_producer_prio, k_ipc_demo_producer_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) panicHalt();
}

export fn main() callconv(.c) void {
    const cfg = BringupCfg{ .console_baud = k_ipc_demo_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
    panicHalt();
}
