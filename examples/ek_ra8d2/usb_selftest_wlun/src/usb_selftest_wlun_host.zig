const core = @import("fw_core");
const board = @import("ra8_board");
const usb_types = @import("usb_types");
const console = @import("usb_selftest_wlun_console.zig");
const usb_host = @import("example_helpers").usb_host_compat;

const invalid_state: u16 = 0x104;
const invalid_size: u16 = 0x105;

const ra8_usb_speed_hs: u8 = 1;
const ra8_board_led2: u8 = 1;

const wlun_boot_wait_ticks: u32 = 500;
const wlun_retry_ticks: u32 = 3000;
const wlun_idle_ticks: u32 = 50;
const wlun_hex_chars_u16: u8 = 4;

const wlun_count: u32 = 1;
const wlun_sectors: u32 = 64;
const wlun_block_size: u32 = 512;
const wlun_burst_blocks: u32 = 8;
const wlun_burst_bytes: u32 = 4096;
const wlun_no_mismatch: u32 = 0xFFFFFFFF;
const wlun_mismatch_lun_shift: u5 = 24;

const wlun_phase_init: u32 = 1;
const wlun_phase_enum: u32 = 2;
const wlun_phase_verify: u32 = 3;
const wlun_phase_pass: u32 = 4;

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

export var s_dbg_phase: u32 = 0;
export var s_dbg_luns_ok: u32 = 0;
export var s_dbg_max_lun: u32 = 0;
export var s_dbg_mismatch: u32 = wlun_no_mismatch;
export var s_dbg_pass_count: u32 = 0;

var wbuf: [wlun_burst_bytes]u8 = @splat(0);
var burst: [wlun_burst_bytes]u8 = @splat(0);
var expect: [wlun_block_size]u8 = @splat(0);

fn setVolatile(ptr: *u32, val: u32) void {
    const vp: *volatile u32 = ptr;
    vp.* = val;
}

fn wlunWriteDisk(lun: u32) u16 {
    var blk: u32 = 0;
    while (blk < wlun_sectors) : (blk += wlun_burst_blocks) {
        var s: u32 = 0;
        while (s < wlun_burst_blocks) : (s += 1) {
            console.wlun_pattern_fill(lun, blk + s, @ptrCast(&wbuf[s * wlun_block_size]));
        }
        const err = usb_host.ra8_usb_hmsc_write10(@intCast(lun), blk, @intCast(wlun_burst_blocks), &wbuf);
        if (err != core.err.ok) {
            _ = console.wlun_print_fail("WRITE(10)", err);
            return err;
        }
    }
    return core.err.ok;
}

fn wlunVerifyOne(lun: u32) u16 {
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var err = usb_host.ra8_usb_hmsc_read_capacity(@intCast(lun), &block_count, &block_size);
    if (err != core.err.ok) {
        _ = console.wlun_print_fail("read_capacity", err);
        return err;
    }
    if (block_count != wlun_sectors) {
        _ = console.wlun_print_fail("capacity mismatch", invalid_size);
        return invalid_size;
    }
    var blk: u32 = 0;
    while (blk < wlun_sectors) : (blk += wlun_burst_blocks) {
        err = usb_host.ra8_usb_hmsc_read10(@intCast(lun), blk, @intCast(wlun_burst_blocks), &burst);
        if (err != core.err.ok) {
            _ = console.wlun_print_fail("READ(10)", err);
            return err;
        }
        var s: u32 = 0;
        while (s < wlun_burst_blocks) : (s += 1) {
            console.wlun_pattern_fill(lun, blk + s, &expect);
            const boff = s * wlun_block_size;
            var j: u32 = 0;
            while (j < wlun_block_size) : (j += 1) {
                if (burst[boff + j] != expect[j]) {
                    setVolatile(&s_dbg_mismatch, (lun << wlun_mismatch_lun_shift) | (blk + s));
                    _ = console.wlun_print_fail("LUN data mismatch", invalid_state);
                    return invalid_state;
                }
            }
        }
    }
    return core.err.ok;
}

fn wlunPrintLunOk(lun: u32) u16 {
    var err = console.wlun_print("ra8d2 wlun: LUN ");
    if (err != core.err.ok) return err;
    err = console.wlun_print_dec(lun);
    if (err != core.err.ok) return err;
    return console.wlun_print(" OK (64 sectors, write+read verified)\r\n");
}

fn wlunHostEnumerate(device: *Ra8UsbHmscDevice) u16 {
    setVolatile(&s_dbg_phase, wlun_phase_enum);
    var err = usb_host.ra8_usb_hmsc_enumerate(@ptrCast(device));
    if (err != core.err.ok) {
        _ = console.wlun_print_fail("enumerate", err);
        _ = usb_host.ra8_usb_hmsc_close();
        return err;
    }
    const max_lun_val: u32 = device.max_lun;
    setVolatile(&s_dbg_max_lun, max_lun_val);
    err = console.wlun_print("ra8d2 wlun: enumerated pid=0x");
    if (err != core.err.ok) return err;
    err = console.wlun_print_hex(device.product_id, wlun_hex_chars_u16);
    if (err != core.err.ok) return err;
    err = console.wlun_print(", GET_MAX_LUN=");
    if (err != core.err.ok) return err;
    err = console.wlun_print_dec(max_lun_val);
    if (err != core.err.ok) return err;
    return console.wlun_print("\r\n");
}

fn wlunHostPass() u16 {
    setVolatile(&s_dbg_phase, wlun_phase_init);
    var err = console.wlun_print("ra8d2 wlun: host up on USB-HS, probing the loop...\r\n");
    if (err != core.err.ok) return err;
    err = usb_host.ra8_usb_hmsc_init(ra8_usb_speed_hs);
    if (err != core.err.ok) {
        _ = console.wlun_print_fail("host init", err);
        return err;
    }

    var device: Ra8UsbHmscDevice = .{};
    err = wlunHostEnumerate(&device);
    if (err != core.err.ok) return err;

    setVolatile(&s_dbg_phase, wlun_phase_verify);
    setVolatile(&s_dbg_luns_ok, 0);
    var lun: u32 = 0;
    while (lun < wlun_count) : (lun += 1) {
        err = wlunWriteDisk(lun);
        if (err != core.err.ok) {
            _ = usb_host.ra8_usb_hmsc_close();
            return err;
        }
        err = wlunVerifyOne(lun);
        if (err != core.err.ok) {
            _ = usb_host.ra8_usb_hmsc_close();
            return err;
        }
        const vp: *volatile u32 = &s_dbg_luns_ok;
        vp.* += 1;
        err = wlunPrintLunOk(lun);
        if (err != core.err.ok) return err;
    }

    setVolatile(&s_dbg_phase, wlun_phase_pass);
    const pp: *volatile u32 = &s_dbg_pass_count;
    pp.* += 1;
    err = console.wlun_print("ra8d2 wlun: USB SELFTEST WRITABLE-LUN PASS\r\n");
    if (err != core.err.ok) return err;
    _ = board.leds.on(board.leds.led2);
    return core.err.ok;
}

pub fn wlun_host_worker(arg: u32) callconv(.c) void {
    _ = arg;
    _ = usb_types._tx_thread_sleep(wlun_boot_wait_ticks);
    while (true) {
        if (wlunHostPass() == core.err.ok) {
            break;
        }
        _ = usb_types._tx_thread_sleep(wlun_retry_ticks);
    }
    while (true) {
        _ = usb_types._tx_thread_sleep(wlun_idle_ticks);
    }
}
