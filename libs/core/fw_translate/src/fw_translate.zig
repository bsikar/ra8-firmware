//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `libs/core/fw_translate`: exposes the ABI layout
//! structs and extern C ABI entry points without emitting symbol exports.

pub const sidecar = @import("sidecar");
pub const vocab = @import("vocab");
pub const overlay = @import("overlay");
pub const ctc_decode = @import("ctc_decode");
pub const detector_post = @import("detector_post");
pub const chapter_checkpoint = @import("chapter_checkpoint");
pub const chapter_job = @import("chapter_job");
pub const marian_container = @import("marian_container");
pub const marian_batch_plan = @import("marian_batch_plan");

pub const SidecarHeader = sidecar.SidecarHeader;
pub const PageEntry = sidecar.PageEntry;
pub const BubbleRecord = sidecar.BubbleRecord;
pub const VocabHeader = vocab.VocabHeaderAbi;
pub const OverlayStyle = overlay.Style;
pub const OverlayBubbleSpec = overlay.BubbleSpec;
pub const OverlayFitResult = overlay.FitResult;
pub const CtcCharsetHeader = ctc_decode.CharsetHeader;
pub const CtcDecodeResult = ctc_decode.DecodeResult;
pub const DetLine = detector_post.DetLine;
pub const DetBubble = detector_post.DetBubble;
pub const DetCfg = detector_post.DetCfg;
pub const JobChapter = chapter_checkpoint.ChapterSpec;
pub const JobPolicy = chapter_job.Policy;
pub const JobEnv = chapter_checkpoint.EnvState;
pub const JobOcrBubble = chapter_checkpoint.OcrBubble;
pub const JobSpan = chapter_checkpoint.Span;
pub const JobStatus = chapter_checkpoint.Status;
pub const JobHooks = chapter_job.Hooks;
pub const MarianHeader = marian_container.MarianHeader;
pub const MarianStats = marian_container.MarianStats;
pub const MarianBatchCfg = marian_batch_plan.MarianBatchCfg;
pub const MarianBatchJob = marian_batch_plan.MarianBatchJob;
pub const MarianBatchStats = marian_batch_plan.MarianBatchStats;

pub const abi = struct {
    pub extern fn fw_translate_job_work_bytes(out_bytes: ?*usize) callconv(.c) u16;
};
