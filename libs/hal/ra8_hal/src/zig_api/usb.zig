//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` USB internal host-test helpers and states.

const hmsc_mod = @import("../internal/usb_hmsc.zig");
const pmsc_mod = @import("../internal/usb_pmsc.zig");
const scsi_mod = @import("../internal/usb_pmsc_scsi.zig");

pub const HmscDevice = hmsc_mod.HmscDevice;
pub const HmscState = hmsc_mod.HmscState;
pub const PmscStorage = scsi_mod.Storage;
pub const PmscState = scsi_mod.State;

pub const pmsc_state_idle: u8 = pmsc_mod.state_idle;
pub const pmsc_state_cbw_rx: u8 = pmsc_mod.state_cbw_rx;
pub const pmsc_state_cdb_decode: u8 = pmsc_mod.state_cdb_decode;
pub const pmsc_state_data_tx: u8 = pmsc_mod.state_data_tx;
pub const pmsc_state_data_rx: u8 = pmsc_mod.state_data_rx;
pub const pmsc_state_csw_tx: u8 = pmsc_mod.state_csw_tx;
pub const pmsc_cbw_len: u16 = @intCast(pmsc_mod.cbw_len);
pub const pmsc_csw_len: u16 = @intCast(pmsc_mod.csw_len);
pub const pmsc_cdb_max_len: u16 = pmsc_mod.cdb_max_len;

pub const dcp_pipe0_bit: u16 = 0x0001;
pub const setup_dir_in: u8 = 0x0080;
pub const devsel_shift: u16 = 12;
pub const devsel_field_mask: u16 = 0x000F;
pub const pipemaxp_mxps: u16 = 0x07FF;

pub fn hmscState() *HmscState {
    return &@import("../usb_hmsc.zig").usb_hmsc_state;
}
pub fn pmscState() *PmscState {
    return &@import("../usb_pmsc.zig").usb_pmsc_state;
}
pub fn dcpLastErr() *u8 {
    return &@import("../usb_xfer.zig").dcp_last_err;
}

pub const ra8_usb_cdc_test_apply_line_coding = @import("../usb_cdc.zig").ra8_usb_cdc_test_apply_line_coding;
const pmsc_scsi_unit = @import("../usb_pmsc_scsi.zig");
pub fn zeroBytes(dst: [*]u8, len: u32) void {
    @memset(dst[0..len], 0);
}
pub const handleInquiry = pmsc_scsi_unit.handleInquiry;
pub const handleReadCapacity = pmsc_scsi_unit.handleReadCapacity;
pub const handleRequestSense = pmsc_scsi_unit.handleRequestSense;
pub const handleModeSense = pmsc_scsi_unit.handleModeSense;
pub const handleRead10 = pmsc_scsi_unit.handleRead10;
pub const handleWrite10 = pmsc_scsi_unit.handleWrite10;

pub const speed_fs: u8 = 0;
pub const speed_hs: u8 = 1;
pub const ep_dir_out: u8 = 0;
pub const ep_dir_in: u8 = 1;
pub const ep_type_bulk: u8 = 0;
pub const ep_type_intr: u8 = 1;
pub const ep_type_iso: u8 = 2;

pub const EventFn = *const fn (ctx: ?*anyopaque, speed: u8, status_mask: u16) void;

pub const Setup = @import("../internal/usb_core.zig").SetupPacket;

pub const cdc = struct {
    const ra8_usb_cdc_init = @import("../usb_cdc.zig").ra8_usb_cdc_init;
    const ra8_usb_cdc_deinit = @import("../usb_cdc.zig").ra8_usb_cdc_deinit;
    const ra8_usb_cdc_attach = @import("../usb_cdc.zig").ra8_usb_cdc_attach;
    const ra8_usb_cdc_send = @import("../usb_cdc.zig").ra8_usb_cdc_send;
    const ra8_usb_cdc_recv = @import("../usb_cdc.zig").ra8_usb_cdc_recv;
    const ra8_usb_cdc_get_line_state = @import("../usb_cdc.zig").ra8_usb_cdc_get_line_state;

    pub const init = ra8_usb_cdc_init;

    pub const deinit = ra8_usb_cdc_deinit;

    pub const attach = ra8_usb_cdc_attach;

    pub fn send(data: []const u8) u16 {
        return ra8_usb_cdc_send(data.ptr, @intCast(data.len));
    }

    pub fn recv(out_buf: []u8, inout_len: *u16) u16 {
        return ra8_usb_cdc_recv(out_buf.ptr, inout_len);
    }

    pub fn getLineState(out_dtr: *bool, out_rts: *bool) u16 {
        return ra8_usb_cdc_get_line_state(out_dtr, out_rts);
    }
};

pub const device = struct {
    const ra8_usb_device_init = @import("../usb_device.zig").ra8_usb_device_init;
    const ra8_usb_device_deinit = @import("../usb_device.zig").ra8_usb_device_deinit;
    const ra8_usb_device_attach = @import("../usb_device.zig").ra8_usb_device_attach;
    const ra8_usb_get_status = @import("../usb_device.zig").ra8_usb_get_status;

    pub const init = ra8_usb_device_init;

    pub const deinit = ra8_usb_device_deinit;

    pub const attach = ra8_usb_device_attach;

    pub fn getStatus(speed: u8, out_mask: *u16) u16 {
        return ra8_usb_get_status(speed, out_mask);
    }
};

pub const composite = struct {
    const ra8_usb_composite_init = @import("../usb_composite.zig").ra8_usb_composite_init;
    const ra8_usb_composite_close = @import("../usb_composite.zig").ra8_usb_composite_close;
    const ra8_usb_composite_step = @import("../usb_composite.zig").ra8_usb_composite_step;
    const ra8_usb_composite_get_class_count = @import("../usb_composite.zig").ra8_usb_composite_get_class_count;

    pub const init = ra8_usb_composite_init;

    pub const close = ra8_usb_composite_close;

    pub const step = ra8_usb_composite_step;

    pub fn getClassCount(out_count: *u8) u16 {
        return ra8_usb_composite_get_class_count(out_count);
    }
};

pub const PaudFormat = @import("../internal/usb_paud.zig").Format;

pub const clearStatus = @import("../usb_device.zig").ra8_usb_clear_status;
pub const configureEndpoint = @import("../usb_device.zig").ra8_usb_configure_endpoint;
pub const deviceBusresetRearm = @import("../usb_device.zig").ra8_usb_device_busreset_rearm;
pub const getDeviceState = @import("../usb_device.zig").ra8_usb_get_device_state;
pub const setAddress = @import("../usb_device.zig").ra8_usb_set_address;
pub const stallEndpoint = @import("../usb_device.zig").ra8_usb_stall_endpoint;

pub const attachHandler = @import("../usb_irq.zig").ra8_usb_attach_handler;
pub const dispatch = @import("../usb_irq.zig").ra8_usb_dispatch;
pub const enterStop = @import("../usb_irq.zig").ra8_usb_enter_stop;
pub const exitStop = @import("../usb_irq.zig").ra8_usb_exit_stop;
pub const hostBusReset = @import("../usb_irq.zig").ra8_usb_host_bus_reset;
pub const hostDeinit = @import("../usb_irq.zig").ra8_usb_host_deinit;
pub const hostInit = @import("../usb_irq.zig").ra8_usb_host_init;
pub const hostSetUact = @import("../usb_irq.zig").ra8_usb_host_set_uact;
pub const hostSetupRequest = @import("../usb_irq.zig").ra8_usb_host_setup_request;
pub const intsts0Snapshot = @import("../usb_irq.zig").ra8_usb_intsts0_snapshot;

pub const controlResponse = @import("../usb_xfer.zig").ra8_usb_control_response;
pub const dcpInData = @import("../usb_xfer.zig").ra8_usb_dcp_in_data;
pub const parkOutPipe = @import("../usb_xfer.zig").ra8_usb_park_out_pipe;
pub const queueIn = @import("../usb_xfer.zig").ra8_usb_queue_in;
pub const queueOut = @import("../usb_xfer.zig").ra8_usb_queue_out;
pub const readSetupIfValid = @import("../usb_xfer.zig").ra8_usb_read_setup_if_valid;
pub const readSetupUnconditional = @import("../usb_xfer.zig").ra8_usb_read_setup_unconditional;
pub const rearmOutPipe = @import("../usb_xfer.zig").ra8_usb_rearm_out_pipe;

pub const dcpOutArm = @import("../usb_host_ctrl.zig").ra8_usb_dcp_out_arm;
pub const dcpOutRead = @import("../usb_host_ctrl.zig").ra8_usb_dcp_out_read;
pub const hostControlXfer = @import("../usb_host_ctrl.zig").ra8_usb_host_control_xfer;
pub const hostCtrlStage = @import("../usb_host_ctrl.zig").ra8_usb_host_ctrl_stage;

pub const hostBulkIn = @import("../hw_usb_host_bulk.zig").bulkIn;
pub const hostBulkOut = @import("../hw_usb_host_bulk.zig").bulkOut;
pub const hostLineState = @import("../hw_usb_host_bulk.zig").lineState;
pub const hostPipeSetup = @import("../hw_usb_host_bulk.zig").pipeSetup;
pub const hostSetTarget = @import("../hw_usb_host_bulk.zig").setTarget;

pub const cdcGetLineCoding = @import("../usb_cdc.zig").ra8_usb_cdc_get_line_coding;
pub const cdcHandleSetup = @import("../usb_cdc.zig").ra8_usb_cdc_handle_setup;

pub const compositeDispatchSetup = @import("../usb_composite.zig").ra8_usb_composite_dispatch_setup;
pub const compositeGetConfigDescriptor = @import("../usb_composite.zig").ra8_usb_composite_get_config_descriptor;
pub const compositeGetDeviceDescriptor = @import("../usb_composite.zig").ra8_usb_composite_get_device_descriptor;
pub const compositeRegisterClass = @import("../usb_composite.zig").ra8_usb_composite_register_class;
pub const compositeSetDescriptors = @import("../usb_composite.zig").ra8_usb_composite_set_descriptors;

pub const hcdcAttachCallback = @import("../direct/usb_hcdc.zig").ra8_usb_hcdc_attach_callback;
pub const hcdcClose = @import("../direct/usb_hcdc.zig").ra8_usb_hcdc_close;
pub const hcdcInit = @import("../direct/usb_hcdc.zig").ra8_usb_hcdc_init;
pub const hcdcRecv = @import("../direct/usb_hcdc.zig").ra8_usb_hcdc_recv;
pub const hcdcSend = @import("../direct/usb_hcdc.zig").ra8_usb_hcdc_send;
pub const hcdcSetLineCoding = @import("../direct/usb_hcdc.zig").ra8_usb_hcdc_set_line_coding;
pub const hcdcStep = @import("../direct/usb_hcdc.zig").ra8_usb_hcdc_step;

pub const hcdcEcmAttachCallback = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_attach_callback;
pub const hcdcEcmClose = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_close;
pub const hcdcEcmGetLinkStatus = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_get_link_status;
pub const hcdcEcmInit = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_init;
pub const hcdcEcmParseMac = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_parse_mac;
pub const hcdcEcmRecvFrame = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_recv_frame;
pub const hcdcEcmSendFrame = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_send_frame;
pub const hcdcEcmSetPacketFilter = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_set_packet_filter;
pub const hcdcEcmStep = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_step;

pub const haudAttachCallback = @import("../usb_haud.zig").ra8_usb_haud_attach_callback;
pub const haudClose = @import("../usb_haud.zig").ra8_usb_haud_close;
pub const haudInit = @import("../usb_haud.zig").ra8_usb_haud_init;
pub const haudRecvSamples = @import("../usb_haud.zig").ra8_usb_haud_recv_samples;
pub const haudSendSamples = @import("../usb_haud.zig").ra8_usb_haud_send_samples;
pub const haudSetFormat = @import("../usb_haud.zig").ra8_usb_haud_set_format;
pub const haudSetMute = @import("../usb_haud.zig").ra8_usb_haud_set_mute;
pub const haudSetVolume = @import("../usb_haud.zig").ra8_usb_haud_set_volume;
pub const haudStep = @import("../usb_haud.zig").ra8_usb_haud_step;

pub const hhidAttachCallback = @import("../usb_hhid.zig").ra8_usb_hhid_attach_callback;
pub const hhidClose = @import("../usb_hhid.zig").ra8_usb_hhid_close;
pub const hhidGetInputReport = @import("../usb_hhid.zig").ra8_usb_hhid_get_input_report;
pub const hhidGetReport = @import("../usb_hhid.zig").ra8_usb_hhid_get_report;
pub const hhidInit = @import("../usb_hhid.zig").ra8_usb_hhid_init;
pub const hhidSetIdle = @import("../usb_hhid.zig").ra8_usb_hhid_set_idle;
pub const hhidSetProtocol = @import("../usb_hhid.zig").ra8_usb_hhid_set_protocol;
pub const hhidSetReport = @import("../usb_hhid.zig").ra8_usb_hhid_set_report;
pub const hhidStep = @import("../usb_hhid.zig").ra8_usb_hhid_step;

pub const hhubAttachCallback = @import("../usb_hhub.zig").ra8_usb_hhub_attach_callback;
pub const hhubClearPortFeature = @import("../usb_hhub.zig").ra8_usb_hhub_clear_port_feature;
pub const hhubClose = @import("../usb_hhub.zig").ra8_usb_hhub_close;
pub const hhubGetPortCount = @import("../usb_hhub.zig").ra8_usb_hhub_get_port_count;
pub const hhubGetPortStatus = @import("../usb_hhub.zig").ra8_usb_hhub_get_port_status;
pub const hhubInit = @import("../usb_hhub.zig").ra8_usb_hhub_init;
pub const hhubSetPortFeature = @import("../usb_hhub.zig").ra8_usb_hhub_set_port_feature;
pub const hhubStep = @import("../usb_hhub.zig").ra8_usb_hhub_step;

pub const hmscAttachCallback = @import("../usb_hmsc.zig").ra8_usb_hmsc_attach_callback;
pub const hmscBuildCbw = @import("../usb_hmsc.zig").ra8_usb_hmsc_build_cbw;
pub const hmscClose = @import("../usb_hmsc.zig").ra8_usb_hmsc_close;
pub const hmscDecodeCsw = @import("../usb_hmsc.zig").ra8_usb_hmsc_decode_csw;
pub const hmscInit = @import("../usb_hmsc.zig").ra8_usb_hmsc_init;
pub const hmscInquiry = @import("../usb_hmsc.zig").ra8_usb_hmsc_inquiry;
pub const hmscRead10 = @import("../usb_hmsc.zig").ra8_usb_hmsc_read10;
pub const hmscReadCapacity = @import("../usb_hmsc.zig").ra8_usb_hmsc_read_capacity;
pub const hmscWrite10 = @import("../usb_hmsc.zig").ra8_usb_hmsc_write10;

pub const hmscEnumerate = @import("../usb_hmsc_enum.zig").ra8_usb_hmsc_enumerate;

pub const paudAttachSetupHandler = @import("../usb_paud.zig").ra8_usb_paud_attach_setup_handler;
pub const paudClose = @import("../usb_paud.zig").ra8_usb_paud_close;
pub const paudGetFormat = @import("../usb_paud.zig").ra8_usb_paud_get_format;
pub const paudGetVolume = @import("../usb_paud.zig").ra8_usb_paud_get_volume;
pub const paudHandleSetup = @import("../usb_paud.zig").ra8_usb_paud_handle_setup;
pub const paudInit = @import("../usb_paud.zig").ra8_usb_paud_init;
pub const paudRecvFrame = @import("../usb_paud.zig").ra8_usb_paud_recv_frame;
pub const paudSendFrame = @import("../usb_paud.zig").ra8_usb_paud_send_frame;
pub const paudSetDescriptors = @import("../usb_paud.zig").ra8_usb_paud_set_descriptors;
pub const paudSetFormat = @import("../usb_paud.zig").ra8_usb_paud_set_format;
pub const paudSetVolume = @import("../usb_paud.zig").ra8_usb_paud_set_volume;

pub const phidAttachSetupHandler = @import("../usb_phid.zig").ra8_usb_phid_attach_setup_handler;
pub const phidClose = @import("../usb_phid.zig").ra8_usb_phid_close;
pub const phidGetIdle = @import("../usb_phid.zig").ra8_usb_phid_get_idle;
pub const phidGetProtocol = @import("../usb_phid.zig").ra8_usb_phid_get_protocol;
pub const phidHandleSetup = @import("../usb_phid.zig").ra8_usb_phid_handle_setup;
pub const phidInit = @import("../usb_phid.zig").ra8_usb_phid_init;
pub const phidRecvReport = @import("../usb_phid.zig").ra8_usb_phid_recv_report;
pub const phidSendReport = @import("../usb_phid.zig").ra8_usb_phid_send_report;
pub const phidSetDescriptors = @import("../usb_phid.zig").ra8_usb_phid_set_descriptors;

pub const pmscAttachStorage = @import("../usb_pmsc.zig").ra8_usb_pmsc_attach_storage;
pub const pmscBuildCsw = @import("../usb_pmsc.zig").ra8_usb_pmsc_build_csw;
pub const pmscClose = @import("../usb_pmsc.zig").ra8_usb_pmsc_close;
pub const pmscDispatchCommand = @import("../usb_pmsc.zig").ra8_usb_pmsc_dispatch_command;
pub const pmscFeedCbw = @import("../usb_pmsc.zig").ra8_usb_pmsc_feed_cbw;
pub const pmscInit = @import("../usb_pmsc.zig").ra8_usb_pmsc_init;
pub const pmscStep = @import("../usb_pmsc.zig").ra8_usb_pmsc_step;

pub const pprnAttachSetupHandler = @import("../usb_pprn.zig").ra8_usb_pprn_attach_setup_handler;
pub const pprnClose = @import("../usb_pprn.zig").ra8_usb_pprn_close;
pub const pprnGetPortStatus = @import("../usb_pprn.zig").ra8_usb_pprn_get_port_status;
pub const pprnHandleSetup = @import("../usb_pprn.zig").ra8_usb_pprn_handle_setup;
pub const pprnInit = @import("../usb_pprn.zig").ra8_usb_pprn_init;
pub const pprnRecv = @import("../usb_pprn.zig").ra8_usb_pprn_recv;
pub const pprnSend = @import("../usb_pprn.zig").ra8_usb_pprn_send;
pub const pprnSetDescriptors = @import("../usb_pprn.zig").ra8_usb_pprn_set_descriptors;
pub const pprnSetPortStatus = @import("../usb_pprn.zig").ra8_usb_pprn_set_port_status;

pub const pvndAttachSetupHandler = @import("../usb_pvnd.zig").ra8_usb_pvnd_attach_setup_handler;
pub const pvndClose = @import("../usb_pvnd.zig").ra8_usb_pvnd_close;
pub const pvndHandleSetup = @import("../usb_pvnd.zig").ra8_usb_pvnd_handle_setup;
pub const pvndInit = @import("../usb_pvnd.zig").ra8_usb_pvnd_init;
pub const pvndRecv = @import("../usb_pvnd.zig").ra8_usb_pvnd_recv;
pub const pvndSend = @import("../usb_pvnd.zig").ra8_usb_pvnd_send;
pub const pvndSetDescriptors = @import("../usb_pvnd.zig").ra8_usb_pvnd_set_descriptors;

pub const cdcSendRaw = @import("../usb_cdc.zig").ra8_usb_cdc_send;
pub const cdcRecvRaw = @import("../usb_cdc.zig").ra8_usb_cdc_recv;
pub const cdcGetLineStateRaw = @import("../usb_cdc.zig").ra8_usb_cdc_get_line_state;
pub const compositeGetClassCountRaw = @import("../usb_composite.zig").ra8_usb_composite_get_class_count;
pub const getStatusRaw = @import("../usb_device.zig").ra8_usb_get_status;

pub const HcdcDevice = @import("../internal/usb_hcdc.zig").HcdcDevice;
pub const HcdcEcmDevice = @import("../internal/usb_hcdc_ecm.zig").EcmDevice;
pub const HhubDevice = @import("../internal/usb_hhub.zig").Device;
pub const HhidDevice = @import("../internal/usb_hhid.zig").HhidDevice;
pub const HaudDevice = @import("../internal/usb_haud.zig").HaudDevice;
pub const HmscInquiryResponse = @import("../internal/usb_hmsc.zig").InquiryResponse;
pub const CompositeClass = @import("../internal/usb_composite.zig").Class;
pub const CdcLineCoding = @import("../internal/usb_cdc.zig").LineCoding;

test "usb facade exposes cdc, device, and composite namespaces" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(cdc, "send"));
    try std.testing.expect(@hasDecl(device, "attach"));
    try std.testing.expect(@hasDecl(composite, "step"));
}
