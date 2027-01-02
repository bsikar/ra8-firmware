//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Typed Zig facade for `ra8_hal.layer3_switch`.

pub const close = @import("../layer3_switch.zig").ra8_layer3_switch_close;
pub const open = @import("../layer3_switch.zig").ra8_layer3_switch_open;
pub const routeAdd = @import("../layer3_switch.zig").ra8_layer3_switch_route_add;
pub const routeDelete = @import("../layer3_switch.zig").ra8_layer3_switch_route_delete;
pub const statusGet = @import("../layer3_switch.zig").ra8_layer3_switch_status_get;

pub const Cfg = @import("../internal/layer3_switch.zig").Cfg;
pub const Route = @import("../internal/layer3_switch.zig").Route;
pub const State = @import("../internal/layer3_switch.zig").State;
