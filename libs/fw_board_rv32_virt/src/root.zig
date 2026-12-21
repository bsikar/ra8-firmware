//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root module for `libs/fw_board_rv32_virt` — QEMU `virt` RISC-V RV32IMC
//! M-mode trap handler, context switch, CLINT timer, and NS16550A UART
//! (RA8FW-1830, RA8FW-1831).

pub const trap = @import("trap.zig");
pub const clint = @import("clint.zig");
pub const uart16550 = @import("uart16550.zig");
pub const context_switch = @import("context_switch.zig");

// --- tests ---

test {
    _ = trap;
    _ = clint;
    _ = uart16550;
    _ = context_switch;
}
