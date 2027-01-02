//! RTOS + wear-levelling demo for EK-RA8D2 OSPI flash.

const std = @import("std");
const rtos_rt = @import("rtos_runtime");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const wl = @import("ra8_wear_level");
const wl_nor = @import("ra8_wear_level_nor");
const xspi_nor = @import("ra8_wear_level_xspi");

const ok: u16 = 0;
const wl_log_every_n: u32 = 100;
const demo_baud: u32 = 115200;
const demo_thread_stack: usize = 4096;
const demo_sector_index: u32 = 0;
const demo_burnin_writes: u32 = 10000;
const demo_tick_ms: u32 = 1000;
const demo_sector_bytes: usize = wl_nor.sector_bytes;
const demo_radix_dec: u32 = 10;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

comptime {}

const ra8_board_uart_console_flush = board.console.flush;
const ra8_isr_globals_enable = hal.isr.enableGlobals;

var nor_partition: wl_nor.NorPartition = .{};
var demo_sector_io: [demo_sector_bytes]u8 = @splat(0);
var demo_thread: rtos_rt.Thread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = undefined;

fn panicHalt() noreturn {
    _ = ra8_board_uart_console_flush();
    while (true) asm volatile ("wfi");
}

fn demoPrint(s: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(s.ptr, s.len);
}

fn demoPrintU32(value_in: u32) void {
    var value = value_in;
    var buf: [12]u8 = undefined;
    var i: usize = buf.len;
    if (value == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (value != 0 and i > 0) {
            i -= 1;
            buf[i] = @as(u8, @intCast('0' + (value % demo_radix_dec)));
            value /= demo_radix_dec;
        }
    }
    demoPrint(buf[i..]);
}

fn demoPrintStat(label: []const u8, val: u32) void {
    demoPrint("  ");
    demoPrint(label);
    demoPrint(": ");
    demoPrintU32(val);
    demoPrint("\r\n");
}

fn norFormatOrPanic() void {
    xspi_nor.setBoardHooks(.{
        .io_expander_set_octospi_active = board.io_expander.setOctospiActive,
        .xspi_pins_init = board.pins.xspiInit,
    });
    nor_partition.format(&xspi_nor.init) catch {
        demoPrint("[lx] format failed\r\n");
        panicHalt();
    };
    nor_partition.open(&xspi_nor.init) catch {
        demoPrint("[lx] open failed\r\n");
        panicHalt();
    };
}

fn heartbeat(counter: u32) wl.Error!void {
    std.mem.writeInt(u32, demo_sector_io[0..4], counter, .little);
    try nor_partition.writeSector(demo_sector_index, &demo_sector_io);
    std.mem.writeInt(u32, demo_sector_io[0..4], 0, .little);
    try nor_partition.readSector(demo_sector_index, &demo_sector_io);
}

fn printWearStats() void {
    const st = nor_partition.stats();
    demoPrint("[lx] wear stats:\r\n");
    demoPrintStat("write_requests       ", @truncate(st.total_writes));
    demoPrintStat("read_requests        ", @truncate(st.total_reads));
    demoPrintStat("minimum_erase_count  ", st.min_erase_count);
    demoPrintStat("maximum_erase_count  ", st.max_erase_count);
    demoPrintStat("usable_sectors       ", @truncate(st.usable_sectors));
    demoPrintStat("mapped_sectors       ", @truncate(st.mapped_sectors));
    demoPrintStat("free_sectors         ", @truncate(st.usable_sectors -| st.mapped_sectors));
    demoPrintStat("total_erases         ", @truncate(st.total_erases));
    demoPrintStat("reclaim_count        ", @truncate(st.reclaim_count));
    demoPrintStat("static_wear_moves    ", @truncate(st.static_wear_moves));
}

fn reportRwOnce(counter: u32, readback: u32) void {
    if (counter != 1) return;
    if (readback == counter) {
        demoPrint("[lx] sector rw verified readback=");
        demoPrintU32(readback);
        demoPrint("\r\n");
    } else {
        demoPrint("[lx] sector rw MISMATCH\r\n");
    }
}

fn threadEntry(thread_input: usize) void {
    _ = thread_input;
    demoPrint("[lx] booting xSPI flash\r\n");
    demoPrint("[lx] formatting + opening wear-level partition\r\n");
    norFormatOrPanic();
    demoPrint("[lx] heartbeat begins\r\n");
    var counter: u32 = 0;
    while (counter < demo_burnin_writes) {
        counter += 1;
        heartbeat(counter) catch {
            demoPrint("[lx] heartbeat I/O error at #");
            demoPrintU32(counter);
            demoPrint("\r\n");
            break;
        };
        const readback = std.mem.readInt(u32, demo_sector_io[0..4], .little);
        reportRwOnce(counter, readback);
        if ((counter % wl_log_every_n) == 0) {
            demoPrint("[lx] cycle #");
            demoPrintU32(counter);
            demoPrint(" readback=");
            demoPrintU32(readback);
            demoPrint("\r\n");
        }
        rtos_rt.sleepMs(demo_tick_ms);
    }
    demoPrint("[lx] burn-in complete\r\n");
    printWearStats();
    nor_partition.close() catch {};
    demoPrint("[lx] done\r\n");
}

fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    demo_thread.spawn(.{ .name = "wl_demo", .entry = &threadEntry, .stack = &demo_stack, .priority = 8 }) catch {};
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = demo_baud };
    var out = BringupOut{};
    if (board.bringup.run(@ptrCast(@alignCast(&cfg)), @ptrCast(@alignCast(&out))) != ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[lx] booting RTOS + wear-levelling...\r\n");
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
    panicHalt();
}
