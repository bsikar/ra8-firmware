//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared archive state for SPI-B (`ra8_spi_state`). All test-only functions
//! live directly in `direct/spi_b_events.zig` (zero `export fn` emissions).

const common = @import("hal_common.zig");
const events = @import("internal/spi_b_events.zig");

const channel_count: usize = 2;

pub const ra8_spi_state_slot = common.SharedVar([channel_count]events.State, "__ra8_hal_spi_b_events_ra8_spi_state", @splat(.{}));
