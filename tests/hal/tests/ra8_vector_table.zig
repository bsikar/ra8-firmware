//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `libs/hal/ra8_hal/src/boot/vector_table.zig`: verifies
//! ARMv8-M vector table slot count, `.vectors` assembly emission, IRQ handler
//! naming, fault-trampoline exception dispatch, and startup binder types.

const std = @import("std");
const vt = @import("ra8_vector_table");

const DummyApp = struct {
    pub fn main() void {}
};

fn dummySystemInit() void {}

test "ra8_vector_table reports 112 ICU IRQs and 128 total vector slots" {
    try std.testing.expectEqual(@as(usize, 112), vt.ra8_vector_table_irq_count());
    try std.testing.expectEqual(@as(usize, 128), vt.ra8_vector_table_slot_count());
}

test "ra8_vector_table_irq_name formats 1-, 2-, and 3-digit IRQ symbols" {
    try std.testing.expectEqualStrings("IRQ0_Handler", vt.ra8_vector_table_irq_name(0));
    try std.testing.expectEqualStrings("IRQ9_Handler", vt.ra8_vector_table_irq_name(9));
    try std.testing.expectEqualStrings("IRQ10_Handler", vt.ra8_vector_table_irq_name(10));
    try std.testing.expectEqualStrings("IRQ99_Handler", vt.ra8_vector_table_irq_name(99));
    try std.testing.expectEqualStrings("IRQ100_Handler", vt.ra8_vector_table_irq_name(100));
    try std.testing.expectEqualStrings("IRQ111_Handler", vt.ra8_vector_table_irq_name(111));
}

test "ra8_vector_table_asm emits exact 128-entry ARMv8-M .vectors table" {
    const asm_text = comptime vt.ra8_vector_table_asm();
    try std.testing.expect(std.mem.indexOf(u8, asm_text, ".section .vectors,\"a\",%progbits") != null);
    try std.testing.expect(std.mem.indexOf(u8, asm_text, ".size g_ra8_vector_table_start, 512") != null);
    try std.testing.expect(std.mem.indexOf(u8, asm_text, ".previous") != null);

    const expected_core = [_][]const u8{
        "g_ra8_ls_stack_top",
        "Reset_Handler",
        "NMI_Handler",
        "HardFault_Handler",
        "MemManage_Handler",
        "BusFault_Handler",
        "UsageFault_Handler",
        "SecureFault_Handler",
        "0",
        "0",
        "0",
        "SVC_Handler",
        "DebugMon_Handler",
        "0",
        "PendSV_Handler",
        "SysTick_Handler",
    };

    var word_count: usize = 0;
    var it = std.mem.splitScalar(u8, asm_text, '\n');
    while (it.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r");
        if (!std.mem.startsWith(u8, trimmed, ".word ")) continue;
        const sym = trimmed[".word ".len..];
        if (word_count < expected_core.len) {
            try std.testing.expectEqualStrings(expected_core[word_count], sym);
        } else {
            var expected_buf: [24]u8 = undefined;
            const irq_idx = word_count - expected_core.len;
            const expected_irq = try std.fmt.bufPrint(&expected_buf, "IRQ{d}_Handler", .{irq_idx});
            try std.testing.expectEqualStrings(expected_irq, sym);
        }
        word_count += 1;
    }
    try std.testing.expectEqual(@as(usize, 128), word_count);
}

test "ra8_vector_table_fault_body selects MSP/PSP and passes exact exception numbers" {
    const cases = [_]struct { exc: vt.VectorExc, imm: []const u8 }{
        .{ .exc = .hardfault, .imm = "movs r1, #3" },
        .{ .exc = .memmanage, .imm = "movs r1, #4" },
        .{ .exc = .busfault, .imm = "movs r1, #5" },
        .{ .exc = .usagefault, .imm = "movs r1, #6" },
    };
    inline for (cases) |c| {
        const body = comptime vt.ra8_vector_table_fault_body(c.exc);
        try std.testing.expect(std.mem.indexOf(u8, body, "tst lr, #4") != null);
        try std.testing.expect(std.mem.indexOf(u8, body, "mrseq r0, msp") != null);
        try std.testing.expect(std.mem.indexOf(u8, body, "mrsne r0, psp") != null);
        try std.testing.expect(std.mem.indexOf(u8, body, c.imm) != null);
        try std.testing.expect(std.mem.indexOf(u8, body, "b ra8_exception_report") != null);
    }
}

test "BindStartup and exportWeakHandlers expose expected comptime signatures" {
    const Startup = vt.BindStartup(DummyApp, dummySystemInit);
    try std.testing.expectEqual(fn () void, @TypeOf(Startup.exportVectors));
    try std.testing.expectEqual(fn () void, @TypeOf(vt.exportWeakHandlers));
}
