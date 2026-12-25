const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_hw_error: u16 = 0x204;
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

extern fn ra8_crc_reset() callconv(.c) void;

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
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = k_crc_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_crc_init(k_ra8_crc_poly_32_ieee802_3) != k_ra8_ok) panicHalt();
}

fn oneIter(out_match: *u8) u16 {
    var hw: u32 = 0;
    ra8_crc_reset();
    if (hal.abi.ra8_crc_compute(&k_payload, k_payload.len, &hw) != k_ra8_ok) return k_ra8_err_hw_error;
    const sw = swCrc32(&k_payload);

    var hwhex: [8]u8 = undefined;
    var swhex: [8]u8 = undefined;
    wordToHex(hw, &hwhex);
    wordToHex(sw, &swhex);

    _ = board.console.write(s_prefix);
    _ = board.console.write(&hwhex);
    _ = board.console.write(s_sw_tag);
    _ = board.console.write(&swhex);
    out_match.* = if (hw == sw) 1 else 0;
    if (out_match.* != 0) {
        _ = board.console.write(s_ok_tag);
        _ = board.console.write(s_pass_msg);
        return k_ra8_ok;
    }
    _ = board.console.write(s_bad_tag);
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var match: u8 = 0;
        if (oneIter(&match) != k_ra8_ok) break;
        const led = if (match != 0) board.leds.led1 else board.leds.led2;
        _ = board.leds.toggle(led);
        core.time.delayMs(k_crc_demo_period_ms);
    }
    panicHalt();
}
