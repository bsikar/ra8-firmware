//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical `fw_if_api` / `ra8_io` stream types held by value in the board layer.

const fw_if = @import("fw_if");

const has_ra8_io = blk: {
    const bc = @import("build_config");
    break :blk @hasDecl(bc, "has_ra8_io") and bc.has_ra8_io;
};

/// Bound byte-stream handle (`fw_if_api.stream.Stream`).
pub const IoStream = fw_if.stream.Stream;

/// UART stream sink's private SCI channel state.
pub const UartState = if (has_ra8_io)
    @import("ra8_io").stream_uart.State
else
    struct {
        channel: u8 = 0,
    };
