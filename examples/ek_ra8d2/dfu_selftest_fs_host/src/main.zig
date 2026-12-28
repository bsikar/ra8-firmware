const core = @import("fw_core");
const example_helpers = @import("example_helpers");
const ux_dcd = @import("ux_dcd_ra8_usb");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const dfu = @import("ra8_dfu");
const dfu_dev = @import("ra8_dfu_device");

const Ra8Err = core.err.Err;
const k_ra8_ok: Ra8Err = core.err.ok;
const k_ra8_err_invalid_arg: Ra8Err = core.err.invalid_arg;

const Ra8UsbSpeed = u8;
const k_ra8_usb_speed_fs: Ra8UsbSpeed = 0;
const k_ra8_usb_speed_hs: Ra8UsbSpeed = 1;

const Ra8DfuSlot = u8;
const k_ra8_dfu_slot_b: Ra8DfuSlot = 1;

const k_ra8_board_usbhs_pin_vbus: u16 = 0x0408;
const k_ra8_board_usbfs_pin_vbus: u16 = 0x0407;
const k_ra8_board_usbfs_pin_vbusen: u16 = 0x0500;
const k_ra8_board_usbfs_pin_dp: u16 = 0x080E;
const k_ra8_board_usbfs_pin_dm: u16 = 0x080F;

const Ra8Psel = u8;
const k_ra8_psel_usb_fs: Ra8Psel = 0x13;
const k_ra8_psel_usb_hs: Ra8Psel = 0x14;

const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;
const k_ra8_usb_class_dfu: u8 = 4;

const tx_thread_size: u32 = 176;
const tx_no_time_slice_val: u32 = 0;
const tx_auto_start_val: u32 = 1;

const Ra8UsbDescDevice = extern struct {
    vid: u16,
    pid: u16,
    bcd_device: u16,
    manufacturer: ?[*:0]const u8,
    product: ?[*:0]const u8,
    serial: ?[*:0]const u8,
    langid: u16,
    max_power_ma: u16,
    self_powered: bool,
    remote_wakeup: bool,
};

const Ra8UsbDescDfu = extern struct {
    can_download: bool,
    can_upload: bool,
    manifestation_tolerant: bool,
    will_detach: bool,
    dfu_mode: bool,
    detach_timeout_ms: u16,
    transfer_bytes: u16,
    bcd_dfu: u16,
};

const Ra8UsbClass = extern struct {
    kind: u8,
    _pad0: u8 = 0,
    dfu: Ra8UsbDescDfu,
};

const Ra8UsbDeviceCfg = extern struct {
    desc: *const Ra8UsbDescDevice,
    classes: *const Ra8UsbClass,
    class_count: u8,
};

const Ra8UsbDeviceFrameworks = extern struct {
    device: [*]u8,
    device_cap: u32,
    device_len: u32 = 0,
    strings: [*]u8,
    strings_cap: u32,
    strings_len: u32 = 0,
    langid: [*]u8,
    langid_cap: u32,
    langid_len: u32 = 0,
};

const Ra8DfuHostResult = extern struct {
    pid: u32 = 0,
    blocks_ok: u32 = 0,
    mismatch: u32 = 0,
    last_err: Ra8Err = 0,
};

const ux_dcd_ra8_usb_irq_reenable = ux_dcd.ux_dcd_ra8_usb_irq_reenable;
const ra8_dfu_device_set_target = dfu_dev.setTarget;
const ra8_dfu_device_start = dfu_dev.start;
const ra8_dfu_device_worker_step = dfu_dev.workerStep;
const dfu_thread_stack: u32 = 4096;
const dfu_host_stack: u32 = 8192;
const dfu_usbx_pool_bytes: u32 = 32768;
const dfu_idle_ticks: u32 = 50;
const dfu_boot_wait_ticks: u32 = 500;
const dfu_retry_ticks: u32 = 3000;
const dfu_baud: u32 = 115200;
const dfu_print_cap: u32 = 160;
const dfu_dev_priority: u32 = 8;
const dfu_host_priority: u32 = 24;

const dfu_hex_chars_u16: u8 = 4;
const dfu_hex_chars_u32: u8 = 8;
const dfu_dec_chars_u32: usize = 10;
const dfu_nibble_bits: u5 = 4;
const dfu_hex_digit_split: u8 = 10;
const dfu_nibble_mask: u32 = 0xF;
const dfu_dec_radix: u32 = 10;

const dfu_xfer_size: usize = 64;
const dfu_blocks: usize = 8;
const dfu_image_bytes: usize = 512;
const dfu_no_mismatch: u32 = 0xFFFFFFFF;
const dfu_pat_blk_mul: u32 = 131;
const dfu_pat_idx_mul: u32 = 7;
const dfu_pat_bias: u32 = 0xA5;
const dfu_byte_mask: u32 = 0xFF;

const dfu_phase_init: u32 = 1;
const dfu_phase_download: u32 = 3;
const dfu_phase_pass: u32 = 5;

const demo_usb_dev = Ra8UsbDescDevice{
    .vid = 0x1209,
    .pid = 0x0019,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 DFU",
    .serial = "00000019",
    .langid = 0,
    .max_power_ma = 100,
    .self_powered = false,
    .remote_wakeup = false,
};

const demo_usb_dfu = Ra8UsbDescDfu{
    .can_download = true,
    .can_upload = true,
    .manifestation_tolerant = true,
    .will_detach = false,
    .dfu_mode = true,
    .detach_timeout_ms = 255,
    .transfer_bytes = 64,
    .bcd_dfu = 0x0110,
};

var tx_kernel_up: bool = false;
var device_thread: [tx_thread_size]u8 align(4) = @splat(0);
var device_stack: [dfu_thread_stack]u8 align(8) = @splat(0);
var host_thread: [tx_thread_size]u8 align(4) = @splat(0);
var host_stack: [dfu_host_stack]u8 align(8) = @splat(0);
var usbx_pool: [dfu_usbx_pool_bytes]u8 align(8) = @splat(0);
var dfu_image: [dfu_image_bytes]u8 = @splat(0);

var dbg_phase: u32 = 0;
var dbg_pid: u32 = 0;
var dbg_pass_count: u32 = 0;
var dbg_blocks_ok: u32 = 0;
var dbg_mismatch: u32 = dfu_no_mismatch;
var dbg_dev_step: u32 = 0;
var dbg_host_err: u32 = 0;

var device_framework: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var string_framework_len: u32 = 0;
var language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var language_id_framework_len: u32 = 0;

var device_thread_name: [10:0]u8 = "dfu_device".*;
var host_thread_name: [8:0]u8 = "dfu_host".*;

export fn SysTick_Handler() callconv(.c) void {
    core.time.onTick();
    if (@as(*const volatile bool, &tx_kernel_up).*) {
        example_helpers.usb_api._tx_timer_interrupt();
        ux_dcd_ra8_usb_irq_reenable();
    }
}

fn dfu_pattern_fill(block: u32, buf: [*]u8, len: u32) void {
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        buf[i] = @intCast(((block *% dfu_pat_blk_mul) +% (i *% dfu_pat_idx_mul) +% dfu_pat_bias) & dfu_byte_mask);
    }
}

fn dfu_usb_build_frameworks() Ra8Err {
    const function = Ra8UsbClass{
        .kind = k_ra8_usb_class_dfu,
        .dfu = demo_usb_dfu,
    };
    const cfg = Ra8UsbDeviceCfg{
        .desc = &demo_usb_dev,
        .classes = &function,
        .class_count = 1,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &device_framework,
        .device_cap = device_framework.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const composed = usb_pal.abi.ra8_usb_device_compose(&cfg, &fw);
    if (composed != k_ra8_ok) return composed;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn dfu_device_worker(arg: u32) callconv(.c) void {
    _ = arg;
    if (dfu_usb_build_frameworks() != k_ra8_ok) {
        dbg_host_err = k_ra8_err_invalid_arg;
        return;
    }
    ra8_dfu_device_set_target(k_ra8_dfu_slot_b);
    const e = ra8_dfu_device_start(
        k_ra8_usb_speed_hs,
        &usbx_pool,
        usbx_pool.len,
        &device_framework,
        device_framework_len,
        &string_framework,
        string_framework_len,
        &language_id_framework,
        language_id_framework_len,
    );
    if (e != k_ra8_ok) {
        dbg_host_err = e;
        return;
    }
    dbg_dev_step = 4;
    while (true) {
        _ = ra8_dfu_device_worker_step();
        _ = example_helpers.usb_api._tx_thread_sleep(dfu_idle_ticks);
    }
}

fn dfu_nibble_to_hex(nibble: u32) u8 {
    if (nibble < dfu_hex_digit_split) {
        return '0' + @as(u8, @intCast(nibble));
    }
    return 'A' + @as(u8, @intCast(nibble)) - dfu_hex_digit_split;
}

fn dfu_print(text: []const u8) Ra8Err {
    const len = @min(text.len, dfu_print_cap);
    return board.console.write(text[0..len]);
}

fn dfu_print_hex(value: u32, digits: u8) Ra8Err {
    var out: [dfu_hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > dfu_hex_chars_u32) dfu_hex_chars_u32 else digits;
    var i: u8 = 0;
    while (i < width) : (i += 1) {
        const shift: u5 = @intCast((width - 1 - i) * dfu_nibble_bits);
        out[i] = dfu_nibble_to_hex((value >> shift) & dfu_nibble_mask);
    }
    return board.console.write(out[0..width]);
}

fn dfu_print_dec(value: u32) Ra8Err {
    var rev: [dfu_dec_chars_u32]u8 = @splat(0);
    var out: [dfu_dec_chars_u32]u8 = @splat(0);
    var n: u32 = value;
    var count: usize = 0;
    if (n == 0) {
        rev[0] = '0';
        count = 1;
    } else {
        while (n > 0 and count < dfu_dec_chars_u32) : (count += 1) {
            rev[count] = '0' + @as(u8, @intCast(n % dfu_dec_radix));
            n /= dfu_dec_radix;
        }
    }
    for (0..count) |i| {
        out[i] = rev[count - 1 - i];
    }
    return board.console.write(out[0..count]);
}

fn dfu_print_fail(what: []const u8, err: Ra8Err) Ra8Err {
    var e = dfu_print("ra8d2 dfu: FAIL ");
    if (e != k_ra8_ok) return e;
    e = dfu_print(what);
    if (e != k_ra8_ok) return e;
    e = dfu_print(" err=0x");
    if (e != k_ra8_ok) return e;
    e = dfu_print_hex(err, dfu_hex_chars_u32);
    if (e != k_ra8_ok) return e;
    return dfu_print("\r\n");
}

fn dfu_host_pass() Ra8Err {
    dbg_phase = dfu_phase_init;
    var err = dfu_print("ra8d2 dfu: host up on USB-FS, probing the loop...\r\n");
    if (err != k_ra8_ok) return err;

    for (0..dfu_blocks) |b| {
        dfu_pattern_fill(@intCast(b), dfu_image[b * dfu_xfer_size ..].ptr, dfu_xfer_size);
    }

    dbg_phase = dfu_phase_download;
    var res = Ra8DfuHostResult{};
    err = dfu.abi.ra8_dfu_host_run(@fromBackingInt(k_ra8_usb_speed_fs), &dfu_image, dfu_image_bytes, @ptrCast(@alignCast(&res)));
    dbg_pid = res.pid;
    dbg_blocks_ok = res.blocks_ok;
    dbg_mismatch = res.mismatch;
    if (err != k_ra8_ok) {
        _ = dfu_print_fail("dfu round-trip", err);
        return err;
    }

    err = dfu_print("ra8d2 dfu: enumerated pid=0x");
    if (err == k_ra8_ok) err = dfu_print_hex(dbg_pid, dfu_hex_chars_u16);
    if (err == k_ra8_ok) err = dfu_print("\r\n");
    if (err != k_ra8_ok) return err;

    dbg_phase = dfu_phase_pass;
    dbg_pass_count += 1;
    err = dfu_print("ra8d2 dfu: ");
    if (err == k_ra8_ok) err = dfu_print_dec(dfu_blocks);
    if (err == k_ra8_ok) err = dfu_print(" blocks DFU-programmed to MRAM + verified -- USB SELFTEST DFU CONFIG B PASS\r\n");
    if (err != k_ra8_ok) return err;
    _ = board.leds.on(board.leds.led2);
    return k_ra8_ok;
}

fn dfu_host_worker(arg: u32) callconv(.c) void {
    _ = arg;
    _ = example_helpers.usb_api._tx_thread_sleep(dfu_boot_wait_ticks);
    while (true) {
        const err = dfu_host_pass();
        if (err == k_ra8_ok) break;
        dbg_host_err = err;
        _ = example_helpers.usb_api._tx_thread_sleep(dfu_retry_ticks);
    }
    while (true) {
        _ = example_helpers.usb_api._tx_thread_sleep(dfu_idle_ticks);
    }
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    tx_kernel_up = true;
    _ = example_helpers.usb_api._txe_thread_create(
        &device_thread,
        &device_thread_name,
        &dfu_device_worker,
        0,
        &device_stack,
        dfu_thread_stack,
        dfu_dev_priority,
        dfu_dev_priority,
        tx_no_time_slice_val,
        tx_auto_start_val,
        tx_thread_size,
    );
    _ = example_helpers.usb_api._txe_thread_create(
        &host_thread,
        &host_thread_name,
        &dfu_host_worker,
        0,
        &host_stack,
        dfu_host_stack,
        dfu_host_priority,
        dfu_host_priority,
        tx_no_time_slice_val,
        tx_auto_start_val,
        tx_thread_size,
    );
}

fn dfu_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn dfu_route_usb_or_halt() void {
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_usbhs_pin_vbus, k_ra8_psel_usb_hs, "dfu.hs_vbus") != k_ra8_ok) dfu_panic_halt();
    if (board.usb.hsPowerSet(false) != k_ra8_ok) dfu_panic_halt();
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_usbfs_pin_vbus, k_ra8_psel_usb_fs, "dfu.fs_vbus") != k_ra8_ok) dfu_panic_halt();
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_usbfs_pin_vbusen, k_ra8_psel_usb_fs, "dfu.fs_vbusen") != k_ra8_ok) dfu_panic_halt();
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_usbfs_pin_dp, k_ra8_psel_usb_fs, "dfu.fs_dp") != k_ra8_ok) dfu_panic_halt();
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_usbfs_pin_dm, k_ra8_psel_usb_fs, "dfu.fs_dm") != k_ra8_ok) dfu_panic_halt();
}

fn dfu_setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = dfu_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) dfu_panic_halt();
    if (hal.abi.ra8_cgc_usbfs_clock_enable() != k_ra8_ok) dfu_panic_halt();
    if (hal.abi.ra8_cgc_usbhs_pll_enable() != k_ra8_ok) dfu_panic_halt();
    dfu_route_usb_or_halt();
}

pub fn main() noreturn {
    dfu_setup_or_halt();
    hal.isr.enableGlobals();
    example_helpers.usb_api._tx_initialize_kernel_enter();
    dfu_panic_halt();
}
