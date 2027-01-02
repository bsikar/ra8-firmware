const dfu = @import("ra8_dfu");

const ra8_dfu_run_base: u32 = 0x22020000;
const dcr_sram_mask: u32 = 0xFF000000;
const dcr_sram_base: u32 = 0x22000000;
const dcr_thumb_bit: u32 = 0x00000001;
const dcr_probe_sentinel_addr: usize = 0x22010000;
const dcr_probe_counter_addr: usize = 0x22010004;

const payload_image: [32]u8 align(4) = .{
    0x00, 0x00, 0x06, 0x22, 0x09, 0x00, 0x02, 0x22, 0x03, 0x4A, 0x04, 0x4B, 0x1A, 0x60, 0x00, 0x22,
    0x5A, 0x60, 0x5A, 0x68, 0x01, 0x32, 0xFB, 0xE7, 0xDE, 0xC0, 0x10, 0x97, 0x00, 0x00, 0x01, 0x22,
};

export var g_dcr_run_sentinel: u32 linksection(".dfu_probe.sentinel") = undefined;
export var g_dcr_run_heartbeat: u32 linksection(".dfu_probe.heartbeat") = undefined;
export var g_dcr_run_err: u32 = 0;

fn dcr_panic_halt() noreturn {
    const err_ptr: *volatile u32 = &g_dcr_run_err;
    err_ptr.* +%= 1;
    while (true) {
        asm volatile ("wfi");
    }
}

fn readLe32(bytes: *const [4]u8) u32 {
    return @bitCast(bytes.*);
}

pub fn main() noreturn {
    comptime {
        if (payload_image.len < 2 * @sizeOf(u32)) {
            @compileError("payload image must contain at least the 2-word vector table");
        }
    }
    if (@intFromPtr(&g_dcr_run_sentinel) != dcr_probe_sentinel_addr) {
        dcr_panic_halt();
    }
    if (@intFromPtr(&g_dcr_run_heartbeat) != dcr_probe_counter_addr) {
        dcr_panic_halt();
    }

    const initial_sp = readLe32(payload_image[0..4]);
    const reset_entry = readLe32(payload_image[4..8]);
    if ((initial_sp & dcr_sram_mask) != dcr_sram_base) {
        dcr_panic_halt();
    }
    if ((reset_entry & dcr_thumb_bit) == 0) {
        dcr_panic_halt();
    }

    dfu.launch.unverified(@intFromPtr(&payload_image[0]), @intCast(payload_image.len), ra8_dfu_run_base);
    dcr_panic_halt();
}
