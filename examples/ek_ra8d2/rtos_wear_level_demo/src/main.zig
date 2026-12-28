//! RTOS + wear-levelling demo for EK-RA8D2 OSPI flash.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const wl_nor = @import("ra8_wear_level_nor");
const lx_fs = @import("ra8_lx_fs_backend");
const lx_xspi = @import("ra8_lx_xspi");

const k_ra8_ok: u16 = 0;
const k_lx_log_every_n: u32 = 100;
const k_demo_baud: u32 = 115200;
const k_demo_thread_stack: usize = 4096;
const k_demo_sector_index: u32 = 0;
const k_demo_burnin_writes: u32 = 10000;
const k_demo_tick_ms: u32 = 1000;
const k_demo_sector_bytes: usize = 512;
const k_demo_radix_dec: u32 = 10;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const LX_SUCCESS: u32 = 0;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const LxNorFlash = extern struct { raw: [122]u32 = @splat(0) };
const TxThread = extern struct { raw: [44]u32 = @splat(0) };

comptime {
    if (@sizeOf(LxNorFlash) != 488) @compileError("LxNorFlash size mismatch");
    if (@sizeOf(TxThread) != 176) @compileError("TxThread size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_board_uart_console_flush = board.console.flush;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
fn lx_nor_driver_ra8_xspi_initialize(nor_flash: *LxNorFlash) callconv(.c) u32 {
    return lx_xspi.lx_nor_driver_ra8_xspi_initialize(@ptrCast(nor_flash));
}
inline fn fw_wl_nor_initialize() u32 {
    return wl_nor.fw_wl_nor_initialize();
}
inline fn fw_wl_nor_format(nor_flash: *LxNorFlash, name: [*:0]u8, init_fn: *const fn (*LxNorFlash) callconv(.c) u32, info: ?*anyopaque) u32 {
    return wl_nor.fw_wl_nor_format(@ptrCast(nor_flash), name, @ptrCast(init_fn), info);
}
inline fn fw_wl_nor_open(nor_flash: *LxNorFlash, name: [*:0]u8, init_fn: *const fn (*LxNorFlash) callconv(.c) u32) u32 {
    return wl_nor.fw_wl_nor_open(@ptrCast(nor_flash), name, @ptrCast(init_fn));
}
inline fn fw_wl_nor_close(nor_flash: *LxNorFlash) u32 {
    return wl_nor.fw_wl_nor_close(@ptrCast(nor_flash));
}
inline fn fw_wl_nor_sector_write(nor_flash: *LxNorFlash, sec: u32, buf: *anyopaque) u32 {
    return wl_nor.fw_wl_nor_sector_write(@ptrCast(nor_flash), sec, buf);
}
inline fn fw_wl_nor_sector_read(nor_flash: *LxNorFlash, sec: u32, buf: *anyopaque) u32 {
    return wl_nor.fw_wl_nor_sector_read(@ptrCast(nor_flash), sec, buf);
}
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(t: *TxThread, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, i: u32, s: ?*anyopaque, l: u32, p: u32, r: u32, c: u32, a: u32, sz: u32) callconv(.c) u32;

var s_nor_flash: LxNorFlash = .{};
var s_demo_sector_io: [k_demo_sector_bytes / 4]u32 = undefined;
var s_demo_thread: TxThread = .{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = undefined;
var s_flash_name = "ra8_xspi_nor".*;
var s_thread_name = "lx_demo".*;

fn panicHalt() noreturn {
    _ = ra8_board_uart_console_flush();
    while (true) asm volatile ("wfi");
}

fn demoPrint(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn demoPrintU32(value_in: u32) void {
    var value = value_in;
    var buf: [12]u8 = undefined;
    var i: usize = buf.len;
    if (value == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (value != 0 and i > 0) {
            i -= 1;
            buf[i] = @as(u8, @intCast('0' + (value % k_demo_radix_dec)));
            value /= k_demo_radix_dec;
        }
    }
    demoPrint(buf[i..]);
}

fn demoPrintStat(label: []const u8, byte_off: usize) void {
    demoPrint("  ");
    demoPrint(label);
    demoPrint(": ");
    demoPrintU32(s_nor_flash.raw[byte_off / 4]);
    demoPrint("\r\n");
}

fn lxFormatOrPanic() void {
    if (fw_wl_nor_format(&s_nor_flash, &s_flash_name, &lx_nor_driver_ra8_xspi_initialize, null) != LX_SUCCESS) {
        demoPrint("[lx] format failed\r\n");
        panicHalt();
    }
    if (fw_wl_nor_open(&s_nor_flash, &s_flash_name, &lx_nor_driver_ra8_xspi_initialize) != LX_SUCCESS) {
        demoPrint("[lx] open failed\r\n");
        panicHalt();
    }
}

fn heartbeat(counter: u32) u32 {
    s_demo_sector_io[0] = counter;
    const st = fw_wl_nor_sector_write(&s_nor_flash, k_demo_sector_index, @ptrCast(&s_demo_sector_io[0]));
    if (st != LX_SUCCESS) return st;
    s_demo_sector_io[0] = 0;
    return fw_wl_nor_sector_read(&s_nor_flash, k_demo_sector_index, @ptrCast(&s_demo_sector_io[0]));
}

fn printWearStats() void {
    demoPrint("[lx] wear stats:\r\n");
    demoPrintStat("write_requests       ", 80);
    demoPrintStat("read_requests        ", 84);
    demoPrintStat("minimum_erase_count  ", 56);
    demoPrintStat("maximum_erase_count  ", 64);
    demoPrintStat("free_physical_sectors", 44);
    demoPrintStat("mapped_phys_sectors  ", 48);
    demoPrintStat("obsolete_phys_sectors", 52);
    demoPrintStat("phys_block_allocates ", 96);
    demoPrintStat("sector_cache_hits    ", 88);
    demoPrintStat("sector_cache_misses  ", 92);
    demoPrintStat("extended_cache_hits  ", 468);
    demoPrintStat("extended_cache_misses", 472);
}

fn reportRwOnce(counter: u32, readback: u32) void {
    if (counter != 1) return;
    if (readback == counter) {
        demoPrint("[lx] sector rw verified readback=");
        demoPrintU32(readback);
        demoPrint("\r\n");
    } else {
        demoPrint("[lx] sector rw MISMATCH\r\n");
    }
}

fn threadEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    demoPrint("[lx] booting xSPI flash\r\n");
    demoPrint("[lx] formatting + opening LevelX partition\r\n");
    lxFormatOrPanic();
    demoPrint("[lx] heartbeat begins\r\n");
    var counter: u32 = 0;
    while (counter < k_demo_burnin_writes) {
        counter += 1;
        if (heartbeat(counter) != LX_SUCCESS) {
            demoPrint("[lx] heartbeat I/O error at #");
            demoPrintU32(counter);
            demoPrint("\r\n");
            break;
        }
        reportRwOnce(counter, s_demo_sector_io[0]);
        if ((counter % k_lx_log_every_n) == 0) {
            demoPrint("[lx] cycle #");
            demoPrintU32(counter);
            demoPrint(" readback=");
            demoPrintU32(s_demo_sector_io[0]);
            demoPrint("\r\n");
        }
        _ = _tx_thread_sleep(k_demo_tick_ms);
    }
    demoPrint("[lx] burn-in complete\r\n");
    printWearStats();
    _ = fw_wl_nor_close(&s_nor_flash);
    demoPrint("[lx] done\r\n");
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    _ = fw_wl_nor_initialize();
    _ = _txe_thread_create(&s_demo_thread, &s_thread_name, &threadEntry, 0, @ptrCast(&s_demo_stack), s_demo_stack.len, 8, 8, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread));
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = k_demo_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[lx] booting RTOS + wear-levelling...\r\n");
    _tx_initialize_kernel_enter();
    panicHalt();
}
