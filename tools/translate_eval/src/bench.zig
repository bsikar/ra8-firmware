//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Target benchmark telemetry parsers and reporters for `ra8_emulator`
//! (`--part ra8p1 --report json`), on-target `EMU_BENCH` DWT cycle telemetry,
//! ELF32 section footprints, and Arm Vela `.npub` manifest budgets (RA8FW-1648).

const std = @import("std");

pub const TargetBenchTrace = struct {
    schema: u32 = 1,
    cpuclk0_hz: u64 = 0,
    chapter_cycles: u64 = 0,
    tpak_load_cycles: u64 = 0,
    tpak_exec_cycles: u64 = 0,
    arena_bytes: u64 = 0,
    tpak_buf_bytes: u64 = 0,
    tpak_bytes: u64 = 0,
    pages: u32 = 0,
    bubbles: u32 = 0,
    weight_bytes: u64 = 0,
};

pub const Ra8ReportSummary = struct {
    part_name_buf: [32]u8 = @splat(0),
    part_name_len: usize = 0,
    elapsed_instructions: u64 = 0,
    elapsed_cycles: u64 = 0,
    bus_faults_raised: u64 = 0,
    mram_bytes: u64 = 0,
    sram_bytes: u64 = 0,
    sdram_read_high_water: u64 = 0,
    sdram_write_high_water: u64 = 0,
    sdram_bytes_read: u64 = 0,
    sdram_bytes_written: u64 = 0,
    sdram_cpu_stall_cycles: u64 = 0,
    ospi_read_high_water: u64 = 0,
    ospi_bytes_read: u64 = 0,
    npu_vela_jobs: u64 = 0,

    pub fn partName(self: *const Ra8ReportSummary) []const u8 {
        return self.part_name_buf[0..self.part_name_len];
    }
};

pub const ElfMemoryBudget = struct {
    mram_bytes: u64 = 0,
    sram_static_bytes: u64 = 0,
    sdram_static_bytes: u64 = 0,
    text_bytes: u64 = 0,
    rodata_bytes: u64 = 0,
    data_bytes: u64 = 0,
    bss_bytes: u64 = 0,
};

pub const VelaManifestSummary = struct {
    sram_budget_kib: f64 = 0.0,
    peak_sram_kib: f64 = 0.0,
    total_npub_ospi_bytes: u64 = 0,
    model_count: u32 = 0,
    all_npu_offload: bool = true,
};

pub const BenchSummary = struct {
    ra8_report: ?Ra8ReportSummary = null,
    target_trace: ?TargetBenchTrace = null,
    elf_memory: ?ElfMemoryBudget = null,
    vela_manifest: ?VelaManifestSummary = null,

    pub fn hasAny(self: BenchSummary) bool {
        return self.ra8_report != null or
            self.target_trace != null or
            self.elf_memory != null or
            self.vela_manifest != null;
    }
};

fn stripConsolePrefix(line: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, line, " \t\r");
    if (std.mem.startsWith(u8, trimmed, "console> ")) return trimmed["console> ".len..];
    if (std.mem.startsWith(u8, trimmed, "console>")) return trimmed["console>".len..];
    return trimmed;
}

/// Extract optional `EMU_BENCH_BEGIN..EMU_BENCH_END` JSON telemetry from UART log.
pub fn extractBenchFromLog(allocator: std.mem.Allocator, log_bytes: []const u8) !?TargetBenchTrace {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    var inside = false;
    var found = false;
    var lines = std.mem.splitScalar(u8, log_bytes, '\n');
    while (lines.next()) |raw_line| {
        const line = stripConsolePrefix(raw_line);
        if (std.mem.eql(u8, line, "EMU_BENCH_BEGIN")) {
            inside = true;
            out.clearRetainingCapacity();
            continue;
        }
        if (std.mem.eql(u8, line, "EMU_BENCH_END")) {
            if (inside) {
                found = true;
                break;
            }
        }
        if (inside) {
            try out.appendSlice(allocator, line);
        }
    }
    if (!found or out.items.len == 0) return null;

    const parsed = try std.json.parseFromSlice(TargetBenchTrace, allocator, out.items, .{
        .ignore_unknown_fields = true,
    });
    defer parsed.deinit();
    if (parsed.value.schema != 1) return error.InvalidBenchSchema;
    return parsed.value;
}

/// Extract the `{"schema":"ra8-report/1",...}` JSON line from `ra8_emulator --report json` output.
pub fn parseRa8ReportFromLog(allocator: std.mem.Allocator, log_bytes: []const u8) !?Ra8ReportSummary {
    var lines = std.mem.splitScalar(u8, log_bytes, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (!std.mem.startsWith(u8, line, "{\"schema\":\"ra8-report/1\"")) continue;

        const ReportJson = struct {
            run: struct {
                part: []const u8 = "",
                elapsed_instructions: u64 = 0,
                elapsed_cycles: u64 = 0,
                bus_faults: struct {
                    raised: u64 = 0,
                } = .{},
            } = .{},
            part: struct {
                name: []const u8 = "",
                mram_bytes: u64 = 0,
                sram_bytes: u64 = 0,
            } = .{},
            memory: struct {
                external_regions: []const struct {
                    name: []const u8 = "",
                    read_high_water_bytes: u64 = 0,
                    write_high_water_bytes: u64 = 0,
                    bytes_read: u64 = 0,
                    bytes_written: u64 = 0,
                    stall_cycles: struct {
                        cpu: u64 = 0,
                        ethos_u55: u64 = 0,
                    } = .{},
                } = &.{},
            } = .{},
            compute: struct {
                vela: struct {
                    jobs: u64 = 0,
                } = .{},
            } = .{},
        };

        const parsed = try std.json.parseFromSlice(ReportJson, allocator, line, .{
            .ignore_unknown_fields = true,
        });
        defer parsed.deinit();

        var summary = Ra8ReportSummary{
            .elapsed_instructions = parsed.value.run.elapsed_instructions,
            .elapsed_cycles = parsed.value.run.elapsed_cycles,
            .bus_faults_raised = parsed.value.run.bus_faults.raised,
            .mram_bytes = parsed.value.part.mram_bytes,
            .sram_bytes = parsed.value.part.sram_bytes,
            .npu_vela_jobs = parsed.value.compute.vela.jobs,
        };
        const pname = if (parsed.value.part.name.len > 0) parsed.value.part.name else parsed.value.run.part;
        const n = @min(pname.len, summary.part_name_buf.len);
        @memcpy(summary.part_name_buf[0..n], pname[0..n]);
        summary.part_name_len = n;

        for (parsed.value.memory.external_regions) |reg| {
            if (std.mem.eql(u8, reg.name, "sdram")) {
                summary.sdram_read_high_water = reg.read_high_water_bytes;
                summary.sdram_write_high_water = reg.write_high_water_bytes;
                summary.sdram_bytes_read = reg.bytes_read;
                summary.sdram_bytes_written = reg.bytes_written;
                summary.sdram_cpu_stall_cycles = reg.stall_cycles.cpu;
            } else if (std.mem.eql(u8, reg.name, "ospi")) {
                summary.ospi_read_high_water = reg.read_high_water_bytes;
                summary.ospi_bytes_read = reg.bytes_read;
            }
        }
        return summary;
    }
    return null;
}

/// Inspect a little-endian ELF32 firmware image and sum MRAM, SRAM, and SDRAM sections.
pub fn inspectElf32(elf_bytes: []const u8) !ElfMemoryBudget {
    if (elf_bytes.len < 52) return error.InvalidElf;
    if (!std.mem.eql(u8, elf_bytes[0..4], "\x7fELF") or elf_bytes[4] != 1 or elf_bytes[5] != 1) {
        return error.InvalidElf;
    }
    const e_shoff = std.mem.readInt(u32, elf_bytes[32..36], .little);
    const e_shentsize = std.mem.readInt(u16, elf_bytes[46..48], .little);
    const e_shnum = std.mem.readInt(u16, elf_bytes[48..50], .little);
    const e_shstrndx = std.mem.readInt(u16, elf_bytes[50..52], .little);

    if (e_shoff == 0 or e_shentsize < 40 or e_shnum == 0 or e_shstrndx >= e_shnum) {
        return error.InvalidElf;
    }
    const sh_table_end = @as(usize, e_shoff) + @as(usize, e_shnum) * @as(usize, e_shentsize);
    if (sh_table_end > elf_bytes.len) return error.InvalidElf;

    const str_sh_off = @as(usize, e_shoff) + @as(usize, e_shstrndx) * @as(usize, e_shentsize);
    const shstr_off = std.mem.readInt(u32, elf_bytes[str_sh_off + 16 ..][0..4], .little);
    const shstr_size = std.mem.readInt(u32, elf_bytes[str_sh_off + 20 ..][0..4], .little);
    if (@as(usize, shstr_off) + @as(usize, shstr_size) > elf_bytes.len) return error.InvalidElf;
    const shstrtab = elf_bytes[shstr_off .. shstr_off + shstr_size];

    var budget = ElfMemoryBudget{};
    for (0..e_shnum) |idx| {
        const off = @as(usize, e_shoff) + idx * @as(usize, e_shentsize);
        const sh_name = std.mem.readInt(u32, elf_bytes[off..][0..4], .little);
        const sh_type = std.mem.readInt(u32, elf_bytes[off + 4 ..][0..4], .little);
        const sh_flags = std.mem.readInt(u32, elf_bytes[off + 8 ..][0..4], .little);
        const sh_addr = std.mem.readInt(u32, elf_bytes[off + 12 ..][0..4], .little);
        const sh_size = std.mem.readInt(u32, elf_bytes[off + 20 ..][0..4], .little);
        if (sh_size == 0 or (sh_flags & 0x2) == 0) continue;

        const name: []const u8 = if (sh_name < shstrtab.len)
            std.mem.sliceTo(shstrtab[sh_name..], 0)
        else
            "";

        if (std.mem.eql(u8, name, ".text")) budget.text_bytes += sh_size;
        if (std.mem.eql(u8, name, ".rodata")) budget.rodata_bytes += sh_size;
        if (std.mem.eql(u8, name, ".data")) budget.data_bytes += sh_size;
        if (std.mem.eql(u8, name, ".bss")) budget.bss_bytes += sh_size;

        if (sh_addr >= 0x0200_0000 and sh_addr < 0x0300_0000) {
            budget.mram_bytes += sh_size;
        } else if (sh_addr >= 0x6800_0000 and sh_addr < 0x7000_0000) {
            budget.sdram_static_bytes += sh_size;
        } else if (sh_addr >= 0x2000_0000 and sh_addr < 0x2300_0000) {
            budget.sram_static_bytes += sh_size;
            if (sh_type == 1) budget.mram_bytes += sh_size;
        }
    }
    return budget;
}

/// Parse `tools/translate_models/generated/model_manifests.json` for Vela `.npub` SRAM/OSPI budgets.
pub fn parseModelManifests(allocator: std.mem.Allocator, json_bytes: []const u8) !VelaManifestSummary {
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, json_bytes, .{});
    defer parsed.deinit();

    const root = switch (parsed.value) {
        .object => |o| o,
        else => return error.InvalidManifestJson,
    };
    var out = VelaManifestSummary{};
    if (root.get("sram_budget_kib")) |v| {
        out.sram_budget_kib = switch (v) {
            .float => |f| f,
            .integer => |i| @floatFromInt(i),
            else => 0.0,
        };
    }
    const models_val = root.get("models") orelse return error.InvalidManifestJson;
    const models_obj = switch (models_val) {
        .object => |o| o,
        else => return error.InvalidManifestJson,
    };
    var it = models_obj.iterator();
    while (it.next()) |entry| {
        const m_obj = switch (entry.value_ptr.*) {
            .object => |o| o,
            else => continue,
        };
        out.model_count += 1;
        if (m_obj.get("npub_bytes")) |nb| {
            if (nb == .integer and nb.integer > 0) {
                out.total_npub_ospi_bytes += @intCast(nb.integer);
            }
        }
        if (m_obj.get("vela")) |vv| {
            if (vv == .object) {
                if (vv.object.get("total_sram_kib")) |sk| {
                    const kib: f64 = switch (sk) {
                        .float => |f| f,
                        .integer => |i| @floatFromInt(i),
                        else => 0.0,
                    };
                    if (kib > out.peak_sram_kib) out.peak_sram_kib = kib;
                }
                if (vv.object.get("cpu_operators")) |co| {
                    if (co == .integer and co.integer > 0) out.all_npu_offload = false;
                }
            }
        }
    }
    return out;
}

pub fn cyclesToMs(cycles: u64, cpuclk0_hz: u64) f64 {
    if (cpuclk0_hz == 0) return 0.0;
    return (@as(f64, @floatFromInt(cycles)) * 1000.0) / @as(f64, @floatFromInt(cpuclk0_hz));
}

pub fn writeMarkdown(summary: BenchSummary, out: *std.Io.Writer) !void {
    if (!summary.hasAny()) return;
    try out.writeAll("\n## Target Benchmark Summary\n");

    const hz: u64 = if (summary.target_trace) |tt|
        (if (tt.cpuclk0_hz > 0) tt.cpuclk0_hz else 1_000_000_000)
    else
        1_000_000_000;

    if (summary.ra8_report) |rr| {
        const total_ms = cyclesToMs(rr.elapsed_cycles, hz);
        try out.print(
            "- Part: `{s}` (CPUCLK0={d} MHz, MRAM={d} KiB, SRAM={d} KiB, bus_faults={d})\n",
            .{ rr.partName(), hz / 1_000_000, rr.mram_bytes / 1024, rr.sram_bytes / 1024, rr.bus_faults_raised },
        );
        try out.print(
            "- Emulator totals: `{d}` instructions, `{d}` cycles (`{d:.2} ms` @ {d} MHz), SDRAM stall `{d}` cycles\n",
            .{ rr.elapsed_instructions, rr.elapsed_cycles, total_ms, hz / 1_000_000, rr.sdram_cpu_stall_cycles },
        );
        try out.print(
            "- External memory traffic: SDRAM high-water `{d}` B (R `{d}` B / W `{d}` B), OSPI R `{d}` B\n",
            .{ @max(rr.sdram_read_high_water, rr.sdram_write_high_water), rr.sdram_bytes_read, rr.sdram_bytes_written, rr.ospi_bytes_read },
        );
    }
    if (summary.target_trace) |tt| {
        const ch_ms = cyclesToMs(tt.chapter_cycles, hz);
        const load_ms = cyclesToMs(tt.tpak_load_cycles, hz);
        const exec_ms = cyclesToMs(tt.tpak_exec_cycles, hz);
        const per_page_ms = if (tt.pages > 0) exec_ms / @as(f64, @floatFromInt(tt.pages)) else 0.0;
        const per_bubble_ms = if (tt.bubbles > 0) exec_ms / @as(f64, @floatFromInt(tt.bubbles)) else 0.0;
        try out.print(
            "- On-target DWT (`CYCCNT`): chapter+TRJC `{d}` cyc (`{d:.2} ms`), TPAK load `{d}` cyc (`{d:.2} ms`), TPAK exec `{d}` cyc (`{d:.2} ms`; `{d:.2} ms/page`, `{d:.2} ms/bubble`)\n",
            .{ tt.chapter_cycles, ch_ms, tt.tpak_load_cycles, load_ms, tt.tpak_exec_cycles, exec_ms, per_page_ms, per_bubble_ms },
        );
        try out.print(
            "- Target workspace: arena `{d}` B, TPAK payload `{d}` B (buf `{d}` B)\n",
            .{ tt.arena_bytes, tt.tpak_bytes, tt.tpak_buf_bytes },
        );
    }
    if (summary.elf_memory) |em| {
        const mram_cap: u64 = if (summary.ra8_report) |rr| rr.mram_bytes else 1_048_576;
        const sram_cap: u64 = if (summary.ra8_report) |rr| rr.sram_bytes else 1_703_936;
        const mram_pct = if (mram_cap > 0) (@as(f64, @floatFromInt(em.mram_bytes)) * 100.0) / @as(f64, @floatFromInt(mram_cap)) else 0.0;
        const sram_pct = if (sram_cap > 0) (@as(f64, @floatFromInt(em.sram_static_bytes)) * 100.0) / @as(f64, @floatFromInt(sram_cap)) else 0.0;
        try out.print(
            "- Firmware ELF footprint: MRAM `{d}` B (`{d:.1}%`, text={d} rodata={d} data={d}), static SRAM `{d}` B (`{d:.1}%`, bss={d}), static SDRAM `{d}` B\n",
            .{ em.mram_bytes, mram_pct, em.text_bytes, em.rodata_bytes, em.data_bytes, em.sram_static_bytes, sram_pct, em.bss_bytes, em.sdram_static_bytes },
        );
    }
    if (summary.vela_manifest) |vm| {
        const pct = if (vm.sram_budget_kib > 0.0) (vm.peak_sram_kib * 100.0) / vm.sram_budget_kib else 0.0;
        try out.print(
            "- Vela `.npub` manifest ({d} models, 100% NPU offload={}): peak SRAM `{d:.2} KiB` / `{d:.1} KiB` (`{d:.1}%`), total OSPI `{d}` B (`{d:.1} KiB`)\n",
            .{ vm.model_count, vm.all_npu_offload, vm.peak_sram_kib, vm.sram_budget_kib, pct, vm.total_npub_ospi_bytes, @as(f64, @floatFromInt(vm.total_npub_ospi_bytes)) / 1024.0 },
        );
    }
}

pub fn writeJsonField(summary: BenchSummary, out: *std.Io.Writer) !void {
    if (!summary.hasAny()) return;
    try out.writeAll(",\"benchmark\":{");
    var first = true;
    if (summary.ra8_report) |rr| {
        first = false;
        try out.print(
            "\"ra8_report\":{{\"part\":\"{s}\",\"elapsed_instructions\":{d},\"elapsed_cycles\":{d}," ++
                "\"bus_faults_raised\":{d},\"mram_bytes\":{d},\"sram_bytes\":{d}," ++
                "\"sdram_high_water_bytes\":{d},\"sdram_bytes_read\":{d},\"sdram_bytes_written\":{d}," ++
                "\"sdram_cpu_stall_cycles\":{d},\"ospi_bytes_read\":{d},\"npu_vela_jobs\":{d}}}",
            .{
                rr.partName(),
                rr.elapsed_instructions,
                rr.elapsed_cycles,
                rr.bus_faults_raised,
                rr.mram_bytes,
                rr.sram_bytes,
                @max(rr.sdram_read_high_water, rr.sdram_write_high_water),
                rr.sdram_bytes_read,
                rr.sdram_bytes_written,
                rr.sdram_cpu_stall_cycles,
                rr.ospi_bytes_read,
                rr.npu_vela_jobs,
            },
        );
    }
    if (summary.target_trace) |tt| {
        if (!first) try out.writeAll(",");
        first = false;
        try out.print(
            "\"target_dwt\":{{\"cpuclk0_hz\":{d},\"chapter_cycles\":{d},\"tpak_load_cycles\":{d}," ++
                "\"tpak_exec_cycles\":{d},\"arena_bytes\":{d},\"tpak_buf_bytes\":{d},\"tpak_bytes\":{d}}}",
            .{
                tt.cpuclk0_hz,
                tt.chapter_cycles,
                tt.tpak_load_cycles,
                tt.tpak_exec_cycles,
                tt.arena_bytes,
                tt.tpak_buf_bytes,
                tt.tpak_bytes,
            },
        );
    }
    if (summary.elf_memory) |em| {
        if (!first) try out.writeAll(",");
        first = false;
        try out.print(
            "\"elf_memory\":{{\"mram_bytes\":{d},\"sram_static_bytes\":{d},\"sdram_static_bytes\":{d}," ++
                "\"text_bytes\":{d},\"rodata_bytes\":{d},\"data_bytes\":{d},\"bss_bytes\":{d}}}",
            .{
                em.mram_bytes,
                em.sram_static_bytes,
                em.sdram_static_bytes,
                em.text_bytes,
                em.rodata_bytes,
                em.data_bytes,
                em.bss_bytes,
            },
        );
    }
    if (summary.vela_manifest) |vm| {
        if (!first) try out.writeAll(",");
        try out.print(
            "\"vela_manifest\":{{\"model_count\":{d},\"sram_budget_kib\":{d:.2},\"peak_sram_kib\":{d:.2}," ++
                "\"total_npub_ospi_bytes\":{d},\"all_npu_offload\":{}}}",
            .{
                vm.model_count,
                vm.sram_budget_kib,
                vm.peak_sram_kib,
                vm.total_npub_ospi_bytes,
                vm.all_npu_offload,
            },
        );
    }
    try out.writeAll("}");
}
