//! SPI_B internal-loopback HIL test for the EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_spi_mode_0: u8 = 0;

const k_spi_demo_baud: u32 = 115200;
const k_spi_demo_period_ms: u32 = 1000;
const k_spi_demo_spi_baud_hz: u32 = 1000000;
const k_spi_demo_spi_channel: u8 = 0;
const k_spi_demo_pattern_len: u8 = 16;
const k_spi_demo_pattern_base: u8 = 0xA0;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const SpiCfg = extern struct { baud_hz: u32 = 0, pclka_hz: u32 = 0, mode: u8 = 0, lsb_first: bool = false, loopback: bool = false };

comptime {
    if (@sizeOf(SpiCfg) != 12) @compileError("SpiCfg size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
const ra8_board_uart_console_init = board.console.init;
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_board_led_init = board.leds.init;
const ra8_board_led_on = board.leds.on;
const ra8_board_led_toggle = board.leds.toggle;
inline fn ra8_spi_init(channel: u8, cfg: *const SpiCfg) u16 {
    return hal.abi.ra8_spi_init(channel, @ptrCast(@alignCast(cfg)));
}
const ra8_spi_xfer8 = hal.abi.ra8_spi_xfer8;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;

const s_msg_pass = "spi: pass\r\n";
const s_msg_fail = "spi: FAIL\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_spi_demo_baud) != k_ra8_ok) panicHalt();
    const spi_cfg = SpiCfg{
        .baud_hz = k_spi_demo_spi_baud_hz,
        .pclka_hz = bringup_out.pclka_hz,
        .mode = k_ra8_spi_mode_0,
        .lsb_first = false,
        .loopback = true,
    };
    if (ra8_spi_init(k_spi_demo_spi_channel, &spi_cfg) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

fn roundTripOk() bool {
    var i: u8 = 0;
    while (i < k_spi_demo_pattern_len) : (i += 1) {
        const tx = k_spi_demo_pattern_base + i;
        var rx: u8 = 0;
        if (ra8_spi_xfer8(k_spi_demo_spi_channel, tx, &rx) != k_ra8_ok) return false;
        if (rx != tx) return false;
    }
    return true;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    while (true) {
        const ok = roundTripOk();
        const msg = if (ok) s_msg_pass else s_msg_fail;
        if (!ok) _ = ra8_board_led_on(k_ra8_board_led2);
        _ = ra8_board_uart_console_write(msg.ptr, msg.len);
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_spi_demo_period_ms);
    }
    panicHalt();
}
