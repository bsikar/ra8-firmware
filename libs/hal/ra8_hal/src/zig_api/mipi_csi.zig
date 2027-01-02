//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` MIPI CSI-2 Receiver.

const cfg_d = @import("../direct/mipi_csi_config.zig");
const info_d = @import("../direct/mipi_csi_info.zig");
const irq_d = @import("../direct/mipi_csi_irq.zig");
const lc_d = @import("../direct/mipi_csi_lifecycle.zig");
const st_d = @import("../direct/mipi_csi_status.zig");

const info_impl = @import("../internal/mipi_csi_info.zig");
const irq_impl = @import("../internal/mipi_csi_irq.zig");
const lc_impl = @import("../internal/mipi_csi_lifecycle.zig");
const st_impl = @import("../internal/mipi_csi_status.zig");

pub const Config = lc_impl.Config;
pub const ModuleInfo = info_impl.ModuleInfo;
pub const ShortPacket = st_impl.ShortPacket;
pub const EventFn = irq_impl.EventFn;
pub const LaneFn = irq_impl.LaneFn;
pub const VcFn = irq_impl.VcFn;
pub const ErrorFn = irq_impl.ErrorFn;

pub const init = lc_d.ra8_mipi_csi_init;
pub const deinit = lc_d.ra8_mipi_csi_deinit;
pub const reset = lc_d.ra8_mipi_csi_reset;
pub const startReceive = lc_d.ra8_mipi_csi_start_receive;
pub const stopReceive = lc_d.ra8_mipi_csi_stop_receive;

pub const setDataTypeFilter = cfg_d.ra8_mipi_csi_set_data_type_filter;
pub const setEccMode = cfg_d.ra8_mipi_csi_set_ecc_mode;
pub const setFrameErrorMode = cfg_d.ra8_mipi_csi_set_frame_error_mode;
pub const setEpd = cfg_d.ra8_mipi_csi_set_epd;
pub const setLrte = cfg_d.ra8_mipi_csi_set_lrte;

pub const getStatus = info_d.ra8_mipi_csi_get_status;
pub const clearStatus = info_d.ra8_mipi_csi_clear_status;
pub const setRxIrqEnable = info_d.ra8_mipi_csi_set_rx_irq_enable;
pub const getModuleIrqStatus = info_d.ra8_mipi_csi_get_module_irq_status;
pub const getModuleInfo = info_d.ra8_mipi_csi_get_module_info;

pub const attachHandler = irq_d.ra8_mipi_csi_attach_handler;
pub const attachDlHandler = irq_d.ra8_mipi_csi_attach_dl_handler;
pub const attachVcHandler = irq_d.ra8_mipi_csi_attach_vc_handler;
pub const attachPmHandler = irq_d.ra8_mipi_csi_attach_pm_handler;
pub const attachShortPacketHandler = irq_d.ra8_mipi_csi_attach_short_packet_handler;
pub const attachErrorHandler = irq_d.ra8_mipi_csi_attach_error_handler;
pub const dispatch = irq_d.ra8_mipi_csi_dispatch;
pub const dispatchDl = irq_d.ra8_mipi_csi_dispatch_dl;
pub const dispatchVc = irq_d.ra8_mipi_csi_dispatch_vc;
pub const dispatchPm = irq_d.ra8_mipi_csi_dispatch_pm;
pub const dispatchShortPacket = irq_d.ra8_mipi_csi_dispatch_short_packet;
pub const detachAllHandlers = irq_d.ra8_mipi_csi_detach_all_handlers;
pub const setVirtualChannels = irq_d.ra8_mipi_csi_set_virtual_channels;
pub const setDataFormat = irq_d.ra8_mipi_csi_set_data_format;

pub const dlGetStatus = st_d.ra8_mipi_csi_dl_get_status;
pub const dlClearStatus = st_d.ra8_mipi_csi_dl_clear_status;
pub const dlSetIrqEnable = st_d.ra8_mipi_csi_dl_set_irq_enable;
pub const vcGetStatus = st_d.ra8_mipi_csi_vc_get_status;
pub const vcClearStatus = st_d.ra8_mipi_csi_vc_clear_status;
pub const vcSetIrqEnable = st_d.ra8_mipi_csi_vc_set_irq_enable;
pub const pmGetStatus = st_d.ra8_mipi_csi_pm_get_status;
pub const pmClearStatus = st_d.ra8_mipi_csi_pm_clear_status;
pub const pmSetIrqEnable = st_d.ra8_mipi_csi_pm_set_irq_enable;
pub const shortPacketConfigure = st_d.ra8_mipi_csi_short_packet_configure;
pub const shortPacketSetIrqEnable = st_d.ra8_mipi_csi_short_packet_set_irq_enable;
pub const shortPacketGetStatus = st_d.ra8_mipi_csi_short_packet_get_status;
pub const shortPacketClearStatus = st_d.ra8_mipi_csi_short_packet_clear_status;
pub const readShortPacket = st_d.ra8_mipi_csi_read_short_packet;
pub const shortPacketClearFifo = st_d.ra8_mipi_csi_short_packet_clear_fifo;
pub const shortPacketReEnableStore = st_d.ra8_mipi_csi_short_packet_re_enable_store;
pub const enterStop = st_d.ra8_mipi_csi_enter_stop;
pub const exitStop = st_d.ra8_mipi_csi_exit_stop;
pub const ErrorReport = @import("../internal/mipi_csi_irq.zig").ErrorReport;
