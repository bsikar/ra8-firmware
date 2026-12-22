//! Shared API structs, constants & externs for usb_selftest_ospi.

pub const k_ra8_ok: u32 = 0;
pub const k_ra8_ok_u16: u16 = 0;
pub const k_ra8_err_invalid_state: u32 = 260;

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
pub const k_ra8_xspi_lio_1s1s1s: u16 = 0;

pub const k_fs_type_fat12: u8 = 12;
pub const k_fs_type_fat16: u8 = 16;
pub const k_fs_type_fat32: u8 = 32;
pub const k_fs_type_exfat: u8 = 64;

pub const k_thread_stack: u32 = 4096;
pub const k_host_stack: u32 = 8192;
pub const k_usbx_pool_bytes: u32 = 32768;
pub const k_block_size: usize = 512;
pub const k_idle_ticks: u32 = 50;
pub const k_boot_wait_ticks: u32 = 500;
pub const k_retry_ticks: u32 = 5000;
pub const k_baud: u32 = 115200;
pub const k_print_cap: usize = 160;
pub const k_dev_priority: u32 = 8;
pub const k_host_priority: u32 = 24;

pub const k_burst_blocks: u16 = 8;
pub const k_burst_bytes: usize = 4096;
pub const k_target_lun: u8 = 0;
pub const k_wp_probe_lba: u32 = 50;
pub const k_no_mismatch: u32 = 0xFFFFFFFF;

pub const k_ospi_instance: u8 = 0;
pub const k_ospi_test_offset: u32 = 0x00100000;
pub const k_ospi_bytes: u32 = 0x00100000;
pub const k_ospi_erase_sector: usize = 0x00001000;
pub const k_ospi_erase_count: u32 = 256;
pub const k_ospi_pat_smul: u32 = 31;
pub const k_ospi_pat_imul: u32 = 131;
pub const k_ospi_pat_bias: u32 = 0xA5;

pub const k_fat_reserved_sectors: u16 = 1;
pub const k_fat_num_fats: u8 = 1;
pub const k_fat_fat_sectors: u16 = 17;
pub const k_fat_root_entries: u16 = 512;
pub const k_fat_fat_lba: u32 = 1;
pub const k_fat_root_lba: u32 = 18;
pub const k_fat_data_lba: u32 = 50;
pub const k_fat_total_sectors: u32 = 4146;
pub const k_fat_first_cluster: u32 = 2;
pub const k_fat_data_clusters: u32 = 2048;
pub const k_fat_last_data_clus: u32 = 2049;

pub fn senseStatus(key: u8, code: u8, qualifier: u8) u32 {
    return @as(u32, key) | (@as(u32, code) << 8) | (@as(u32, qualifier) << 16);
}

pub const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
pub const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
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
pub const BlockDev = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
pub const BlockDevUsbState = extern struct { lun: u8 = 0 };
pub const FsBackend = extern struct {
    read_block: ?*const anyopaque = null,
    write_block: ?*const anyopaque = null,
    get_capacity: ?*const anyopaque = null,
    erase_blocks: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};
pub const FsMountHeader = extern struct { backend: FsBackend = .{}, type: u8 = 0 };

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
pub inline fn ra8_board_io_expander_set_octospi_active() u16 {
    const Abi = struct {
        extern fn ra8_board_io_expander_set_octospi_active() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_io_expander_set_octospi_active());
}
pub inline fn ra8_board_xspi_pins_init() u16 {
    const Abi = struct {
        extern fn ra8_board_xspi_pins_init() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_xspi_pins_init());
}
pub extern fn ra8_board_usbhs_pwr_set(on: bool) callconv(.c) u32;
pub extern fn ra8_xspi_init(instance: u8, mode: u16) callconv(.c) u16;
pub extern fn ra8_xspi_flash_read(instance: u8, addr: u32, buf: [*]u8, len: u32) callconv(.c) u16;
pub extern fn ra8_xspi_flash_program(instance: u8, addr: u32, data: [*]const u8, len: u32) callconv(.c) u16;
pub extern fn ra8_xspi_flash_erase_sector(instance: u8, addr: u32) callconv(.c) u16;
pub extern fn ra8_xspi_flash_read_id(instance: u8, out_id: *u32) callconv(.c) u16;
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
pub inline fn ra8_usb_hmsc_read10(lun: u8, lba: u32, count: u16, out_buf: [*]u8) u32 {
    const Abi = struct {
        extern fn ra8_usb_hmsc_read10(lun: u8, lba: u32, count: u16, out_buf: [*]u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_hmsc_read10(lun, lba, count, out_buf));
}
pub inline fn ra8_usb_hmsc_write10(lun: u8, lba: u32, count: u16, in_buf: [*]const u8) u32 {
    const Abi = struct {
        extern fn ra8_usb_hmsc_write10(lun: u8, lba: u32, count: u16, in_buf: [*]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_usb_hmsc_write10(lun, lba, count, in_buf));
}
pub inline fn ra8_io_blockdev_usbmsc_init(bd: *BlockDev, st: *BlockDevUsbState, lun: u8) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_usbmsc_init(bd: *BlockDev, st: *BlockDevUsbState, lun: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_usbmsc_init(bd, st, lun));
}
pub inline fn ra8_io_blockdev_as_fs_backend(bd: *const BlockDev, out: *FsBackend) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_as_fs_backend(bd: *const BlockDev, out: *FsBackend) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_as_fs_backend(bd, out));
}
pub inline fn ra8_fs_mount(backend: *const FsBackend, out_mount: *?*FsMountHeader) u32 {
    const Abi = struct {
        extern fn ra8_fs_mount(backend: *const FsBackend, out_mount: *?*FsMountHeader) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_mount(backend, out_mount));
}
pub inline fn ra8_fs_unmount(mount: ?*FsMountHeader) u32 {
    const Abi = struct {
        extern fn ra8_fs_unmount(mount: ?*FsMountHeader) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_unmount(mount));
}
pub extern fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void;
pub extern fn ux_device_port_stack_ops_with_dcd() *const anyopaque;
pub extern fn _ux_device_class_storage_entry(cmd: ?*anyopaque) callconv(.c) u32;
pub extern fn _tx_initialize_kernel_enter() callconv(.c) void;
pub extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;
pub extern fn _tx_timer_interrupt() callconv(.c) void;
pub extern fn _txe_thread_create(t: *anyopaque, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, a: u32, stk: *anyopaque, sz: u32, p: u32, pt: u32, ts: u32, as: u32, tcb_sz: u32) callconv(.c) u32;

pub fn storageClassEntry(cmd: ?*anyopaque) callconv(.c) u32 {
    return _ux_device_class_storage_entry(cmd);
}
pub const k_msc_driver: ClassDriver = .{ .name = "ux_slave_class_storage", .entry = storageClassEntry };
