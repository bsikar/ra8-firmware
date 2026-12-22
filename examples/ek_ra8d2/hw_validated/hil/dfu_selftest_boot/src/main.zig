const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_hw_timeout: ra8_err_t = 0x0203;
const k_ra8_err_crc_mismatch: ra8_err_t = 0x0405;
const k_ra8_err_invalid_arg: ra8_err_t = 0x0103;

const ra8_board_led_t = i32;
const k_ra8_board_led1: ra8_board_led_t = 0;
const k_ra8_board_led2: ra8_board_led_t = 1;

const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_board_bringup_led2: u32 = 1 << 1;

const ra8_usb_speed_t = u8;
const k_ra8_usb_speed_fs: ra8_usb_speed_t = 0;
const k_ra8_usb_speed_hs: ra8_usb_speed_t = 1;

const ra8_dfu_slot_t = u8;
const k_ra8_dfu_slot_a: ra8_dfu_slot_t = 0;
const k_ra8_dfu_slot_b: ra8_dfu_slot_t = 1;

const k_ra8_board_usb_port_fs: i32 = 0;
const k_ra8_board_usb_role_device: i32 = 0;
const k_ra8_board_usbhs_pin_vbus: u16 = 0x0408;
const k_ra8_board_usbfs_pin_vbus: u16 = 0x0407;
const k_ra8_board_usbfs_pin_vbusen: u16 = 0x0500;
const k_ra8_board_usbfs_pin_dp: u16 = 0x080E;
const k_ra8_board_usbfs_pin_dm: u16 = 0x080F;

const ra8_psel_t = u8;
const k_ra8_psel_usb_fs: ra8_psel_t = 0x13;
const k_ra8_psel_usb_hs: ra8_psel_t = 0x14;

const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;
const k_ra8_usb_class_dfu: u8 = 4;

const k_tx_thread_size: u32 = 176;
const k_tx_no_time_slice: u32 = 0;
const k_tx_auto_start: u32 = 1;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_irq_globals: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    leds_initialized: u32 = 0,
    console_ready: bool = false,
};

const ra8_usb_desc_device_t = extern struct {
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

const ra8_usb_desc_dfu_t = extern struct {
    can_download: bool,
    can_upload: bool,
    manifestation_tolerant: bool,
    will_detach: bool,
    dfu_mode: bool,
    detach_timeout_ms: u16,
    transfer_bytes: u16,
    bcd_dfu: u16,
};

const ra8_usb_class_t = extern struct {
    kind: u8,
    _pad0: u8 = 0,
    dfu: ra8_usb_desc_dfu_t,
};

const ra8_usb_device_cfg_t = extern struct {
    desc: *const ra8_usb_desc_device_t,
    classes: *const ra8_usb_class_t,
    class_count: u8,
};

const ra8_usb_device_frameworks_t = extern struct {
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

const ra8_dfu_host_result_t = extern struct {
    pid: u32 = 0,
    blocks_ok: u32 = 0,
    mismatch: u32 = 0,
    last_err: ra8_err_t = 0,
};

extern fn ra8_time_on_tick() void;
extern fn _tx_timer_interrupt() void;
extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _txe_thread_create(
    thread_ptr: *anyopaque,
    name_ptr: [*]u8,
    entry_function: *const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    tcb_bytes: u32,
) callconv(.c) u32;
extern fn ux_dcd_ra8_usb_irq_reenable() void;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(buf, len));
}
inline fn ra8_board_led_on(led: ra8_board_led_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_on(led: ra8_board_led_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
extern fn ra8_cgc_usbfs_clock_enable() ra8_err_t;
extern fn ra8_cgc_usbhs_pll_enable() ra8_err_t;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_pfs_route_peripheral(pin: u16, psel: ra8_psel_t, name: [*:0]const u8) ra8_err_t;
extern fn ra8_usb_device_compose(cfg: *const ra8_usb_device_cfg_t, fw: *ra8_usb_device_frameworks_t) ra8_err_t;
extern fn ra8_dfu_device_set_target(slot: ra8_dfu_slot_t) void;
extern fn ra8_dfu_device_start(
    speed: ra8_usb_speed_t,
    pool: [*]u8,
    pool_bytes: u32,
    dev_fw: [*]const u8,
    dev_fw_len: u32,
    str_fw: [*]const u8,
    str_fw_len: u32,
    lang_fw: [*]const u8,
    lang_fw_len: u32,
) ra8_err_t;
extern fn ra8_dfu_device_worker_step() ra8_err_t;

inline fn ra8_board_usb_port_init(port: i32, role: i32) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: i32, role: i32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_board_io_expander_set_usbhs_host_mode() ra8_err_t;
inline fn ra8_board_usbhs_pwr_set(enable: bool) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_usbhs_pwr_set(enable: bool) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usbhs_pwr_set(enable));
}
extern fn ra8_dfu_host_program(host_speed: ra8_usb_speed_t, img: [*]const u8, img_len: u32, out: *ra8_dfu_host_result_t) ra8_err_t;
extern fn ra8_dfu_device_committed() bool;
extern fn ra8_dfu_device_last_error() ra8_err_t;
extern fn ra8_dfu_slot_valid(slot: ra8_dfu_slot_t) bool;
extern fn ra8_dfu_slot_base(slot: ra8_dfu_slot_t) usize;
extern fn ra8_rot_trailer_after(body: *const anyopaque, body_len: u32) ?*const ra8_rot_trailer_t;
extern fn ra8_rot_verify_image(body: [*]const u8, body_len: u32, trailer: *const ra8_rot_trailer_t) ra8_err_t;

const k_ra8_rot_trailer_magic: u32 = 0x524F5431;
const k_ra8_rot_version: u32 = 1;
const PSA_ERROR_INSUFFICIENT_ENTROPY: i32 = -148;

const ra8_rot_trailer_t = extern struct {
    magic: u32,
    version: u32,
    img_version: u32,
    body_len: u32,
    sig_len: u32,
    digest: [32]u8,
    sig: [64]u8,
};

const k_dfu_thread_stack: u32 = 4096;
const k_dfu_host_stack: u32 = 8192;
const k_dfu_usbx_pool_bytes: u32 = 32768;
const k_dfu_idle_ticks: u32 = 50;
const k_dfu_boot_wait_ticks: u32 = 500;
const k_dfu_retry_ticks: u32 = 3000;
const k_dfu_baud: u32 = 115200;
const k_dfu_print_cap: u32 = 160;
const k_dfu_dev_priority: u32 = 8;
const k_dfu_host_priority: u32 = 24;
const k_dfu_commit_tries: u32 = 200;

const k_dfu_hex_chars_u32: u8 = 8;
const k_dfu_nibble_bits: u5 = 4;
const k_dfu_hex_digit_split: u8 = 10;
const k_dfu_nibble_mask: u32 = 0xF;

const k_dfu_phase_init: u32 = 1;
const k_dfu_phase_download: u32 = 3;
const k_dfu_phase_pass: u32 = 5;

const s_boot_payload: [64]u8 = .{
    0x00, 0x00, 0x07, 0x22, 0x11, 0x00, 0x02, 0x02, 0xAF, 0xF3, 0x00, 0x80, 0xAF,
    0xF3, 0x00, 0x80, 0x46, 0xF2, 0x0D, 0x00, 0xC6, 0xF2, 0x0D, 0x00, 0x40, 0xF2,
    0x00, 0x01, 0xC2, 0xF2, 0x04, 0x21, 0x08, 0x60, 0xFE, 0xE7, 0xFF, 0xFF, 0xFF,
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
};

const k_demo_usb_dev = ra8_usb_desc_device_t{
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

const k_demo_usb_dfu = ra8_usb_desc_dfu_t{
    .can_download = true,
    .can_upload = true,
    .manifestation_tolerant = true,
    .will_detach = false,
    .dfu_mode = true,
    .detach_timeout_ms = 255,
    .transfer_bytes = 64,
    .bcd_dfu = 0x0110,
};

var s_tx_kernel_up: bool = false;
var s_device_thread: [k_tx_thread_size]u8 align(4) = @splat(0);
var s_device_stack: [k_dfu_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [k_tx_thread_size]u8 align(4) = @splat(0);
var s_host_stack: [k_dfu_host_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [k_dfu_usbx_pool_bytes]u8 align(8) = @splat(0);

var s_dbg_phase: u32 = 0;
var s_dbg_pid: u32 = 0;
var s_dbg_pass_count: u32 = 0;
var s_dbg_dev_step: u32 = 0;
var s_dbg_host_err: u32 = 0;

var s_device_framework: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_language_id_framework_len: u32 = 0;

var s_device_thread_name: [10:0]u8 = "dfu_device".*;
var s_host_thread_name: [8:0]u8 = "dfu_host".*;

export fn fw_tls_external_get_random(
    context: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) callconv(.c) i32 {
    _ = context;
    _ = output;
    _ = output_size;
    if (output_length) |p| p.* = 0;
    return PSA_ERROR_INSUFFICIENT_ENTROPY;
}

export fn SysTick_Handler() callconv(.c) void {
    ra8_time_on_tick();
    if (@as(*const volatile bool, &s_tx_kernel_up).*) {
        _tx_timer_interrupt();
        ux_dcd_ra8_usb_irq_reenable();
    }
}

fn dfu_usb_build_frameworks() ra8_err_t {
    const function = ra8_usb_class_t{
        .kind = k_ra8_usb_class_dfu,
        .dfu = k_demo_usb_dfu,
    };
    const cfg = ra8_usb_device_cfg_t{
        .desc = &k_demo_usb_dev,
        .classes = &function,
        .class_count = 1,
    };
    var fw = ra8_usb_device_frameworks_t{
        .device = &s_device_framework,
        .device_cap = s_device_framework.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const composed = ra8_usb_device_compose(&cfg, &fw);
    if (composed != k_ra8_ok) return composed;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn dfu_device_worker(arg: u32) callconv(.c) void {
    _ = arg;
    if (dfu_usb_build_frameworks() != k_ra8_ok) {
        s_dbg_host_err = k_ra8_err_invalid_arg;
        return;
    }
    ra8_dfu_device_set_target(k_ra8_dfu_slot_a);
    const e = ra8_dfu_device_start(
        k_ra8_usb_speed_fs,
        &s_usbx_pool,
        s_usbx_pool.len,
        &s_device_framework,
        s_device_framework_len,
        &s_string_framework,
        s_string_framework_len,
        &s_language_id_framework,
        s_language_id_framework_len,
    );
    if (e != k_ra8_ok) {
        s_dbg_host_err = e;
        return;
    }
    s_dbg_dev_step = 4;
    while (true) {
        _ = ra8_dfu_device_worker_step();
        _ = _tx_thread_sleep(k_dfu_idle_ticks);
    }
}

fn dfu_nibble_to_hex(nibble: u32) u8 {
    if (nibble < k_dfu_hex_digit_split) {
        return '0' + @as(u8, @intCast(nibble));
    }
    return 'A' + @as(u8, @intCast(nibble)) - k_dfu_hex_digit_split;
}

fn dfu_print(text: []const u8) ra8_err_t {
    const len = @min(text.len, k_dfu_print_cap);
    return ra8_board_uart_console_write(text.ptr, len);
}

fn dfu_print_cstr(text: [*:0]const u8) ra8_err_t {
    var len: usize = 0;
    while (len < k_dfu_print_cap and text[len] != 0) : (len += 1) {}
    return ra8_board_uart_console_write(text, len);
}

fn dfu_print_hex(value: u32, digits: u8) ra8_err_t {
    var out: [k_dfu_hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > k_dfu_hex_chars_u32) k_dfu_hex_chars_u32 else digits;
    var i: u8 = 0;
    while (i < width) : (i += 1) {
        const shift: u5 = @intCast((width - 1 - i) * k_dfu_nibble_bits);
        out[i] = dfu_nibble_to_hex((value >> shift) & k_dfu_nibble_mask);
    }
    return ra8_board_uart_console_write(&out, width);
}

fn dfu_print_fail(what: [*:0]const u8, err: ra8_err_t) ra8_err_t {
    var e = dfu_print("ra8d2 dfu: FAIL ");
    if (e != k_ra8_ok) return e;
    e = dfu_print_cstr(what);
    if (e != k_ra8_ok) return e;
    e = dfu_print(" err=0x");
    if (e != k_ra8_ok) return e;
    e = dfu_print_hex(err, k_dfu_hex_chars_u32);
    if (e != k_ra8_ok) return e;
    return dfu_print("\r\n");
}

fn dfu_host_pass() ra8_err_t {
    s_dbg_phase = k_dfu_phase_init;
    var err = dfu_print("ra8d2 dfu-boot: host up, DFU-flashing a bootable Slot-A payload...\r\n");
    if (err != k_ra8_ok) return err;

    s_dbg_phase = k_dfu_phase_download;
    var res = ra8_dfu_host_result_t{};
    err = ra8_dfu_host_program(k_ra8_usb_speed_hs, &s_boot_payload, s_boot_payload.len, &res);
    s_dbg_pid = res.pid;
    if (err != k_ra8_ok) {
        _ = dfu_print_fail("dfu program", err);
        return err;
    }

    var committed = false;
    var i: u32 = 0;
    while (i < k_dfu_commit_tries) : (i += 1) {
        if (ra8_dfu_device_committed()) {
            committed = true;
            break;
        }
        _ = _tx_thread_sleep(k_dfu_idle_ticks);
    }
    if (!committed) {
        _ = dfu_print_fail("commit timeout", k_ra8_err_hw_timeout);
        return k_ra8_err_hw_timeout;
    }
    const cerr = ra8_dfu_device_last_error();
    if (cerr != k_ra8_ok) {
        _ = dfu_print_fail("device commit", cerr);
        return cerr;
    }
    if (!ra8_dfu_slot_valid(k_ra8_dfu_slot_a)) {
        _ = dfu_print_fail("Slot A not bootable after commit", k_ra8_err_crc_mismatch);
        return k_ra8_err_crc_mismatch;
    }

    const slot_a_base = ra8_dfu_slot_base(k_ra8_dfu_slot_a);
    const slot_ptr: [*]const u8 = @ptrFromInt(slot_a_base);
    if (ra8_rot_trailer_after(slot_ptr, s_boot_payload.len)) |trailer| {
        if (trailer.magic == k_ra8_rot_trailer_magic and trailer.version == k_ra8_rot_version) {
            const rot_err = ra8_rot_verify_image(slot_ptr, s_boot_payload.len, trailer);
            if (rot_err != k_ra8_ok) {
                _ = dfu_print_fail("Slot A RoT signature verify", rot_err);
                return rot_err;
            }
        }
    }

    s_dbg_phase = k_dfu_phase_pass;
    s_dbg_pass_count += 1;
    err = dfu_print("ra8d2 dfu-boot: Slot A DFU-committed + bootable -- USB SELFTEST DFU-BOOT COMMIT PASS\r\n");
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_on(k_ra8_board_led2);
    return k_ra8_ok;
}

fn dfu_host_worker(arg: u32) callconv(.c) void {
    _ = arg;
    _ = _tx_thread_sleep(k_dfu_boot_wait_ticks);
    while (true) {
        const err = dfu_host_pass();
        if (err == k_ra8_ok) break;
        s_dbg_host_err = err;
        _ = _tx_thread_sleep(k_dfu_retry_ticks);
    }
    while (true) {
        _ = _tx_thread_sleep(k_dfu_idle_ticks);
    }
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    s_tx_kernel_up = true;
    _ = _txe_thread_create(
        &s_device_thread,
        &s_device_thread_name,
        &dfu_device_worker,
        0,
        &s_device_stack,
        k_dfu_thread_stack,
        k_dfu_dev_priority,
        k_dfu_dev_priority,
        k_tx_no_time_slice,
        k_tx_auto_start,
        k_tx_thread_size,
    );
    _ = _txe_thread_create(
        &s_host_thread,
        &s_host_thread_name,
        &dfu_host_worker,
        0,
        &s_host_stack,
        k_dfu_host_stack,
        k_dfu_host_priority,
        k_dfu_host_priority,
        k_tx_no_time_slice,
        k_tx_auto_start,
        k_tx_thread_size,
    );
}

fn dfu_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn dfu_route_usb_or_halt() void {
    if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) dfu_panic_halt();
    if (ra8_board_io_expander_set_usbhs_host_mode() != k_ra8_ok) dfu_panic_halt();
    if (ra8_board_usbhs_pwr_set(true) != k_ra8_ok) dfu_panic_halt();
    if (ra8_pfs_route_peripheral(k_ra8_board_usbhs_pin_vbus, k_ra8_psel_usb_hs, "dfu.hs_vbus") != k_ra8_ok) dfu_panic_halt();
}

fn dfu_setup_or_halt() void {
    const cfg = ra8_board_bringup_cfg_t{
        .console_baud = k_dfu_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) dfu_panic_halt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) dfu_panic_halt();
    if (ra8_cgc_usbhs_pll_enable() != k_ra8_ok) dfu_panic_halt();
    dfu_route_usb_or_halt();
}

pub fn main() noreturn {
    dfu_setup_or_halt();
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
    dfu_panic_halt();
}
