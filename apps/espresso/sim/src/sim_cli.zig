//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CLI runner that executes all 5 RA8FW-2082 E24 profile sweeps and prints
//! deterministic JSON metrics for cross-checking against the MATLAB reference.

const std = @import("std");
const plant = @import("espresso_plant_core");

pub fn main(init: std.process.Init) !void {
    var stdout_buf: [8192]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buf);
    const out = &stdout_writer.interface;

    const kinds = [_]plant.ProfileKind{
        .flat_9bar,
        .blooming,
        .londinium,
        .turbo,
        .dreamsteam,
    };

    try out.writeAll("{\n  \"profiles\": {\n");
    for (kinds, 0..) |k, idx| {
        const s = plant.runProfileSweep(k, .{ .feedforward_enabled = true });
        try out.print(
            "    \"{s}\": {{\n" ++
                "      \"steady_state_error_max_c\": {d:.4},\n" ++
                "      \"shot_temp_min_c\": {d:.4},\n" ++
                "      \"shot_temp_max_c\": {d:.4},\n" ++
                "      \"shot_droop_c\": {d:.4},\n" ++
                "      \"peak_pressure_bar\": {d:.4},\n" ++
                "      \"final_vent_pressure_bar\": {d:.4},\n" ++
                "      \"total_yield_ml\": {d:.4},\n" ++
                "      \"peak_temp_c\": {d:.4},\n" ++
                "      \"steam_end_temp_c\": {d:.4},\n" ++
                "      \"min_water_fraction\": {d:.4},\n" ++
                "      \"heater_avg_duty\": {d:.4}\n" ++
                "    }}{s}\n",
            .{
                k.name(),
                s.steady_state_error_max_c,
                s.shot_temp_min_c,
                s.shot_temp_max_c,
                s.shot_droop_c,
                s.peak_pressure_bar,
                s.final_vent_pressure_bar,
                s.total_yield_ml,
                s.peak_temp_c,
                s.steam_end_temp_c,
                s.min_water_fraction,
                s.heater_avg_duty,
                if (idx + 1 < kinds.len) "," else "",
            },
        );
    }
    try out.writeAll("  }\n}\n");
    try out.flush();
}
