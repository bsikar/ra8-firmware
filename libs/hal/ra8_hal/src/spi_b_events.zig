//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared archive state for SPI-B (`ra8_spi_state`). All test-only functions
//! live directly in `direct/spi_b_events.zig` (zero `export fn` emissions).

const events = @import("internal/spi_b_events.zig");

const channel_count: usize = 2;

export var ra8_spi_state: [channel_count]events.State = @splat(.{});
