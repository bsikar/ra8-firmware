//! Hello-world ZMOD module (`RA8FW-1621`).

const rtos = @import("ra8_zig_rtos");

const sleep_ticks: u32 = 1;

export fn demo_module_start(id: u32) callconv(.c) noreturn {
    _ = id;
    while (true) rtos.zmod.client.sleep(sleep_ticks);
}
