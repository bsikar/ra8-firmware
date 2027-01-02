//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` MIPI DSI Host Controller.

const cmd_d = @import("../direct/mipi_dsi_cmd.zig");
const command_d = @import("../direct/mipi_dsi_command.zig");
const disp_d = @import("../direct/mipi_dsi_dispatch.zig");
const lanes_d = @import("../direct/mipi_dsi_lanes.zig");
const lc_d = @import("../direct/mipi_dsi_lifecycle.zig");
const st_d = @import("../direct/mipi_dsi_status.zig");
const vid_d = @import("../direct/mipi_dsi_video.zig");

const cmd_impl = @import("../internal/mipi_dsi_cmd.zig");
const lc_impl = @import("../internal/mipi_dsi_lifecycle.zig");
const st_impl = @import("../internal/mipi_dsi_status.zig");
const vid_impl = @import("../internal/mipi_dsi_video.zig");

pub const Config = lc_impl.Config;
pub const Timing = lc_impl.Timing;
pub const Command = cmd_impl.Command;
pub const LinkStatus = st_impl.LinkStatus;
pub const AckError = st_impl.AckError;
pub const RxResult = st_impl.RxResult;
pub const VideoCfg = vid_impl.VideoCfg;
pub const VideoTiming = vid_impl.VideoTiming;

pub const init = lc_d.ra8_mipi_dsi_init;
pub const deinit = lc_d.ra8_mipi_dsi_deinit;
pub const enterStop = lc_d.ra8_mipi_dsi_enter_stop;
pub const exitStop = lc_d.ra8_mipi_dsi_exit_stop;

pub const softReset = lanes_d.ra8_mipi_dsi_soft_reset;
pub const hsClockStart = lanes_d.ra8_mipi_dsi_hs_clock_start;
pub const hsClockStop = lanes_d.ra8_mipi_dsi_hs_clock_stop;
pub const ulpsEnter = lanes_d.ra8_mipi_dsi_ulps_enter;
pub const ulpsExit = lanes_d.ra8_mipi_dsi_ulps_exit;

pub const sendCommand = cmd_d.ra8_mipi_dsi_send_command;
pub const sendShortPacket = cmd_d.ra8_mipi_dsi_send_short_packet;
pub const sendLongPacket = cmd_d.ra8_mipi_dsi_send_long_packet;
pub const readPacket = cmd_d.ra8_mipi_dsi_read_packet;

pub const sendCommandShort = command_d.ra8_mipi_dsi_send_command_short;
pub const sendCommandLong = command_d.ra8_mipi_dsi_send_command_long;
pub const sendCommandPayload = command_d.ra8_mipi_dsi_send_command_payload;
pub const enterUlps = command_d.ra8_mipi_dsi_enter_ulps;
pub const exitUlps = command_d.ra8_mipi_dsi_exit_ulps;
pub const getLinkStatus = command_d.ra8_mipi_dsi_get_link_status;

pub const getStatus = st_d.ra8_mipi_dsi_get_status;
pub const linkStatusGet = st_d.ra8_mipi_dsi_link_status_get;
pub const clearStatus = st_d.ra8_mipi_dsi_clear_status;
pub const ackErrorGet = st_d.ra8_mipi_dsi_ack_error_get;
pub const rxResultGet = st_d.ra8_mipi_dsi_rx_result_get;
pub const rxPayloadRead = st_d.ra8_mipi_dsi_rx_payload_read;
pub const teEventPending = st_d.ra8_mipi_dsi_te_event_pending;
pub const teEventClear = st_d.ra8_mipi_dsi_te_event_clear;
pub const irqEnable = st_d.ra8_mipi_dsi_irq_enable;

pub const videoConfigure = vid_d.ra8_mipi_dsi_video_configure;
pub const videoStart = vid_d.ra8_mipi_dsi_video_start;
pub const videoStop = vid_d.ra8_mipi_dsi_video_stop;
pub const setVideoTiming = vid_d.ra8_mipi_dsi_set_video_timing;

pub const attachHandler = disp_d.ra8_mipi_dsi_attach_handler;
pub const dispatchSeq0 = disp_d.ra8_mipi_dsi_dispatch_seq0;
pub const dispatchSeq1 = disp_d.ra8_mipi_dsi_dispatch_seq1;
pub const dispatchVideo = disp_d.ra8_mipi_dsi_dispatch_video;
pub const dispatchReceive = disp_d.ra8_mipi_dsi_dispatch_receive;
pub const dispatchFatal = disp_d.ra8_mipi_dsi_dispatch_fatal;
pub const dispatchPhy = disp_d.ra8_mipi_dsi_dispatch_phy;
pub const dispatch = disp_d.ra8_mipi_dsi_dispatch;

pub const Timeouts = @import("../internal/mipi_dsi_lifecycle.zig").Timeouts;
