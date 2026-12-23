//! Hello-world RMOD module (`RA8FW-1621`).

const rtos = @import("fw_rtos");

const sleep_ticks: u32 = 1;

export fn demo_module_start(id: u32) callconv(.c) noreturn {
    _ = id;
    while (true) rtos.module.client.sleep(sleep_ticks);
}
