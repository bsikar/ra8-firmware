//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `table.zig` without the table: the same writable global and the same
//! kernel call through ra8_rpc_tx's module Api (`RA8FW-1621`).

const rtos = @import("ra8_zig_rtos");
const rpc_tx = @import("ra8_rpc_tx");
const module = rpc_tx.module;
const tx = rpc_tx.api;

var counter: u32 = 5;

fn double(x: u32) u32 {
    return x *% 2;
}

fn square(x: u32) u32 {
    return x *% x;
}

export fn demo_module_start(id: u32) callconv(.c) noreturn {
    var which = id;
    const dispatcher = module.zmodDispatcher(8);
    while (true) : (which +%= 1) {
        counter = if (which & 1 == 0) double(counter) else square(counter);
        var ref: module.QueueRef = .{
            .dispatcher = dispatcher,
            .queue = @ptrFromInt(1),
        };
        var waiting: tx.Ulong = 0;
        var free: tx.Ulong = 0;
        _ = module.api.info_get(ref.handle(), null, &waiting, &free, null, null, null);
        rtos.zmod.client.sleep(1);
    }
}
