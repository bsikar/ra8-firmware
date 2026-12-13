const k_ra8_dfu_run_base: u32 = 0x22020000;
const k_dcr_sram_mask: u32 = 0xFF000000;
const k_dcr_sram_base: u32 = 0x22000000;
const k_dcr_thumb_bit: u32 = 0x00000001;
const k_dcr_probe_sentinel_addr: usize = 0x22010000;
const k_dcr_probe_counter_addr: usize = 0x22010004;

extern fn ra8_dfu_launch_unverified(src: usize, img_len: u32, entry: u32) void;

const s_payload_image: [32]u8 align(4) = .{
    0x00, 0x00, 0x06, 0x22, 0x09, 0x00, 0x02, 0x22, 0x03, 0x4A, 0x04, 0x4B, 0x1A, 0x60, 0x00, 0x22,
    0x5A, 0x60, 0x5A, 0x68, 0x01, 0x32, 0xFB, 0xE7, 0xDE, 0xC0, 0x10, 0x97, 0x00, 0x00, 0x01, 0x22,
};

export var g_dcr_run_sentinel: u32 linksection(".dfu_probe.sentinel") = undefined;
export var g_dcr_run_heartbeat: u32 linksection(".dfu_probe.heartbeat") = undefined;

fn internal_dcr_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn readLe32(bytes: *const [4]u8) u32 {
    return @bitCast(bytes.*);
}

export fn main() callconv(.c) noreturn {
    comptime {
        if (s_payload_image.len < 2 * @sizeOf(u32)) {
            @compileError("payload image must contain at least the 2-word vector table");
        }
    }
    if (@intFromPtr(&g_dcr_run_sentinel) != k_dcr_probe_sentinel_addr) {
        internal_dcr_panic_halt();
    }
    if (@intFromPtr(&g_dcr_run_heartbeat) != k_dcr_probe_counter_addr) {
        internal_dcr_panic_halt();
    }

    const initial_sp = readLe32(s_payload_image[0..4]);
    const reset_entry = readLe32(s_payload_image[4..8]);
    if ((initial_sp & k_dcr_sram_mask) != k_dcr_sram_base) {
        internal_dcr_panic_halt();
    }
    if ((reset_entry & k_dcr_thumb_bit) == 0) {
        internal_dcr_panic_halt();
    }

    ra8_dfu_launch_unverified(@intFromPtr(&s_payload_image[0]), @intCast(s_payload_image.len), k_ra8_dfu_run_base);
    internal_dcr_panic_halt();
}
