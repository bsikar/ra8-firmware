//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Audited ABI membrane for `libs/core/fw_box/src/` (re-exported from
//! `example_helpers.box_ffi`) and EK-RA8D2 board bringup APIs.

const builtin = @import("builtin");
const box_ffi = @import("example_helpers").box_ffi;

pub const Ra8UiRect = box_ffi.Ra8UiRect;
pub const Ra8Box = box_ffi.Ra8Box;
pub const Ra8BoxTree = box_ffi.Ra8BoxTree;
pub const boxTreeInit = box_ffi.boxTreeInit;
pub const boxAdd = box_ffi.boxAdd;
pub const boxLayout = box_ffi.boxLayout;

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

    extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u16;
    extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u16;
    extern fn ra8_board_led_toggle(led: u8) callconv(.c) u16;
    extern fn ra8_isr_globals_enable() callconv(.c) void;
    extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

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
        return ra8_board_bringup(&cfg, &out);
    }

    pub fn enableGlobalIrqs() void {
        ra8_isr_globals_enable();
    }

    pub fn uartWrite(bytes: []const u8) u16 {
        return ra8_board_uart_console_write(bytes.ptr, bytes.len);
    }

    pub fn ledToggle(led: u8) u16 {
        return ra8_board_led_toggle(led);
    }

    pub fn delayMs(ms: u32) void {
        ra8_delay_ms(ms);
    }
} else struct {};
