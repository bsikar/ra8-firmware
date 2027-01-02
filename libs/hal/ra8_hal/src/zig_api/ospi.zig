//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Octal/xSPI (OSPI_B) Flash Controller.

const ev_impl = @import("../internal/xspi_events.zig");
const init_d = @import("../direct/xspi_init.zig");
const cmd_d = @import("../direct/xspi_cmd.zig");
const read_d = @import("../direct/xspi_read.zig");
const prog_d = @import("../direct/xspi_program.zig");
const rst_d = @import("../direct/xspi_reset.zig");
const xip_d = @import("../direct/xspi_xip.zig");
const ev_d = @import("../direct/xspi_events.zig");

pub const EventFn = ev_impl.EventFn;

pub const init = init_d.ra8_xspi_init;
pub const directCommand = init_d.ra8_xspi_direct_command;
pub const deinit = init_d.ra8_xspi_deinit;

pub const flashReadStatus = cmd_d.ra8_xspi_flash_read_status;
pub const flashReadId = cmd_d.ra8_xspi_flash_read_id;
pub const flashRead = read_d.ra8_xspi_flash_read;
pub const flashProgram = prog_d.ra8_xspi_flash_program;
pub const flashEraseSector = prog_d.ra8_xspi_flash_erase_sector;

pub const suspendOp = rst_d.ra8_xspi_suspend;
pub const resumeOp = rst_d.ra8_xspi_resume;
pub const softwareReset = rst_d.ra8_xspi_software_reset;

pub const xipEnter = xip_d.ra8_xspi_xip_enter;
pub const xipExit = xip_d.ra8_xspi_xip_exit;
pub const setXipMode = xip_d.ra8_xspi_set_xip_mode;
pub const setDtrMode = xip_d.ra8_xspi_set_dtr_mode;
pub const calibrateDqs = xip_d.ra8_xspi_calibrate_dqs;

pub const getStatus = ev_d.ra8_xspi_get_status;
pub const clearStatus = ev_d.ra8_xspi_clear_status;
pub const attachHandler = ev_d.ra8_xspi_attach_handler;
pub const dispatch = ev_d.ra8_xspi_dispatch;
pub const enterStop = ev_d.ra8_xspi_enter_stop;
pub const exitStop = ev_d.ra8_xspi_exit_stop;
