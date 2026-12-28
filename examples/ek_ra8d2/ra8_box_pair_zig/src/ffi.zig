//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Audited ABI membrane for `libs/core/fw_box/src/` (re-exported from
//! `example_helpers.box_vectors`) and EK-RA8D2 board bringup APIs.

const builtin = @import("builtin");
const box_vectors = @import("example_helpers").box_vectors;

pub const Ra8UiRect = box_vectors.Ra8UiRect;
pub const Ra8Box = box_vectors.Ra8Box;
pub const Ra8BoxTree = box_vectors.Ra8BoxTree;
pub const boxTreeInit = box_vectors.boxTreeInit;
pub const boxAdd = box_vectors.boxAdd;
pub const boxLayout = box_vectors.boxLayout;

pub const board = if (builtin.os.tag == .freestanding) struct {
    /// Selector bit for LED1 (`k_ra8_board_bringup_led1`).
    pub const bringup_led1_mask: u32 = 0x1;
    /// LED1 identifier (`k_ra8_board_led1`).
    pub const led1_id: u8 = 0;

    /// Substrate prologue configuration (`ra8_board_bringup_cfg_t`).
    pub const BringupCfg = extern struct {
        console_baud: u32,
        leds_mask: u32,
        enable_interrupts: bool,
    };

    /// Observed clock rates (`ra8_board_bringup_out_t`).
    pub const BringupOut = extern struct {
        cpuclk0_hz: u32,
        pclka_hz: u32,
    };

    const core = @import("fw_core");
    const ra8_board = @import("ra8_board");
    const ra8_hal = @import("ra8_hal");

    pub fn bringup(console_baud: u32) u16 {
        const cfg = BringupCfg{
            .console_baud = console_baud,
            .leds_mask = bringup_led1_mask,
            .enable_interrupts = false,
        };
        var out = BringupOut{
            .cpuclk0_hz = 0,
            .pclka_hz = 0,
        };
        return ra8_board.abi.ra8_board_bringup(&cfg, &out);
    }

    pub fn enableGlobalIrqs() void {
        ra8_hal.abi.ra8_isr_globals_enable();
    }

    pub fn uartWrite(bytes: []const u8) u16 {
        return ra8_board.abi.ra8_board_uart_console_write(bytes.ptr, bytes.len);
    }

    pub fn ledToggle(led: u8) u16 {
        return ra8_board.abi.ra8_board_led_toggle(led);
    }

    pub fn delayMs(ms: u32) void {
        core.time.delayMs(ms);
    }
} else struct {};
