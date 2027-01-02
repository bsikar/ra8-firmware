//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Typed Zig facade for `ra8_hal.audio`.

pub const sourcePdmInit = @import("../audio_source_pdm.zig").fw_audio_source_pdm_init;

pub const PdmCfg = @import("../audio_source_pdm.zig").PdmCfg;
pub const PdmState = @import("../audio_source_pdm.zig").PdmState;
pub const PdmChannelCfg = @import("../audio_source_pdm.zig").PdmChannelCfg;
pub const Source = @import("audio_abi_types").Source;
