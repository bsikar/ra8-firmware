// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for USB class/composite HAL layers (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        // Composite
        pub const Ra8UsbCompositeLimits = u8;
        pub const k_ra8_usb_composite_max_classes: Ra8UsbCompositeLimits = 4;
        pub const k_ra8_usb_composite_max_ifs: Ra8UsbCompositeLimits = 16;

        pub const Ra8UsbCompositeIad = u8;
        pub const k_ra8_usb_composite_class_misc: Ra8UsbCompositeIad = 0xEF;
        pub const k_ra8_usb_composite_subclass_common: Ra8UsbCompositeIad = 0x02;
        pub const k_ra8_usb_composite_protocol_iad: Ra8UsbCompositeIad = 0x01;
        pub const k_ra8_usb_composite_descriptor_type_iad: Ra8UsbCompositeIad = 0x0B;

        pub const Ra8UsbCompositeInitFn = ?*const fn (?*anyopaque) callconv(.c) C.Ra8Err;
        pub const Ra8UsbCompositeSetupFn = ?*const fn (?*anyopaque, ?*const C.Ra8UsbSetup) callconv(.c) C.Ra8Err;
        pub const Ra8UsbCompositeCloseFn = ?*const fn (?*anyopaque) callconv(.c) C.Ra8Err;

        pub const Ra8UsbCompositeClass = extern struct {
            interface_number_first: u8 = 0,
            interface_number_count: u8 = 0,
            init: Ra8UsbCompositeInitFn = null,
            handle_setup: Ra8UsbCompositeSetupFn = null,
            close: Ra8UsbCompositeCloseFn = null,
            ctx: ?*anyopaque = null,
        };

        pub extern fn ra8_usb_composite_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_composite_close() C.Ra8Err;
        pub extern fn ra8_usb_composite_register_class(class_layer: ?*const Ra8UsbCompositeClass) C.Ra8Err;
        pub extern fn ra8_usb_composite_set_descriptors(device_desc: ?[*]const u8, config_desc: ?[*]const u8) C.Ra8Err;
        pub extern fn ra8_usb_composite_step() C.Ra8Err;
        pub extern fn ra8_usb_composite_dispatch_setup(setup: ?*const C.Ra8UsbSetup, out_handler_class: ?*u8) C.Ra8Err;
        pub extern fn ra8_usb_composite_get_class_count(out_count: ?*u8) C.Ra8Err;
        pub extern fn ra8_usb_composite_get_device_descriptor(out_desc: ?*?[*]const u8) C.Ra8Err;
        pub extern fn ra8_usb_composite_get_config_descriptor(out_desc: ?*?[*]const u8) C.Ra8Err;

        // HAUD
        pub const Ra8UsbHaudPipe = u8;
        pub const k_ra8_haud_pipe_iso_in: Ra8UsbHaudPipe = 1;
        pub const k_ra8_haud_pipe_iso_out: Ra8UsbHaudPipe = 2;

        pub const Ra8UsbHaudClass = u8;
        pub const k_ra8_haud_class_audio: Ra8UsbHaudClass = 0x01;
        pub const k_ra8_haud_subclass_undefined: Ra8UsbHaudClass = 0x00;
        pub const k_ra8_haud_subclass_audiocontrol: Ra8UsbHaudClass = 0x01;
        pub const k_ra8_haud_subclass_audiostreaming: Ra8UsbHaudClass = 0x02;
        pub const k_ra8_haud_subclass_midistreaming: Ra8UsbHaudClass = 0x03;

        pub const Ra8UsbHaudCsDesc = u8;
        pub const k_ra8_haud_cs_desc_undefined: Ra8UsbHaudCsDesc = 0x20;
        pub const k_ra8_haud_cs_desc_device: Ra8UsbHaudCsDesc = 0x21;
        pub const k_ra8_haud_cs_desc_config: Ra8UsbHaudCsDesc = 0x22;
        pub const k_ra8_haud_cs_desc_string: Ra8UsbHaudCsDesc = 0x23;
        pub const k_ra8_haud_cs_desc_interface: Ra8UsbHaudCsDesc = 0x24;
        pub const k_ra8_haud_cs_desc_endpoint: Ra8UsbHaudCsDesc = 0x25;

        pub const Ra8UsbHaudAcSubtype = u8;
        pub const k_ra8_haud_ac_header: Ra8UsbHaudAcSubtype = 0x01;
        pub const k_ra8_haud_ac_input_terminal: Ra8UsbHaudAcSubtype = 0x02;
        pub const k_ra8_haud_ac_output_terminal: Ra8UsbHaudAcSubtype = 0x03;
        pub const k_ra8_haud_ac_mixer_unit: Ra8UsbHaudAcSubtype = 0x04;
        pub const k_ra8_haud_ac_selector_unit: Ra8UsbHaudAcSubtype = 0x05;
        pub const k_ra8_haud_ac_feature_unit: Ra8UsbHaudAcSubtype = 0x06;
        pub const k_ra8_haud_ac_processing_unit: Ra8UsbHaudAcSubtype = 0x07;
        pub const k_ra8_haud_ac_extension_unit: Ra8UsbHaudAcSubtype = 0x08;

        pub const Ra8UsbHaudAsSubtype = u8;
        pub const k_ra8_haud_as_general: Ra8UsbHaudAsSubtype = 0x01;
        pub const k_ra8_haud_as_format_type: Ra8UsbHaudAsSubtype = 0x02;
        pub const k_ra8_haud_as_format_specific: Ra8UsbHaudAsSubtype = 0x03;

        pub const Ra8UsbHaudFormatType = u8;
        pub const k_ra8_haud_format_type_undefined: Ra8UsbHaudFormatType = 0x00;
        pub const k_ra8_haud_format_type_i: Ra8UsbHaudFormatType = 0x01;
        pub const k_ra8_haud_format_type_ii: Ra8UsbHaudFormatType = 0x02;
        pub const k_ra8_haud_format_type_iii: Ra8UsbHaudFormatType = 0x03;

        pub const Ra8UsbHaudRequest = u8;
        pub const k_ra8_haud_req_undefined: Ra8UsbHaudRequest = 0x00;
        pub const k_ra8_haud_req_set_cur: Ra8UsbHaudRequest = 0x01;
        pub const k_ra8_haud_req_get_cur: Ra8UsbHaudRequest = 0x81;
        pub const k_ra8_haud_req_set_min: Ra8UsbHaudRequest = 0x02;
        pub const k_ra8_haud_req_get_min: Ra8UsbHaudRequest = 0x82;
        pub const k_ra8_haud_req_set_max: Ra8UsbHaudRequest = 0x03;
        pub const k_ra8_haud_req_get_max: Ra8UsbHaudRequest = 0x83;
        pub const k_ra8_haud_req_set_res: Ra8UsbHaudRequest = 0x04;
        pub const k_ra8_haud_req_get_res: Ra8UsbHaudRequest = 0x84;

        pub const Ra8UsbHaudFuControl = u8;
        pub const k_ra8_haud_fu_control_undefined: Ra8UsbHaudFuControl = 0x00;
        pub const k_ra8_haud_fu_control_mute: Ra8UsbHaudFuControl = 0x01;
        pub const k_ra8_haud_fu_control_volume: Ra8UsbHaudFuControl = 0x02;
        pub const k_ra8_haud_fu_control_bass: Ra8UsbHaudFuControl = 0x03;
        pub const k_ra8_haud_fu_control_mid: Ra8UsbHaudFuControl = 0x04;
        pub const k_ra8_haud_fu_control_treble: Ra8UsbHaudFuControl = 0x05;
        pub const k_ra8_haud_fu_control_graphic_eq: Ra8UsbHaudFuControl = 0x06;
        pub const k_ra8_haud_fu_control_auto_gain: Ra8UsbHaudFuControl = 0x07;
        pub const k_ra8_haud_fu_control_delay: Ra8UsbHaudFuControl = 0x08;
        pub const k_ra8_haud_fu_control_bass_boost: Ra8UsbHaudFuControl = 0x09;
        pub const k_ra8_haud_fu_control_loudness: Ra8UsbHaudFuControl = 0x0A;

        pub const Ra8UsbHaudEpControl = u8;
        pub const k_ra8_haud_ep_control_undefined: Ra8UsbHaudEpControl = 0x00;
        pub const k_ra8_haud_ep_control_sampling_freq: Ra8UsbHaudEpControl = 0x01;
        pub const k_ra8_haud_ep_control_pitch: Ra8UsbHaudEpControl = 0x02;

        pub const Ra8UsbHaudVolume = i32;
        pub const k_ra8_haud_volume_silence: Ra8UsbHaudVolume = 0x8000;
        pub const k_ra8_haud_volume_min_db: Ra8UsbHaudVolume = -32768;
        pub const k_ra8_haud_volume_max_db: Ra8UsbHaudVolume = 32767;

        pub const Ra8UsbHaudPacket = u16;
        pub const k_ra8_haud_iso_max_packet_default: Ra8UsbHaudPacket = 192;
        pub const k_ra8_haud_iso_max_packet_fs: Ra8UsbHaudPacket = 1023;
        pub const k_ra8_haud_iso_max_packet_hs: Ra8UsbHaudPacket = 1024;

        pub const Ra8UsbHaudDefault = u32;
        pub const k_ra8_haud_default_sample_rate_hz: Ra8UsbHaudDefault = 48000;
        pub const k_ra8_haud_default_channels: Ra8UsbHaudDefault = 2;
        pub const k_ra8_haud_default_bits: Ra8UsbHaudDefault = 16;

        pub const Ra8UsbHaudFormatLimit = u32;
        pub const k_ra8_haud_min_channels: Ra8UsbHaudFormatLimit = 1;
        pub const k_ra8_haud_max_channels: Ra8UsbHaudFormatLimit = 8;
        pub const k_ra8_haud_min_bits: Ra8UsbHaudFormatLimit = 8;
        pub const k_ra8_haud_max_bits: Ra8UsbHaudFormatLimit = 32;
        pub const k_ra8_haud_min_sample_rate_hz: Ra8UsbHaudFormatLimit = 8000;
        pub const k_ra8_haud_max_sample_rate_hz: Ra8UsbHaudFormatLimit = 192000;

        pub const Ra8UsbHaudDevice = extern struct {
            device_address: u8 = 0,
            ac_interface: u8 = 0,
            as_interface: u8 = 0,
            feature_unit_id: u8 = 0,
            iso_in_ep: u8 = 0,
            iso_out_ep: u8 = 0,
            channel_count: u8 = 0,
            bits_per_sample: u8 = 0,
            iso_in_max_packet: u16 = 0,
            iso_out_max_packet: u16 = 0,
            vendor_id: u16 = 0,
            product_id: u16 = 0,
            sample_rate_min_hz: u32 = 0,
            sample_rate_max_hz: u32 = 0,
        };

        pub const Ra8UsbHaudAttachFn = ?*const fn (?*anyopaque, ?*const Ra8UsbHaudDevice) callconv(.c) void;

        pub extern fn ra8_usb_haud_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_haud_close() C.Ra8Err;
        pub extern fn ra8_usb_haud_attach_callback(on_attach: Ra8UsbHaudAttachFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_usb_haud_set_format(channel_count: u8, bits_per_sample: u8, sample_rate_hz: u32) C.Ra8Err;
        pub extern fn ra8_usb_haud_set_volume(channel: u8, volume: i16) C.Ra8Err;
        pub extern fn ra8_usb_haud_set_mute(channel: u8, mute: bool) C.Ra8Err;
        pub extern fn ra8_usb_haud_send_samples(buf: ?[*]const u8, len_bytes: u16) C.Ra8Err;
        pub extern fn ra8_usb_haud_recv_samples(buf: ?[*]u8, max_len_bytes: u16, got_len_bytes: ?*u16) C.Ra8Err;
        pub extern fn ra8_usb_haud_step() C.Ra8Err;

        // HCDC ECM
        pub const Ra8UsbHcdcEcmPipe = u8;
        pub const k_ra8_hcdc_ecm_pipe_bulk_in: Ra8UsbHcdcEcmPipe = 1;
        pub const k_ra8_hcdc_ecm_pipe_bulk_out: Ra8UsbHcdcEcmPipe = 2;
        pub const k_ra8_hcdc_ecm_pipe_intr_in: Ra8UsbHcdcEcmPipe = 6;

        pub const Ra8UsbHcdcEcmPacket = u16;
        pub const k_ra8_hcdc_ecm_bulk_max_packet_fs: Ra8UsbHcdcEcmPacket = 64;
        pub const k_ra8_hcdc_ecm_bulk_max_packet_hs: Ra8UsbHcdcEcmPacket = 512;
        pub const k_ra8_hcdc_ecm_intr_max_packet: Ra8UsbHcdcEcmPacket = 16;
        pub const k_ra8_hcdc_ecm_max_ethernet_frame: Ra8UsbHcdcEcmPacket = 1514;

        pub const Ra8UsbHcdcEcmClass = u8;
        pub const k_ra8_hcdc_ecm_class_comms: Ra8UsbHcdcEcmClass = 0x02;
        pub const k_ra8_hcdc_ecm_subclass_ecm: Ra8UsbHcdcEcmClass = 0x06;
        pub const k_ra8_hcdc_ecm_protocol_none: Ra8UsbHcdcEcmClass = 0x00;
        pub const k_ra8_hcdc_ecm_class_data: Ra8UsbHcdcEcmClass = 0x0A;
        pub const k_ra8_hcdc_ecm_subclass_zero: Ra8UsbHcdcEcmClass = 0x00;
        pub const k_ra8_hcdc_ecm_protocol_zero: Ra8UsbHcdcEcmClass = 0x00;

        pub const Ra8UsbHcdcEcmRequest = u8;
        pub const k_ra8_hcdc_ecm_req_set_packet_filter: Ra8UsbHcdcEcmRequest = 0x43;
        pub const k_ra8_hcdc_ecm_req_get_statistic: Ra8UsbHcdcEcmRequest = 0x44;

        pub const Ra8UsbHcdcEcmFilter = u16;
        pub const k_ra8_hcdc_ecm_filter_promiscuous: Ra8UsbHcdcEcmFilter = 0x01;
        pub const k_ra8_hcdc_ecm_filter_all_multicast: Ra8UsbHcdcEcmFilter = 0x02;
        pub const k_ra8_hcdc_ecm_filter_directed: Ra8UsbHcdcEcmFilter = 0x04;
        pub const k_ra8_hcdc_ecm_filter_broadcast: Ra8UsbHcdcEcmFilter = 0x08;
        pub const k_ra8_hcdc_ecm_filter_multicast: Ra8UsbHcdcEcmFilter = 0x10;
        pub const k_ra8_hcdc_ecm_filter_all: Ra8UsbHcdcEcmFilter = 0x1F;

        pub const Ra8UsbHcdcEcmLink = u8;
        pub const k_ra8_hcdc_ecm_link_down: Ra8UsbHcdcEcmLink = 0;
        pub const k_ra8_hcdc_ecm_link_up: Ra8UsbHcdcEcmLink = 1;

        pub const Ra8UsbHcdcEcmMac = u8;
        pub const k_ra8_hcdc_ecm_mac_bytes: Ra8UsbHcdcEcmMac = 6;
        pub const k_ra8_hcdc_ecm_mac_hex_chars: Ra8UsbHcdcEcmMac = 12;

        pub const Ra8UsbHcdcEcmDevice = extern struct {
            device_address: u8 = 0,
            bulk_in_ep: u8 = 0,
            bulk_out_ep: u8 = 0,
            intr_in_ep: u8 = 0,
            bulk_in_max_packet: u16 = 0,
            bulk_out_max_packet: u16 = 0,
            vendor_id: u16 = 0,
            product_id: u16 = 0,
            i_mac_address: u8 = 0,
            mac_address: [k_ra8_hcdc_ecm_mac_bytes]u8 = @splat(0),
        };

        pub const Ra8UsbHcdcEcmAttachFn = ?*const fn (?*anyopaque, ?*const Ra8UsbHcdcEcmDevice) callconv(.c) void;

        pub extern fn ra8_usb_hcdc_ecm_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_close() C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_attach_callback(on_attach: Ra8UsbHcdcEcmAttachFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_send_frame(buf: ?[*]const u8, len: u16) C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_recv_frame(buf: ?[*]u8, max_len: u16, got_len: ?*u16) C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_set_packet_filter(filter_mask: u16) C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_get_link_status(out_link: ?*Ra8UsbHcdcEcmLink) C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_step() C.Ra8Err;
        pub extern fn ra8_usb_hcdc_ecm_parse_mac(chars: ?[*]const u8, out_mac: ?[*]u8) C.Ra8Err;

        // HHID
        pub const Ra8UsbHhidPipe = u8;
        pub const k_ra8_hhid_pipe_intr_in: Ra8UsbHhidPipe = 6;
        pub const k_ra8_hhid_pipe_intr_out: Ra8UsbHhidPipe = 7;

        pub const Ra8UsbHhidPacket = u16;
        pub const k_ra8_hhid_intr_max_packet_default: Ra8UsbHhidPacket = 8;
        pub const k_ra8_hhid_intr_max_packet_fs: Ra8UsbHhidPacket = 64;
        pub const k_ra8_hhid_intr_max_packet_hs: Ra8UsbHhidPacket = 1024;

        pub const Ra8UsbHhidClass = u8;
        pub const k_ra8_hhid_class_hid: Ra8UsbHhidClass = 0x03;
        pub const k_ra8_hhid_subclass_none: Ra8UsbHhidClass = 0x00;
        pub const k_ra8_hhid_subclass_boot: Ra8UsbHhidClass = 0x01;
        pub const k_ra8_hhid_protocol_other: Ra8UsbHhidClass = 0x00;
        pub const k_ra8_hhid_protocol_keyboard: Ra8UsbHhidClass = 0x01;
        pub const k_ra8_hhid_protocol_mouse: Ra8UsbHhidClass = 0x02;

        pub const Ra8UsbHhidRequest = u8;
        pub const k_ra8_hhid_req_get_report: Ra8UsbHhidRequest = 0x01;
        pub const k_ra8_hhid_req_get_idle: Ra8UsbHhidRequest = 0x02;
        pub const k_ra8_hhid_req_get_protocol: Ra8UsbHhidRequest = 0x03;
        pub const k_ra8_hhid_req_set_report: Ra8UsbHhidRequest = 0x09;
        pub const k_ra8_hhid_req_set_idle: Ra8UsbHhidRequest = 0x0A;
        pub const k_ra8_hhid_req_set_protocol: Ra8UsbHhidRequest = 0x0B;

        pub const Ra8UsbHhidReportType = u8;
        pub const k_ra8_hhid_report_type_input: Ra8UsbHhidReportType = 0x01;
        pub const k_ra8_hhid_report_type_output: Ra8UsbHhidReportType = 0x02;
        pub const k_ra8_hhid_report_type_feature: Ra8UsbHhidReportType = 0x03;

        pub const Ra8UsbHhidProtocolSelect = u8;
        pub const k_ra8_hhid_proto_boot: Ra8UsbHhidProtocolSelect = 0;
        pub const k_ra8_hhid_proto_report: Ra8UsbHhidProtocolSelect = 1;

        pub const Ra8UsbHhidDesc = u8;
        pub const k_ra8_hhid_desc_hid: Ra8UsbHhidDesc = 0x21;
        pub const k_ra8_hhid_desc_report: Ra8UsbHhidDesc = 0x22;
        pub const k_ra8_hhid_desc_physical: Ra8UsbHhidDesc = 0x23;

        pub const Ra8UsbHhidReportBuf = u16;
        pub const k_ra8_hhid_report_desc_max: Ra8UsbHhidReportBuf = 256;

        pub const Ra8UsbHhidDevice = extern struct {
            device_address: u8 = 0,
            intr_in_ep: u8 = 0,
            intr_out_ep: u8 = 0,
            interface_number: u8 = 0,
            subclass: u8 = 0,
            protocol: u8 = 0,
            intr_in_max_packet: u16 = 0,
            intr_out_max_packet: u16 = 0,
            vendor_id: u16 = 0,
            product_id: u16 = 0,
            report_descriptor_len: u16 = 0,
            hid_descriptor: ?[*]const u8 = null,
            report_descriptor: ?[*]const u8 = null,
        };

        pub const Ra8UsbHhidAttachFn = ?*const fn (?*anyopaque, ?*const Ra8UsbHhidDevice) callconv(.c) void;

        pub extern fn ra8_usb_hhid_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_hhid_close() C.Ra8Err;
        pub extern fn ra8_usb_hhid_attach_callback(on_attach: Ra8UsbHhidAttachFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_usb_hhid_get_report(
            target_report_type: Ra8UsbHhidReportType,
            target_report_id: u8,
            out_buf: ?[*]u8,
            max_len: u16,
            got_len: ?*u16,
        ) C.Ra8Err;
        pub extern fn ra8_usb_hhid_set_report(
            target_report_type: Ra8UsbHhidReportType,
            target_report_id: u8,
            in_buf: ?[*]const u8,
            len: u16,
        ) C.Ra8Err;
        pub extern fn ra8_usb_hhid_set_idle(duration: u8, report_id: u8) C.Ra8Err;
        pub extern fn ra8_usb_hhid_set_protocol(boot_or_report: Ra8UsbHhidProtocolSelect) C.Ra8Err;
        pub extern fn ra8_usb_hhid_get_input_report(out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) C.Ra8Err;
        pub extern fn ra8_usb_hhid_step() C.Ra8Err;

        // HHUB
        pub const Ra8UsbHhubClass = u8;
        pub const k_ra8_hhub_class_hub: Ra8UsbHhubClass = 0x09;

        pub const Ra8UsbHhubDesc = u8;
        pub const k_ra8_hhub_desc_hub: Ra8UsbHhubDesc = 0x29;

        pub const Ra8UsbHhubRequest = u8;
        pub const k_ra8_hhub_req_get_status: Ra8UsbHhubRequest = 0x00;
        pub const k_ra8_hhub_req_clear_feature: Ra8UsbHhubRequest = 0x01;
        pub const k_ra8_hhub_req_set_feature: Ra8UsbHhubRequest = 0x03;
        pub const k_ra8_hhub_req_get_descriptor: Ra8UsbHhubRequest = 0x06;
        pub const k_ra8_hhub_req_set_descriptor: Ra8UsbHhubRequest = 0x07;
        pub const k_ra8_hhub_req_clear_tt_buffer: Ra8UsbHhubRequest = 0x08;
        pub const k_ra8_hhub_req_reset_tt: Ra8UsbHhubRequest = 0x09;

        pub const Ra8UsbHhubFeature = u16;
        pub const k_ra8_hhub_feature_port_connection: Ra8UsbHhubFeature = 0;
        pub const k_ra8_hhub_feature_port_enable: Ra8UsbHhubFeature = 1;
        pub const k_ra8_hhub_feature_port_suspend: Ra8UsbHhubFeature = 2;
        pub const k_ra8_hhub_feature_port_overcurrent: Ra8UsbHhubFeature = 3;
        pub const k_ra8_hhub_feature_port_reset: Ra8UsbHhubFeature = 4;
        pub const k_ra8_hhub_feature_port_power: Ra8UsbHhubFeature = 8;
        pub const k_ra8_hhub_feature_port_low_speed: Ra8UsbHhubFeature = 9;
        pub const k_ra8_hhub_feature_c_port_connection: Ra8UsbHhubFeature = 16;
        pub const k_ra8_hhub_feature_c_port_enable: Ra8UsbHhubFeature = 17;
        pub const k_ra8_hhub_feature_c_port_suspend: Ra8UsbHhubFeature = 18;
        pub const k_ra8_hhub_feature_c_port_overcurr: Ra8UsbHhubFeature = 19;
        pub const k_ra8_hhub_feature_c_port_reset: Ra8UsbHhubFeature = 20;

        pub const Ra8UsbHhubPortStatusBits = u8;
        pub const k_ra8_hhub_status_bit_connection: Ra8UsbHhubPortStatusBits = 0;
        pub const k_ra8_hhub_status_bit_enable: Ra8UsbHhubPortStatusBits = 1;
        pub const k_ra8_hhub_status_bit_suspend: Ra8UsbHhubPortStatusBits = 2;
        pub const k_ra8_hhub_status_bit_overcurrent: Ra8UsbHhubPortStatusBits = 3;
        pub const k_ra8_hhub_status_bit_reset: Ra8UsbHhubPortStatusBits = 4;
        pub const k_ra8_hhub_status_bit_power: Ra8UsbHhubPortStatusBits = 8;
        pub const k_ra8_hhub_status_bit_low_speed: Ra8UsbHhubPortStatusBits = 9;
        pub const k_ra8_hhub_status_bit_high_speed: Ra8UsbHhubPortStatusBits = 10;

        pub const Ra8UsbHhubLimits = u8;
        pub const k_ra8_hhub_max_ports: Ra8UsbHhubLimits = 16;
        pub const k_ra8_hhub_first_port: Ra8UsbHhubLimits = 1;

        pub const Ra8UsbHhubDevice = extern struct {
            device_address: u8 = 0,
            port_count: u8 = 0,
            vendor_id: u16 = 0,
            product_id: u16 = 0,
        };

        pub const Ra8UsbHhubAttachFn = ?*const fn (?*anyopaque, ?*const Ra8UsbHhubDevice) callconv(.c) void;

        pub extern fn ra8_usb_hhub_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_hhub_close() C.Ra8Err;
        pub extern fn ra8_usb_hhub_attach_callback(on_attach: Ra8UsbHhubAttachFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_usb_hhub_get_port_count(count: ?*u8) C.Ra8Err;
        pub extern fn ra8_usb_hhub_get_port_status(port: u8, status: ?*u32) C.Ra8Err;
        pub extern fn ra8_usb_hhub_set_port_feature(port: u8, feature: Ra8UsbHhubFeature) C.Ra8Err;
        pub extern fn ra8_usb_hhub_clear_port_feature(port: u8, feature: Ra8UsbHhubFeature) C.Ra8Err;
        pub extern fn ra8_usb_hhub_step() C.Ra8Err;

        // PHID
        pub const Ra8UsbPhidPipe = u8;
        pub const k_ra8_phid_pipe_intr_in: Ra8UsbPhidPipe = 6;
        pub const k_ra8_phid_pipe_intr_out: Ra8UsbPhidPipe = 7;

        pub const Ra8UsbPhidEp = u8;
        pub const k_ra8_phid_ep_intr_in_addr: Ra8UsbPhidEp = 1;
        pub const k_ra8_phid_ep_intr_out_addr: Ra8UsbPhidEp = 2;

        pub const Ra8UsbPhidPacket = u16;
        pub const k_ra8_phid_intr_max_packet_default: Ra8UsbPhidPacket = 8;
        pub const k_ra8_phid_intr_max_packet_fs: Ra8UsbPhidPacket = 64;
        pub const k_ra8_phid_intr_max_packet_hs: Ra8UsbPhidPacket = 1024;

        pub const Ra8UsbPhidClass = u8;
        pub const k_ra8_phid_class_hid: Ra8UsbPhidClass = 0x03;
        pub const k_ra8_phid_subclass_none: Ra8UsbPhidClass = 0x00;
        pub const k_ra8_phid_subclass_boot: Ra8UsbPhidClass = 0x01;
        pub const k_ra8_phid_protocol_other: Ra8UsbPhidClass = 0x00;
        pub const k_ra8_phid_protocol_keyboard: Ra8UsbPhidClass = 0x01;
        pub const k_ra8_phid_protocol_mouse: Ra8UsbPhidClass = 0x02;

        pub const Ra8UsbPhidRequest = u8;
        pub const k_ra8_phid_req_get_report: Ra8UsbPhidRequest = 0x01;
        pub const k_ra8_phid_req_get_idle: Ra8UsbPhidRequest = 0x02;
        pub const k_ra8_phid_req_get_protocol: Ra8UsbPhidRequest = 0x03;
        pub const k_ra8_phid_req_set_report: Ra8UsbPhidRequest = 0x09;
        pub const k_ra8_phid_req_set_idle: Ra8UsbPhidRequest = 0x0A;
        pub const k_ra8_phid_req_set_protocol: Ra8UsbPhidRequest = 0x0B;

        pub const Ra8UsbPhidReportType = u8;
        pub const k_ra8_phid_report_type_input: Ra8UsbPhidReportType = 0x01;
        pub const k_ra8_phid_report_type_output: Ra8UsbPhidReportType = 0x02;
        pub const k_ra8_phid_report_type_feature: Ra8UsbPhidReportType = 0x03;

        pub const Ra8UsbPhidProtocolSelect = u8;
        pub const k_ra8_phid_proto_boot: Ra8UsbPhidProtocolSelect = 0;
        pub const k_ra8_phid_proto_report: Ra8UsbPhidProtocolSelect = 1;

        pub const Ra8UsbPhidDesc = u8;
        pub const k_ra8_phid_desc_hid: Ra8UsbPhidDesc = 0x21;
        pub const k_ra8_phid_desc_report: Ra8UsbPhidDesc = 0x22;
        pub const k_ra8_phid_desc_physical: Ra8UsbPhidDesc = 0x23;

        pub const Ra8UsbPhidSetupFn = ?*const fn (?*anyopaque, ?*const C.Ra8UsbSetup) callconv(.c) C.Ra8Err;

        pub extern fn ra8_usb_phid_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_phid_close() C.Ra8Err;
        pub extern fn ra8_usb_phid_set_descriptors(
            report_desc: ?[*]const u8,
            report_desc_len: u16,
            hid_desc: ?[*]const u8,
            hid_desc_len: u16,
        ) C.Ra8Err;
        pub extern fn ra8_usb_phid_send_report(report_id: u8, payload: ?[*]const u8, len: u16) C.Ra8Err;
        pub extern fn ra8_usb_phid_recv_report(report_id: u8, buf: ?[*]u8, max_len: u16, got_len: ?*u16) C.Ra8Err;
        pub extern fn ra8_usb_phid_attach_setup_handler(setup_fn: Ra8UsbPhidSetupFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_usb_phid_handle_setup(setup: ?*const C.Ra8UsbSetup) C.Ra8Err;
        pub extern fn ra8_usb_phid_get_idle(out_idle_rate: ?*u8) C.Ra8Err;
        pub extern fn ra8_usb_phid_get_protocol(out_protocol: ?*Ra8UsbPhidProtocolSelect) C.Ra8Err;

        // PPRN
        pub const Ra8UsbPprnPipe = u8;
        pub const k_ra8_pprn_pipe_bulk_out: Ra8UsbPprnPipe = 3;
        pub const k_ra8_pprn_pipe_bulk_in: Ra8UsbPprnPipe = 4;

        pub const Ra8UsbPprnEp = u8;
        pub const k_ra8_pprn_ep_bulk_out_addr: Ra8UsbPprnEp = 1;
        pub const k_ra8_pprn_ep_bulk_in_addr: Ra8UsbPprnEp = 2;

        pub const Ra8UsbPprnPacket = u16;
        pub const k_ra8_pprn_bulk_max_packet_fs: Ra8UsbPprnPacket = 64;
        pub const k_ra8_pprn_bulk_max_packet_hs: Ra8UsbPprnPacket = 512;

        pub const Ra8UsbPprnClass = u8;
        pub const k_ra8_pprn_class_printer: Ra8UsbPprnClass = 0x07;
        pub const k_ra8_pprn_subclass_default: Ra8UsbPprnClass = 0x01;
        pub const k_ra8_pprn_protocol_unidir: Ra8UsbPprnClass = 0x01;
        pub const k_ra8_pprn_protocol_bidir: Ra8UsbPprnClass = 0x02;
        pub const k_ra8_pprn_protocol_1284_4: Ra8UsbPprnClass = 0x03;

        pub const Ra8UsbPprnRequest = u8;
        pub const k_ra8_pprn_req_get_device_id: Ra8UsbPprnRequest = 0x00;
        pub const k_ra8_pprn_req_get_port_status: Ra8UsbPprnRequest = 0x01;
        pub const k_ra8_pprn_req_soft_reset: Ra8UsbPprnRequest = 0x02;

        pub const Ra8UsbPprnPortStatusBit = u8;
        pub const k_ra8_pprn_status_bit_paper_empty: Ra8UsbPprnPortStatusBit = 5;
        pub const k_ra8_pprn_status_bit_select: Ra8UsbPprnPortStatusBit = 4;
        pub const k_ra8_pprn_status_bit_not_error: Ra8UsbPprnPortStatusBit = 3;

        pub const Ra8UsbPprnSetupFn = ?*const fn (?*anyopaque, ?*const C.Ra8UsbSetup) callconv(.c) C.Ra8Err;

        pub extern fn ra8_usb_pprn_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_pprn_close() C.Ra8Err;
        pub extern fn ra8_usb_pprn_set_descriptors(
            desc: ?[*]const u8,
            desc_len: u16,
            device_id: ?[*]const u8,
            device_id_len: u16,
        ) C.Ra8Err;
        pub extern fn ra8_usb_pprn_recv(buf: ?[*]u8, max_len: u16, got_len: ?*u16) C.Ra8Err;
        pub extern fn ra8_usb_pprn_send(data: ?[*]const u8, len: u16) C.Ra8Err;
        pub extern fn ra8_usb_pprn_set_port_status(status_byte: u8) C.Ra8Err;
        pub extern fn ra8_usb_pprn_get_port_status(out_status: ?*u8) C.Ra8Err;
        pub extern fn ra8_usb_pprn_attach_setup_handler(setup_fn: Ra8UsbPprnSetupFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_usb_pprn_handle_setup(setup: ?*const C.Ra8UsbSetup) C.Ra8Err;

        // PVND
        pub const Ra8UsbPvndPipe = u8;
        pub const k_ra8_pvnd_pipe_bulk_in: Ra8UsbPvndPipe = 5;
        pub const k_ra8_pvnd_pipe_bulk_out: Ra8UsbPvndPipe = 1;

        pub const Ra8UsbPvndEp = u8;
        pub const k_ra8_pvnd_ep_bulk_in_addr: Ra8UsbPvndEp = 1;
        pub const k_ra8_pvnd_ep_bulk_out_addr: Ra8UsbPvndEp = 2;

        pub const Ra8UsbPvndPacket = u16;
        pub const k_ra8_pvnd_bulk_max_packet_fs: Ra8UsbPvndPacket = 64;
        pub const k_ra8_pvnd_bulk_max_packet_hs: Ra8UsbPvndPacket = 512;

        pub const Ra8UsbPvndClass = u8;
        pub const k_ra8_pvnd_class_vendor: Ra8UsbPvndClass = 0xFF;

        pub const Ra8UsbPvndEnvelope = u8;
        pub const k_ra8_pvnd_bm_vendor_dev_in: Ra8UsbPvndEnvelope = 0xC0;
        pub const k_ra8_pvnd_bm_vendor_dev_out: Ra8UsbPvndEnvelope = 0x40;
        pub const k_ra8_pvnd_bm_vendor_iface_in: Ra8UsbPvndEnvelope = 0xC1;
        pub const k_ra8_pvnd_bm_vendor_iface_out: Ra8UsbPvndEnvelope = 0x41;
        pub const k_ra8_pvnd_bm_vendor_ep_in: Ra8UsbPvndEnvelope = 0xC2;
        pub const k_ra8_pvnd_bm_vendor_ep_out: Ra8UsbPvndEnvelope = 0x42;

        pub const Ra8UsbPvndSetupFn = ?*const fn (?*anyopaque, ?*const C.Ra8UsbSetup) callconv(.c) C.Ra8Err;

        pub extern fn ra8_usb_pvnd_init(speed: C.Ra8UsbSpeed) C.Ra8Err;
        pub extern fn ra8_usb_pvnd_close() C.Ra8Err;
        pub extern fn ra8_usb_pvnd_set_descriptors(desc: ?[*]const u8, desc_len: u16) C.Ra8Err;
        pub extern fn ra8_usb_pvnd_send(data: ?[*]const u8, len: u16) C.Ra8Err;
        pub extern fn ra8_usb_pvnd_recv(buf: ?[*]u8, max_len: u16, got_len: ?*u16) C.Ra8Err;
        pub extern fn ra8_usb_pvnd_attach_setup_handler(setup_fn: Ra8UsbPvndSetupFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_usb_pvnd_handle_setup(setup: ?*const C.Ra8UsbSetup) C.Ra8Err;
    };
}
