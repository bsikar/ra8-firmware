//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `libs/core/fw_translate`: aggregates C ABI boundary adapters.

comptime {
    _ = @import("fw_translate_abi");
    _ = @import("ctc_decode_abi");
    _ = @import("detector_post_abi");
    _ = @import("chapter_job_abi");
    _ = @import("marian_abi");
}
