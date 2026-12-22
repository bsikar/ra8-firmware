//! Shared API structs, constants & externs for usb_selftest_cdc.

pub const k_ra8_ok: u32 = 0;
pub const k_ra8_err_invalid_arg: u32 = 259;
pub const k_ra8_err_invalid_state: u32 = 260;
pub const k_ra8_err_invalid_size: u32 = 261;
pub const k_ra8_err_hw_timeout: u32 = 515;
pub const k_ra8_err_hw_error: u32 = 516;

pub const k_tx_no_time_slice: u32 = 0;
pub const k_tx_auto_start: u32 = 1;
pub const k_tx_wait_forever: u32 = 0xFFFFFFFF;
pub const k_tx_thread_bytes: usize = 176;
pub const k_tx_sem_bytes: usize = 28;

pub const k_ux_success: u32 = 0;
pub const k_ux_device_configured: u32 = 3;

pub const k_ra8_board_led1: u8 = 0;
pub const k_ra8_board_led2: u8 = 1;
pub const k_ra8_board_bringup_led1: u32 = 1;
pub const k_ra8_board_bringup_led2: u32 = 2;
pub const k_ra8_board_usb_port_fs: u8 = 0;
pub const k_ra8_board_usb_role_device: u8 = 0;
pub const k_ra8_board_usbhs_pin_vbus: u16 = 1032;
pub const k_ra8_psel_usb_hs: u8 = 20;
pub const k_ra8_usb_speed_fs: u8 = 0;
pub const k_ra8_usb_speed_hs: u8 = 1;
pub const k_ra8_usb_device_port_fs: u8 = 0;
pub const k_ra8_usb_class_cdc_acm: u8 = 1;
pub const k_ra8_usb_desc_langid_en_us: u16 = 1033;

pub const k_cdc_thread_stack: u32 = 4096;
pub const k_cdc_host_stack: u32 = 8192;
pub const k_cdc_usbx_pool_bytes: u32 = 32768;
pub const k_cdc_idle_ticks: u32 = 50;
pub const k_cdc_boot_wait_ticks: u32 = 500;
pub const k_cdc_retry_ticks: u32 = 3000;
pub const k_cdc_baud: u32 = 115200;
pub const k_cdc_print_cap: usize = 160;
pub const k_cdc_dev_priority: u32 = 8;
pub const k_cdc_host_priority: u32 = 24;

pub const k_cdc_mps: u16 = 64;
pub const k_cdc_payload: usize = 60;
pub const k_cdc_rounds: u32 = 8;
pub const k_cdc_echo_buf: usize = 64;
pub const k_cdc_dev_addr: u8 = 1;
pub const k_cdc_ep_in_num: u8 = 1;
pub const k_cdc_ep_out_num: u8 = 2;
pub const k_cdc_pipe_in: u8 = 1;
pub const k_cdc_pipe_out: u8 = 2;
pub const k_cdc_no_mismatch: u32 = 0xFFFFFFFF;

pub const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
pub const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
pub const UsbSetup = extern struct { bm_request_type: u8 = 0, b_request: u8 = 0, w_value: u16 = 0, w_index: u16 = 0, w_length: u16 = 0 };
pub const DescDevice = extern struct {
    vid: u16 = 0,
    pid: u16 = 0,
    bcd_device: u16 = 0,
    manufacturer: ?[*:0]const u8 = null,
    product: ?[*:0]const u8 = null,
    serial: ?[*:0]const u8 = null,
    langid: u16 = 0,
    max_power_ma: u16 = 0,
    self_powered: bool = false,
    remote_wakeup: bool = false,
};
pub const DescCdcAcm = extern struct { notify_ep: u8 = 0, notify_bytes: u16 = 0, notify_interval_ms: u8 = 0, out_ep: u8 = 0, in_ep: u8 = 0, data_bytes: u16 = 0, high_speed: bool = false };
pub const DescHid = extern struct { in_ep: u8 = 0, data_bytes: u16 = 0, poll_interval_ms: u8 = 0, report_bytes: u16 = 0, boot_interface: bool = false, protocol: u8 = 0 };
pub const DescMsc = extern struct { in_ep: u8 = 0, out_ep: u8 = 0, data_bytes: u16 = 0, high_speed: bool = false };
pub const DescDfu = extern struct { can_download: bool = false, can_upload: bool = false, manifestation_tolerant: bool = false, will_detach: bool = false, dfu_mode: bool = false, detach_timeout_ms: u16 = 0, transfer_bytes: u16 = 0, bcd_dfu: u16 = 0 };
pub const UsbClassUnion = extern union { cdc_acm: DescCdcAcm, hid: DescHid, msc: DescMsc, dfu: DescDfu };
pub const UsbClass = extern struct { kind: u8 = 0, payload: UsbClassUnion = .{ .cdc_acm = .{} } };
pub const UsbDeviceCfg = extern struct { desc: ?*const DescDevice = null, classes: ?[*]const UsbClass = null, class_count: u8 = 0 };
pub const UsbFrameworks = extern struct {
    device: ?[*]u8 = null,
    device_cap: u32 = 0,
    device_len: u32 = 0,
    strings: ?[*]u8 = null,
    strings_cap: u32 = 0,
    strings_len: u32 = 0,
    langid: ?[*]u8 = null,
    langid_cap: u32 = 0,
    langid_len: u32 = 0,
};
pub const ClassDriver = extern struct { name: ?[*:0]const u8 = null, entry: ?*const fn (?*anyopaque) callconv(.c) u32 = null };
pub const DeviceOpenCfg = extern struct {
    port: u8 = 0,
    configuration: u8 = 0,
    interface: u8 = 0,
    pool_bytes: u32 = 0,
    pool: ?*anyopaque = null,
    device_cfg: ?*const UsbDeviceCfg = null,
    frameworks: ?*UsbFrameworks = null,
    hs_device_framework: ?[*]u8 = null,
    ops: ?*const anyopaque = null,
    class_driver: ?*const ClassDriver = null,
    class_param: ?*anyopaque = null,
    error_cb: ?*const anyopaque = null,
    hs_device_framework_len: u32 = 0,
};
pub const CdcAcmParam = extern struct {
    activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    parameter_change: ?*const anyopaque = null,
};

pub extern var _ux_system_slave: ?*align(4) anyopaque;
pub extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
pub extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
pub extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
pub extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
pub extern fn ra8_board_usb_port_init(port: u8, role: u8) callconv(.c) u32;
pub inline fn ra8_board_io_expander_set_usbhs_host_mode() u32 {
    const Abi = struct {
        extern fn ra8_board_io_expander_set_usbhs_host_mode() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_board_io_expander_set_usbhs_host_mode());
}
pub extern fn ra8_board_usbhs_pwr_set(on: bool) callconv(.c) u32;
pub inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) u32 {
    const Abi = struct {
        extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_pfs_route_peripheral(pin, psel, owner));
}
pub inline fn ra8_cgc_usbfs_clock_enable() u32 {
    const Abi = struct {
        extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cgc_usbfs_clock_enable());
}
pub inline fn ra8_cgc_usbhs_pll_enable() u32 {
    const Abi = struct {
        extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cgc_usbhs_pll_enable());
}
pub extern fn ra8_isr_globals_enable() callconv(.c) void;
pub extern fn ra8_time_ms() callconv(.c) u32;
pub extern fn ra8_time_on_tick() callconv(.c) void;
pub extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
pub inline fn ra8_usb_host_init(speed: u8) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_init(speed: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_init(speed));
}
pub inline fn ra8_usb_host_deinit(speed: u8) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_deinit(speed: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_deinit(speed));
}
pub inline fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_bus_reset(speed, assert_reset));
}
pub inline fn ra8_usb_host_set_uact(speed: u8, enable: bool) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_set_uact(speed, enable));
}
pub inline fn ra8_usb_host_control_xfer(speed: u8, setup: *const UsbSetup, data: ?[*]u8, len: u16, out_rx: ?*u16) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_control_xfer(speed: u8, setup: *const UsbSetup, data: ?[*]u8, len: u16, out_rx: ?*u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_control_xfer(speed, setup, data, len, out_rx));
}
pub extern fn ra8_usb_host_line_state(speed: u8) u16;
pub inline fn ra8_usb_host_set_target(speed: u8, dev_addr: u8) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_set_target(speed: u8, dev_addr: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_set_target(speed, dev_addr));
}
pub inline fn ra8_usb_host_pipe_setup(speed: u8, pipe_num: u8, dev_addr: u8, ep_num: u8, d2h: bool, mps: u16) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_pipe_setup(speed: u8, pipe_num: u8, dev_addr: u8, ep_num: u8, d2h: bool, mps: u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_pipe_setup(speed, pipe_num, dev_addr, ep_num, d2h, mps));
}
pub inline fn ra8_usb_host_bulk_out(speed: u8, pipe_num: u8, buf: [*]const u8, len: u16) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_bulk_out(speed: u8, pipe_num: u8, buf: [*]const u8, len: u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_bulk_out(speed, pipe_num, buf, len));
}
pub inline fn ra8_usb_host_bulk_in(speed: u8, pipe_num: u8, buf: [*]u8, max_len: u16, out_rx: *u16) u32 {
    const Abi = struct {
        extern fn ra8_usb_host_bulk_in(speed: u8, pipe_num: u8, buf: [*]u8, max_len: u16, out_rx: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_host_bulk_in(speed, pipe_num, buf, max_len, out_rx));
}
pub inline fn ra8_usb_device_compose(cfg: *const UsbDeviceCfg, fw: *UsbFrameworks) u32 {
    const Abi = struct {
        extern fn ra8_usb_device_compose(cfg: *const UsbDeviceCfg, fw: *UsbFrameworks) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_device_compose(cfg, fw));
}
pub inline fn ra8_usb_device_open(cfg: *const DeviceOpenCfg) u32 {
    const Abi = struct {
        extern fn ra8_usb_device_open(cfg: *const DeviceOpenCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_device_open(cfg));
}
pub inline fn ra8_usb_device_attach(speed: u8, attached: bool) u32 {
    const Abi = struct {
        extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_device_attach(speed, attached));
}
pub inline fn ux_dcd_ra8_usb_initialize(speed: u8) u32 {
    const Abi = struct {
        extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ux_dcd_ra8_usb_initialize(speed));
}
pub extern fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void;
pub extern fn ux_device_port_stack_ops() *const anyopaque;
pub extern fn _ux_device_class_cdc_acm_entry(cmd: ?*anyopaque) callconv(.c) u32;
pub extern fn _ux_device_class_cdc_acm_read(cdc: ?*anyopaque, buf: [*]u8, req_len: u32, actual: *u32) callconv(.c) u32;
pub extern fn _ux_device_class_cdc_acm_write(cdc: ?*anyopaque, buf: [*]u8, req_len: u32, actual: *u32) callconv(.c) u32;
pub extern fn _tx_initialize_kernel_enter() callconv(.c) void;
pub extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;
pub extern fn _tx_timer_interrupt() callconv(.c) void;
pub extern fn _txe_thread_create(t: *anyopaque, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, a: u32, stk: *anyopaque, sz: u32, p: u32, pt: u32, ts: u32, as: u32, tcb_sz: u32) callconv(.c) u32;
pub extern fn _txe_semaphore_create(s: *anyopaque, n: [*:0]u8, init: u32, sz: u32) callconv(.c) u32;
pub extern fn _txe_semaphore_get(s: *anyopaque, wait: u32) callconv(.c) u32;
pub extern fn _txe_semaphore_put(s: *anyopaque) callconv(.c) u32;

pub fn cdcClassEntry(cmd: ?*anyopaque) callconv(.c) u32 {
    return _ux_device_class_cdc_acm_entry(cmd);
}
pub const k_cdc_driver: ClassDriver = .{ .name = "ux_slave_class_cdc_acm", .entry = cdcClassEntry };

pub fn markDeviceConfigured() void {
    if (_ux_system_slave) |slave| {
        @as(*volatile u32, @ptrFromInt(@intFromPtr(slave) + 32)).* = k_ux_device_configured;
    }
}
