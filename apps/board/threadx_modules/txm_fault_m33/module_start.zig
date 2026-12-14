//! Fault-isolation ZMOD negative test module (`RA8FW-1621`).

const rtos = @import("ra8_zig_rtos");

pub const outside_address: usize = 0x2210_0040;
pub const poke_value: u32 = 0x4641_554C;

const sleep_ticks: u32 = 1;

export fn demo_module_start(id: u32) callconv(.c) noreturn {
    _ = id;
    const target: *volatile u32 = @ptrFromInt(outside_address);
    target.* = poke_value;
    while (true) rtos.zmod.client.sleep(sleep_ticks);
}
