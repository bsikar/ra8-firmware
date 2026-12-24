//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared SRAM1 upper-half window (`0x2210_0000`) and common dual-core
//! ping-pong handshake layout shared across Cortex-M85 + Cortex-M33 examples.

/// Base address of the shared SRAM1 upper-half window used by dual-core demos.
pub const address: usize = 0x2210_0000;

/// Return a volatile pointer to `T` mapped at the shared SRAM window base.
pub inline fn block(comptime T: type) *volatile T {
    return @ptrFromInt(@This().address);
}

/// Ping-pong handshake contract shared by `cpu1_pingpong` and `cpu1_pingpong_ra8p1`.
pub const pingpong = struct {
    pub const address: usize = 0x2210_0000;
    pub const magic_ping: u32 = 0x1234;
    pub const magic_pong: u32 = 0x4321;
    /// Round trips the M85 completes before it prints PASS.
    pub const rounds: u32 = 10;

    pub const Block = extern struct {
        /// The M85 bumps it after writing `ping_payload`.
        ping_seq: u32,
        /// CPU1 copies `ping_seq` here after writing `pong_payload`.
        pong_seq: u32,
        ping_payload: u32,
        pong_payload: u32,
    };

    pub inline fn block() *volatile Block {
        return @ptrFromInt(@This().address);
    }
};
