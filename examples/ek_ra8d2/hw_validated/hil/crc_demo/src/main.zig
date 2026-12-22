const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 0x204;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_crc_poly_32_ieee802_3: u8 = 4;

const k_crc_demo_baud: u32 = 115200;
const k_crc_demo_period_ms: u32 = 1000;
const k_crc_demo_sw_poly_rev: u32 = 0xEDB88320;
const k_crc_demo_sw_init: u32 = 0xFFFFFFFF;
const k_crc_demo_sw_xor_out: u32 = 0xFFFFFFFF;

const k_payload = [_]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
};

const s_prefix = "crc: hw=";
const s_sw_tag = " sw=";
const s_ok_tag = " match=Y\r\n";
const s_bad_tag = " match=N\r\n";
const s_pass_msg = "crc: selftest PASS\r\n";

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_crc_init(poly: u8) callconv(.c) u16;
extern fn ra8_crc_reset() callconv(.c) void;
extern fn ra8_crc_compute(data: [*]const u8, len: u32, out_crc: *u32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn nibbleToHex(nibble: u8) u8 {
    const n = nibble & 0x0F;
    if (n < 10) return '0' + n;
    return 'a' + (n - 10);
}

fn wordToHex(v: u32, dst: *[8]u8) void {
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        dst[i] = nibbleToHex(@truncate(v >> shift));
    }
}

fn swCrc32(data: []const u8) u32 {
    var crc: u32 = k_crc_demo_sw_init;
    for (data) |byte| {
        crc ^= byte;
        var b: u8 = 0;
        while (b < 8) : (b += 1) {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ k_crc_demo_sw_poly_rev;
            } else {
                crc >>= 1;
            }
        }
    }
    return crc ^ k_crc_demo_sw_xor_out;
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = k_crc_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (ra8_crc_init(k_ra8_crc_poly_32_ieee802_3) != k_ra8_ok) panicHalt();
}

fn oneIter(out_match: *u8) u16 {
    var hw: u32 = 0;
    ra8_crc_reset();
    if (ra8_crc_compute(&k_payload, k_payload.len, &hw) != k_ra8_ok) return k_ra8_err_hw_error;
    const sw = swCrc32(&k_payload);

    var hwhex: [8]u8 = undefined;
    var swhex: [8]u8 = undefined;
    wordToHex(hw, &hwhex);
    wordToHex(sw, &swhex);

    _ = ra8_board_uart_console_write(s_prefix.ptr, s_prefix.len);
    _ = ra8_board_uart_console_write(&hwhex, hwhex.len);
    _ = ra8_board_uart_console_write(s_sw_tag.ptr, s_sw_tag.len);
    _ = ra8_board_uart_console_write(&swhex, swhex.len);
    out_match.* = if (hw == sw) 1 else 0;
    if (out_match.* != 0) {
        _ = ra8_board_uart_console_write(s_ok_tag.ptr, s_ok_tag.len);
        _ = ra8_board_uart_console_write(s_pass_msg.ptr, s_pass_msg.len);
        return k_ra8_ok;
    }
    _ = ra8_board_uart_console_write(s_bad_tag.ptr, s_bad_tag.len);
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    while (true) {
        var match: u8 = 0;
        if (oneIter(&match) != k_ra8_ok) break;
        const led = if (match != 0) k_ra8_board_led1 else k_ra8_board_led2;
        _ = ra8_board_led_toggle(led);
        ra8_delay_ms(k_crc_demo_period_ms);
    }
    panicHalt();
}
