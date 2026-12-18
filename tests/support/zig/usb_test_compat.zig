//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/usb/**`.
//! Replaces `translate_c` over `ra8_usb*.h`, `ra8_usb_pal.h`, `ra8_dfu.h`,
//! `ra8_rot.h`, and `fw_psa_crypto.h` with verified C-ABI bindings backed by
//! `host_common_compat`, `soc_ra8`, and `ra8_hal`.

const common = @import("host_common_compat");
const ra8_hal = @import("ra8_hal");
const soc = @import("soc_ra8");

// ---- Re-exports from host_common_compat ------------------------------------
pub const ra8_err_t = common.ra8_err_t;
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
pub const ra8_fake_mmio_limits_t = common.ra8_fake_mmio_limits_t;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const k_ra8_mstp_usbfs = common.k_ra8_mstp_usbfs;
pub const k_ra8_mstp_usbhs = common.k_ra8_mstp_usbhs;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

pub const usb_regs = soc.usb;

// ---- ra8_usb_device.h / ra8_usb.h ------------------------------------------
pub const ra8_usb_speed_t = u8;
pub const k_ra8_usb_speed_fs: ra8_usb_speed_t = 0;
pub const k_ra8_usb_speed_hs: ra8_usb_speed_t = 1;

pub const ra8_usb_dev_state_t = u8;
pub const k_ra8_usb_dev_state_powered: ra8_usb_dev_state_t = 0;
pub const k_ra8_usb_dev_state_default: ra8_usb_dev_state_t = 1;
pub const k_ra8_usb_dev_state_address: ra8_usb_dev_state_t = 2;
pub const k_ra8_usb_dev_state_configured: ra8_usb_dev_state_t = 3;
pub const k_ra8_usb_dev_state_suspended: ra8_usb_dev_state_t = 4;

pub const ra8_usb_ep_dir_t = u8;
pub const k_ra8_usb_ep_dir_out: ra8_usb_ep_dir_t = 0;
pub const k_ra8_usb_ep_dir_in: ra8_usb_ep_dir_t = 1;

pub const ra8_usb_ep_type_t = u8;
pub const k_ra8_usb_ep_type_bulk: ra8_usb_ep_type_t = 0;
pub const k_ra8_usb_ep_type_intr: ra8_usb_ep_type_t = 1;
pub const k_ra8_usb_ep_type_iso: ra8_usb_ep_type_t = 2;

pub const ra8_usb_setup_t = ra8_hal.usb.Setup;
pub const ra8_usb_event_fn_t = ?*const fn (?*anyopaque, ra8_usb_speed_t, u16) callconv(.c) void;

pub extern fn ra8_usb_device_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_device_deinit(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_device_attach(speed: ra8_usb_speed_t, attached: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_get_status(speed: ra8_usb_speed_t, out_mask: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_clear_status(speed: ra8_usb_speed_t, mask: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_get_device_state(speed: ra8_usb_speed_t, out_state: [*c]ra8_usb_dev_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_set_address(speed: ra8_usb_speed_t, address: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_device_busreset_rearm(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_configure_endpoint(
    speed: ra8_usb_speed_t,
    pipe_num: u8,
    ep_addr: u8,
    dir: ra8_usb_ep_dir_t,
    ep_type: ra8_usb_ep_type_t,
    max_packet: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_stall_endpoint(speed: ra8_usb_speed_t, pipe_num: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_queue_in(
    speed: ra8_usb_speed_t,
    pipe_num: u8,
    data: [*c]const u8,
    len: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_queue_out(
    speed: ra8_usb_speed_t,
    pipe_num: u8,
    out_buf: [*c]u8,
    inout_len: [*c]u16,
    rearm: bool,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_rearm_out_pipe(speed: ra8_usb_speed_t, pipe_num: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_park_out_pipe(speed: ra8_usb_speed_t, pipe_num: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_read_setup_if_valid(
    speed: ra8_usb_speed_t,
    out_setup: [*c]ra8_usb_setup_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_read_setup_unconditional(
    speed: ra8_usb_speed_t,
    out_setup: [*c]ra8_usb_setup_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_control_response(speed: ra8_usb_speed_t, accept: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_dcp_in_data(
    speed: ra8_usb_speed_t,
    data: [*c]const u8,
    len: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_dcp_out_arm(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_dcp_out_read(
    speed: ra8_usb_speed_t,
    buf: [*c]u8,
    cap: u16,
    out_rx: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_attach_handler(
    speed: ra8_usb_speed_t,
    fn_ptr: ra8_usb_event_fn_t,
    ctx: ?*anyopaque,
) callconv(.c) void;
pub extern fn ra8_usb_dispatch(speed: ra8_usb_speed_t) callconv(.c) void;
pub extern fn ra8_usb_intsts0_snapshot(speed: ra8_usb_speed_t) callconv(.c) u16;
pub extern fn ra8_usb_enter_stop(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_exit_stop(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;

// ---- ra8_usb_host.h --------------------------------------------------------
pub extern fn ra8_usb_host_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_deinit(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_bus_reset(speed: ra8_usb_speed_t, assert_reset: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_set_uact(speed: ra8_usb_speed_t, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_setup_request(
    speed: ra8_usb_speed_t,
    setup: [*c]const ra8_usb_setup_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_control_xfer(
    speed: ra8_usb_speed_t,
    setup: [*c]const ra8_usb_setup_t,
    data: [*c]u8,
    data_len: u16,
    out_received: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_ctrl_stage() callconv(.c) u8;
pub extern fn ra8_usb_host_line_state(speed: ra8_usb_speed_t) callconv(.c) u16;
pub extern fn ra8_usb_host_set_target(speed: ra8_usb_speed_t, dev_addr: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_pipe_setup(
    speed: ra8_usb_speed_t,
    pipe_num: u8,
    dev_addr: u8,
    ep_num: u8,
    device_to_host: bool,
    max_packet: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_bulk_out(
    speed: ra8_usb_speed_t,
    pipe_num: u8,
    data: [*c]const u8,
    len: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_bulk_in(
    speed: ra8_usb_speed_t,
    pipe_num: u8,
    buf: [*c]u8,
    max_len: u16,
    out_received: [*c]u16,
) callconv(.c) ra8_err_t;

// ---- ra8_usb_cdc.h ---------------------------------------------------------
pub const ra8_usb_cdc_pipe_t = u8;
pub const k_ra8_cdc_pipe_bulk_in: ra8_usb_cdc_pipe_t = 1;
pub const k_ra8_cdc_pipe_bulk_out: ra8_usb_cdc_pipe_t = 2;
pub const k_ra8_cdc_pipe_intr_in: ra8_usb_cdc_pipe_t = 6;

pub const ra8_usb_cdc_ep_t = u8;
pub const k_ra8_cdc_ep_bulk_in_addr: ra8_usb_cdc_ep_t = 1;
pub const k_ra8_cdc_ep_bulk_out_addr: ra8_usb_cdc_ep_t = 2;
pub const k_ra8_cdc_ep_intr_in_addr: ra8_usb_cdc_ep_t = 3;

pub const ra8_usb_cdc_packet_t = u16;
pub const k_ra8_cdc_bulk_max_packet_fs: ra8_usb_cdc_packet_t = 64;
pub const k_ra8_cdc_bulk_max_packet_hs: ra8_usb_cdc_packet_t = 512;
pub const k_ra8_cdc_intr_max_packet: ra8_usb_cdc_packet_t = 8;

pub const ra8_usb_cdc_request_t = u8;
pub const k_ra8_cdc_req_set_line_coding: ra8_usb_cdc_request_t = 0x20;
pub const k_ra8_cdc_req_get_line_coding: ra8_usb_cdc_request_t = 0x21;
pub const k_ra8_cdc_req_set_control_line_state: ra8_usb_cdc_request_t = 0x22;

pub const ra8_usb_cdc_line_state_t = u16;
pub const k_ra8_cdc_line_state_dtr: ra8_usb_cdc_line_state_t = 0x0001;
pub const k_ra8_cdc_line_state_rts: ra8_usb_cdc_line_state_t = 0x0002;

pub const ra8_usb_cdc_line_coding_t = extern struct {
    dte_rate: u32 = 0,
    char_format: u8 = 0,
    parity_type: u8 = 0,
    data_bits: u8 = 0,
};

pub extern fn ra8_usb_cdc_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_attach(attached: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_send(data: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_recv(out_buf: [*c]u8, inout_len: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_handle_setup(setup: [*c]const ra8_usb_setup_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_get_line_coding(out: [*c]ra8_usb_cdc_line_coding_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_get_line_state(out_dtr: [*c]bool, out_rts: [*c]bool) callconv(.c) ra8_err_t;

// ---- ra8_usb_hmsc.h --------------------------------------------------------
pub const ra8_usb_hmsc_pipe_t = u8;
pub const k_ra8_hmsc_pipe_bulk_in: ra8_usb_hmsc_pipe_t = 3;
pub const k_ra8_hmsc_pipe_bulk_out: ra8_usb_hmsc_pipe_t = 4;

pub const ra8_usb_hmsc_packet_t = u16;
pub const k_ra8_hmsc_bulk_max_packet_fs: ra8_usb_hmsc_packet_t = 64;
pub const k_ra8_hmsc_bulk_max_packet_hs: ra8_usb_hmsc_packet_t = 512;

pub const ra8_usb_hmsc_class_t = u8;
pub const k_ra8_hmsc_class_msc: ra8_usb_hmsc_class_t = 0x08;
pub const k_ra8_hmsc_subclass_scsi: ra8_usb_hmsc_class_t = 0x06;
pub const k_ra8_hmsc_protocol_bbb: ra8_usb_hmsc_class_t = 0x50;

pub const ra8_usb_hmsc_request_t = u8;
pub const k_ra8_hmsc_req_mass_storage_reset: ra8_usb_hmsc_request_t = 0xFF;
pub const k_ra8_hmsc_req_get_max_lun: ra8_usb_hmsc_request_t = 0xFE;

pub const ra8_usb_hmsc_max_lun_t = u8;
pub const k_ra8_hmsc_max_lun: ra8_usb_hmsc_max_lun_t = 4;

pub const ra8_usb_hmsc_csw_status_t = u8;
pub const k_ra8_hmsc_csw_status_passed: ra8_usb_hmsc_csw_status_t = 0x00;
pub const k_ra8_hmsc_csw_status_failed: ra8_usb_hmsc_csw_status_t = 0x01;
pub const k_ra8_hmsc_csw_status_phase_error: ra8_usb_hmsc_csw_status_t = 0x02;

pub const ra8_usb_hmsc_scsi_t = u8;
pub const k_ra8_hmsc_scsi_test_unit_ready: ra8_usb_hmsc_scsi_t = 0x00;
pub const k_ra8_hmsc_scsi_request_sense: ra8_usb_hmsc_scsi_t = 0x03;
pub const k_ra8_hmsc_scsi_inquiry: ra8_usb_hmsc_scsi_t = 0x12;
pub const k_ra8_hmsc_scsi_read_capacity_10: ra8_usb_hmsc_scsi_t = 0x25;
pub const k_ra8_hmsc_scsi_read_10: ra8_usb_hmsc_scsi_t = 0x28;
pub const k_ra8_hmsc_scsi_write_10: ra8_usb_hmsc_scsi_t = 0x2A;

pub const ra8_usb_hmsc_resp_size_t = u16;
pub const k_ra8_hmsc_inquiry_resp_len: ra8_usb_hmsc_resp_size_t = 36;
pub const k_ra8_hmsc_read_capacity_resp_len: ra8_usb_hmsc_resp_size_t = 8;
pub const k_ra8_hmsc_block_size_default: ra8_usb_hmsc_resp_size_t = 512;

pub const ra8_usb_hmsc_device_t = ra8_hal.usb.HmscDevice;

pub const ra8_usb_hmsc_inquiry_response_t = extern struct {
    peripheral_qualifier: u8 = 0,
    peripheral_device_type: u8 = 0,
    removable: u8 = 0,
    version: u8 = 0,
    vendor_id: [8]u8 = @splat(0),
    product_id: [16]u8 = @splat(0),
    product_revision: [4]u8 = @splat(0),
};

pub const ra8_usb_hmsc_attach_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_hmsc_device_t) callconv(.c) void;

pub extern fn ra8_usb_hmsc_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_close() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_enumerate(out_device: [*c]ra8_usb_hmsc_device_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_attach_callback(
    on_attach: ra8_usb_hmsc_attach_fn_t,
    ctx: ?*anyopaque,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_inquiry(
    target_lun: u8,
    response: [*c]ra8_usb_hmsc_inquiry_response_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_read_capacity(
    target_lun: u8,
    block_count: [*c]u32,
    block_size: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_read10(
    target_lun: u8,
    lba: u32,
    block_count: u16,
    out_buf: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_write10(
    target_lun: u8,
    lba: u32,
    block_count: u16,
    in_buf: [*c]const u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_build_cbw(
    target_lun: u8,
    data_transfer_length: u32,
    data_in: bool,
    cdb: [*c]const u8,
    cdb_len: u8,
    out_cbw: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_decode_csw(
    csw: [*c]const u8,
    expected_tag: u32,
    out_status: [*c]ra8_usb_hmsc_csw_status_t,
) callconv(.c) ra8_err_t;

// ---- ra8_usb_paud.h --------------------------------------------------------
pub const ra8_usb_paud_pipe_t = u8;
pub const k_ra8_paud_pipe_iso_in: ra8_usb_paud_pipe_t = 1;
pub const k_ra8_paud_pipe_iso_out: ra8_usb_paud_pipe_t = 2;

pub const ra8_usb_paud_ep_t = u8;
pub const k_ra8_paud_ep_iso_in_addr: ra8_usb_paud_ep_t = 1;
pub const k_ra8_paud_ep_iso_out_addr: ra8_usb_paud_ep_t = 2;

pub const ra8_usb_paud_packet_t = u16;
pub const k_ra8_paud_iso_max_packet_fs_default: ra8_usb_paud_packet_t = 192;
pub const k_ra8_paud_iso_max_packet_fs: ra8_usb_paud_packet_t = 1023;
pub const k_ra8_paud_iso_max_packet_hs: ra8_usb_paud_packet_t = 1024;

pub const ra8_usb_paud_class_t = u8;
pub const k_ra8_paud_class_audio: ra8_usb_paud_class_t = 0x01;
pub const k_ra8_paud_subclass_control: ra8_usb_paud_class_t = 0x01;
pub const k_ra8_paud_subclass_streaming: ra8_usb_paud_class_t = 0x02;
pub const k_ra8_paud_protocol_none: ra8_usb_paud_class_t = 0x00;

pub const ra8_usb_paud_request_t = u8;
pub const k_ra8_paud_req_set_cur: ra8_usb_paud_request_t = 0x01;
pub const k_ra8_paud_req_get_cur: ra8_usb_paud_request_t = 0x81;
pub const k_ra8_paud_req_set_min: ra8_usb_paud_request_t = 0x02;
pub const k_ra8_paud_req_get_min: ra8_usb_paud_request_t = 0x82;
pub const k_ra8_paud_req_set_max: ra8_usb_paud_request_t = 0x03;
pub const k_ra8_paud_req_get_max: ra8_usb_paud_request_t = 0x83;
pub const k_ra8_paud_req_set_res: ra8_usb_paud_request_t = 0x04;
pub const k_ra8_paud_req_get_res: ra8_usb_paud_request_t = 0x84;
pub const k_ra8_paud_req_get_stat: ra8_usb_paud_request_t = 0xFF;

pub const ra8_usb_paud_control_sel_t = u8;
pub const k_ra8_paud_ctl_mute: ra8_usb_paud_control_sel_t = 0x01;
pub const k_ra8_paud_ctl_volume: ra8_usb_paud_control_sel_t = 0x02;
pub const k_ra8_paud_ctl_sample_rate: ra8_usb_paud_control_sel_t = 0x01;

pub const ra8_usb_paud_format_t = extern struct {
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    bytes_per_sample: u8 = 0,
};

pub const ra8_usb_paud_setup_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_setup_t) callconv(.c) ra8_err_t;

pub extern fn ra8_usb_paud_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_close() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_set_descriptors(desc: [*c]const u8, desc_len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_send_frame(frame: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_recv_frame(
    buf: [*c]u8,
    max_len: u16,
    got_len: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_set_format(format: ra8_usb_paud_format_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_get_format(out_format: [*c]ra8_usb_paud_format_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_set_volume(volume_q8_8: i16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_get_volume(out_volume: [*c]i16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_attach_setup_handler(
    setup_fn: ra8_usb_paud_setup_fn_t,
    ctx: ?*anyopaque,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_paud_handle_setup(setup: [*c]const ra8_usb_setup_t) callconv(.c) ra8_err_t;

// ---- ra8_usb_pmsc.h --------------------------------------------------------
pub const ra8_usb_pmsc_pipe_t = u8;
pub const k_ra8_pmsc_pipe_bulk_in: ra8_usb_pmsc_pipe_t = 3;
pub const k_ra8_pmsc_pipe_bulk_out: ra8_usb_pmsc_pipe_t = 4;

pub const ra8_usb_pmsc_endpoint_t = u8;
pub const k_ra8_pmsc_ep_bulk_in: ra8_usb_pmsc_endpoint_t = 1;
pub const k_ra8_pmsc_ep_bulk_out: ra8_usb_pmsc_endpoint_t = 2;

pub const ra8_usb_pmsc_packet_t = u16;
pub const k_ra8_pmsc_bulk_max_packet_fs: ra8_usb_pmsc_packet_t = 64;
pub const k_ra8_pmsc_bulk_max_packet_hs: ra8_usb_pmsc_packet_t = 512;

pub const ra8_usb_pmsc_class_t = u8;
pub const k_ra8_pmsc_class_msc: ra8_usb_pmsc_class_t = 0x08;
pub const k_ra8_pmsc_subclass_scsi: ra8_usb_pmsc_class_t = 0x06;
pub const k_ra8_pmsc_protocol_bbb: ra8_usb_pmsc_class_t = 0x50;

pub const ra8_usb_pmsc_request_t = u8;
pub const k_ra8_pmsc_req_mass_storage_reset: ra8_usb_pmsc_request_t = 0xFF;
pub const k_ra8_pmsc_req_get_max_lun: ra8_usb_pmsc_request_t = 0xFE;

pub const ra8_usb_pmsc_max_lun_t = u8;
pub const k_ra8_pmsc_max_lun: ra8_usb_pmsc_max_lun_t = 0;

pub const ra8_usb_pmsc_csw_status_t = u8;
pub const k_ra8_pmsc_csw_status_passed: ra8_usb_pmsc_csw_status_t = 0x00;
pub const k_ra8_pmsc_csw_status_failed: ra8_usb_pmsc_csw_status_t = 0x01;
pub const k_ra8_pmsc_csw_status_phase_error: ra8_usb_pmsc_csw_status_t = 0x02;

pub const ra8_usb_pmsc_scsi_t = u8;
pub const k_ra8_pmsc_scsi_test_unit_ready: ra8_usb_pmsc_scsi_t = 0x00;
pub const k_ra8_pmsc_scsi_request_sense: ra8_usb_pmsc_scsi_t = 0x03;
pub const k_ra8_pmsc_scsi_inquiry: ra8_usb_pmsc_scsi_t = 0x12;
pub const k_ra8_pmsc_scsi_mode_sense_6: ra8_usb_pmsc_scsi_t = 0x1A;
pub const k_ra8_pmsc_scsi_read_capacity_10: ra8_usb_pmsc_scsi_t = 0x25;
pub const k_ra8_pmsc_scsi_read_10: ra8_usb_pmsc_scsi_t = 0x28;
pub const k_ra8_pmsc_scsi_write_10: ra8_usb_pmsc_scsi_t = 0x2A;

pub const ra8_usb_pmsc_resp_size_t = u16;
pub const k_ra8_pmsc_inquiry_resp_len: ra8_usb_pmsc_resp_size_t = 36;
pub const k_ra8_pmsc_read_capacity_resp_len: ra8_usb_pmsc_resp_size_t = 8;
pub const k_ra8_pmsc_request_sense_resp_len: ra8_usb_pmsc_resp_size_t = 18;
pub const k_ra8_pmsc_mode_sense_resp_len: ra8_usb_pmsc_resp_size_t = 4;
pub const k_ra8_pmsc_block_size_default: ra8_usb_pmsc_resp_size_t = 512;

pub const ra8_usb_pmsc_inquiry_field_t = u8;
pub const k_ra8_pmsc_inq_vendor_len: ra8_usb_pmsc_inquiry_field_t = 8;
pub const k_ra8_pmsc_inq_product_len: ra8_usb_pmsc_inquiry_field_t = 16;
pub const k_ra8_pmsc_inq_revision_len: ra8_usb_pmsc_inquiry_field_t = 4;

pub const ra8_usb_pmsc_read_block_fn_t = ?*const fn (?*anyopaque, u32, u32, [*c]u8) callconv(.c) ra8_err_t;
pub const ra8_usb_pmsc_write_block_fn_t = ?*const fn (?*anyopaque, u32, u32, [*c]const u8) callconv(.c) ra8_err_t;
pub const ra8_usb_pmsc_get_capacity_fn_t = ?*const fn (?*anyopaque, [*c]u32, [*c]u32) callconv(.c) ra8_err_t;
pub const ra8_usb_pmsc_get_inquiry_fn_t = ?*const fn (?*anyopaque, [*c]u8, [*c]u8, [*c]u8) callconv(.c) ra8_err_t;

pub const ra8_usb_pmsc_storage_t = extern struct {
    read_block: ra8_usb_pmsc_read_block_fn_t = null,
    write_block: ra8_usb_pmsc_write_block_fn_t = null,
    get_capacity: ra8_usb_pmsc_get_capacity_fn_t = null,
    get_inquiry: ra8_usb_pmsc_get_inquiry_fn_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_usb_pmsc_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pmsc_close() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pmsc_attach_storage(storage: [*c]const ra8_usb_pmsc_storage_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pmsc_step() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pmsc_feed_cbw(cbw: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pmsc_dispatch_command(
    data_buf: [*c]u8,
    data_buf_capacity: u32,
    data_len: [*c]u32,
    csw_status: [*c]ra8_usb_pmsc_csw_status_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pmsc_build_csw(
    csw_status: ra8_usb_pmsc_csw_status_t,
    residue: u32,
    out_csw: [*c]u8,
) callconv(.c) ra8_err_t;

// ---- ra8_usb_pal.h ---------------------------------------------------------
pub const ra8_usb_pal_limits_t = u16;
pub const k_ra8_usb_pal_ep_max: ra8_usb_pal_limits_t = 10;
pub const k_ra8_usb_pal_ep0_max_packet: ra8_usb_pal_limits_t = 64;
pub const k_ra8_usb_pal_bulk_max_fs: ra8_usb_pal_limits_t = 64;
pub const k_ra8_usb_pal_bulk_max_hs: ra8_usb_pal_limits_t = 512;
pub const k_ra8_usb_pal_xfer_max: ra8_usb_pal_limits_t = 1024;
pub const k_ra8_usb_pal_ep_addr_mask: ra8_usb_pal_limits_t = 0x7F;

pub const ra8_usb_pal_ep_dir_t = u8;
pub const k_ra8_usb_pal_ep_dir_out: ra8_usb_pal_ep_dir_t = 0;
pub const k_ra8_usb_pal_ep_dir_in: ra8_usb_pal_ep_dir_t = 1;

pub const ra8_usb_pal_ep_type_t = u8;
pub const k_ra8_usb_pal_ep_type_control: ra8_usb_pal_ep_type_t = 0;
pub const k_ra8_usb_pal_ep_type_iso: ra8_usb_pal_ep_type_t = 1;
pub const k_ra8_usb_pal_ep_type_bulk: ra8_usb_pal_ep_type_t = 2;
pub const k_ra8_usb_pal_ep_type_intr: ra8_usb_pal_ep_type_t = 3;

pub const ra8_usb_pal_state_t = u8;
pub const k_ra8_usb_pal_state_detached: ra8_usb_pal_state_t = 0;
pub const k_ra8_usb_pal_state_attached: ra8_usb_pal_state_t = 1;
pub const k_ra8_usb_pal_state_default: ra8_usb_pal_state_t = 2;
pub const k_ra8_usb_pal_state_addressed: ra8_usb_pal_state_t = 3;
pub const k_ra8_usb_pal_state_configd: ra8_usb_pal_state_t = 4;
pub const k_ra8_usb_pal_state_suspended: ra8_usb_pal_state_t = 5;

pub const ra8_usb_pal_event_t = u16;
pub const k_ra8_usb_pal_event_none: ra8_usb_pal_event_t = 0x0000;
pub const k_ra8_usb_pal_event_reset: ra8_usb_pal_event_t = 0x0001;
pub const k_ra8_usb_pal_event_suspend: ra8_usb_pal_event_t = 0x0002;
pub const k_ra8_usb_pal_event_resume: ra8_usb_pal_event_t = 0x0004;
pub const k_ra8_usb_pal_event_setup: ra8_usb_pal_event_t = 0x0008;
pub const k_ra8_usb_pal_event_ep_in: ra8_usb_pal_event_t = 0x0010;
pub const k_ra8_usb_pal_event_ep_out: ra8_usb_pal_event_t = 0x0020;
pub const k_ra8_usb_pal_event_sof: ra8_usb_pal_event_t = 0x0040;
pub const k_ra8_usb_pal_event_attach: ra8_usb_pal_event_t = 0x0080;
pub const k_ra8_usb_pal_event_detach: ra8_usb_pal_event_t = 0x0100;
pub const k_ra8_usb_pal_event_error: ra8_usb_pal_event_t = 0x8000;

pub const ra8_usb_pal_event_fn_t = ?*const fn (?*anyopaque, ra8_usb_speed_t, u16) callconv(.c) void;

pub extern fn ra8_usb_pal_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_attach(attached: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_get_state(out_state: [*c]ra8_usb_pal_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_open(
    ep_addr: u8,
    dir: ra8_usb_pal_ep_dir_t,
    ep_type: ra8_usb_pal_ep_type_t,
    max_packet: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_recv(
    ep_addr: u8,
    out_buf: [*c]u8,
    inout_len: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_set_event_handler(
    fn_ptr: ra8_usb_pal_event_fn_t,
    ctx: ?*anyopaque,
) callconv(.c) ra8_err_t;

// ---- ra8_dfu.h -------------------------------------------------------------
pub const ra8_dfu_layout_t = u32;
pub const k_ra8_dfu_mram_base: ra8_dfu_layout_t = 0x02000000;
pub const k_ra8_dfu_mram_size: ra8_dfu_layout_t = 0x00100000;
pub const k_ra8_dfu_bl_size: ra8_dfu_layout_t = 0x00020000;
pub const k_ra8_dfu_slot_a_base: ra8_dfu_layout_t = 0x02020000;
pub const k_ra8_dfu_slot_b_base: ra8_dfu_layout_t = 0x0208F000;
pub const k_ra8_dfu_slot_size: ra8_dfu_layout_t = 0x0006F000;
pub const k_ra8_dfu_page_size: ra8_dfu_layout_t = 0x00000020;
pub const k_ra8_dfu_hdr_size: ra8_dfu_layout_t = 0x00000020;
pub const k_ra8_dfu_img_max: ra8_dfu_layout_t = 0x0006EFE0;
pub const k_ra8_dfu_hdr_offset: ra8_dfu_layout_t = 0x0006EFE0;
pub const k_ra8_dfu_hdr_magic: ra8_dfu_layout_t = 0x52413844;
pub const k_ra8_dfu_trigger_magic: ra8_dfu_layout_t = 0xDF00B007;

pub const ra8_dfu_slot_t = u8;
pub const k_ra8_dfu_slot_a: ra8_dfu_slot_t = 0;
pub const k_ra8_dfu_slot_b: ra8_dfu_slot_t = 1;
pub const k_ra8_dfu_slot_none: ra8_dfu_slot_t = 2;

pub extern fn ra8_dfu_slot_base(slot: ra8_dfu_slot_t) callconv(.c) usize;
pub extern fn ra8_dfu_other_slot(slot: ra8_dfu_slot_t) callconv(.c) ra8_dfu_slot_t;
pub extern fn ra8_dfu_slot_valid(slot: ra8_dfu_slot_t) callconv(.c) bool;
pub extern fn ra8_dfu_slot_seq(slot: ra8_dfu_slot_t, out_seq: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_prepare(inactive: ra8_dfu_slot_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_image(
    inactive: ra8_dfu_slot_t,
    img_offset: u32,
    data: [*c]const u8,
    len: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_commit(
    inactive: ra8_dfu_slot_t,
    img_len: u32,
    seq: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_verify(slot: ra8_dfu_slot_t) callconv(.c) ra8_err_t;

// ---- ra8_rot.h -------------------------------------------------------------
pub const ra8_rot_size_t = u8;
pub const k_ra8_rot_digest_bytes: ra8_rot_size_t = 32;
pub const k_ra8_rot_sig_bytes: ra8_rot_size_t = 64;
pub const k_ra8_rot_pubkey_bytes: ra8_rot_size_t = 65;

pub const ra8_rot_const_t = u32;
pub const k_ra8_rot_trailer_magic: ra8_rot_const_t = 0x524F5431;
pub const k_ra8_rot_version: ra8_rot_const_t = 0x00000001;
pub const k_ra8_rot_body_max: ra8_rot_const_t = 0x00100000;

pub const ra8_rot_trailer_t = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    img_version: u32 = 0,
    body_len: u32 = 0,
    sig_len: u32 = 0,
    digest: [k_ra8_rot_digest_bytes]u8 = @splat(0),
    sig: [k_ra8_rot_sig_bytes]u8 = @splat(0),
};

pub extern fn ra8_rot_verify_image(
    body: [*c]const u8,
    body_len: u32,
    trailer: [*c]const ra8_rot_trailer_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rot_trailer_after(
    image_base: ?*const anyopaque,
    body_len: u32,
) callconv(.c) [*c]const ra8_rot_trailer_t;
pub extern fn ra8_rot_trailer_image_version(trailer: [*c]const ra8_rot_trailer_t) callconv(.c) u32;
pub extern fn ra8_rot_root_public_key(
    out_key: [*c][*c]const u8,
    out_len: [*c]u32,
) callconv(.c) ra8_err_t;

// ---- fw_psa_crypto.h -------------------------------------------------------
pub const fw_psa_limits_t = u8;
pub const k_ra8_psa_max_keys: fw_psa_limits_t = 16;
pub const k_ra8_psa_max_key_bytes: fw_psa_limits_t = 96;
pub const k_ra8_psa_sha256_len: fw_psa_limits_t = 32;
pub const k_ra8_psa_gcm_nonce_len: fw_psa_limits_t = 12;
pub const k_ra8_psa_gcm_tag_len: fw_psa_limits_t = 16;
pub const k_ra8_psa_max_sig_bytes: fw_psa_limits_t = 96;

pub const fw_psa_key_type_t = u8;
pub const k_ra8_psa_key_type_raw: fw_psa_key_type_t = 0;
pub const k_ra8_psa_key_type_aes: fw_psa_key_type_t = 1;
pub const k_ra8_psa_key_type_hmac: fw_psa_key_type_t = 2;
pub const k_ra8_psa_key_type_ecc_p256_priv: fw_psa_key_type_t = 3;
pub const k_ra8_psa_key_type_ecc_p256_pub: fw_psa_key_type_t = 4;

pub const fw_psa_alg_t = u8;
pub const k_ra8_psa_alg_none: fw_psa_alg_t = 0;
pub const k_ra8_psa_alg_sha_256: fw_psa_alg_t = 1;
pub const k_ra8_psa_alg_aes_gcm: fw_psa_alg_t = 2;
pub const k_ra8_psa_alg_ecdsa_sha_256: fw_psa_alg_t = 3;

pub const fw_psa_key_usage_t = u32;
pub const k_ra8_psa_usage_none: fw_psa_key_usage_t = 0x00;
pub const k_ra8_psa_usage_sign: fw_psa_key_usage_t = 0x01;
pub const k_ra8_psa_usage_verify: fw_psa_key_usage_t = 0x02;
pub const k_ra8_psa_usage_encrypt: fw_psa_key_usage_t = 0x04;
pub const k_ra8_psa_usage_decrypt: fw_psa_key_usage_t = 0x08;
pub const k_ra8_psa_usage_derive: fw_psa_key_usage_t = 0x10;

pub const fw_psa_key_handle = opaque {};
pub const fw_psa_key_t = ?*fw_psa_key_handle;

pub const fw_psa_key_attr_t = extern struct {
    type: fw_psa_key_type_t = 0,
    alg: fw_psa_alg_t = 0,
    usage: fw_psa_key_usage_t align(4) = 0,
};

pub extern fn fw_psa_crypto_init() callconv(.c) ra8_err_t;
pub extern fn fw_psa_crypto_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_psa_key_import(
    out_handle: [*c]fw_psa_key_t,
    attr: [*c]const fw_psa_key_attr_t,
    data: [*c]const u8,
    data_len: usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_key_destroy(handle: fw_psa_key_t) callconv(.c) ra8_err_t;
pub extern fn fw_psa_hash_compute(
    alg: fw_psa_alg_t,
    input: [*c]const u8,
    input_len: usize,
    out: [*c]u8,
    out_cap: usize,
    out_len: [*c]usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_sign_hash(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    hash: [*c]const u8,
    hash_len: usize,
    sig: [*c]u8,
    sig_cap: usize,
    sig_len: [*c]usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_verify_hash(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    hash: [*c]const u8,
    hash_len: usize,
    sig: [*c]const u8,
    sig_len: usize,
) callconv(.c) ra8_err_t;

// ---- ABI layout guards -----------------------------------------------------
comptime {
    if (@sizeOf(ra8_usb_setup_t) != 8) @compileError("ra8_usb_setup_t must be 8 bytes");
    if (@sizeOf(ra8_usb_cdc_line_coding_t) != 8) @compileError("ra8_usb_cdc_line_coding_t must be 8 bytes");
    if (@sizeOf(ra8_usb_paud_format_t) != 8) @compileError("ra8_usb_paud_format_t must be 8 bytes");
    if (@sizeOf(ra8_usb_hmsc_device_t) != 14) @compileError("ra8_usb_hmsc_device_t must be 14 bytes");
    if (@sizeOf(ra8_usb_hmsc_inquiry_response_t) != 32) @compileError("ra8_usb_hmsc_inquiry_response_t must be 32 bytes");
    if (@sizeOf(ra8_usb_pmsc_storage_t) != 5 * @sizeOf(?*anyopaque)) @compileError("ra8_usb_pmsc_storage_t size mismatch");
    if (@sizeOf(ra8_rot_trailer_t) != (5 * @sizeOf(u32)) + k_ra8_rot_digest_bytes + k_ra8_rot_sig_bytes) {
        @compileError("ra8_rot_trailer_t must have no implicit padding");
    }
    if (@sizeOf(fw_psa_key_attr_t) != 8 or @alignOf(fw_psa_key_attr_t) != 4 or @offsetOf(fw_psa_key_attr_t, "usage") != 4) {
        @compileError("fw_psa_key_attr_t ABI layout mismatch");
    }
}
