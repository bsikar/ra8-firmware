export var g_tz_nsc_cgc_usb_s_fallback_count: u32 = 0;

pub fn main() void {
    const p: *volatile u32 = &g_tz_nsc_cgc_usb_s_fallback_count;
    p.* = 1;
    while (true) {
        asm volatile ("nop");
    }
}
