//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Typed Zig facade for `ra8_hal.camera`.

pub const ceuWaitForFrame = @import("../camera_source_ceu.zig").waitForFrameCeu;
pub const sourceCeuGetLastEvents = @import("../camera_source_ceu.zig").fw_camera_source_ceu_get_last_events;
pub const sourceCeuInit = @import("../camera_source_ceu.zig").fw_camera_source_ceu_init;

pub const CeuCfg = @import("../camera_source_ceu.zig").Cfg;
pub const CeuState = @import("../camera_source_ceu.zig").State;
pub const Source = @import("camera_abi_types").Source;
