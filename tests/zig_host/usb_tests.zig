// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `usb` test suites ported from C (`RA8FW-1570`).

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
};

const pipe_cov_decl =
    "\n" ++
    \\ra8_err_t internal_mock_configure_endpoint(ra8_usb_speed_t speed, uint8_t pipe_num, uint8_t ep_addr, ra8_usb_ep_dir_t dir, ra8_usb_ep_type_t type, uint16_t max_packet);
    \\#define ra8_usb_configure_endpoint internal_mock_configure_endpoint
    \\
    ;

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_dfu_signed",
        .root_source = "usb/tests/ra8_dfu_signed_test.zig",
        .headers =
        \\#define RA8_ENABLE_ROOT_OF_TRUST 1
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_dfu.h"
        \\#include "ra8_dfu_internal.h"
        \\#include "ra8_err.h"
        \\#include "ra8_flash_regs.h"
        \\#include "ra8_psa_crypto.h"
        \\#include "ra8_rot.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb",
        .root_source = "usb/tests/ra8_usb_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_cdc",
        .root_source = "usb/tests/ra8_usb_cdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_cdc.h"
        \\#include "ra8_usb_cdc_internal.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_cdc_cov",
        .root_source = "usb/tests/ra8_usb_cdc_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_cdc.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_composite",
        .root_source = "usb/tests/ra8_usb_composite_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_composite.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_device_cov",
        .root_source = "usb/tests/ra8_usb_device_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_device.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_haud",
        .root_source = "usb/tests/ra8_usb_haud_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_haud.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_haud_pipe_cov",
        .root_source = "usb/tests/ra8_usb_haud_pipe_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_usb.h"
        ++ pipe_cov_decl ++
            \\#define ra8_usb_haud_init ra8_usb_haud_init_pipe_cov
            \\#define ra8_usb_haud_close ra8_usb_haud_close_pipe_cov
            \\#define ra8_usb_haud_attach_callback ra8_usb_haud_attach_callback_pipe_cov
            \\#define ra8_usb_haud_step ra8_usb_haud_step_pipe_cov
            \\#define ra8_usb_haud_set_format ra8_usb_haud_set_format_pipe_cov
            \\#define ra8_usb_haud_set_volume ra8_usb_haud_set_volume_pipe_cov
            \\#define ra8_usb_haud_set_mute ra8_usb_haud_set_mute_pipe_cov
            \\#define ra8_usb_haud_send_samples ra8_usb_haud_send_samples_pipe_cov
            \\#define ra8_usb_haud_recv_samples ra8_usb_haud_recv_samples_pipe_cov
            \\#include "ra8_usb_haud.c"
            \\
        ,
    },
    .{
        .name = "test_ra8_usb_hcdc_ecm_pipe_cov",
        .root_source = "usb/tests/ra8_usb_hcdc_ecm_pipe_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_usb.h"
        ++ pipe_cov_decl ++
            \\#define ra8_usb_hcdc_ecm_init ra8_usb_hcdc_ecm_init_pipe_cov
            \\#define ra8_usb_hcdc_ecm_close ra8_usb_hcdc_ecm_close_pipe_cov
            \\#define ra8_usb_hcdc_ecm_attach_callback ra8_usb_hcdc_ecm_attach_callback_pipe_cov
            \\#define ra8_usb_hcdc_ecm_step ra8_usb_hcdc_ecm_step_pipe_cov
            \\#define ra8_usb_hcdc_ecm_set_packet_filter ra8_usb_hcdc_ecm_set_packet_filter_pipe_cov
            \\#define ra8_usb_hcdc_ecm_send_frame ra8_usb_hcdc_ecm_send_frame_pipe_cov
            \\#define ra8_usb_hcdc_ecm_recv_frame ra8_usb_hcdc_ecm_recv_frame_pipe_cov
            \\#define ra8_usb_hcdc_ecm_get_link_status ra8_usb_hcdc_ecm_get_link_status_pipe_cov
            \\#define ra8_usb_hcdc_ecm_parse_mac ra8_usb_hcdc_ecm_parse_mac_pipe_cov
            \\#include "ra8_usb_hcdc_ecm.c"
            \\
        ,
    },
    .{
        .name = "test_ra8_usb_hcdc_pipe_cov",
        .root_source = "usb/tests/ra8_usb_hcdc_pipe_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_usb.h"
        ++ pipe_cov_decl ++
            \\#define ra8_usb_hcdc_init ra8_usb_hcdc_init_pipe_cov
            \\#define ra8_usb_hcdc_close ra8_usb_hcdc_close_pipe_cov
            \\#define ra8_usb_hcdc_attach_callback ra8_usb_hcdc_attach_callback_pipe_cov
            \\#define ra8_usb_hcdc_step ra8_usb_hcdc_step_pipe_cov
            \\#define ra8_usb_hcdc_set_line_coding ra8_usb_hcdc_set_line_coding_pipe_cov
            \\#define ra8_usb_hcdc_send ra8_usb_hcdc_send_pipe_cov
            \\#define ra8_usb_hcdc_recv ra8_usb_hcdc_recv_pipe_cov
            \\#include "ra8_usb_hcdc.c"
            \\
        ,
    },
    .{
        .name = "test_ra8_usb_hhid",
        .root_source = "usb/tests/ra8_usb_hhid_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_hhid.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_hhid_pipe_cov",
        .root_source = "usb/tests/ra8_usb_hhid_pipe_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_usb.h"
        ++ pipe_cov_decl ++
            \\#define ra8_usb_hhid_init ra8_usb_hhid_init_pipe_cov
            \\#define ra8_usb_hhid_close ra8_usb_hhid_close_pipe_cov
            \\#define ra8_usb_hhid_attach_callback ra8_usb_hhid_attach_callback_pipe_cov
            \\#define ra8_usb_hhid_step ra8_usb_hhid_step_pipe_cov
            \\#define ra8_usb_hhid_get_report ra8_usb_hhid_get_report_pipe_cov
            \\#define ra8_usb_hhid_set_report ra8_usb_hhid_set_report_pipe_cov
            \\#define ra8_usb_hhid_set_idle ra8_usb_hhid_set_idle_pipe_cov
            \\#define ra8_usb_hhid_set_protocol ra8_usb_hhid_set_protocol_pipe_cov
            \\#define ra8_usb_hhid_get_input_report ra8_usb_hhid_get_input_report_pipe_cov
            \\#include "ra8_usb_hhid.c"
            \\
        ,
    },
    .{
        .name = "test_ra8_usb_hhub",
        .root_source = "usb/tests/ra8_usb_hhub_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_hhub.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_hmsc",
        .root_source = "usb/tests/ra8_usb_hmsc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_hmsc.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_hmsc_bot_cov",
        .root_source = "usb/tests/ra8_usb_hmsc_bot_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_usb.h"
        \\ra8_err_t internal_mock_bulk_out(ra8_usb_speed_t speed, uint8_t pipe_num, const uint8_t* data, uint16_t len);
        \\ra8_err_t internal_mock_bulk_in(ra8_usb_speed_t speed, uint8_t pipe_num, uint8_t* buf, uint16_t max_len, uint16_t* out_received);
        \\#define ra8_usb_host_bulk_out internal_mock_bulk_out
        \\#define ra8_usb_host_bulk_in internal_mock_bulk_in
        \\#define g_usb_hmsc_state g_usb_hmsc_state_bot_cov
        \\#define ra8_usb_hmsc_build_cbw ra8_usb_hmsc_build_cbw_bot_cov
        \\#define ra8_usb_hmsc_decode_csw ra8_usb_hmsc_decode_csw_bot_cov
        \\#define ra8_usb_hmsc_init ra8_usb_hmsc_init_bot_cov
        \\#define ra8_usb_hmsc_close ra8_usb_hmsc_close_bot_cov
        \\#define ra8_usb_hmsc_attach_callback ra8_usb_hmsc_attach_callback_bot_cov
        \\#define ra8_usb_hmsc_inquiry ra8_usb_hmsc_inquiry_bot_cov
        \\#define ra8_usb_hmsc_read_capacity ra8_usb_hmsc_read_capacity_bot_cov
        \\#define ra8_usb_hmsc_read10 ra8_usb_hmsc_read10_bot_cov
        \\#define ra8_usb_hmsc_write10 ra8_usb_hmsc_write10_bot_cov
        \\#include "ra8_usb_hmsc.c"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_hmsc_cov",
        .root_source = "usb/tests/ra8_usb_hmsc_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_hal_internal.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_hmsc.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_hmsc_enum_cov",
        .root_source = "usb/tests/ra8_usb_hmsc_enum_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_check.h"
        \\#include "ra8_err.h"
        \\#include "ra8_hal_internal.h"
        \\#include "ra8_time.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_hmsc.h"
        \\#include "test_ra8_usb_hmsc_enum_fixture.h"
        \\ra8_err_t internal_mock_ctrl_xfer(ra8_usb_speed_t speed, const ra8_usb_setup_t* setup, uint8_t* data, uint16_t data_len, uint16_t* out_received);
        \\uint16_t internal_mock_line_state(ra8_usb_speed_t speed);
        \\ra8_err_t internal_mock_bus_reset(ra8_usb_speed_t speed, bool assert_reset);
        \\ra8_err_t internal_mock_set_uact(ra8_usb_speed_t speed, bool enable);
        \\ra8_err_t internal_mock_set_target(ra8_usb_speed_t speed, uint8_t dev_addr);
        \\ra8_err_t internal_mock_pipe_setup(ra8_usb_speed_t speed, uint8_t pipe_num, uint8_t dev_addr, uint8_t ep_num, bool device_to_host, uint16_t max_packet);
        \\void internal_mock_delay_ms(uint32_t ms);
        \\uint32_t internal_mock_time_ms(void);
        \\#define ra8_usb_hmsc_enumerate ra8_usb_hmsc_enumerate_cov
        \\#define ra8_usb_host_control_xfer internal_mock_ctrl_xfer
        \\#define ra8_usb_host_line_state internal_mock_line_state
        \\#define ra8_usb_host_bus_reset internal_mock_bus_reset
        \\#define ra8_usb_host_set_uact internal_mock_set_uact
        \\#define ra8_usb_host_set_target internal_mock_set_target
        \\#define ra8_usb_host_pipe_setup internal_mock_pipe_setup
        \\#define ra8_delay_ms internal_mock_delay_ms
        \\#define ra8_time_ms internal_mock_time_ms
        \\#include "ra8_usb_hmsc_enum.c"
        \\
        ,
        .extra_include_dirs = &.{"usb/inc"},
    },
    .{
        .name = "test_ra8_usb_host_bulk_cov",
        .root_source = "usb/tests/ra8_usb_host_bulk_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_internal.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_host_ctrl_cov",
        .root_source = "usb/tests/ra8_usb_host_ctrl_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_internal.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_mcdc",
        .root_source = "usb/tests/ra8_usb_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_paud",
        .root_source = "usb/tests/ra8_usb_paud_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_paud.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_paud_cov",
        .root_source = "usb/tests/ra8_usb_paud_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_paud.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_phid",
        .root_source = "usb/tests/ra8_usb_phid_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_phid.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_pmsc",
        .root_source = "usb/tests/ra8_usb_pmsc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pmsc.h"
        \\#include "ra8_usb_pmsc_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_pmsc_guards",
        .root_source = "usb/tests/ra8_usb_pmsc_guards_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pmsc.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_pmsc_scsi_cov",
        .root_source = "usb/tests/ra8_usb_pmsc_scsi_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pmsc.h"
        \\#include "ra8_usb_pmsc_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_pprn",
        .root_source = "usb/tests/ra8_usb_pprn_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pprn.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_pprn_cov",
        .root_source = "usb/tests/ra8_usb_pprn_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pprn.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_pvnd",
        .root_source = "usb/tests/ra8_usb_pvnd_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pvnd.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_pvnd_cov",
        .root_source = "usb/tests/ra8_usb_pvnd_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pvnd.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_usb_role_flip",
        .root_source = "usb/tests/ra8_usb_role_flip_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_host.h"
        \\#include "ra8_usb_pal.h"
        \\#include "usb_role_flip.h"
        \\
        ,
        .extra_include_dirs = &.{
            "../examples/ek_ra8d2/hw_pending/usb_role_flip/inc",
            "../examples/ek_ra8d2/hw_pending/usb_role_flip/src",
        },
        .extra_c_sources = &.{"../examples/ek_ra8d2/hw_pending/usb_role_flip/src/usb_role_flip_steps.zig"},
    },
    .{
        .name = "test_ra8_usb_xfer_cov",
        .root_source = "usb/tests/ra8_usb_xfer_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ux_dcd_ra8_usb",
        .root_source = "usb/tests/ux_dcd_ra8_usb_test.zig",
        .headers = "",
    },
    .{
        .name = "test_ux_hcd_ra8_usb",
        .root_source = "usb/tests/ux_hcd_ra8_usb_test.zig",
        .headers = "",
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    spec: SuiteSpec,
    idx: usize,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("usb_{d}_c_api.h", .{idx}), spec.headers);
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (spec.extra_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    return translator.mod;
}

pub fn wireUsbSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"usb"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    var count: usize = 0;

    for (specs, 0..) |spec, idx| {
        if (!special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"usb"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        if (spec.headers.len > 0) {
            test_mod.addImport("c", translateHeaders(b, ctx, translate_c_dep, spec, idx));
        }
        if (spec.extra_c_sources.len > 0) {
            for (spec.extra_include_dirs) |dir| test_mod.addIncludePath(b.path(dir));
            paths.addCommonIncludes(b, test_mod, ctx.bundle.esp_hosted);
            for (spec.extra_c_sources) |src| {
                if (std.mem.endsWith(u8, src, ".zig")) {
                    const zmod = b.createModule(.{
                        .root_source_file = b.path(src),
                        .target = ctx.target,
                        .optimize = ctx.c_optimize,
                        .link_libc = true,
                    });
                    const zobj = b.addObject(.{
                        .name = b.fmt("usb_zig_{s}_{d}", .{ std.fs.path.stem(src), idx }),
                        .root_module = zmod,
                        .use_llvm = true,
                    });
                    test_mod.addObject(zobj);
                } else {
                    test_mod.addCSourceFile(.{
                        .file = b.path(src),
                        .flags = &paths.special_test_c_flags,
                    });
                }
            }
        }

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "usb", spec.name);
        count += 1;
    }
    return count;
}
