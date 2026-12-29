//! SSIE I2S internal-loopback audio integrity demo for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_ssie_role_controller: u8 = 1;
const ra8_ssie_format_i2s: u8 = 0;
const ra8_ssie_dwl_16: u8 = 1;
const ra8_ssie_swl_32: u8 = 3;
const ra8_ssie_bclk_div_32: u8 = 5;
const ra8_ssie_dir_tx_rx: u8 = 3;

const ssie_loop_baud: u32 = 115200;
const ssie_loop_channel: u8 = 0;
const ssie_loop_tx_threshold: u8 = 4;
const ssie_loop_rx_threshold: u8 = 4;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const SsieCfg = extern struct {
    role: u8 = 0,
    format: u8 = 0,
    data_word: u8 = 0,
    system_word: u8 = 0,
    bclk_div: u8 = 0,
    use_gpt_clk: bool = false,
    long_frame: bool = false,
    bckp_rising: bool = false,
    lrckp_low: bool = false,
    spdp_high: bool = false,
    byte_swap: bool = false,
    lr_continue: bool = false,
    bck_idle_stop: bool = false,
    enable_aucke: bool = false,
    tx_threshold: u8 = 0,
    rx_threshold: u8 = 0,
};

comptime {
    if (@sizeOf(SsieCfg) != 16) @compileError("SsieCfg size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_ssie_init = hal.abi.ra8_ssie_init;
fn ra8_ssie_start(channel: u8, dir: u8) u16 {
    return hal.abi.ra8_ssie_start(channel, dir);
}
fn ra8_ssie_write_sample(channel: u8, sample: u32) u16 {
    return hal.abi.ra8_ssie_write_sample(channel, sample);
}
fn ra8_ssie_stop(channel: u8) u16 {
    return hal.abi.ra8_ssie_stop(channel);
}
fn ra8_ssie_deinit(channel: u8) u16 {
    return hal.abi.ra8_ssie_deinit(channel);
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;

const log_msg = "ssie: loop ok\r\n";
const pattern = [16]u32{
    0x00000000, 0x30FB0000, 0x5A820000, 0x76410000,
    0x7FFF0000, 0x76410000, 0x5A820000, 0x30FB0000,
    0x00000000, 0xCF050000, 0xA57E0000, 0x89BF0000,
    0x80010000, 0x89BF0000, 0xA57E0000, 0xCF050000,
};

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = ssie_loop_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != ok) panicHalt();
}

fn runLoop() u16 {
    const cfg = SsieCfg{
        .role = ra8_ssie_role_controller,
        .format = ra8_ssie_format_i2s,
        .data_word = ra8_ssie_dwl_16,
        .system_word = ra8_ssie_swl_32,
        .bclk_div = ra8_ssie_bclk_div_32,
        .use_gpt_clk = false,
        .long_frame = true,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = true,
        .tx_threshold = ssie_loop_tx_threshold,
        .rx_threshold = ssie_loop_rx_threshold,
    };
    var err = ra8_ssie_init(ssie_loop_channel, &cfg);
    if (err != ok) return err;
    err = ra8_ssie_start(ssie_loop_channel, ra8_ssie_dir_tx_rx);
    if (err != ok) return err;
    for (pattern) |sample| {
        err = ra8_ssie_write_sample(ssie_loop_channel, sample);
        if (err != ok) return err;
    }
    return ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (runLoop() != ok) panicHalt();
    if (ra8_board_uart_console_write(log_msg.ptr, log_msg.len) != ok) panicHalt();
    _ = ra8_ssie_stop(ssie_loop_channel);
    _ = ra8_ssie_deinit(ssie_loop_channel);
    while (true) {
        asm volatile ("wfi");
    }
}
