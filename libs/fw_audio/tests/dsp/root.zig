//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Aggregated host test root for `fw_audio` DSP conformance, THD+N,
//! frequency-response, and microbenchmark suites (RA8FW-1686..1694).

test {
    _ = @import("dsp_conformance_test.zig");
    _ = @import("dsp_bench_thdn_test.zig");
}
