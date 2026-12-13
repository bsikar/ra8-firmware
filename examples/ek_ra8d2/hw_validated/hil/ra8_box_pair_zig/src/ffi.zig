//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Audited C ABI membrane for `libs/ra8_box/inc/ra8_box.h` and EK-RA8D2 board
//! bringup APIs.

const builtin = @import("builtin");

/// Layout rectangle (`ra8_ui_rect_t`).
pub const Ra8UiRect = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

/// Box-tree node (`ra8_box_t`).
pub const Ra8Box = extern struct {
    kind: u8 = 0,
    grid_cols: u8 = 0,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = 0,
    first_child: i32 = 0,
    next: i32 = 0,
    rect: Ra8UiRect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },

    /// Return a zeroed node matching C aggregate zero-initialization (`= {}`).
    pub fn zeroed() Ra8Box {
        return .{};
    }
};

/// Fixed-capacity box-tree arena descriptor (`ra8_box_tree_t`).
pub const Ra8BoxTree = extern struct {
    nodes: ?[*]Ra8Box = null,
    cap: u16 = 0,
    count: u16 = 0,

    pub fn empty() Ra8BoxTree {
        return .{};
    }
};

comptime {
    if (@sizeOf(Ra8UiRect) != 16) @compileError("ra8_ui_rect_t ABI size mismatch");
    if (@alignOf(Ra8UiRect) < 4) @compileError("ra8_ui_rect_t ABI alignment mismatch");
    if (@sizeOf(Ra8Box) != 48) @compileError("ra8_box_t ABI size mismatch");
    if (@alignOf(Ra8Box) < 4) @compileError("ra8_box_t ABI alignment mismatch");
}

extern fn ra8_box_tree_init(tree: ?*Ra8BoxTree, storage: ?[*]Ra8Box, cap: u16) callconv(.c) u16;
extern fn ra8_box_add(tree: ?*Ra8BoxTree, parent: i16, node: ?*const Ra8Box) callconv(.c) i16;
extern fn ra8_box_layout(tree: ?*Ra8BoxTree, root: i16, frame: ?*const Ra8UiRect) callconv(.c) u16;

/// Bind `tree` to caller-owned `storage` (nullable arguments exercise null-ptr guards).
pub fn boxTreeInit(tree: ?*Ra8BoxTree, storage: ?[]Ra8Box, cap: u16) u16 {
    const storage_ptr: ?[*]Ra8Box = if (storage) |s| s.ptr else null;
    return ra8_box_tree_init(tree, storage_ptr, cap);
}

/// Append `node` as a child of `parent` (nullable arguments exercise null-ptr guards).
pub fn boxAdd(tree: ?*Ra8BoxTree, parent: i16, node: ?*const Ra8Box) i16 {
    return ra8_box_add(tree, parent, node);
}

/// Lay out `tree` starting at `root` into `frame` (nullable arguments exercise null-ptr guards).
pub fn boxLayout(tree: ?*Ra8BoxTree, root: i16, frame: ?*const Ra8UiRect) u16 {
    return ra8_box_layout(tree, root, frame);
}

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
