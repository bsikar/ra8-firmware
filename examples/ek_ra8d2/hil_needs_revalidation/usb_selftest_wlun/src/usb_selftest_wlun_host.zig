const console = @import("usb_selftest_wlun_console.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 0x104;
const k_ra8_err_invalid_size: u16 = 0x105;

const k_ra8_usb_speed_hs: u8 = 1;
const k_ra8_board_led2: u8 = 1;

const k_wlun_boot_wait_ticks: u32 = 500;
const k_wlun_retry_ticks: u32 = 3000;
const k_wlun_idle_ticks: u32 = 50;
const k_wlun_hex_chars_u16: u8 = 4;

const k_wlun_count: u32 = 1;
const k_wlun_sectors: u32 = 64;
const k_wlun_block_size: u32 = 512;
const k_wlun_burst_blocks: u32 = 8;
const k_wlun_burst_bytes: u32 = 4096;
const k_wlun_no_mismatch: u32 = 0xFFFFFFFF;
const k_wlun_mismatch_lun_shift: u5 = 24;

const k_wlun_phase_init: u32 = 1;
const k_wlun_phase_enum: u32 = 2;
const k_wlun_phase_verify: u32 = 3;
const k_wlun_phase_pass: u32 = 4;

const Ra8UsbHmscDevice = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    max_lun: u8 = 0,
    interface_number: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

comptime {
    if (@sizeOf(Ra8UsbHmscDevice) != 14) @compileError("Ra8UsbHmscDevice size mismatch");
    if (@offsetOf(Ra8UsbHmscDevice, "max_lun") != 3) @compileError("max_lun offset mismatch");
    if (@offsetOf(Ra8UsbHmscDevice, "product_id") != 12) @compileError("product_id offset mismatch");
}

extern fn ra8_usb_hmsc_init(speed: u8) callconv(.c) u16;
extern fn ra8_usb_hmsc_close() callconv(.c) u16;
extern fn ra8_usb_hmsc_enumerate(device: *Ra8UsbHmscDevice) callconv(.c) u16;
extern fn ra8_usb_hmsc_read_capacity(lun: u8, block_count: *u32, block_size: *u32) callconv(.c) u16;
extern fn ra8_usb_hmsc_write10(lun: u8, lba: u32, block_count: u16, buf: [*]const u8) callconv(.c) u16;
extern fn ra8_usb_hmsc_read10(lun: u8, lba: u32, block_count: u16, buf: [*]u8) callconv(.c) u16;
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
extern fn _tx_thread_sleep(timer_input: u32) callconv(.c) u32;

export var s_dbg_phase: u32 = 0;
export var s_dbg_luns_ok: u32 = 0;
export var s_dbg_max_lun: u32 = 0;
export var s_dbg_mismatch: u32 = k_wlun_no_mismatch;
export var s_dbg_pass_count: u32 = 0;

var s_wbuf: [k_wlun_burst_bytes]u8 = @splat(0);
var s_burst: [k_wlun_burst_bytes]u8 = @splat(0);
var s_expect: [k_wlun_block_size]u8 = @splat(0);

fn setVolatile(ptr: *u32, val: u32) void {
    const vp: *volatile u32 = ptr;
    vp.* = val;
}

fn wlunWriteDisk(lun: u32) u16 {
    var blk: u32 = 0;
    while (blk < k_wlun_sectors) : (blk += k_wlun_burst_blocks) {
        var s: u32 = 0;
        while (s < k_wlun_burst_blocks) : (s += 1) {
            console.wlun_pattern_fill(lun, blk + s, @ptrCast(&s_wbuf[s * k_wlun_block_size]));
        }
        const err = ra8_usb_hmsc_write10(@intCast(lun), blk, @intCast(k_wlun_burst_blocks), &s_wbuf);
        if (err != k_ra8_ok) {
            _ = console.wlun_print_fail("WRITE(10)", err);
            return err;
        }
    }
    return k_ra8_ok;
}

fn wlunVerifyOne(lun: u32) u16 {
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var err = ra8_usb_hmsc_read_capacity(@intCast(lun), &block_count, &block_size);
    if (err != k_ra8_ok) {
        _ = console.wlun_print_fail("read_capacity", err);
        return err;
    }
    if (block_count != k_wlun_sectors) {
        _ = console.wlun_print_fail("capacity mismatch", k_ra8_err_invalid_size);
        return k_ra8_err_invalid_size;
    }
    var blk: u32 = 0;
    while (blk < k_wlun_sectors) : (blk += k_wlun_burst_blocks) {
        err = ra8_usb_hmsc_read10(@intCast(lun), blk, @intCast(k_wlun_burst_blocks), &s_burst);
        if (err != k_ra8_ok) {
            _ = console.wlun_print_fail("READ(10)", err);
            return err;
        }
        var s: u32 = 0;
        while (s < k_wlun_burst_blocks) : (s += 1) {
            console.wlun_pattern_fill(lun, blk + s, &s_expect);
            const boff = s * k_wlun_block_size;
            var j: u32 = 0;
            while (j < k_wlun_block_size) : (j += 1) {
                if (s_burst[boff + j] != s_expect[j]) {
                    setVolatile(&s_dbg_mismatch, (lun << k_wlun_mismatch_lun_shift) | (blk + s));
                    _ = console.wlun_print_fail("LUN data mismatch", k_ra8_err_invalid_state);
                    return k_ra8_err_invalid_state;
                }
            }
        }
    }
    return k_ra8_ok;
}

fn wlunPrintLunOk(lun: u32) u16 {
    var err = console.wlun_print("ra8d2 wlun: LUN ");
    if (err != k_ra8_ok) return err;
    err = console.wlun_print_dec(lun);
    if (err != k_ra8_ok) return err;
    return console.wlun_print(" OK (64 sectors, write+read verified)\r\n");
}

fn wlunHostEnumerate(device: *Ra8UsbHmscDevice) u16 {
    setVolatile(&s_dbg_phase, k_wlun_phase_enum);
    var err = ra8_usb_hmsc_enumerate(device);
    if (err != k_ra8_ok) {
        _ = console.wlun_print_fail("enumerate", err);
        _ = ra8_usb_hmsc_close();
        return err;
    }
    const max_lun_val: u32 = device.max_lun;
    setVolatile(&s_dbg_max_lun, max_lun_val);
    err = console.wlun_print("ra8d2 wlun: enumerated pid=0x");
    if (err != k_ra8_ok) return err;
    err = console.wlun_print_hex(device.product_id, k_wlun_hex_chars_u16);
    if (err != k_ra8_ok) return err;
    err = console.wlun_print(", GET_MAX_LUN=");
    if (err != k_ra8_ok) return err;
    err = console.wlun_print_dec(max_lun_val);
    if (err != k_ra8_ok) return err;
    return console.wlun_print("\r\n");
}

fn wlunHostPass() u16 {
    setVolatile(&s_dbg_phase, k_wlun_phase_init);
    var err = console.wlun_print("ra8d2 wlun: host up on USB-HS, probing the loop...\r\n");
    if (err != k_ra8_ok) return err;
    err = ra8_usb_hmsc_init(k_ra8_usb_speed_hs);
    if (err != k_ra8_ok) {
        _ = console.wlun_print_fail("host init", err);
        return err;
    }

    var device: Ra8UsbHmscDevice = .{};
    err = wlunHostEnumerate(&device);
    if (err != k_ra8_ok) return err;

    setVolatile(&s_dbg_phase, k_wlun_phase_verify);
    setVolatile(&s_dbg_luns_ok, 0);
    var lun: u32 = 0;
    while (lun < k_wlun_count) : (lun += 1) {
        err = wlunWriteDisk(lun);
        if (err != k_ra8_ok) {
            _ = ra8_usb_hmsc_close();
            return err;
        }
        err = wlunVerifyOne(lun);
        if (err != k_ra8_ok) {
            _ = ra8_usb_hmsc_close();
            return err;
        }
        const vp: *volatile u32 = &s_dbg_luns_ok;
        vp.* += 1;
        err = wlunPrintLunOk(lun);
        if (err != k_ra8_ok) return err;
    }

    setVolatile(&s_dbg_phase, k_wlun_phase_pass);
    const pp: *volatile u32 = &s_dbg_pass_count;
    pp.* += 1;
    err = console.wlun_print("ra8d2 wlun: USB SELFTEST WRITABLE-LUN PASS\r\n");
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_on(k_ra8_board_led2);
    return k_ra8_ok;
}

pub export fn wlun_host_worker(arg: u32) callconv(.c) void {
    _ = arg;
    _ = _tx_thread_sleep(k_wlun_boot_wait_ticks);
    while (true) {
        if (wlunHostPass() == k_ra8_ok) {
            break;
        }
        _ = _tx_thread_sleep(k_wlun_retry_ticks);
    }
    while (true) {
        _ = _tx_thread_sleep(k_wlun_idle_ticks);
    }
}
