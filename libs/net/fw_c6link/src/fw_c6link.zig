//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `fw_c6link` (zero internal C-ABI externs/exports).

pub const lib = @import("fw_c6link_lib.zig");
pub const types = @import("c6link_h");
pub const rpc_types = @import("c6link_rpc_h");
pub const proto = @import("c6proto");

pub const Link = types.Link;
pub const Cfg = types.Cfg;
pub const Transport = types.Transport;
pub const Stats = types.Stats;
pub const Mac = types.Mac;
pub const FwVersion = types.FwVersion;
pub const ApInfo = rpc_types.ApInfo;
pub const StaCfg = rpc_types.StaCfg;
pub const Event = types.Event;
pub const Fault = types.Fault;

pub const abi = @import("compat_exports.zig").abi;
