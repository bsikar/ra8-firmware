const lx = @import("lx_nor_ram.zig");
const demo = @import("cache_store_demo.zig");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const k_ra8_ok: u32 = 0;

const rcs_baud: u32 = 115200;
const rcs_index_cap: u16 = 16;
const rcs_staging_bytes: usize = 512;
const rcs_scratch_bytes: usize = 1536;
const rcs_logical_sectors: u32 = 128;
const rcs_reemit_ms: u32 = 1000;
const rcs_u32_buf_size: usize = 12;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32 {
    return board.abi.ra8_board_uart_console_write(data, len);
}
const ra8_board_uart_console_flush = board.console.flush;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;

var nor_flash_state = lx.LxNorFlash{};
var index_state: [rcs_index_cap]demo.Ra8CacheStoreEntry = @splat(demo.Ra8CacheStoreEntry{});
var staging_state: [rcs_staging_bytes]u8 = @splat(0);
var scratch_state: [rcs_scratch_bytes]u8 = @splat(0);

fn panicHalt() noreturn {
    _ = ra8_board_uart_console_flush();
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = rcs_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn rcsPrint(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn rcsPrintU32(val_in: u32) void {
    var value = val_in;
    var buf: [rcs_u32_buf_size]u8 = undefined;
    var i: usize = buf.len;
    if (value == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (value != 0 and i > 0) {
            i -= 1;
            buf[i] = @intCast('0' + (value % 10));
            value /= 10;
        }
    }
    rcsPrint(buf[i..]);
}

fn rcsReport(rc: u16, res: *const demo.CacheStoreDemoResult) void {
    if (rc == k_ra8_ok and res.status == demo.k_status_ok) {
        rcsPrint("[rcs] cache_store demo PASS survivors=");
        rcsPrintU32(res.survivors);
        rcsPrint(" evicted_gone=");
        rcsPrintU32(if (res.evicted_stayed_gone) 1 else 0);
        rcsPrint(" pin=");
        rcsPrintU32(if (res.pin_survived) 1 else 0);
        rcsPrint("\r\n");
        return;
    }
    rcsPrint("[rcs] cache_store demo FAIL stage=");
    rcsPrintU32(res.last_stage);
    rcsPrint(" status=");
    rcsPrintU32(res.status);
    rcsPrint("\r\n");
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    lx.lx_nor_ram_wipe();

    const cfg = demo.CacheStoreDemoCfg{
        .nor_flash = &nor_flash_state,
        .nor_driver_init = lx.lx_nor_ram_init,
        .index = &index_state,
        .staging = &staging_state,
        .scratch = &scratch_state,
        .staging_bytes = rcs_staging_bytes,
        .scratch_bytes = rcs_scratch_bytes,
        .logical_sectors = rcs_logical_sectors,
        .index_cap = rcs_index_cap,
    };
    var res = demo.CacheStoreDemoResult{};
    const rc = demo.cache_store_demo_run(&cfg, &res);
    rcsReport(rc, &res);
    _ = ra8_board_uart_console_flush();

    while (true) {
        ra8_delay_ms(rcs_reemit_ms);
        rcsReport(rc, &res);
    }
}
