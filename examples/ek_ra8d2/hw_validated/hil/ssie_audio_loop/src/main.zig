//! SSIE I2S internal-loopback audio integrity demo for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_ssie_role_controller: u8 = 1;
const k_ra8_ssie_format_i2s: u8 = 0;
const k_ra8_ssie_dwl_16: u8 = 1;
const k_ra8_ssie_swl_32: u8 = 3;
const k_ra8_ssie_bclk_div_32: u8 = 5;
const k_ra8_ssie_dir_tx_rx: u8 = 3;

const k_ssie_loop_baud: u32 = 115200;
const k_ssie_loop_channel: u8 = 0;
const k_ssie_loop_tx_threshold: u8 = 4;
const k_ssie_loop_rx_threshold: u8 = 4;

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
extern fn ra8_ssie_init(channel: u8, cfg: *const SsieCfg) callconv(.c) u16;
extern fn ra8_ssie_start(channel: u8, dir: u8) callconv(.c) u16;
extern fn ra8_ssie_write_sample(channel: u8, sample: u32) callconv(.c) u16;
extern fn ra8_ssie_stop(channel: u8) callconv(.c) u16;
extern fn ra8_ssie_deinit(channel: u8) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;

const s_log_msg = "ssie: loop ok\r\n";
const s_pattern = [16]u32{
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
    const cfg = BringupCfg{ .console_baud = k_ssie_loop_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn runLoop() u16 {
    const cfg = SsieCfg{
        .role = k_ra8_ssie_role_controller,
        .format = k_ra8_ssie_format_i2s,
        .data_word = k_ra8_ssie_dwl_16,
        .system_word = k_ra8_ssie_swl_32,
        .bclk_div = k_ra8_ssie_bclk_div_32,
        .use_gpt_clk = false,
        .long_frame = true,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = true,
        .tx_threshold = k_ssie_loop_tx_threshold,
        .rx_threshold = k_ssie_loop_rx_threshold,
    };
    var err = ra8_ssie_init(k_ssie_loop_channel, &cfg);
    if (err != k_ra8_ok) return err;
    err = ra8_ssie_start(k_ssie_loop_channel, k_ra8_ssie_dir_tx_rx);
    if (err != k_ra8_ok) return err;
    for (s_pattern) |sample| {
        err = ra8_ssie_write_sample(k_ssie_loop_channel, sample);
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (runLoop() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_write(s_log_msg.ptr, s_log_msg.len) != k_ra8_ok) panicHalt();
    _ = ra8_ssie_stop(k_ssie_loop_channel);
    _ = ra8_ssie_deinit(k_ssie_loop_channel);
    while (true) {
        asm volatile ("wfi");
    }
}
