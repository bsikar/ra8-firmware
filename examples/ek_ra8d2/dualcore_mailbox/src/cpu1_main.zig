const k_dualcore_mailbox_addr: usize = 0x22100000;
const k_dualcore_m33_signature: u32 = 33;
const k_dualcore_m33_mul: u32 = 3;
const k_dualcore_m33_add: u32 = 1;

const dualcore_mailbox_t = extern struct {
    request_seq: u32,
    reply_seq: u32,
    request: u32,
    reply: u32,
    m33_signature: u32,
    m33_replies: u32,
};

extern var g_ra8_ls_cpu1_stack_top: u32;
extern var g_ra8_ls_cpu1_data_start: u32;
extern var g_ra8_ls_cpu1_data_end: u32;
extern var g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern var g_ra8_ls_cpu1_bss_end: u32;

fn dualcore_mailbox() *volatile dualcore_mailbox_t {
    return @ptrFromInt(k_dualcore_mailbox_addr);
}

fn cpu1_main() noreturn {
    const mb = dualcore_mailbox();
    var last_seen: u32 = 0;
    var reply_count: u32 = 0;

    mb.m33_signature = k_dualcore_m33_signature;
    asm volatile ("dsb" ::: .{ .memory = true });

    while (true) {
        while (mb.request_seq == last_seen) {
            asm volatile ("nop");
        }
        last_seen = mb.request_seq;
        const operand = mb.request;
        const answer = operand *% k_dualcore_m33_mul +% k_dualcore_m33_add;
        mb.reply = answer;
        reply_count +%= 1;
        mb.m33_replies = reply_count;
        asm volatile ("dsb" ::: .{ .memory = true });
        mb.reply_seq = last_seen;
    }
}

export fn cpu1_reset_handler() callconv(.c) noreturn {
    var dst: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_data_start);
    var src: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_data_load);
    const data_end: usize = @intFromPtr(&g_ra8_ls_cpu1_data_end);
    while (@intFromPtr(dst) < data_end) {
        dst[0] = src[0];
        dst += 1;
        src += 1;
    }

    var bss: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_bss_start);
    const bss_end: usize = @intFromPtr(&g_ra8_ls_cpu1_bss_end);
    while (@intFromPtr(bss) < bss_end) {
        bss[0] = 0;
        bss += 1;
    }

    cpu1_main();
}

fn cpu1_fault_handler() callconv(.c) noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

export const g_cpu1_vector_table: [8]*const anyopaque linksection(".cpu1_vectors") = .{
    @ptrCast(&g_ra8_ls_cpu1_stack_top),
    @ptrCast(&cpu1_reset_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
};
