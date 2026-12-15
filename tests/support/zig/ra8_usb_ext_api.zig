// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for USB class/composite HAL layers (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        // Composite
        pub const ra8_usb_composite_limits_t = u8;
        pub const k_ra8_usb_composite_max_classes: ra8_usb_composite_limits_t = 4;
        pub const k_ra8_usb_composite_max_ifs: ra8_usb_composite_limits_t = 16;

        pub const ra8_usb_composite_iad_t = u8;
        pub const k_ra8_usb_composite_class_misc: ra8_usb_composite_iad_t = 0xEF;
        pub const k_ra8_usb_composite_subclass_common: ra8_usb_composite_iad_t = 0x02;
        pub const k_ra8_usb_composite_protocol_iad: ra8_usb_composite_iad_t = 0x01;
        pub const k_ra8_usb_composite_descriptor_type_iad: ra8_usb_composite_iad_t = 0x0B;

        pub const ra8_usb_composite_init_fn_t = ?*const fn (?*anyopaque) callconv(.c) C.ra8_err_t;
        pub const ra8_usb_composite_setup_fn_t = ?*const fn (?*anyopaque, [*c]const C.ra8_usb_setup_t) callconv(.c) C.ra8_err_t;
        pub const ra8_usb_composite_close_fn_t = ?*const fn (?*anyopaque) callconv(.c) C.ra8_err_t;

        pub const ra8_usb_composite_class_t = extern struct {
            interface_number_first: u8 = 0,
            interface_number_count: u8 = 0,
            init: ra8_usb_composite_init_fn_t = null,
            handle_setup: ra8_usb_composite_setup_fn_t = null,
            close: ra8_usb_composite_close_fn_t = null,
            ctx: ?*anyopaque = null,
        };

        pub extern fn ra8_usb_composite_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_composite_close() C.ra8_err_t;
        pub extern fn ra8_usb_composite_register_class(class_layer: [*c]const ra8_usb_composite_class_t) C.ra8_err_t;
        pub extern fn ra8_usb_composite_set_descriptors(device_desc: [*c]const u8, config_desc: [*c]const u8) C.ra8_err_t;
        pub extern fn ra8_usb_composite_step() C.ra8_err_t;
        pub extern fn ra8_usb_composite_dispatch_setup(setup: [*c]const C.ra8_usb_setup_t, out_handler_class: [*c]u8) C.ra8_err_t;
        pub extern fn ra8_usb_composite_get_class_count(out_count: [*c]u8) C.ra8_err_t;
        pub extern fn ra8_usb_composite_get_device_descriptor(out_desc: [*c][*c]const u8) C.ra8_err_t;
        pub extern fn ra8_usb_composite_get_config_descriptor(out_desc: [*c][*c]const u8) C.ra8_err_t;

        // HAUD
        pub const ra8_usb_haud_pipe_t = u8;
        pub const k_ra8_haud_pipe_iso_in: ra8_usb_haud_pipe_t = 1;
        pub const k_ra8_haud_pipe_iso_out: ra8_usb_haud_pipe_t = 2;

        pub const ra8_usb_haud_class_t = u8;
        pub const k_ra8_haud_class_audio: ra8_usb_haud_class_t = 0x01;
        pub const k_ra8_haud_subclass_undefined: ra8_usb_haud_class_t = 0x00;
        pub const k_ra8_haud_subclass_audiocontrol: ra8_usb_haud_class_t = 0x01;
        pub const k_ra8_haud_subclass_audiostreaming: ra8_usb_haud_class_t = 0x02;
        pub const k_ra8_haud_subclass_midistreaming: ra8_usb_haud_class_t = 0x03;

        pub const ra8_usb_haud_cs_desc_t = u8;
        pub const k_ra8_haud_cs_desc_undefined: ra8_usb_haud_cs_desc_t = 0x20;
        pub const k_ra8_haud_cs_desc_device: ra8_usb_haud_cs_desc_t = 0x21;
        pub const k_ra8_haud_cs_desc_config: ra8_usb_haud_cs_desc_t = 0x22;
        pub const k_ra8_haud_cs_desc_string: ra8_usb_haud_cs_desc_t = 0x23;
        pub const k_ra8_haud_cs_desc_interface: ra8_usb_haud_cs_desc_t = 0x24;
        pub const k_ra8_haud_cs_desc_endpoint: ra8_usb_haud_cs_desc_t = 0x25;

        pub const ra8_usb_haud_ac_subtype_t = u8;
        pub const k_ra8_haud_ac_header: ra8_usb_haud_ac_subtype_t = 0x01;
        pub const k_ra8_haud_ac_input_terminal: ra8_usb_haud_ac_subtype_t = 0x02;
        pub const k_ra8_haud_ac_output_terminal: ra8_usb_haud_ac_subtype_t = 0x03;
        pub const k_ra8_haud_ac_mixer_unit: ra8_usb_haud_ac_subtype_t = 0x04;
        pub const k_ra8_haud_ac_selector_unit: ra8_usb_haud_ac_subtype_t = 0x05;
        pub const k_ra8_haud_ac_feature_unit: ra8_usb_haud_ac_subtype_t = 0x06;
        pub const k_ra8_haud_ac_processing_unit: ra8_usb_haud_ac_subtype_t = 0x07;
        pub const k_ra8_haud_ac_extension_unit: ra8_usb_haud_ac_subtype_t = 0x08;

        pub const ra8_usb_haud_as_subtype_t = u8;
        pub const k_ra8_haud_as_general: ra8_usb_haud_as_subtype_t = 0x01;
        pub const k_ra8_haud_as_format_type: ra8_usb_haud_as_subtype_t = 0x02;
        pub const k_ra8_haud_as_format_specific: ra8_usb_haud_as_subtype_t = 0x03;

        pub const ra8_usb_haud_format_type_t = u8;
        pub const k_ra8_haud_format_type_undefined: ra8_usb_haud_format_type_t = 0x00;
        pub const k_ra8_haud_format_type_i: ra8_usb_haud_format_type_t = 0x01;
        pub const k_ra8_haud_format_type_ii: ra8_usb_haud_format_type_t = 0x02;
        pub const k_ra8_haud_format_type_iii: ra8_usb_haud_format_type_t = 0x03;

        pub const ra8_usb_haud_request_t = u8;
        pub const k_ra8_haud_req_undefined: ra8_usb_haud_request_t = 0x00;
        pub const k_ra8_haud_req_set_cur: ra8_usb_haud_request_t = 0x01;
        pub const k_ra8_haud_req_get_cur: ra8_usb_haud_request_t = 0x81;
        pub const k_ra8_haud_req_set_min: ra8_usb_haud_request_t = 0x02;
        pub const k_ra8_haud_req_get_min: ra8_usb_haud_request_t = 0x82;
        pub const k_ra8_haud_req_set_max: ra8_usb_haud_request_t = 0x03;
        pub const k_ra8_haud_req_get_max: ra8_usb_haud_request_t = 0x83;
        pub const k_ra8_haud_req_set_res: ra8_usb_haud_request_t = 0x04;
        pub const k_ra8_haud_req_get_res: ra8_usb_haud_request_t = 0x84;

        pub const ra8_usb_haud_fu_control_t = u8;
        pub const k_ra8_haud_fu_control_undefined: ra8_usb_haud_fu_control_t = 0x00;
        pub const k_ra8_haud_fu_control_mute: ra8_usb_haud_fu_control_t = 0x01;
        pub const k_ra8_haud_fu_control_volume: ra8_usb_haud_fu_control_t = 0x02;
        pub const k_ra8_haud_fu_control_bass: ra8_usb_haud_fu_control_t = 0x03;
        pub const k_ra8_haud_fu_control_mid: ra8_usb_haud_fu_control_t = 0x04;
        pub const k_ra8_haud_fu_control_treble: ra8_usb_haud_fu_control_t = 0x05;
        pub const k_ra8_haud_fu_control_graphic_eq: ra8_usb_haud_fu_control_t = 0x06;
        pub const k_ra8_haud_fu_control_auto_gain: ra8_usb_haud_fu_control_t = 0x07;
        pub const k_ra8_haud_fu_control_delay: ra8_usb_haud_fu_control_t = 0x08;
        pub const k_ra8_haud_fu_control_bass_boost: ra8_usb_haud_fu_control_t = 0x09;
        pub const k_ra8_haud_fu_control_loudness: ra8_usb_haud_fu_control_t = 0x0A;

        pub const ra8_usb_haud_ep_control_t = u8;
        pub const k_ra8_haud_ep_control_undefined: ra8_usb_haud_ep_control_t = 0x00;
        pub const k_ra8_haud_ep_control_sampling_freq: ra8_usb_haud_ep_control_t = 0x01;
        pub const k_ra8_haud_ep_control_pitch: ra8_usb_haud_ep_control_t = 0x02;

        pub const ra8_usb_haud_volume_t = i32;
        pub const k_ra8_haud_volume_silence: ra8_usb_haud_volume_t = 0x8000;
        pub const k_ra8_haud_volume_min_db: ra8_usb_haud_volume_t = -32768;
        pub const k_ra8_haud_volume_max_db: ra8_usb_haud_volume_t = 32767;

        pub const ra8_usb_haud_packet_t = u16;
        pub const k_ra8_haud_iso_max_packet_default: ra8_usb_haud_packet_t = 192;
        pub const k_ra8_haud_iso_max_packet_fs: ra8_usb_haud_packet_t = 1023;
        pub const k_ra8_haud_iso_max_packet_hs: ra8_usb_haud_packet_t = 1024;

        pub const ra8_usb_haud_default_t = u32;
        pub const k_ra8_haud_default_sample_rate_hz: ra8_usb_haud_default_t = 48000;
        pub const k_ra8_haud_default_channels: ra8_usb_haud_default_t = 2;
        pub const k_ra8_haud_default_bits: ra8_usb_haud_default_t = 16;

        pub const ra8_usb_haud_format_limit_t = u32;
        pub const k_ra8_haud_min_channels: ra8_usb_haud_format_limit_t = 1;
        pub const k_ra8_haud_max_channels: ra8_usb_haud_format_limit_t = 8;
        pub const k_ra8_haud_min_bits: ra8_usb_haud_format_limit_t = 8;
        pub const k_ra8_haud_max_bits: ra8_usb_haud_format_limit_t = 32;
        pub const k_ra8_haud_min_sample_rate_hz: ra8_usb_haud_format_limit_t = 8000;
        pub const k_ra8_haud_max_sample_rate_hz: ra8_usb_haud_format_limit_t = 192000;

        pub const ra8_usb_haud_device_t = extern struct {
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

        pub const ra8_usb_haud_attach_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_haud_device_t) callconv(.c) void;

        pub extern fn ra8_usb_haud_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_haud_close() C.ra8_err_t;
        pub extern fn ra8_usb_haud_attach_callback(on_attach: ra8_usb_haud_attach_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_usb_haud_set_format(channel_count: u8, bits_per_sample: u8, sample_rate_hz: u32) C.ra8_err_t;
        pub extern fn ra8_usb_haud_set_volume(channel: u8, volume: i16) C.ra8_err_t;
        pub extern fn ra8_usb_haud_set_mute(channel: u8, mute: bool) C.ra8_err_t;
        pub extern fn ra8_usb_haud_send_samples(buf: [*c]const u8, len_bytes: u16) C.ra8_err_t;
        pub extern fn ra8_usb_haud_recv_samples(buf: [*c]u8, max_len_bytes: u16, got_len_bytes: [*c]u16) C.ra8_err_t;
        pub extern fn ra8_usb_haud_step() C.ra8_err_t;

        // HCDC ECM
        pub const ra8_usb_hcdc_ecm_pipe_t = u8;
        pub const k_ra8_hcdc_ecm_pipe_bulk_in: ra8_usb_hcdc_ecm_pipe_t = 1;
        pub const k_ra8_hcdc_ecm_pipe_bulk_out: ra8_usb_hcdc_ecm_pipe_t = 2;
        pub const k_ra8_hcdc_ecm_pipe_intr_in: ra8_usb_hcdc_ecm_pipe_t = 6;

        pub const ra8_usb_hcdc_ecm_packet_t = u16;
        pub const k_ra8_hcdc_ecm_bulk_max_packet_fs: ra8_usb_hcdc_ecm_packet_t = 64;
        pub const k_ra8_hcdc_ecm_bulk_max_packet_hs: ra8_usb_hcdc_ecm_packet_t = 512;
        pub const k_ra8_hcdc_ecm_intr_max_packet: ra8_usb_hcdc_ecm_packet_t = 16;
        pub const k_ra8_hcdc_ecm_max_ethernet_frame: ra8_usb_hcdc_ecm_packet_t = 1514;

        pub const ra8_usb_hcdc_ecm_class_t = u8;
        pub const k_ra8_hcdc_ecm_class_comms: ra8_usb_hcdc_ecm_class_t = 0x02;
        pub const k_ra8_hcdc_ecm_subclass_ecm: ra8_usb_hcdc_ecm_class_t = 0x06;
        pub const k_ra8_hcdc_ecm_protocol_none: ra8_usb_hcdc_ecm_class_t = 0x00;
        pub const k_ra8_hcdc_ecm_class_data: ra8_usb_hcdc_ecm_class_t = 0x0A;
        pub const k_ra8_hcdc_ecm_subclass_zero: ra8_usb_hcdc_ecm_class_t = 0x00;
        pub const k_ra8_hcdc_ecm_protocol_zero: ra8_usb_hcdc_ecm_class_t = 0x00;

        pub const ra8_usb_hcdc_ecm_request_t = u8;
        pub const k_ra8_hcdc_ecm_req_set_packet_filter: ra8_usb_hcdc_ecm_request_t = 0x43;
        pub const k_ra8_hcdc_ecm_req_get_statistic: ra8_usb_hcdc_ecm_request_t = 0x44;

        pub const ra8_usb_hcdc_ecm_filter_t = u16;
        pub const k_ra8_hcdc_ecm_filter_promiscuous: ra8_usb_hcdc_ecm_filter_t = 0x01;
        pub const k_ra8_hcdc_ecm_filter_all_multicast: ra8_usb_hcdc_ecm_filter_t = 0x02;
        pub const k_ra8_hcdc_ecm_filter_directed: ra8_usb_hcdc_ecm_filter_t = 0x04;
        pub const k_ra8_hcdc_ecm_filter_broadcast: ra8_usb_hcdc_ecm_filter_t = 0x08;
        pub const k_ra8_hcdc_ecm_filter_multicast: ra8_usb_hcdc_ecm_filter_t = 0x10;
        pub const k_ra8_hcdc_ecm_filter_all: ra8_usb_hcdc_ecm_filter_t = 0x1F;

        pub const ra8_usb_hcdc_ecm_link_t = u8;
        pub const k_ra8_hcdc_ecm_link_down: ra8_usb_hcdc_ecm_link_t = 0;
        pub const k_ra8_hcdc_ecm_link_up: ra8_usb_hcdc_ecm_link_t = 1;

        pub const ra8_usb_hcdc_ecm_mac_t = u8;
        pub const k_ra8_hcdc_ecm_mac_bytes: ra8_usb_hcdc_ecm_mac_t = 6;
        pub const k_ra8_hcdc_ecm_mac_hex_chars: ra8_usb_hcdc_ecm_mac_t = 12;

        pub const ra8_usb_hcdc_ecm_device_t = extern struct {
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

        pub const ra8_usb_hcdc_ecm_attach_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_hcdc_ecm_device_t) callconv(.c) void;

        pub extern fn ra8_usb_hcdc_ecm_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_close() C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_attach_callback(on_attach: ra8_usb_hcdc_ecm_attach_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_send_frame(buf: [*c]const u8, len: u16) C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_recv_frame(buf: [*c]u8, max_len: u16, got_len: [*c]u16) C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_set_packet_filter(filter_mask: u16) C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_get_link_status(out_link: [*c]ra8_usb_hcdc_ecm_link_t) C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_step() C.ra8_err_t;
        pub extern fn ra8_usb_hcdc_ecm_parse_mac(chars: [*c]const u8, out_mac: [*c]u8) C.ra8_err_t;

        // HHID
        pub const ra8_usb_hhid_pipe_t = u8;
        pub const k_ra8_hhid_pipe_intr_in: ra8_usb_hhid_pipe_t = 6;
        pub const k_ra8_hhid_pipe_intr_out: ra8_usb_hhid_pipe_t = 7;

        pub const ra8_usb_hhid_packet_t = u16;
        pub const k_ra8_hhid_intr_max_packet_default: ra8_usb_hhid_packet_t = 8;
        pub const k_ra8_hhid_intr_max_packet_fs: ra8_usb_hhid_packet_t = 64;
        pub const k_ra8_hhid_intr_max_packet_hs: ra8_usb_hhid_packet_t = 1024;

        pub const ra8_usb_hhid_class_t = u8;
        pub const k_ra8_hhid_class_hid: ra8_usb_hhid_class_t = 0x03;
        pub const k_ra8_hhid_subclass_none: ra8_usb_hhid_class_t = 0x00;
        pub const k_ra8_hhid_subclass_boot: ra8_usb_hhid_class_t = 0x01;
        pub const k_ra8_hhid_protocol_other: ra8_usb_hhid_class_t = 0x00;
        pub const k_ra8_hhid_protocol_keyboard: ra8_usb_hhid_class_t = 0x01;
        pub const k_ra8_hhid_protocol_mouse: ra8_usb_hhid_class_t = 0x02;

        pub const ra8_usb_hhid_request_t = u8;
        pub const k_ra8_hhid_req_get_report: ra8_usb_hhid_request_t = 0x01;
        pub const k_ra8_hhid_req_get_idle: ra8_usb_hhid_request_t = 0x02;
        pub const k_ra8_hhid_req_get_protocol: ra8_usb_hhid_request_t = 0x03;
        pub const k_ra8_hhid_req_set_report: ra8_usb_hhid_request_t = 0x09;
        pub const k_ra8_hhid_req_set_idle: ra8_usb_hhid_request_t = 0x0A;
        pub const k_ra8_hhid_req_set_protocol: ra8_usb_hhid_request_t = 0x0B;

        pub const ra8_usb_hhid_report_type_t = u8;
        pub const k_ra8_hhid_report_type_input: ra8_usb_hhid_report_type_t = 0x01;
        pub const k_ra8_hhid_report_type_output: ra8_usb_hhid_report_type_t = 0x02;
        pub const k_ra8_hhid_report_type_feature: ra8_usb_hhid_report_type_t = 0x03;

        pub const ra8_usb_hhid_protocol_select_t = u8;
        pub const k_ra8_hhid_proto_boot: ra8_usb_hhid_protocol_select_t = 0;
        pub const k_ra8_hhid_proto_report: ra8_usb_hhid_protocol_select_t = 1;

        pub const ra8_usb_hhid_desc_t = u8;
        pub const k_ra8_hhid_desc_hid: ra8_usb_hhid_desc_t = 0x21;
        pub const k_ra8_hhid_desc_report: ra8_usb_hhid_desc_t = 0x22;
        pub const k_ra8_hhid_desc_physical: ra8_usb_hhid_desc_t = 0x23;

        pub const ra8_usb_hhid_report_buf_t = u16;
        pub const k_ra8_hhid_report_desc_max: ra8_usb_hhid_report_buf_t = 256;

        pub const ra8_usb_hhid_device_t = extern struct {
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
            hid_descriptor: [*c]const u8 = null,
            report_descriptor: [*c]const u8 = null,
        };

        pub const ra8_usb_hhid_attach_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_hhid_device_t) callconv(.c) void;

        pub extern fn ra8_usb_hhid_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_hhid_close() C.ra8_err_t;
        pub extern fn ra8_usb_hhid_attach_callback(on_attach: ra8_usb_hhid_attach_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_usb_hhid_get_report(
            target_report_type: ra8_usb_hhid_report_type_t,
            target_report_id: u8,
            out_buf: [*c]u8,
            max_len: u16,
            got_len: [*c]u16,
        ) C.ra8_err_t;
        pub extern fn ra8_usb_hhid_set_report(
            target_report_type: ra8_usb_hhid_report_type_t,
            target_report_id: u8,
            in_buf: [*c]const u8,
            len: u16,
        ) C.ra8_err_t;
        pub extern fn ra8_usb_hhid_set_idle(duration: u8, report_id: u8) C.ra8_err_t;
        pub extern fn ra8_usb_hhid_set_protocol(boot_or_report: ra8_usb_hhid_protocol_select_t) C.ra8_err_t;
        pub extern fn ra8_usb_hhid_get_input_report(out_buf: [*c]u8, max_len: u16, got_len: [*c]u16) C.ra8_err_t;
        pub extern fn ra8_usb_hhid_step() C.ra8_err_t;

        // HHUB
        pub const ra8_usb_hhub_class_t = u8;
        pub const k_ra8_hhub_class_hub: ra8_usb_hhub_class_t = 0x09;

        pub const ra8_usb_hhub_desc_t = u8;
        pub const k_ra8_hhub_desc_hub: ra8_usb_hhub_desc_t = 0x29;

        pub const ra8_usb_hhub_request_t = u8;
        pub const k_ra8_hhub_req_get_status: ra8_usb_hhub_request_t = 0x00;
        pub const k_ra8_hhub_req_clear_feature: ra8_usb_hhub_request_t = 0x01;
        pub const k_ra8_hhub_req_set_feature: ra8_usb_hhub_request_t = 0x03;
        pub const k_ra8_hhub_req_get_descriptor: ra8_usb_hhub_request_t = 0x06;
        pub const k_ra8_hhub_req_set_descriptor: ra8_usb_hhub_request_t = 0x07;
        pub const k_ra8_hhub_req_clear_tt_buffer: ra8_usb_hhub_request_t = 0x08;
        pub const k_ra8_hhub_req_reset_tt: ra8_usb_hhub_request_t = 0x09;

        pub const ra8_usb_hhub_feature_t = u16;
        pub const k_ra8_hhub_feature_port_connection: ra8_usb_hhub_feature_t = 0;
        pub const k_ra8_hhub_feature_port_enable: ra8_usb_hhub_feature_t = 1;
        pub const k_ra8_hhub_feature_port_suspend: ra8_usb_hhub_feature_t = 2;
        pub const k_ra8_hhub_feature_port_overcurrent: ra8_usb_hhub_feature_t = 3;
        pub const k_ra8_hhub_feature_port_reset: ra8_usb_hhub_feature_t = 4;
        pub const k_ra8_hhub_feature_port_power: ra8_usb_hhub_feature_t = 8;
        pub const k_ra8_hhub_feature_port_low_speed: ra8_usb_hhub_feature_t = 9;
        pub const k_ra8_hhub_feature_c_port_connection: ra8_usb_hhub_feature_t = 16;
        pub const k_ra8_hhub_feature_c_port_enable: ra8_usb_hhub_feature_t = 17;
        pub const k_ra8_hhub_feature_c_port_suspend: ra8_usb_hhub_feature_t = 18;
        pub const k_ra8_hhub_feature_c_port_overcurr: ra8_usb_hhub_feature_t = 19;
        pub const k_ra8_hhub_feature_c_port_reset: ra8_usb_hhub_feature_t = 20;

        pub const ra8_usb_hhub_port_status_bits_t = u8;
        pub const k_ra8_hhub_status_bit_connection: ra8_usb_hhub_port_status_bits_t = 0;
        pub const k_ra8_hhub_status_bit_enable: ra8_usb_hhub_port_status_bits_t = 1;
        pub const k_ra8_hhub_status_bit_suspend: ra8_usb_hhub_port_status_bits_t = 2;
        pub const k_ra8_hhub_status_bit_overcurrent: ra8_usb_hhub_port_status_bits_t = 3;
        pub const k_ra8_hhub_status_bit_reset: ra8_usb_hhub_port_status_bits_t = 4;
        pub const k_ra8_hhub_status_bit_power: ra8_usb_hhub_port_status_bits_t = 8;
        pub const k_ra8_hhub_status_bit_low_speed: ra8_usb_hhub_port_status_bits_t = 9;
        pub const k_ra8_hhub_status_bit_high_speed: ra8_usb_hhub_port_status_bits_t = 10;

        pub const ra8_usb_hhub_limits_t = u8;
        pub const k_ra8_hhub_max_ports: ra8_usb_hhub_limits_t = 16;
        pub const k_ra8_hhub_first_port: ra8_usb_hhub_limits_t = 1;

        pub const ra8_usb_hhub_device_t = extern struct {
            device_address: u8 = 0,
            port_count: u8 = 0,
            vendor_id: u16 = 0,
            product_id: u16 = 0,
        };

        pub const ra8_usb_hhub_attach_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_hhub_device_t) callconv(.c) void;

        pub extern fn ra8_usb_hhub_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_hhub_close() C.ra8_err_t;
        pub extern fn ra8_usb_hhub_attach_callback(on_attach: ra8_usb_hhub_attach_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_usb_hhub_get_port_count(count: [*c]u8) C.ra8_err_t;
        pub extern fn ra8_usb_hhub_get_port_status(port: u8, status: [*c]u32) C.ra8_err_t;
        pub extern fn ra8_usb_hhub_set_port_feature(port: u8, feature: ra8_usb_hhub_feature_t) C.ra8_err_t;
        pub extern fn ra8_usb_hhub_clear_port_feature(port: u8, feature: ra8_usb_hhub_feature_t) C.ra8_err_t;
        pub extern fn ra8_usb_hhub_step() C.ra8_err_t;

        // PHID
        pub const ra8_usb_phid_pipe_t = u8;
        pub const k_ra8_phid_pipe_intr_in: ra8_usb_phid_pipe_t = 6;
        pub const k_ra8_phid_pipe_intr_out: ra8_usb_phid_pipe_t = 7;

        pub const ra8_usb_phid_ep_t = u8;
        pub const k_ra8_phid_ep_intr_in_addr: ra8_usb_phid_ep_t = 1;
        pub const k_ra8_phid_ep_intr_out_addr: ra8_usb_phid_ep_t = 2;

        pub const ra8_usb_phid_packet_t = u16;
        pub const k_ra8_phid_intr_max_packet_default: ra8_usb_phid_packet_t = 8;
        pub const k_ra8_phid_intr_max_packet_fs: ra8_usb_phid_packet_t = 64;
        pub const k_ra8_phid_intr_max_packet_hs: ra8_usb_phid_packet_t = 1024;

        pub const ra8_usb_phid_class_t = u8;
        pub const k_ra8_phid_class_hid: ra8_usb_phid_class_t = 0x03;
        pub const k_ra8_phid_subclass_none: ra8_usb_phid_class_t = 0x00;
        pub const k_ra8_phid_subclass_boot: ra8_usb_phid_class_t = 0x01;
        pub const k_ra8_phid_protocol_other: ra8_usb_phid_class_t = 0x00;
        pub const k_ra8_phid_protocol_keyboard: ra8_usb_phid_class_t = 0x01;
        pub const k_ra8_phid_protocol_mouse: ra8_usb_phid_class_t = 0x02;

        pub const ra8_usb_phid_request_t = u8;
        pub const k_ra8_phid_req_get_report: ra8_usb_phid_request_t = 0x01;
        pub const k_ra8_phid_req_get_idle: ra8_usb_phid_request_t = 0x02;
        pub const k_ra8_phid_req_get_protocol: ra8_usb_phid_request_t = 0x03;
        pub const k_ra8_phid_req_set_report: ra8_usb_phid_request_t = 0x09;
        pub const k_ra8_phid_req_set_idle: ra8_usb_phid_request_t = 0x0A;
        pub const k_ra8_phid_req_set_protocol: ra8_usb_phid_request_t = 0x0B;

        pub const ra8_usb_phid_report_type_t = u8;
        pub const k_ra8_phid_report_type_input: ra8_usb_phid_report_type_t = 0x01;
        pub const k_ra8_phid_report_type_output: ra8_usb_phid_report_type_t = 0x02;
        pub const k_ra8_phid_report_type_feature: ra8_usb_phid_report_type_t = 0x03;

        pub const ra8_usb_phid_protocol_select_t = u8;
        pub const k_ra8_phid_proto_boot: ra8_usb_phid_protocol_select_t = 0;
        pub const k_ra8_phid_proto_report: ra8_usb_phid_protocol_select_t = 1;

        pub const ra8_usb_phid_desc_t = u8;
        pub const k_ra8_phid_desc_hid: ra8_usb_phid_desc_t = 0x21;
        pub const k_ra8_phid_desc_report: ra8_usb_phid_desc_t = 0x22;
        pub const k_ra8_phid_desc_physical: ra8_usb_phid_desc_t = 0x23;

        pub const ra8_usb_phid_setup_fn_t = ?*const fn (?*anyopaque, [*c]const C.ra8_usb_setup_t) callconv(.c) C.ra8_err_t;

        pub extern fn ra8_usb_phid_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_phid_close() C.ra8_err_t;
        pub extern fn ra8_usb_phid_set_descriptors(
            report_desc: [*c]const u8,
            report_desc_len: u16,
            hid_desc: [*c]const u8,
            hid_desc_len: u16,
        ) C.ra8_err_t;
        pub extern fn ra8_usb_phid_send_report(report_id: u8, payload: [*c]const u8, len: u16) C.ra8_err_t;
        pub extern fn ra8_usb_phid_recv_report(report_id: u8, buf: [*c]u8, max_len: u16, got_len: [*c]u16) C.ra8_err_t;
        pub extern fn ra8_usb_phid_attach_setup_handler(setup_fn: ra8_usb_phid_setup_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_usb_phid_handle_setup(setup: [*c]const C.ra8_usb_setup_t) C.ra8_err_t;
        pub extern fn ra8_usb_phid_get_idle(out_idle_rate: [*c]u8) C.ra8_err_t;
        pub extern fn ra8_usb_phid_get_protocol(out_protocol: [*c]ra8_usb_phid_protocol_select_t) C.ra8_err_t;

        // PPRN
        pub const ra8_usb_pprn_pipe_t = u8;
        pub const k_ra8_pprn_pipe_bulk_out: ra8_usb_pprn_pipe_t = 3;
        pub const k_ra8_pprn_pipe_bulk_in: ra8_usb_pprn_pipe_t = 4;

        pub const ra8_usb_pprn_ep_t = u8;
        pub const k_ra8_pprn_ep_bulk_out_addr: ra8_usb_pprn_ep_t = 1;
        pub const k_ra8_pprn_ep_bulk_in_addr: ra8_usb_pprn_ep_t = 2;

        pub const ra8_usb_pprn_packet_t = u16;
        pub const k_ra8_pprn_bulk_max_packet_fs: ra8_usb_pprn_packet_t = 64;
        pub const k_ra8_pprn_bulk_max_packet_hs: ra8_usb_pprn_packet_t = 512;

        pub const ra8_usb_pprn_class_t = u8;
        pub const k_ra8_pprn_class_printer: ra8_usb_pprn_class_t = 0x07;
        pub const k_ra8_pprn_subclass_default: ra8_usb_pprn_class_t = 0x01;
        pub const k_ra8_pprn_protocol_unidir: ra8_usb_pprn_class_t = 0x01;
        pub const k_ra8_pprn_protocol_bidir: ra8_usb_pprn_class_t = 0x02;
        pub const k_ra8_pprn_protocol_1284_4: ra8_usb_pprn_class_t = 0x03;

        pub const ra8_usb_pprn_request_t = u8;
        pub const k_ra8_pprn_req_get_device_id: ra8_usb_pprn_request_t = 0x00;
        pub const k_ra8_pprn_req_get_port_status: ra8_usb_pprn_request_t = 0x01;
        pub const k_ra8_pprn_req_soft_reset: ra8_usb_pprn_request_t = 0x02;

        pub const ra8_usb_pprn_port_status_bit_t = u8;
        pub const k_ra8_pprn_status_bit_paper_empty: ra8_usb_pprn_port_status_bit_t = 5;
        pub const k_ra8_pprn_status_bit_select: ra8_usb_pprn_port_status_bit_t = 4;
        pub const k_ra8_pprn_status_bit_not_error: ra8_usb_pprn_port_status_bit_t = 3;

        pub const ra8_usb_pprn_setup_fn_t = ?*const fn (?*anyopaque, [*c]const C.ra8_usb_setup_t) callconv(.c) C.ra8_err_t;

        pub extern fn ra8_usb_pprn_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_pprn_close() C.ra8_err_t;
        pub extern fn ra8_usb_pprn_set_descriptors(
            desc: [*c]const u8,
            desc_len: u16,
            device_id: [*c]const u8,
            device_id_len: u16,
        ) C.ra8_err_t;
        pub extern fn ra8_usb_pprn_recv(buf: [*c]u8, max_len: u16, got_len: [*c]u16) C.ra8_err_t;
        pub extern fn ra8_usb_pprn_send(data: [*c]const u8, len: u16) C.ra8_err_t;
        pub extern fn ra8_usb_pprn_set_port_status(status_byte: u8) C.ra8_err_t;
        pub extern fn ra8_usb_pprn_get_port_status(out_status: [*c]u8) C.ra8_err_t;
        pub extern fn ra8_usb_pprn_attach_setup_handler(setup_fn: ra8_usb_pprn_setup_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_usb_pprn_handle_setup(setup: [*c]const C.ra8_usb_setup_t) C.ra8_err_t;

        // PVND
        pub const ra8_usb_pvnd_pipe_t = u8;
        pub const k_ra8_pvnd_pipe_bulk_in: ra8_usb_pvnd_pipe_t = 5;
        pub const k_ra8_pvnd_pipe_bulk_out: ra8_usb_pvnd_pipe_t = 1;

        pub const ra8_usb_pvnd_ep_t = u8;
        pub const k_ra8_pvnd_ep_bulk_in_addr: ra8_usb_pvnd_ep_t = 1;
        pub const k_ra8_pvnd_ep_bulk_out_addr: ra8_usb_pvnd_ep_t = 2;

        pub const ra8_usb_pvnd_packet_t = u16;
        pub const k_ra8_pvnd_bulk_max_packet_fs: ra8_usb_pvnd_packet_t = 64;
        pub const k_ra8_pvnd_bulk_max_packet_hs: ra8_usb_pvnd_packet_t = 512;

        pub const ra8_usb_pvnd_class_t = u8;
        pub const k_ra8_pvnd_class_vendor: ra8_usb_pvnd_class_t = 0xFF;

        pub const ra8_usb_pvnd_envelope_t = u8;
        pub const k_ra8_pvnd_bm_vendor_dev_in: ra8_usb_pvnd_envelope_t = 0xC0;
        pub const k_ra8_pvnd_bm_vendor_dev_out: ra8_usb_pvnd_envelope_t = 0x40;
        pub const k_ra8_pvnd_bm_vendor_iface_in: ra8_usb_pvnd_envelope_t = 0xC1;
        pub const k_ra8_pvnd_bm_vendor_iface_out: ra8_usb_pvnd_envelope_t = 0x41;
        pub const k_ra8_pvnd_bm_vendor_ep_in: ra8_usb_pvnd_envelope_t = 0xC2;
        pub const k_ra8_pvnd_bm_vendor_ep_out: ra8_usb_pvnd_envelope_t = 0x42;

        pub const ra8_usb_pvnd_setup_fn_t = ?*const fn (?*anyopaque, [*c]const C.ra8_usb_setup_t) callconv(.c) C.ra8_err_t;

        pub extern fn ra8_usb_pvnd_init(speed: C.ra8_usb_speed_t) C.ra8_err_t;
        pub extern fn ra8_usb_pvnd_close() C.ra8_err_t;
        pub extern fn ra8_usb_pvnd_set_descriptors(desc: [*c]const u8, desc_len: u16) C.ra8_err_t;
        pub extern fn ra8_usb_pvnd_send(data: [*c]const u8, len: u16) C.ra8_err_t;
        pub extern fn ra8_usb_pvnd_recv(buf: [*c]u8, max_len: u16, got_len: [*c]u16) C.ra8_err_t;
        pub extern fn ra8_usb_pvnd_attach_setup_handler(setup_fn: ra8_usb_pvnd_setup_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_usb_pvnd_handle_setup(setup: [*c]const C.ra8_usb_setup_t) C.ra8_err_t;
    };
}
