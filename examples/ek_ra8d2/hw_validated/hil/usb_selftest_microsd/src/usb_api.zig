//! Shared API structs, constants & externs for usb_selftest_microsd.

pub const k_ra8_ok: u32 = 0;
pub const k_ra8_ok_u16: u16 = 0;
pub const k_ra8_err_invalid_state: u32 = 260;
pub const k_ra8_err_invalid_size: u32 = 261;

pub const k_tx_no_time_slice: u32 = 0;
pub const k_tx_auto_start: u32 = 1;
pub const k_tx_thread_bytes: usize = 176;

pub const k_ux_success: u32 = 0;
pub const k_ux_error: u32 = 0xFF;
pub const k_ux_true: u32 = 1;
pub const k_ux_media_fat_disk: u32 = 0;
pub const k_ux_media_is_removable: u32 = 0x100;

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
pub const k_ra8_usb_class_msc: u8 = 3;
pub const k_ra8_usb_desc_langid_en_us: u16 = 1033;

pub const k_ra8_spi_mode_0: u8 = 0;
pub const k_ra8_sdmmc_spi_clock_init_hz: u32 = 400_000;
pub const k_fw_clock_module_uart: u8 = 2;
pub const k_ra8_board_pmod2_sci_channel: u8 = 0;

pub const k_microsd_thread_stack: u32 = 4096;
pub const k_microsd_host_stack: u32 = 8192;
pub const k_microsd_usbx_pool_bytes: u32 = 32768;
pub const k_microsd_idle_ticks: u32 = 50;
pub const k_microsd_boot_wait_ticks: u32 = 500;
pub const k_microsd_retry_ticks: u32 = 3000;
pub const k_microsd_baud: u32 = 115200;
pub const k_microsd_sd_spi_channel: u8 = 0;
pub const k_microsd_print_cap: usize = 160;
pub const k_microsd_dev_priority: u32 = 8;
pub const k_microsd_host_priority: u32 = 24;

pub const k_microsd_count: u32 = 1;
pub const k_microsd_sectors: u32 = 64;
pub const k_microsd_block_size: usize = 512;
pub const k_microsd_burst_blocks: u16 = 8;
pub const k_microsd_burst_bytes: usize = 4096;
pub const k_microsd_no_mismatch: u32 = 0xFFFFFFFF;
pub const k_microsd_snap_bytes: usize = 64 * 512;
pub const k_microsd_bootsig_off: usize = 510;
pub const k_microsd_bootsig_lo: u8 = 0x55;
pub const k_microsd_bootsig_hi: u8 = 0xAA;

pub fn senseStatus(key: u8, code: u8, qualifier: u8) u32 {
    return @as(u32, key) | (@as(u32, code) << 8) | (@as(u32, qualifier) << 16);
}

pub const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
pub const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
pub const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };
pub const SciSpiCfg = extern struct { baud_hz: u32 = 0, pclk_hz: u32 = 0, mode: u8 = 0, lsb_first: bool = false };
pub const SdmmcSpiTransport = extern struct {
    set_clock: ?*const fn (?*const anyopaque, u32) callconv(.c) u16 = null,
    cs: ?*const fn (?*const anyopaque, bool) callconv(.c) u16 = null,
    xfer: ?*const fn (?*const anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) u16 = null,
    ctx: ?*const anyopaque = null,
};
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
pub const UsbClass = extern struct { kind: u8 = 0, payload: UsbClassUnion = .{ .msc = .{} } };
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
pub const StorageLun = extern struct {
    last_lba: u32 = 0,
    block_length: u32 = 0,
    media_type: u32 = 0,
    removable_flag: u32 = 0,
    read_only_flag: u32 = 0,
    media_id: u32 = 0,
    request_sense_status: u32 = 0,
    disk_status: u32 = 0,
    last_session_state: u32 = 0,
    prevent_medium_removal: u32 = 0,
    medium_loaded_status: u32 = 0,
    media_read: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    media_write: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    media_flush: ?*const anyopaque = null,
    media_status: ?*const fn (?*anyopaque, u32, u32, *u32) callconv(.c) u32 = null,
    media_notification: ?*const anyopaque = null,
    media_start_stop: ?*const anyopaque = null,
};
pub const StorageParam = extern struct {
    activate: ?*const anyopaque = null,
    deactivate: ?*const anyopaque = null,
    number_lun: u32 = 0,
    lun: [2]StorageLun = .{ .{}, .{} },
    vendor_id: ?[*]u8 = null,
    product_id: ?[*]u8 = null,
    product_rev: ?[*]u8 = null,
    product_serial: ?[*]u8 = null,
};
pub const HmscDevice = extern struct {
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

pub extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
pub extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
pub inline fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_clock_rate_for(clk, module, out_hz));
}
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
pub inline fn ra8_board_pmod2_spi_bus_init() u16 {
    const Abi = struct {
        extern fn ra8_board_pmod2_spi_bus_init() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_pmod2_spi_bus_init());
}
pub inline fn ra8_board_pmod2_spi_cs_set(asserted: bool) u16 {
    const Abi = struct {
        extern fn ra8_board_pmod2_spi_cs_set(asserted: bool) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_pmod2_spi_cs_set(asserted));
}
pub extern fn ra8_sci_spi_init(channel: u8, cfg: *const SciSpiCfg) callconv(.c) u16;
pub extern fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) callconv(.c) u16;
pub extern fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16;
pub extern fn ra8_sdmmc_spi_init(tr: *const SdmmcSpiTransport) callconv(.c) u16;
pub extern fn ra8_sdmmc_spi_get_capacity(out_blocks: *u32) callconv(.c) u16;
pub extern fn ra8_sdmmc_spi_read_block(lba: u32, buf: [*]u8) callconv(.c) u16;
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
pub extern fn ra8_time_on_tick() callconv(.c) void;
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
pub inline fn ra8_usb_hmsc_init(speed: u8) u32 {
    const Abi = struct {
        extern fn ra8_usb_hmsc_init(speed: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_hmsc_init(speed));
}
pub inline fn ra8_usb_hmsc_close() u32 {
    const Abi = struct {
        extern fn ra8_usb_hmsc_close() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_hmsc_close());
}
pub inline fn ra8_usb_hmsc_enumerate(out_dev: *HmscDevice) u32 {
    const Abi = struct {
        extern fn ra8_usb_hmsc_enumerate(out_dev: *HmscDevice) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_hmsc_enumerate(out_dev));
}
pub inline fn ra8_usb_hmsc_read_capacity(lun: u8, block_count: *u32, block_size: *u32) u32 {
    const Abi = struct {
        extern fn ra8_usb_hmsc_read_capacity(lun: u8, block_count: *u32, block_size: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_hmsc_read_capacity(lun, block_count, block_size));
}
pub inline fn ra8_usb_hmsc_read10(lun: u8, lba: u32, count: u16, out_buf: [*]u8) u32 {
    const Abi = struct {
        extern fn ra8_usb_hmsc_read10(lun: u8, lba: u32, count: u16, out_buf: [*]u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_hmsc_read10(lun, lba, count, out_buf));
}
pub inline fn ux_dcd_ra8_usb_initialize(speed: u8) u32 {
    const Abi = struct {
        extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ux_dcd_ra8_usb_initialize(speed));
}
pub extern fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void;
pub extern fn ux_device_port_stack_ops() *const anyopaque;
pub extern fn _ux_device_class_storage_entry(cmd: ?*anyopaque) callconv(.c) u32;
pub extern fn _tx_initialize_kernel_enter() callconv(.c) void;
pub extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;
pub extern fn _tx_timer_interrupt() callconv(.c) void;
pub extern fn _txe_thread_create(t: *anyopaque, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, a: u32, stk: *anyopaque, sz: u32, p: u32, pt: u32, ts: u32, as: u32, tcb_sz: u32) callconv(.c) u32;

pub fn storageClassEntry(cmd: ?*anyopaque) callconv(.c) u32 {
    return _ux_device_class_storage_entry(cmd);
}
pub const k_msc_driver: ClassDriver = .{ .name = "ux_slave_class_storage", .entry = storageClassEntry };
