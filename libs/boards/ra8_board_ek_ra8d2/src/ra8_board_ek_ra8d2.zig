//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_board_ek_ra8d2` (zero `export fn` emissions).

const zig_api = @import("zig_api.zig");
pub const abi = zig_api.abi;
pub const pmod1_sci_channel = zig_api.pmod1_sci_channel;
pub const bringup = zig_api.bringup;
pub const clock = zig_api.clock;
pub const info = zig_api.info;
pub const shared_ram = zig_api.shared_ram;
pub const camera = zig_api.camera;
pub const backdrop = zig_api.backdrop;
pub const pdm = zig_api.pdm;
pub const console_stream = zig_api.console_stream;
pub const gpt_profile = zig_api.gpt_profile;
pub const internal = zig_api.internal;
pub const leds = zig_api.leds;
pub const switches = zig_api.switches;
pub const panel = zig_api.panel;
pub const console = zig_api.console;
pub const io_expander = zig_api.io_expander;
pub const usb = zig_api.usb;
pub const audio = zig_api.audio;
pub const ethernet = zig_api.ethernet;
pub const pins = zig_api.pins;
