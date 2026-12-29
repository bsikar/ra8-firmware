//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig helper modules and test fixtures for firmware examples.
//! Submodules are lazily analyzed on first reference, so examples pull in
//! only the helpers and fixtures they explicitly touch.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const core = @import("fw_core");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const if_api = @import("fw_if_api");
const sdmmc = @import("ra8_sdmmc_spi");
const usb_rt = @import("ra8_usb_core_runtime");
const ux_dcd = @import("ux_dcd_ra8_usb");
const rtos_rt = @import("rtos_runtime");

pub const box_vectors = @import("box_vectors.zig");
pub const c6_cam_types = @import("c6_cam_types.zig");
pub const dualcore_sram = @import("dualcore_sram.zig");
pub const epub_fixture = @import("epub_fixture.zig");
pub const font_fixture = @import("font_fixture.zig");
pub const psa_kat = @import("psa_kat.zig");
pub const ra8_io_roundtrip = @import("ra8_io_roundtrip.zig");
pub const rabook_fixture = @import("rabook_fixture.zig");

/// Direct pure-Zig ThreadX runtime helpers (zero `extern fn`).
pub const rtos_compat = struct {
    pub fn _tx_timer_interrupt() void {
        rtos_rt._tx_timer_interrupt();
    }
    pub fn _txe_thread_resume(t: *anyopaque) u32 {
        return rtos_rt._txe_thread_resume(@ptrCast(@alignCast(t)));
    }
};

/// Direct pure-Zig USB HMSC and host bulk HAL helpers (zero `extern fn`).
pub const usb_host_compat = struct {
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

    pub fn ra8_usb_host_pipe_setup(speed: u8, pipe_num: u8, dev_addr: u8, ep_num: u8, d2h: bool, mps: u16) u16 {
        return hal.abi.ra8_usb_host_pipe_setup(speed, pipe_num, dev_addr, ep_num, d2h, mps);
    }
    pub fn ra8_usb_host_bulk_in(speed: u8, pipe_num: u8, buf: [*]u8, max_len: u16, out_rx: *u16) u16 {
        return hal.abi.ra8_usb_host_bulk_in(speed, pipe_num, @ptrCast(buf), max_len, out_rx);
    }
    pub fn ra8_usb_host_bulk_out(speed: u8, pipe_num: u8, buf: [*]const u8, len: u16) u16 {
        return hal.abi.ra8_usb_host_bulk_out(speed, pipe_num, @ptrCast(buf), len);
    }
    pub fn ra8_usb_hmsc_init(speed: u8) u16 {
        return hal.abi.ra8_usb_hmsc_init(speed);
    }
    pub fn ra8_usb_hmsc_close() u16 {
        return hal.abi.ra8_usb_hmsc_close();
    }
    pub fn ra8_usb_hmsc_enumerate(out_dev: *HmscDevice) u16 {
        return hal.abi.ra8_usb_hmsc_enumerate(out_dev);
    }
    pub fn ra8_usb_hmsc_read10(lun: u8, lba: u32, count: u16, out_buf: [*]u8) u16 {
        return hal.abi.ra8_usb_hmsc_read10(lun, lba, count, @ptrCast(out_buf));
    }
    pub fn ra8_usb_hmsc_write10(lun: u8, lba: u32, count: u16, in_buf: [*]const u8) u16 {
        return hal.abi.ra8_usb_hmsc_write10(lun, lba, count, @ptrCast(in_buf));
    }
    pub fn ra8_usb_hmsc_read_capacity(lun: u8, block_count: *u32, block_size: *u32) u16 {
        return hal.abi.ra8_usb_hmsc_read_capacity(lun, block_count, block_size);
    }
};

/// Shared pure-Zig USB selftest / host demo constants, descriptor records, and
/// class-driver helpers (zero `extern fn` declarations).
pub const usb_selftest = struct {
    pub const ok: u32 = core.err.ok;
    pub const invalid_arg: u32 = core.err.invalid_arg;
    pub const invalid_state: u32 = core.err.invalid_state;
    pub const invalid_size: u32 = core.err.invalid_size;
    pub const hw_error: u32 = 516;
    pub const hw_timeout: u32 = 515;
    pub const tx_success_val: u32 = 0;
    pub const tx_no_time_slice: u32 = 0;
    pub const tx_auto_start: u32 = 1;
    pub const tx_wait_forever: u32 = 0xFFFFFFFF;
    pub const tx_thread_bytes: usize = 176;
    pub const tx_sem_bytes: usize = 28;
    pub const tx_suspended: u32 = 3;
    pub const ux_success: u32 = 0;
    pub const ux_error: u32 = 0xFF;
    pub const ux_true: u32 = 1;
    pub const ux_false: u32 = 0;
    pub const ux_device_configured: u32 = 3;
    pub const ux_hid_report_type_input: u32 = 1;
    pub const ux_media_fat_disk: u32 = 0;
    pub const ux_media_is_removable: u32 = 0x100;
    pub const ux_dfu_media_status_ok: u32 = 0;
    pub const ux_dfu_cap_can_download: u32 = 0x01;
    pub const ux_dfu_cap_can_upload: u32 = 0x02;
    pub const ra8_board_led1: u8 = 0;
    pub const ra8_board_led2: u8 = 1;
    pub const ra8_board_bringup_led1: u32 = 1;
    pub const ra8_board_bringup_led2: u32 = 2;
    pub const ra8_board_usb_port_fs: u8 = 0;
    pub const ra8_board_usb_role_device: u8 = 0;
    pub const ra8_board_usbhs_pin_vbus: u16 = 1032;
    pub const ra8_board_usbfs_pin_dp: u16 = 2062;
    pub const ra8_board_usbfs_pin_dm: u16 = 2063;
    pub const ra8_board_usbfs_pin_vbus: u16 = 1031;
    pub const ra8_board_usbfs_pin_vbusen: u16 = 1280;
    pub const ra8_psel_usb_fs: u8 = 19;
    pub const ra8_psel_usb_hs: u8 = 20;
    pub const ra8_usb_speed_fs: u8 = 0;
    pub const ra8_usb_speed_hs: u8 = 1;
    pub const ra8_usb_device_port_fs: u8 = 0;
    pub const ra8_usb_device_port_hs: u8 = 1;
    pub const ra8_usb_class_cdc_acm: u8 = 1;
    pub const ra8_usb_class_hid: u8 = 2;
    pub const ra8_usb_class_msc: u8 = 3;
    pub const ra8_usb_class_dfu: u8 = 4;
    pub const ra8_usb_desc_hid_protocol_none: u8 = 0;
    pub const ra8_usb_desc_hid_protocol_keyboard: u8 = 1;
    pub const ra8_usb_desc_langid_en_us: u16 = 1033;
    pub const hid_thread_stack: u32 = 4096;
    pub const hid_host_stack: u32 = 8192;
    pub const hid_usbx_pool_bytes: u32 = 32768;
    pub const hid_idle_ticks: u32 = 50;
    pub const hid_boot_wait_ticks: u32 = 500;
    pub const hid_retry_ticks: u32 = 3000;
    pub const hid_baud: u32 = 115200;
    pub const hid_dev_priority: u32 = 8;
    pub const hid_host_priority: u32 = 24;
    pub const hid_report_len = 8;
    pub const hid_rounds: u32 = 8;
    pub const hid_read_buf: usize = 64;
    pub const hid_dev_addr: u8 = 1;
    pub const hid_ep_in_num: u8 = 1;
    pub const hid_pipe_in: u8 = 1;
    pub const hid_mps: u16 = 64;
    pub const hid_no_mismatch: u32 = 0xFFFFFFFF;
    pub const fs_type_unknown: u8 = 0;
    pub const fs_type_fat12_val: u8 = 12;
    pub const fs_type_fat16_val: u8 = 16;
    pub const fs_type_fat32: u8 = 32;
    pub const fs_type_exfat: u8 = 64;
    pub const thread_stack_val: u32 = 4096;
    pub const host_stack_val: u32 = 8192;
    pub const usbx_pool_bytes: u32 = 32768;
    pub const block_size_val = 512;
    pub const idle_ticks: u32 = 50;
    pub const boot_wait_ticks: u32 = 500;
    pub const retry_ticks: u32 = 5000;
    pub const baud_val: u32 = 115200;
    pub const dev_priority: u32 = 8;
    pub const host_priority: u32 = 24;
    pub const mram_base_addr_val: usize = 0x02000000;
    pub const mram_bytes_val: u32 = 0x00100000;
    pub const fat_reserved_sectors_val = 1;
    pub const fat_num_fats_val = 1;
    pub const fat_fat_sectors_val = 17;
    pub const fat_root_entries_val = 512;
    pub const fat_root_lba_val: u32 = 18;
    pub const fat_data_lba_val: u32 = 50;
    pub const fat_total_sectors: u32 = 4146;
    pub const fat_first_cluster_val: u32 = 2;
    pub const fat_mram_clusters: u32 = 2048;
    pub const fat_last_mram_clus_val: u32 = 2049;
    pub const print_cap: usize = 160;
    pub const burst_blocks_val: u16 = 8;
    pub const burst_bytes_val: usize = 4096;
    pub const target_lun_val: u8 = 0;
    pub const wp_probe_lba_val: u32 = 50;
    pub const no_mismatch_val: u32 = 0xFFFFFFFF;
    pub const fat_fat_lba_val: u32 = 1;
    pub const ra8_ok_u16: u16 = 0;
    pub const ra8_spi_mode_0: u8 = 0;
    pub const ra8_sdmmc_spi_clock_init_hz: u32 = 400_000;
    pub const fw_clock_module_uart_val: u8 = 2;
    pub const ra8_board_pmod2_sci_channel: u8 = 0;
    pub const ra8_xspi_lio_1s1s1s: u16 = 0;

    pub const BringupCfg = board.bringup.Cfg;
    pub const BringupOut = board.bringup.Rates;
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
    pub const DescHid = extern struct { in_ep: u8 = 0, data_bytes: u16 = 0, poll_interval_ms: u8 = 0, report_bytes: u16 = 0, boot_interface: bool = false, protocol: u8 = 0 };
    pub const DescCdcAcm = extern struct { notify_ep: u8 = 0, notify_bytes: u16 = 0, notify_interval_ms: u8 = 0, out_ep: u8 = 0, in_ep: u8 = 0, data_bytes: u16 = 0, high_speed: bool = false };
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
    pub const HidEvent = extern struct {
        report_id: u32 = 0,
        report_type: u32 = 0,
        length: u32 = 0,
        buffer: [32]u8 = @splat(0),
    };
    pub const HidParam = extern struct {
        activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
        deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
        report_address: ?[*]u8 = null,
        report_id: u32 = 0,
        report_length: u32 = 0,
        callback: ?*const fn (?*anyopaque, *HidEvent) callconv(.c) u32 = null,
        get_callback: ?*const fn (?*anyopaque, *HidEvent) callconv(.c) u32 = null,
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
    pub const HmscDevice = usb_host_compat.HmscDevice;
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
    pub const CdcAcmParam = extern struct {
        activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
        deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
        parameter_change: ?*const anyopaque = null,
    };
    pub const DfuParam = extern struct {
        will_detach: u32 = 0,
        capabilities: u32 = 0,
        activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
        deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
        read: ?*const fn (?*anyopaque, u32, [*]u8, u32, *u32) callconv(.c) u32 = null,
        write: ?*const fn (?*anyopaque, u32, [*]u8, u32, *u32) callconv(.c) u32 = null,
        get_status: ?*const fn (?*anyopaque, *u32) callconv(.c) u32 = null,
        notify: ?*const fn (?*anyopaque, u32) callconv(.c) u32 = null,
        framework: ?[*]u8 = null,
        framework_length: u32 = 0,
    };
    pub const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };
    pub const SciSpiCfg = extern struct { baud_hz: u32 = 0, pclk_hz: u32 = 0, mode: u8 = 0, lsb_first: bool = false };
    pub const SdmmcSpiTransport = extern struct {
        set_clock: ?*const fn (?*const anyopaque, u32) callconv(.c) u16 = null,
        cs: ?*const fn (?*const anyopaque, bool) callconv(.c) u16 = null,
        xfer: ?*const fn (?*const anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) u16 = null,
        ctx: ?*const anyopaque = null,
    };

    pub const hid_driver: ClassDriver = .{ .name = "ux_slave_class_hid", .entry = @ptrCast(&usb_rt.cdc_hid._ux_device_class_hid_entry) };
    pub const msc_driver: ClassDriver = .{ .name = "ux_slave_class_storage", .entry = @ptrCast(&usb_rt.msc._ux_device_class_storage_entry) };
    pub const cdc_driver: ClassDriver = .{ .name = "ux_slave_class_cdc_acm", .entry = @ptrCast(&usb_rt.cdc_hid._ux_device_class_cdc_acm_entry) };
    pub const dfu_driver: ClassDriver = .{ .name = "ux_slave_class_dfu", .entry = @ptrCast(&usb_rt.dfu._ux_device_class_dfu_entry) };

    pub inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32 {
        return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
    }
    pub inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32 {
        return board.abi.ra8_board_uart_console_write(data, len);
    }
    pub const ra8_board_led_on = board.leds.on;
    pub const ra8_board_led_toggle = board.leds.toggle;
    pub const ra8_board_usb_port_init = board.usb.portInit;
    pub const ra8_board_io_expander_set_usbhs_host_mode = board.io_expander.setUsbhsHostMode;
    pub const ra8_board_usbhs_pwr_set = board.usb.hsPowerSet;
    pub const ra8_pfs_route_peripheral = hal.abi.ra8_pfs_route_peripheral;
    pub const ra8_cgc_usbfs_clock_enable = hal.abi.ra8_cgc_usbfs_clock_enable;
    pub const ra8_cgc_usbhs_pll_enable = hal.abi.ra8_cgc_usbhs_pll_enable;
    pub const ra8_isr_globals_enable = hal.isr.enableGlobals;
    pub const ra8_time_ms = core.time.ms;
    pub const ra8_time_on_tick = core.time.onTick;
    pub const ra8_delay_ms = core.time.delayMs;
    pub const ra8_usb_host_init = hal.abi.ra8_usb_host_init;
    pub const ra8_usb_host_deinit = hal.abi.ra8_usb_host_deinit;
    pub const ra8_usb_host_bus_reset = hal.abi.ra8_usb_host_bus_reset;
    pub const ra8_usb_host_set_uact = hal.abi.ra8_usb_host_set_uact;
    pub const ra8_usb_host_control_xfer = hal.abi.ra8_usb_host_control_xfer;
    pub const ra8_usb_host_line_state = hal.abi.ra8_usb_host_line_state;
    pub const ra8_usb_host_set_target = hal.abi.ra8_usb_host_set_target;
    pub const ra8_usb_host_pipe_setup = usb_host_compat.ra8_usb_host_pipe_setup;
    pub const ra8_usb_host_bulk_in = usb_host_compat.ra8_usb_host_bulk_in;
    pub const ra8_usb_host_bulk_out = usb_host_compat.ra8_usb_host_bulk_out;
    pub const ra8_usb_hmsc_init = usb_host_compat.ra8_usb_hmsc_init;
    pub const ra8_usb_hmsc_close = usb_host_compat.ra8_usb_hmsc_close;
    pub const ra8_usb_hmsc_enumerate = usb_host_compat.ra8_usb_hmsc_enumerate;
    pub const ra8_usb_hmsc_read10 = usb_host_compat.ra8_usb_hmsc_read10;
    pub const ra8_usb_hmsc_write10 = usb_host_compat.ra8_usb_hmsc_write10;
    pub const ra8_usb_hmsc_read_capacity = usb_host_compat.ra8_usb_hmsc_read_capacity;
    pub const ra8_usb_device_compose = usb_pal.abi.ra8_usb_device_compose;
    pub const ra8_usb_device_open = usb_pal.abi.ra8_usb_device_open;
    pub const ra8_usb_device_attach = hal.abi.ra8_usb_device_attach;
    pub const ux_dcd_ra8_usb_initialize = ux_dcd.ux_dcd_ra8_usb_initialize;
    pub const ux_dcd_ra8_usb_irq_reenable = ux_dcd.ux_dcd_ra8_usb_irq_reenable;
    pub inline fn ux_device_port_stack_ops() *const anyopaque {
        return @ptrCast(ux_dcd.ux_device_port_stack_ops());
    }
    pub inline fn ux_device_port_stack_ops_with_dcd() *const anyopaque {
        return @ptrCast(ux_dcd.ux_device_port_stack_ops_with_dcd());
    }
    pub inline fn _ux_device_class_hid_event_set(hid: ?*anyopaque, ev: *HidEvent) u32 {
        return usb_rt.cdc_hid._ux_device_class_hid_event_set(@ptrCast(@alignCast(hid)), @ptrCast(@alignCast(ev)));
    }
    pub inline fn _ux_device_class_cdc_acm_read(cdc: ?*anyopaque, buf: [*]u8, req_len: u32, actual: *u32) u32 {
        return usb_rt.cdc_hid._ux_device_class_cdc_acm_read(@ptrCast(@alignCast(cdc)), buf, req_len, @ptrCast(actual));
    }
    pub inline fn _ux_device_class_cdc_acm_write(cdc: ?*anyopaque, buf: [*]u8, req_len: u32, actual: *u32) u32 {
        return usb_rt.cdc_hid._ux_device_class_cdc_acm_write(@ptrCast(@alignCast(cdc)), buf, req_len, @ptrCast(actual));
    }
    pub inline fn ra8_io_blockdev_usbmsc_init(bd: *BlockDev, st: *BlockDevUsbState, lun: u8) u32 {
        return io.abi.ra8_io_blockdev_usbmsc_init(@ptrCast(@alignCast(bd)), st, lun);
    }
    pub inline fn ra8_io_blockdev_as_fs_backend(bd: *const BlockDev, out: *FsBackend) u32 {
        return io.abi.ra8_io_blockdev_as_fs_backend(@ptrCast(@alignCast(bd)), out);
    }
    pub inline fn ra8_fs_mount(backend: *const FsBackend, out_mount: *?*FsMountHeader) u32 {
        return fs.abi.ra8_fs_mount(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(out_mount)));
    }
    pub const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
    pub const ra8_board_clock = board.clock.handle;
    pub inline fn fw_clock_rate_for(clk: *const anyopaque, m: FwClockModule, out_hz: *u32) u16 {
        return if_api.clock.rateFor(@ptrCast(@alignCast(clk)), .{ .kind = m.kind, .index = m.index }, out_hz);
    }
    pub const ra8_board_pmod2_spi_bus_init = board.pins.pmod2SpiInit;
    pub const ra8_board_pmod2_spi_cs_set = board.pins.pmod2SpiCsSet;
    pub inline fn ra8_sci_spi_init(channel: u8, cfg: *const SciSpiCfg) u16 {
        return hal.abi.ra8_sci_spi_init(channel, @ptrCast(@alignCast(cfg)));
    }
    pub const ra8_sci_spi_set_clock = hal.abi.ra8_sci_spi_set_clock;
    pub const ra8_sci_spi_xfer = hal.abi.ra8_sci_spi_xfer;
    pub const ra8_sdmmc_spi_init = sdmmc.abi.ra8_sdmmc_spi_init;
    pub const ra8_sdmmc_spi_get_capacity = sdmmc.abi.ra8_sdmmc_spi_get_capacity;
    pub const ra8_sdmmc_spi_read_block = sdmmc.abi.ra8_sdmmc_spi_read_block;
    pub const ra8_board_io_expander_set_octospi_active = board.io_expander.setOctospiActive;
    pub const ra8_board_xspi_pins_init = board.pins.xspiInit;
    pub const ra8_xspi_init = hal.abi.ra8_xspi_init;
    pub const ra8_xspi_flash_read = hal.abi.ra8_xspi_flash_read;
    pub const ra8_xspi_flash_program = hal.abi.ra8_xspi_flash_program;
    pub const ra8_xspi_flash_erase_sector = hal.abi.ra8_xspi_flash_erase_sector;
    pub const ra8_xspi_flash_read_id = hal.abi.ra8_xspi_flash_read_id;

    pub fn markDeviceConfigured() void {
        if (usb_rt.system.slave()) |slave| {
            slave.ux_system_slave_device.ux_slave_device_state = ux_device_configured;
        }
    }

    pub fn senseStatus(key: u8, code: u8, qualifier: u8) u32 {
        return @as(u32, key) | (@as(u32, code) << 8) | (@as(u32, qualifier) << 16);
    }

    pub const _tx_timer_interrupt = rtos_compat._tx_timer_interrupt;
    pub const _txe_thread_resume = rtos_compat._txe_thread_resume;
};
