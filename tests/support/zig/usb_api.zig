//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/usb/**`.
//! Replaces `translate_c` over `ra8_usb*.h`, `ra8_usb_pal.h`, `ra8_dfu.h`,
//! `ra8_rot.h`, and `fw_crypto.h` with verified C-ABI bindings backed by
//! `host_common_api`, `ra8_regs`, and `ra8_hal`.

const common = @import("host_common_api");
const ra8_hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const fw_crypto = @import("fw_crypto");
const ra8_dfu = @import("ra8_dfu");
const ra8_rot = @import("ra8_rot");

// ---- Re-exports from host_common_api ------------------------------------
pub const Ra8Err = common.Ra8Err;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_estop = common.k_ra8_err_estop;
pub const k_ra8_err_not_empty = common.k_ra8_err_not_empty;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;

pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_gpio_conflict = common.k_ra8_err_gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_hw_unmapped = common.k_ra8_err_hw_unmapped;

pub const k_ra8_err_comm_error = common.k_ra8_err_comm_error;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_protocol_error = common.k_ra8_err_protocol_error;
pub const k_ra8_err_nack = common.k_ra8_err_nack;
pub const k_ra8_err_conflict = common.k_ra8_err_conflict;
pub const k_ra8_err_retry_limit = common.k_ra8_err_retry_limit;

pub const k_ra8_err_validation_failed = common.k_ra8_err_validation_failed;
pub const k_ra8_err_checksum_mismatch = common.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_range_check_failed = common.k_ra8_err_range_check_failed;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const Ra8FakeMmioLimits = common.Ra8FakeMmioLimits;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const Ra8Mstp = common.Ra8Mstp;
pub const k_ra8_mstp_usbfs = common.k_ra8_mstp_usbfs;
pub const k_ra8_mstp_usbhs = common.k_ra8_mstp_usbhs;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

pub const usb_regs = soc.usb;

// ---- ra8_usb_device.h / ra8_usb.h ------------------------------------------
pub const Ra8UsbSpeed = u8;
pub const k_ra8_usb_speed_fs: Ra8UsbSpeed = 0;
pub const k_ra8_usb_speed_hs: Ra8UsbSpeed = 1;

pub const Ra8UsbDevState = u8;
pub const k_ra8_usb_dev_state_powered: Ra8UsbDevState = 0;
pub const k_ra8_usb_dev_state_default: Ra8UsbDevState = 1;
pub const k_ra8_usb_dev_state_address: Ra8UsbDevState = 2;
pub const k_ra8_usb_dev_state_configured: Ra8UsbDevState = 3;
pub const k_ra8_usb_dev_state_suspended: Ra8UsbDevState = 4;

pub const Ra8UsbEpDir = u8;
pub const k_ra8_usb_ep_dir_out: Ra8UsbEpDir = 0;
pub const k_ra8_usb_ep_dir_in: Ra8UsbEpDir = 1;

pub const Ra8UsbEpType = u8;
pub const k_ra8_usb_ep_type_bulk: Ra8UsbEpType = 0;
pub const k_ra8_usb_ep_type_intr: Ra8UsbEpType = 1;
pub const k_ra8_usb_ep_type_iso: Ra8UsbEpType = 2;

pub const Ra8UsbSetup = ra8_hal.usb.Setup;
pub const Ra8UsbEventFn = ?*const fn (?*anyopaque, Ra8UsbSpeed, u16) callconv(.c) void;

pub extern fn ra8_usb_device_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_device_deinit(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_device_attach(speed: Ra8UsbSpeed, attached: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_get_status(speed: Ra8UsbSpeed, out_mask: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_clear_status(speed: Ra8UsbSpeed, mask: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_get_device_state(speed: Ra8UsbSpeed, out_state: ?*Ra8UsbDevState) callconv(.c) Ra8Err;
pub extern fn ra8_usb_set_address(speed: Ra8UsbSpeed, address: u8) callconv(.c) Ra8Err;
pub extern fn ra8_usb_device_busreset_rearm(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_configure_endpoint(
    speed: Ra8UsbSpeed,
    pipe_num: u8,
    ep_addr: u8,
    dir: Ra8UsbEpDir,
    ep_type: Ra8UsbEpType,
    max_packet: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_stall_endpoint(speed: Ra8UsbSpeed, pipe_num: u8) callconv(.c) Ra8Err;
pub extern fn ra8_usb_queue_in(
    speed: Ra8UsbSpeed,
    pipe_num: u8,
    data: ?[*]const u8,
    len: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_queue_out(
    speed: Ra8UsbSpeed,
    pipe_num: u8,
    out_buf: ?[*]u8,
    inout_len: ?*u16,
    rearm: bool,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_rearm_out_pipe(speed: Ra8UsbSpeed, pipe_num: u8) callconv(.c) Ra8Err;
pub extern fn ra8_usb_park_out_pipe(speed: Ra8UsbSpeed, pipe_num: u8) callconv(.c) Ra8Err;
pub extern fn ra8_usb_read_setup_if_valid(
    speed: Ra8UsbSpeed,
    out_setup: ?*Ra8UsbSetup,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_read_setup_unconditional(
    speed: Ra8UsbSpeed,
    out_setup: ?*Ra8UsbSetup,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_control_response(speed: Ra8UsbSpeed, accept: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_dcp_in_data(
    speed: Ra8UsbSpeed,
    data: ?[*]const u8,
    len: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_dcp_out_arm(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_dcp_out_read(
    speed: Ra8UsbSpeed,
    buf: ?[*]u8,
    cap: u16,
    out_rx: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_attach_handler(
    speed: Ra8UsbSpeed,
    fn_ptr: Ra8UsbEventFn,
    ctx: ?*anyopaque,
) callconv(.c) void;
pub extern fn ra8_usb_dispatch(speed: Ra8UsbSpeed) callconv(.c) void;
pub extern fn ra8_usb_intsts0_snapshot(speed: Ra8UsbSpeed) callconv(.c) u16;
pub extern fn ra8_usb_enter_stop(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_exit_stop(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;

// ---- ra8_usb_host.h --------------------------------------------------------
pub extern fn ra8_usb_host_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_deinit(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_bus_reset(speed: Ra8UsbSpeed, assert_reset: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_set_uact(speed: Ra8UsbSpeed, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_setup_request(
    speed: Ra8UsbSpeed,
    setup: ?*const Ra8UsbSetup,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_control_xfer(
    speed: Ra8UsbSpeed,
    setup: ?*const Ra8UsbSetup,
    data: ?[*]u8,
    data_len: u16,
    out_received: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_ctrl_stage() callconv(.c) u8;
pub extern fn ra8_usb_host_line_state(speed: Ra8UsbSpeed) callconv(.c) u16;
pub extern fn ra8_usb_host_set_target(speed: Ra8UsbSpeed, dev_addr: u8) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_pipe_setup(
    speed: Ra8UsbSpeed,
    pipe_num: u8,
    dev_addr: u8,
    ep_num: u8,
    device_to_host: bool,
    max_packet: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_bulk_out(
    speed: Ra8UsbSpeed,
    pipe_num: u8,
    data: ?[*]const u8,
    len: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_bulk_in(
    speed: Ra8UsbSpeed,
    pipe_num: u8,
    buf: ?[*]u8,
    max_len: u16,
    out_received: ?*u16,
) callconv(.c) Ra8Err;

// ---- ra8_usb_cdc.h ---------------------------------------------------------
pub const Ra8UsbCdcPipe = u8;
pub const k_ra8_cdc_pipe_bulk_in: Ra8UsbCdcPipe = 1;
pub const k_ra8_cdc_pipe_bulk_out: Ra8UsbCdcPipe = 2;
pub const k_ra8_cdc_pipe_intr_in: Ra8UsbCdcPipe = 6;

pub const Ra8UsbCdcEp = u8;
pub const k_ra8_cdc_ep_bulk_in_addr: Ra8UsbCdcEp = 1;
pub const k_ra8_cdc_ep_bulk_out_addr: Ra8UsbCdcEp = 2;
pub const k_ra8_cdc_ep_intr_in_addr: Ra8UsbCdcEp = 3;

pub const Ra8UsbCdcPacket = u16;
pub const k_ra8_cdc_bulk_max_packet_fs: Ra8UsbCdcPacket = 64;
pub const k_ra8_cdc_bulk_max_packet_hs: Ra8UsbCdcPacket = 512;
pub const k_ra8_cdc_intr_max_packet: Ra8UsbCdcPacket = 8;

pub const Ra8UsbCdcRequest = u8;
pub const k_ra8_cdc_req_set_line_coding: Ra8UsbCdcRequest = 0x20;
pub const k_ra8_cdc_req_get_line_coding: Ra8UsbCdcRequest = 0x21;
pub const k_ra8_cdc_req_set_control_line_state: Ra8UsbCdcRequest = 0x22;

pub const Ra8UsbCdcLineState = u16;
pub const k_ra8_cdc_line_state_dtr: Ra8UsbCdcLineState = 0x0001;
pub const k_ra8_cdc_line_state_rts: Ra8UsbCdcLineState = 0x0002;

pub const Ra8UsbCdcLineCoding = extern struct {
    dte_rate: u32 = 0,
    char_format: u8 = 0,
    parity_type: u8 = 0,
    data_bits: u8 = 0,
};

pub extern fn ra8_usb_cdc_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_attach(attached: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_send(data: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_recv(out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_handle_setup(setup: ?*const Ra8UsbSetup) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_get_line_coding(out: ?*Ra8UsbCdcLineCoding) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_get_line_state(out_dtr: ?*bool, out_rts: ?*bool) callconv(.c) Ra8Err;

// ---- ra8_usb_hmsc.h --------------------------------------------------------
pub const Ra8UsbHmscPipe = u8;
pub const k_ra8_hmsc_pipe_bulk_in: Ra8UsbHmscPipe = 3;
pub const k_ra8_hmsc_pipe_bulk_out: Ra8UsbHmscPipe = 4;

pub const Ra8UsbHmscPacket = u16;
pub const k_ra8_hmsc_bulk_max_packet_fs: Ra8UsbHmscPacket = 64;
pub const k_ra8_hmsc_bulk_max_packet_hs: Ra8UsbHmscPacket = 512;

pub const Ra8UsbHmscClass = u8;
pub const k_ra8_hmsc_class_msc: Ra8UsbHmscClass = 0x08;
pub const k_ra8_hmsc_subclass_scsi: Ra8UsbHmscClass = 0x06;
pub const k_ra8_hmsc_protocol_bbb: Ra8UsbHmscClass = 0x50;

pub const Ra8UsbHmscRequest = u8;
pub const k_ra8_hmsc_req_mass_storage_reset: Ra8UsbHmscRequest = 0xFF;
pub const k_ra8_hmsc_req_get_max_lun: Ra8UsbHmscRequest = 0xFE;

pub const Ra8UsbHmscMaxLun = u8;
pub const k_ra8_hmsc_max_lun: Ra8UsbHmscMaxLun = 4;

pub const Ra8UsbHmscCswStatus = u8;
pub const k_ra8_hmsc_csw_status_passed: Ra8UsbHmscCswStatus = 0x00;
pub const k_ra8_hmsc_csw_status_failed: Ra8UsbHmscCswStatus = 0x01;
pub const k_ra8_hmsc_csw_status_phase_error: Ra8UsbHmscCswStatus = 0x02;

pub const Ra8UsbHmscScsi = u8;
pub const k_ra8_hmsc_scsi_test_unit_ready: Ra8UsbHmscScsi = 0x00;
pub const k_ra8_hmsc_scsi_request_sense: Ra8UsbHmscScsi = 0x03;
pub const k_ra8_hmsc_scsi_inquiry: Ra8UsbHmscScsi = 0x12;
pub const k_ra8_hmsc_scsi_read_capacity_10: Ra8UsbHmscScsi = 0x25;
pub const k_ra8_hmsc_scsi_read_10: Ra8UsbHmscScsi = 0x28;
pub const k_ra8_hmsc_scsi_write_10: Ra8UsbHmscScsi = 0x2A;

pub const Ra8UsbHmscRespSize = u16;
pub const k_ra8_hmsc_inquiry_resp_len: Ra8UsbHmscRespSize = 36;
pub const k_ra8_hmsc_read_capacity_resp_len: Ra8UsbHmscRespSize = 8;
pub const k_ra8_hmsc_block_size_default: Ra8UsbHmscRespSize = 512;

pub const Ra8UsbHmscDevice = ra8_hal.usb.HmscDevice;

pub const Ra8UsbHmscInquiryResponse = extern struct {
    peripheral_qualifier: u8 = 0,
    peripheral_device_type: u8 = 0,
    removable: u8 = 0,
    version: u8 = 0,
    vendor_id: [8]u8 = @splat(0),
    product_id: [16]u8 = @splat(0),
    product_revision: [4]u8 = @splat(0),
};

pub const Ra8UsbHmscAttachFn = ?*const fn (?*anyopaque, ?*const Ra8UsbHmscDevice) callconv(.c) void;

pub extern fn ra8_usb_hmsc_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_close() callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_enumerate(out_device: ?*Ra8UsbHmscDevice) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_attach_callback(
    on_attach: Ra8UsbHmscAttachFn,
    ctx: ?*anyopaque,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_inquiry(
    target_lun: u8,
    response: ?*Ra8UsbHmscInquiryResponse,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_read_capacity(
    target_lun: u8,
    block_count: ?*u32,
    block_size: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_read10(
    target_lun: u8,
    lba: u32,
    block_count: u16,
    out_buf: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_write10(
    target_lun: u8,
    lba: u32,
    block_count: u16,
    in_buf: ?[*]const u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_build_cbw(
    target_lun: u8,
    data_transfer_length: u32,
    data_in: bool,
    cdb: ?[*]const u8,
    cdb_len: u8,
    out_cbw: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_decode_csw(
    csw: ?[*]const u8,
    expected_tag: u32,
    out_status: ?*Ra8UsbHmscCswStatus,
) callconv(.c) Ra8Err;

// ---- ra8_usb_paud.h --------------------------------------------------------
pub const Ra8UsbPaudPipe = u8;
pub const k_ra8_paud_pipe_iso_in: Ra8UsbPaudPipe = 1;
pub const k_ra8_paud_pipe_iso_out: Ra8UsbPaudPipe = 2;

pub const Ra8UsbPaudEp = u8;
pub const k_ra8_paud_ep_iso_in_addr: Ra8UsbPaudEp = 1;
pub const k_ra8_paud_ep_iso_out_addr: Ra8UsbPaudEp = 2;

pub const Ra8UsbPaudPacket = u16;
pub const k_ra8_paud_iso_max_packet_fs_default: Ra8UsbPaudPacket = 192;
pub const k_ra8_paud_iso_max_packet_fs: Ra8UsbPaudPacket = 1023;
pub const k_ra8_paud_iso_max_packet_hs: Ra8UsbPaudPacket = 1024;

pub const Ra8UsbPaudClass = u8;
pub const k_ra8_paud_class_audio: Ra8UsbPaudClass = 0x01;
pub const k_ra8_paud_subclass_control: Ra8UsbPaudClass = 0x01;
pub const k_ra8_paud_subclass_streaming: Ra8UsbPaudClass = 0x02;
pub const k_ra8_paud_protocol_none: Ra8UsbPaudClass = 0x00;

pub const Ra8UsbPaudRequest = u8;
pub const k_ra8_paud_req_set_cur: Ra8UsbPaudRequest = 0x01;
pub const k_ra8_paud_req_get_cur: Ra8UsbPaudRequest = 0x81;
pub const k_ra8_paud_req_set_min: Ra8UsbPaudRequest = 0x02;
pub const k_ra8_paud_req_get_min: Ra8UsbPaudRequest = 0x82;
pub const k_ra8_paud_req_set_max: Ra8UsbPaudRequest = 0x03;
pub const k_ra8_paud_req_get_max: Ra8UsbPaudRequest = 0x83;
pub const k_ra8_paud_req_set_res: Ra8UsbPaudRequest = 0x04;
pub const k_ra8_paud_req_get_res: Ra8UsbPaudRequest = 0x84;
pub const k_ra8_paud_req_get_stat: Ra8UsbPaudRequest = 0xFF;

pub const Ra8UsbPaudControlSel = u8;
pub const k_ra8_paud_ctl_mute: Ra8UsbPaudControlSel = 0x01;
pub const k_ra8_paud_ctl_volume: Ra8UsbPaudControlSel = 0x02;
pub const k_ra8_paud_ctl_sample_rate: Ra8UsbPaudControlSel = 0x01;

pub const Ra8UsbPaudFormat = extern struct {
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    bytes_per_sample: u8 = 0,
};

pub const Ra8UsbPaudSetupFn = ?*const fn (?*anyopaque, ?*const Ra8UsbSetup) callconv(.c) Ra8Err;

pub extern fn ra8_usb_paud_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_close() callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_set_descriptors(desc: ?[*]const u8, desc_len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_send_frame(frame: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_recv_frame(
    buf: ?[*]u8,
    max_len: u16,
    got_len: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_set_format(format: Ra8UsbPaudFormat) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_get_format(out_format: ?*Ra8UsbPaudFormat) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_set_volume(volume_q8_8: i16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_get_volume(out_volume: ?*i16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_attach_setup_handler(
    setup_fn: Ra8UsbPaudSetupFn,
    ctx: ?*anyopaque,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_paud_handle_setup(setup: ?*const Ra8UsbSetup) callconv(.c) Ra8Err;

// ---- ra8_usb_pmsc.h --------------------------------------------------------
pub const Ra8UsbPmscPipe = u8;
pub const k_ra8_pmsc_pipe_bulk_in: Ra8UsbPmscPipe = 3;
pub const k_ra8_pmsc_pipe_bulk_out: Ra8UsbPmscPipe = 4;

pub const Ra8UsbPmscEndpoint = u8;
pub const k_ra8_pmsc_ep_bulk_in: Ra8UsbPmscEndpoint = 1;
pub const k_ra8_pmsc_ep_bulk_out: Ra8UsbPmscEndpoint = 2;

pub const Ra8UsbPmscPacket = u16;
pub const k_ra8_pmsc_bulk_max_packet_fs: Ra8UsbPmscPacket = 64;
pub const k_ra8_pmsc_bulk_max_packet_hs: Ra8UsbPmscPacket = 512;

pub const Ra8UsbPmscClass = u8;
pub const k_ra8_pmsc_class_msc: Ra8UsbPmscClass = 0x08;
pub const k_ra8_pmsc_subclass_scsi: Ra8UsbPmscClass = 0x06;
pub const k_ra8_pmsc_protocol_bbb: Ra8UsbPmscClass = 0x50;

pub const Ra8UsbPmscRequest = u8;
pub const k_ra8_pmsc_req_mass_storage_reset: Ra8UsbPmscRequest = 0xFF;
pub const k_ra8_pmsc_req_get_max_lun: Ra8UsbPmscRequest = 0xFE;

pub const Ra8UsbPmscMaxLun = u8;
pub const k_ra8_pmsc_max_lun: Ra8UsbPmscMaxLun = 0;

pub const Ra8UsbPmscCswStatus = u8;
pub const k_ra8_pmsc_csw_status_passed: Ra8UsbPmscCswStatus = 0x00;
pub const k_ra8_pmsc_csw_status_failed: Ra8UsbPmscCswStatus = 0x01;
pub const k_ra8_pmsc_csw_status_phase_error: Ra8UsbPmscCswStatus = 0x02;

pub const Ra8UsbPmscScsi = u8;
pub const k_ra8_pmsc_scsi_test_unit_ready: Ra8UsbPmscScsi = 0x00;
pub const k_ra8_pmsc_scsi_request_sense: Ra8UsbPmscScsi = 0x03;
pub const k_ra8_pmsc_scsi_inquiry: Ra8UsbPmscScsi = 0x12;
pub const k_ra8_pmsc_scsi_mode_sense_6: Ra8UsbPmscScsi = 0x1A;
pub const k_ra8_pmsc_scsi_read_capacity_10: Ra8UsbPmscScsi = 0x25;
pub const k_ra8_pmsc_scsi_read_10: Ra8UsbPmscScsi = 0x28;
pub const k_ra8_pmsc_scsi_write_10: Ra8UsbPmscScsi = 0x2A;

pub const Ra8UsbPmscRespSize = u16;
pub const k_ra8_pmsc_inquiry_resp_len: Ra8UsbPmscRespSize = 36;
pub const k_ra8_pmsc_read_capacity_resp_len: Ra8UsbPmscRespSize = 8;
pub const k_ra8_pmsc_request_sense_resp_len: Ra8UsbPmscRespSize = 18;
pub const k_ra8_pmsc_mode_sense_resp_len: Ra8UsbPmscRespSize = 4;
pub const k_ra8_pmsc_block_size_default: Ra8UsbPmscRespSize = 512;

pub const Ra8UsbPmscInquiryField = u8;
pub const k_ra8_pmsc_inq_vendor_len: Ra8UsbPmscInquiryField = 8;
pub const k_ra8_pmsc_inq_product_len: Ra8UsbPmscInquiryField = 16;
pub const k_ra8_pmsc_inq_revision_len: Ra8UsbPmscInquiryField = 4;

pub const Ra8UsbPmscReadBlockFn = ?*const fn (?*anyopaque, u32, u32, ?[*]u8) callconv(.c) Ra8Err;
pub const Ra8UsbPmscWriteBlockFn = ?*const fn (?*anyopaque, u32, u32, ?[*]const u8) callconv(.c) Ra8Err;
pub const Ra8UsbPmscGetCapacityFn = ?*const fn (?*anyopaque, ?*u32, ?*u32) callconv(.c) Ra8Err;
pub const Ra8UsbPmscGetInquiryFn = ?*const fn (?*anyopaque, ?[*]u8, ?[*]u8, ?[*]u8) callconv(.c) Ra8Err;

pub const Ra8UsbPmscStorage = extern struct {
    read_block: Ra8UsbPmscReadBlockFn = null,
    write_block: Ra8UsbPmscWriteBlockFn = null,
    get_capacity: Ra8UsbPmscGetCapacityFn = null,
    get_inquiry: Ra8UsbPmscGetInquiryFn = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_usb_pmsc_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pmsc_close() callconv(.c) Ra8Err;
pub extern fn ra8_usb_pmsc_attach_storage(storage: ?*const Ra8UsbPmscStorage) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pmsc_step() callconv(.c) Ra8Err;
pub extern fn ra8_usb_pmsc_feed_cbw(cbw: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pmsc_dispatch_command(
    data_buf: ?[*]u8,
    data_buf_capacity: u32,
    data_len: ?*u32,
    csw_status: ?*Ra8UsbPmscCswStatus,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pmsc_build_csw(
    csw_status: Ra8UsbPmscCswStatus,
    residue: u32,
    out_csw: ?[*]u8,
) callconv(.c) Ra8Err;

// ---- ra8_usb_pal.h ---------------------------------------------------------
pub const Ra8UsbPalLimits = u16;
pub const k_ra8_usb_pal_ep_max: Ra8UsbPalLimits = 10;
pub const k_ra8_usb_pal_ep0_max_packet: Ra8UsbPalLimits = 64;
pub const k_ra8_usb_pal_bulk_max_fs: Ra8UsbPalLimits = 64;
pub const k_ra8_usb_pal_bulk_max_hs: Ra8UsbPalLimits = 512;
pub const k_ra8_usb_pal_xfer_max: Ra8UsbPalLimits = 1024;
pub const k_ra8_usb_pal_ep_addr_mask: Ra8UsbPalLimits = 0x7F;

pub const Ra8UsbPalEpDir = u8;
pub const k_ra8_usb_pal_ep_dir_out: Ra8UsbPalEpDir = 0;
pub const k_ra8_usb_pal_ep_dir_in: Ra8UsbPalEpDir = 1;

pub const Ra8UsbPalEpType = u8;
pub const k_ra8_usb_pal_ep_type_control: Ra8UsbPalEpType = 0;
pub const k_ra8_usb_pal_ep_type_iso: Ra8UsbPalEpType = 1;
pub const k_ra8_usb_pal_ep_type_bulk: Ra8UsbPalEpType = 2;
pub const k_ra8_usb_pal_ep_type_intr: Ra8UsbPalEpType = 3;

pub const Ra8UsbPalState = u8;
pub const k_ra8_usb_pal_state_detached: Ra8UsbPalState = 0;
pub const k_ra8_usb_pal_state_attached: Ra8UsbPalState = 1;
pub const k_ra8_usb_pal_state_default: Ra8UsbPalState = 2;
pub const k_ra8_usb_pal_state_addressed: Ra8UsbPalState = 3;
pub const k_ra8_usb_pal_state_configd: Ra8UsbPalState = 4;
pub const k_ra8_usb_pal_state_suspended: Ra8UsbPalState = 5;

pub const Ra8UsbPalEvent = u16;
pub const k_ra8_usb_pal_event_none: Ra8UsbPalEvent = 0x0000;
pub const k_ra8_usb_pal_event_reset: Ra8UsbPalEvent = 0x0001;
pub const k_ra8_usb_pal_event_suspend: Ra8UsbPalEvent = 0x0002;
pub const k_ra8_usb_pal_event_resume: Ra8UsbPalEvent = 0x0004;
pub const k_ra8_usb_pal_event_setup: Ra8UsbPalEvent = 0x0008;
pub const k_ra8_usb_pal_event_ep_in: Ra8UsbPalEvent = 0x0010;
pub const k_ra8_usb_pal_event_ep_out: Ra8UsbPalEvent = 0x0020;
pub const k_ra8_usb_pal_event_sof: Ra8UsbPalEvent = 0x0040;
pub const k_ra8_usb_pal_event_attach: Ra8UsbPalEvent = 0x0080;
pub const k_ra8_usb_pal_event_detach: Ra8UsbPalEvent = 0x0100;
pub const k_ra8_usb_pal_event_error: Ra8UsbPalEvent = 0x8000;

pub const Ra8UsbPalEventFn = ?*const fn (?*anyopaque, Ra8UsbSpeed, u16) callconv(.c) void;

pub extern fn ra8_usb_pal_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_attach(attached: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_get_state(out_state: ?*Ra8UsbPalState) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_open(
    ep_addr: u8,
    dir: Ra8UsbPalEpDir,
    ep_type: Ra8UsbPalEpType,
    max_packet: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_recv(
    ep_addr: u8,
    out_buf: ?[*]u8,
    inout_len: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_set_event_handler(
    fn_ptr: Ra8UsbPalEventFn,
    ctx: ?*anyopaque,
) callconv(.c) Ra8Err;

// ---- ra8_dfu.h -------------------------------------------------------------
pub const Ra8DfuLayout = u32;
pub const k_ra8_dfu_mram_base: Ra8DfuLayout = 0x02000000;
pub const k_ra8_dfu_mram_size: Ra8DfuLayout = 0x00100000;
pub const k_ra8_dfu_bl_size: Ra8DfuLayout = 0x00020000;
pub const k_ra8_dfu_slot_a_base: Ra8DfuLayout = 0x02020000;
pub const k_ra8_dfu_slot_b_base: Ra8DfuLayout = 0x0208F000;
pub const k_ra8_dfu_slot_size: Ra8DfuLayout = 0x0006F000;
pub const k_ra8_dfu_page_size: Ra8DfuLayout = 0x00000020;
pub const k_ra8_dfu_hdr_size: Ra8DfuLayout = 0x00000020;
pub const k_ra8_dfu_img_max: Ra8DfuLayout = 0x0006EFE0;
pub const k_ra8_dfu_hdr_offset: Ra8DfuLayout = 0x0006EFE0;
pub const k_ra8_dfu_hdr_magic: Ra8DfuLayout = 0x52413844;
pub const k_ra8_dfu_trigger_magic: Ra8DfuLayout = 0xDF00B007;

pub const Ra8DfuSlot = u8;
pub const k_ra8_dfu_slot_a: Ra8DfuSlot = 0;
pub const k_ra8_dfu_slot_b: Ra8DfuSlot = 1;
pub const k_ra8_dfu_slot_none: Ra8DfuSlot = 2;

pub const ra8_dfu_slot_base = ra8_dfu.abi.ra8_dfu_slot_base;
pub const ra8_dfu_other_slot = ra8_dfu.abi.ra8_dfu_other_slot;
pub fn ra8_dfu_slot_valid(slot: Ra8DfuSlot) bool {
    return ra8_dfu.abi.ra8_dfu_slot_valid(@fromBackingInt(slot));
}
pub const ra8_dfu_slot_seq = ra8_dfu.abi.ra8_dfu_slot_seq;
pub const ra8_dfu_program_prepare = ra8_dfu.abi.ra8_dfu_program_prepare;
pub const ra8_dfu_program_image = ra8_dfu.abi.ra8_dfu_program_image;
pub const ra8_dfu_program_commit = ra8_dfu.abi.ra8_dfu_program_commit;
pub fn ra8_dfu_program_verify(slot: Ra8DfuSlot) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_program_verify(@fromBackingInt(slot));
}

// ---- ra8_rot.h -------------------------------------------------------------
pub const Ra8RotSize = u8;
pub const k_ra8_rot_digest_bytes: Ra8RotSize = 32;
pub const k_ra8_rot_sig_bytes: Ra8RotSize = 64;
pub const k_ra8_rot_pubkey_bytes: Ra8RotSize = 65;

pub const Ra8RotConst = u32;
pub const k_ra8_rot_trailer_magic: Ra8RotConst = 0x524F5431;
pub const k_ra8_rot_version: Ra8RotConst = 0x00000001;
pub const k_ra8_rot_body_max: Ra8RotConst = 0x00100000;

pub const Ra8RotTrailer = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    img_version: u32 = 0,
    body_len: u32 = 0,
    sig_len: u32 = 0,
    digest: [k_ra8_rot_digest_bytes]u8 = @splat(0),
    sig: [k_ra8_rot_sig_bytes]u8 = @splat(0),
};

pub fn ra8_rot_verify_image(
    body: ?[*]const u8,
    body_len: u32,
    trailer: ?*const Ra8RotTrailer,
) Ra8Err {
    return ra8_rot.abi.ra8_rot_verify_image(body, body_len, @ptrCast(trailer));
}
pub fn ra8_rot_trailer_after(
    image_base: ?*const anyopaque,
    body_len: u32,
) ?*const Ra8RotTrailer {
    return @ptrCast(@alignCast(ra8_rot.abi.ra8_rot_trailer_after(image_base, body_len)));
}
pub fn ra8_rot_trailer_image_version(trailer: ?*const Ra8RotTrailer) u32 {
    return ra8_rot.abi.ra8_rot_trailer_image_version(@ptrCast(trailer));
}
pub const ra8_rot_root_public_key = ra8_rot.abi.ra8_rot_root_public_key;

// ---- fw_crypto.h -------------------------------------------------------
pub const FwPsaLimits = u8;
pub const k_ra8_psa_max_keys: FwPsaLimits = 16;
pub const k_ra8_psa_max_key_bytes: FwPsaLimits = 96;
pub const k_ra8_psa_sha256_len: FwPsaLimits = 32;
pub const k_ra8_psa_gcm_nonce_len: FwPsaLimits = 12;
pub const k_ra8_psa_gcm_tag_len: FwPsaLimits = 16;
pub const k_ra8_psa_max_sig_bytes: FwPsaLimits = 96;

pub const FwPsaKeyType = u8;
pub const k_ra8_psa_key_type_raw: FwPsaKeyType = 0;
pub const k_ra8_psa_key_type_aes: FwPsaKeyType = 1;
pub const k_ra8_psa_key_type_hmac: FwPsaKeyType = 2;
pub const k_ra8_psa_key_type_ecc_p256_priv: FwPsaKeyType = 3;
pub const k_ra8_psa_key_type_ecc_p256_pub: FwPsaKeyType = 4;

pub const FwPsaAlg = u8;
pub const k_ra8_psa_alg_none: FwPsaAlg = 0;
pub const k_ra8_psa_alg_sha_256: FwPsaAlg = 1;
pub const k_ra8_psa_alg_aes_gcm: FwPsaAlg = 2;
pub const k_ra8_psa_alg_ecdsa_sha_256: FwPsaAlg = 3;

pub const FwPsaKeyUsage = u32;
pub const k_ra8_psa_usage_none: FwPsaKeyUsage = 0x00;
pub const k_ra8_psa_usage_sign: FwPsaKeyUsage = 0x01;
pub const k_ra8_psa_usage_verify: FwPsaKeyUsage = 0x02;
pub const k_ra8_psa_usage_encrypt: FwPsaKeyUsage = 0x04;
pub const k_ra8_psa_usage_decrypt: FwPsaKeyUsage = 0x08;
pub const k_ra8_psa_usage_derive: FwPsaKeyUsage = 0x10;

pub const fw_psa_key_handle = opaque {};
pub const FwPsaKey = ?*fw_psa_key_handle;

pub const FwPsaKeyAttr = extern struct {
    type: FwPsaKeyType = 0,
    alg: FwPsaAlg = 0,
    usage: FwPsaKeyUsage align(4) = 0,
};

pub const fw_crypto_init = fw_crypto.abi.fw_crypto_init;
pub const fw_crypto_deinit = fw_crypto.abi.fw_crypto_deinit;
pub fn fw_psa_key_import(
    out_handle: ?*FwPsaKey,
    attr: ?*const FwPsaKeyAttr,
    data: ?[*]const u8,
    data_len: usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_key_import(@ptrCast(@alignCast(out_handle)), @ptrCast(@alignCast(attr)), data, data_len);
}
pub fn fw_psa_key_destroy(handle: FwPsaKey) Ra8Err {
    return fw_crypto.abi.fw_psa_key_destroy(@ptrCast(@alignCast(handle)));
}
pub const fw_psa_hash_compute = fw_crypto.abi.fw_psa_hash_compute;
pub fn fw_psa_sign_hash(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    hash: ?[*]const u8,
    hash_len: usize,
    sig: ?[*]u8,
    sig_cap: usize,
    sig_len: ?*usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_sign_hash(@ptrCast(@alignCast(handle)), alg, hash, hash_len, sig, sig_cap, sig_len);
}
pub fn fw_psa_verify_hash(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    hash: ?[*]const u8,
    hash_len: usize,
    sig: ?[*]const u8,
    sig_len: usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_verify_hash(@ptrCast(@alignCast(handle)), alg, hash, hash_len, sig, sig_len);
}

// ---- ABI layout guards -----------------------------------------------------
comptime {
    if (@sizeOf(Ra8UsbSetup) != 8) @compileError("ra8_usb_setup_t must be 8 bytes");
    if (@sizeOf(Ra8UsbCdcLineCoding) != 8) @compileError("ra8_usb_cdc_line_coding_t must be 8 bytes");
    if (@sizeOf(Ra8UsbPaudFormat) != 8) @compileError("ra8_usb_paud_format_t must be 8 bytes");
    if (@sizeOf(Ra8UsbHmscDevice) != 14) @compileError("ra8_usb_hmsc_device_t must be 14 bytes");
    if (@sizeOf(Ra8UsbHmscInquiryResponse) != 32) @compileError("ra8_usb_hmsc_inquiry_response_t must be 32 bytes");
    if (@sizeOf(Ra8UsbPmscStorage) != 5 * @sizeOf(?*anyopaque)) @compileError("ra8_usb_pmsc_storage_t size mismatch");
    if (@sizeOf(Ra8RotTrailer) != (5 * @sizeOf(u32)) + k_ra8_rot_digest_bytes + k_ra8_rot_sig_bytes) {
        @compileError("ra8_rot_trailer_t must have no implicit padding");
    }
    if (@sizeOf(FwPsaKeyAttr) != 8 or @alignOf(FwPsaKeyAttr) != 4 or @offsetOf(FwPsaKeyAttr, "usage") != 4) {
        @compileError("fw_psa_key_attr_t ABI layout mismatch");
    }
}
