// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared freestanding C-ABI types and constants for `translate_eval_e2e`.

pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_invalid_arg: ra8_err_t = 259;
pub const k_ra8_err_invalid_state: ra8_err_t = 260;
pub const k_ra8_err_invalid_size: ra8_err_t = 261;
pub const k_ra8_err_not_found: ra8_err_t = 262;
pub const k_ra8_err_not_supported: ra8_err_t = 263;
pub const k_ra8_err_timeout: ra8_err_t = 264;
pub const k_ra8_err_out_of_range: ra8_err_t = 520;
pub const k_ra8_err_hw_init_failed: ra8_err_t = 513;
pub const k_ra8_err_crc_mismatch: ra8_err_t = 1029;
pub const k_ra8_err_validation_failed: ra8_err_t = 1281;
pub const k_ra8_err_null_ptr: ra8_err_t = 1284;

pub const k_te2e_job_work_cap: usize = 262144;
pub const k_te2e_model_work_cap: usize = 262144;
pub const k_te2e_ckpt_cap: usize = 65536;
pub const k_te2e_trn1_cap: usize = 32768;
pub const k_te2e_tgl1_cap: usize = 4096;
pub const k_te2e_det_map_cap: usize = 8192;
pub const k_te2e_tchr_cap: usize = 2048;
pub const k_te2e_logits_cap: usize = 2048;
pub const k_te2e_tvoc_cap: usize = 4096;
pub const k_te2e_tmnt_cap: usize = 65536;
pub const k_te2e_fixture_bubbles: usize = 3;
pub const k_te2e_fixture_pages: usize = 2;
pub const k_te2e_max_det_comps: usize = 32;

pub const k_te2e_tpak_magic: u32 = 0x4B415054;
pub const k_te2e_tpak_version: u32 = 1;
pub const k_te2e_tpak_header_bytes: usize = 20;
pub const k_te2e_tpak_page_bytes: usize = 64;
pub const k_te2e_tpak_bubble_bytes: usize = 44;
pub const k_te2e_tpak_page_id_cap: u32 = 32;

pub const translate_e2e_emit_fn = ?*const fn (ctx: ?*anyopaque, bytes: ?[*]const u8, len: usize) callconv(.c) void;

pub const translate_e2e_bubble_pack_t = extern struct {
    src_utf8: ?[*:0]const u8 = null,
    masked_src_utf8: ?[*:0]const u8 = null,
    eng_utf8: ?[*:0]const u8 = null,
    tchr_buf: [k_te2e_tchr_cap]u8 = @splat(0),
    tchr_len: usize = 0,
    logits_i8: [k_te2e_logits_cap]i8 = @splat(0),
    logits_len: usize = 0,
    time_steps: u32 = 0,
    ocr_scale: f32 = 0,
    ocr_zp: i8 = 0,
    tvoc_buf: [k_te2e_tvoc_cap]u8 = @splat(0),
    tvoc_len: usize = 0,
    tmnt_buf: [k_te2e_tmnt_cap]u8 = @splat(0),
    tmnt_len: usize = 0,
};

pub const translate_e2e_page_pack_t = extern struct {
    page_w: u16 = 0,
    page_h: u16 = 0,
    map_w: u16 = 0,
    map_h: u16 = 0,
    det_map: [k_te2e_det_map_cap]i8 = @splat(0),
    det_elems: usize = 0,
    det_scale: f32 = 0,
    det_zp: i8 = 0,
    bubble_count: u8 = 0,
    first_bubble: u8 = 0,
};

pub const translate_e2e_arena_t = extern struct {
    job_work: [k_te2e_job_work_cap]u8 = @splat(0),
    model_work: [k_te2e_model_work_cap]u8 = @splat(0),
    ckpt_snap: [k_te2e_ckpt_cap]u8 = @splat(0),
    ckpt_snap_len: usize = 0,
    trn1_clean: [k_te2e_trn1_cap]u8 = @splat(0),
    trn1_clean_len: usize = 0,
    trn1_resume: [k_te2e_trn1_cap]u8 = @splat(0),
    trn1_resume_len: usize = 0,
    tgl1_out: [k_te2e_tgl1_cap]u8 = @splat(0),
    tgl1_out_len: usize = 0,
    pages: [k_te2e_fixture_pages]translate_e2e_page_pack_t = @splat(.{}),
    bubbles: [k_te2e_fixture_bubbles]translate_e2e_bubble_pack_t = @splat(.{}),
    capture_after_ckpt_seq: u16 = 0,
    furigana_dropped_total: u32 = 0,
    weight_bytes_read: u64 = 0,
    term_calls: u32 = 0,
    batch_calls: u32 = 0,
};

pub const translate_e2e_chapter_report_t = extern struct {
    bubble_count: u32 = 0,
    furigana_dropped: u32 = 0,
    trn1_bytes: u32 = 0,
    trn1_crc32: u32 = 0,
    weight_bytes_read: u64 = 0,
    policy_verified: u8 = 0,
    checkpoint_bit_exact: u8 = 0,
};

pub const translate_e2e_tpak_stats_t = extern struct {
    page_count: u32 = 0,
    bubble_count: u32 = 0,
    furigana_dropped: u32 = 0,
    weight_bytes_read: u64 = 0,
};

pub const k_ra8_translate_ctc_magic: u32 = 1380467540;
pub const k_ra8_translate_ctc_version: u16 = 1;
pub const k_ra8_translate_ctc_header_bytes: usize = 36;
pub const k_ra8_translate_ctc_index_none: u32 = 4294967295;
pub const k_ra8_translate_ctc_default_low_conf_bps: u16 = 7500;
pub const k_ra8_translate_ctc_score_logits: u8 = 0;

pub const k_ra8_translate_det_def_txt_bps: u16 = 3000;
pub const k_ra8_translate_det_def_bub_bps: u16 = 4000;
pub const k_ra8_translate_det_def_gap_pct: u16 = 150;
pub const k_ra8_translate_det_def_furi_pct: u16 = 55;
pub const k_ra8_translate_det_def_fgap_pct: u16 = 120;
pub const k_ra8_translate_det_order_manga_rtl: u8 = 0;
pub const k_ra8_translate_det_flag_drop_furigana: u8 = 1;

pub const k_ra8_translate_marian_magic: u32 = 1414417748;
pub const k_ra8_translate_marian_version: u16 = 1;
pub const k_ra8_translate_marian_header_bytes: usize = 84;
pub const k_ra8_translate_marian_tensor_desc_bytes: usize = 24;
pub const k_ra8_translate_marian_flag_pre_norm: u16 = 1;
pub const k_ra8_translate_marian_open_verify_payload: u8 = 1;
pub const k_ra8_translate_marian_dtype_none: u8 = 0;
pub const k_ra8_translate_marian_dtype_i8: u8 = 1;
pub const k_ra8_translate_marian_dtype_f32: u8 = 2;

pub const k_ra8_translate_tok_unigram: u8 = 0;
pub const k_ra8_translate_tok_piece_normal: u8 = 0;
pub const k_ra8_translate_tok_piece_unknown: u8 = 1;
pub const k_ra8_translate_tok_piece_control: u8 = 2;
pub const k_ra8_translate_tok_flag_add_dummy_prefix: u8 = 1;
pub const k_ra8_translate_tok_flag_remove_extra_ws: u8 = 2;
pub const k_ra8_translate_tok_flag_escape_ws: u8 = 4;
pub const k_ra8_translate_tok_enc_add_eos: u8 = 2;
pub const k_ra8_translate_tok_id_none: u32 = 4294967295;

pub const k_ra8_translate_lang_unknown: u8 = 0;
pub const k_ra8_translate_lang_japanese: u8 = 2;
pub const k_ra8_translate_shape_rounded_rect: u8 = 2;
pub const k_ra8_translate_ocr_japanese: u8 = 2;
pub const k_ra8_translate_nmt_ja_en: u8 = 2;

pub const k_ra8_translate_overlay_default_fg: u32 = 0;
pub const k_ra8_translate_overlay_default_bg: u32 = 16777215;
pub const k_ra8_translate_overlay_default_border: u32 = 0;

pub const k_ra8_widget_align_center: u8 = 1;
pub const k_ra8_widget_text_face_sans: u8 = 0;
pub const k_ra8_widget_text_weight_regular: u8 = 0;

pub const k_ra8_translate_job_default_batch: u8 = 8;
pub const k_ra8_translate_job_default_batt_pct: u8 = 25;
pub const k_ra8_translate_job_trigger_mdl_download: u8 = 1;
pub const k_ra8_translate_job_state_yielded: u8 = 2;
pub const k_ra8_translate_job_state_paused_battery: u8 = 3;
pub const k_ra8_translate_job_state_completed: u8 = 4;
pub const k_ra8_translate_job_stage_translate_fit: u8 = 3;

pub const ra8_translate_ctc_charset_header_t = extern struct {
    total_bytes: u32 = 0,
    container_crc32: u32 = 0,
    version: u16 = 0,
    flags: u16 = 0,
    class_count: u32 = 0,
    blank_index: u32 = 0,
    unk_index: u32 = 0,
    string_pool_bytes: u32 = 0,
    ocr_model: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

pub const ra8_translate_ctc_decode_cfg_t = extern struct {
    time_steps: u32 = 0,
    class_stride: u32 = 0,
    score_mode: u8 = 0,
    decode_flags: u8 = 0,
    low_confidence_thresh_bps: u16 = 0,
    expected_ocr_model: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

pub const ra8_translate_ctc_result_t = extern struct {
    text_bytes: u32 = 0,
    emitted_tokens: u32 = 0,
    blank_frames: u32 = 0,
    unk_count: u32 = 0,
    confidence_bps: u16 = 0,
    min_token_confidence_bps: u16 = 0,
    low_confidence: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

pub const ra8_translate_det_line_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
    bubble_index: u16 = 0,
    confidence_bps: u16 = 0,
    text_orientation: u8 = 0,
    flags: u8 = 0,
    order_in_bubble: u16 = 0,
};

pub const ra8_translate_det_bubble_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
    reading_order: u16 = 0,
    confidence_bps: u16 = 0,
    first_line: u16 = 0,
    line_count: u16 = 0,
    shape: u8 = 0,
    text_orientation: u8 = 0,
    flags: u8 = 0,
    reserved: u8 = 0,
};

pub const ra8_translate_det_cfg_t = extern struct {
    map_width: u16 = 0,
    map_height: u16 = 0,
    row_stride: u16 = 0,
    elem_stride: u16 = 0,
    page_width: u16 = 0,
    page_height: u16 = 0,
    text_thresh_bps: u16 = 0,
    bubble_thresh_bps: u16 = 0,
    min_comp_area: u16 = 0,
    box_pad_pct: u16 = 0,
    group_gap_pct: u16 = 0,
    furigana_max_ratio_pct: u16 = 0,
    furigana_max_gap_pct: u16 = 0,
    reading_order: u8 = 0,
    flags: u8 = 0,
    max_components: u16 = 0,
    reserved: [2]u8 = @splat(0),
};

pub const ra8_translate_det_summary_t = extern struct {
    raw_components: u32 = 0,
    dropped_furigana: u32 = 0,
    line_count: u32 = 0,
    bubble_count: u32 = 0,
};

pub const ra8_translate_vocab_header_t = extern struct {
    total_bytes: u32 = 0,
    container_crc32: u32 = 0,
    vocab_size: u32 = 0,
    unk_id: u32 = 0,
    bos_id: u32 = 0,
    eos_id: u32 = 0,
    pad_id: u32 = 0,
    min_normal_score: f32 = 0,
    model_type: u8 = 0,
    flags: u8 = 0,
    reserved: [2]u8 = @splat(0),
};

pub const ra8_translate_marian_header_t = extern struct {
    total_bytes: u32 = 0,
    meta_crc32: u32 = 0,
    payload_crc32: u32 = 0,
    vocab_size: u32 = 0,
    unk_id: u32 = 0,
    bos_id: u32 = 0,
    eos_id: u32 = 0,
    pad_id: u32 = 0,
    shortlist_off: u32 = 0,
    shortlist_bytes: u32 = 0,
    ln_eps: f32 = 0,
    version: u16 = 0,
    model_flags: u16 = 0,
    d_model: u16 = 0,
    d_ff: u16 = 0,
    max_seq_len: u16 = 0,
    nmt_model: u8 = 0,
    num_heads: u8 = 0,
    num_enc_layers: u8 = 0,
    num_dec_layers: u8 = 0,
    reserved: [6]u8 = @splat(0),
};

pub const ra8_translate_marian_stats_t = extern struct {
    weight_bytes_read: u64 = 0,
    generated_tokens: u32 = 0,
    stopped_on_eos: u8 = 0,
    used_helium_mve: u8 = 0,
    reserved: [2]u8 = @splat(0),
};

pub const ra8_widget_paint_t = extern struct {
    user: ?*anyopaque = null,
    fill_rect: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) callconv(.c) void = null,
    draw_text: ?*const fn (?*anyopaque, i32, i32, ?[*:0]const u8, u32, u32) callconv(.c) void = null,
    text_size: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*i32, ?*i32) callconv(.c) void = null,
    draw_text_face: ?*const fn (?*anyopaque, i32, i32, ?[*:0]const u8, u8, u32, u32) callconv(.c) void = null,
    text_size_face: ?*const fn (?*anyopaque, ?[*:0]const u8, u8, ?*i32, ?*i32) callconv(.c) void = null,
    draw_text_style: ?*const fn (?*anyopaque, i32, i32, ?[*:0]const u8, u8, u8, u8, u32, u32) callconv(.c) void = null,
    text_size_style: ?*const fn (?*anyopaque, ?[*:0]const u8, u8, u8, u8, ?*i32, ?*i32) callconv(.c) void = null,
    draw_line: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) callconv(.c) void = null,
    blit: ?*const fn (?*anyopaque, i32, i32, i32, i32, ?[*]const u8, i32, u8) callconv(.c) void = null,
    push_clip: ?*const fn (?*anyopaque, i32, i32, i32, i32) callconv(.c) void = null,
    pop_clip: ?*const fn (?*anyopaque) callconv(.c) void = null,
    fill_rect_alpha: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32, u8) callconv(.c) void = null,
    caps: ?*const anyopaque = null,
};

pub const ra8_translate_overlay_style_t = extern struct {
    fg_color: u32 = 0,
    bg_color: u32 = 0,
    border_color: u32 = 0,
    pad: i16 = 0,
    border_w: i16 = 0,
    line_gap: i16 = 0,
    @"align": u8 = 0,
    face: u8 = 0,
    weight: u8 = 0,
    flags: u8 = 0,
    reserved: [2]u8 = @splat(0),
};

pub const ra8_translate_sidecar_key_t = extern struct {
    chapter_hash: [32]u8 = @splat(0),
    detector_model_version: u32 = 0,
    ocr_model_version: u32 = 0,
    nmt_model_version: u32 = 0,
    glossary_revision: u32 = 0,
    source_lang: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

pub const ra8_translate_sidecar_header_t = extern struct {
    total_bytes: u32 = 0,
    file_crc32: u32 = 0,
    key: ra8_translate_sidecar_key_t = .{},
    page_count: u16 = 0,
    reserved: u16 = 0,
    bubble_count: u32 = 0,
    line_break_count: u32 = 0,
    text_pool_bytes: u32 = 0,
};

pub const ra8_translate_job_chapter_t = extern struct {
    sidecar_key: ra8_translate_sidecar_key_t = .{},
    title_id: u32 = 0,
    chapter_order: u32 = 0,
    page_count: u16 = 0,
    lang_hint: u8 = 0,
    unread: u8 = 0,
    trigger: u8 = 0,
    reserved0: [3]u8 = @splat(0),
};

pub const ra8_translate_job_policy_t = extern struct {
    battery_min_pct: u8 = 0,
    battery_hysteresis_pct: u8 = 0,
    nmt_batch_max: u8 = 0,
    yield_to_reader: u8 = 0,
    yield_to_display: u8 = 0,
    reserved0: [3]u8 = @splat(0),
    overlay_style: ra8_translate_overlay_style_t = .{},
};

pub const ra8_translate_job_env_t = extern struct {
    battery_pct: u8 = 0,
    charging: u8 = 0,
    reader_active: u8 = 0,
    display_busy: u8 = 0,
};

pub const ra8_translate_job_ocr_bubble_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
    shape: u8 = 0,
    text_orientation: u8 = 0,
    corner_radius: u16 = 0,
    reading_order: u16 = 0,
    ocr_confidence_bps: u16 = 0,
    source_off: u32 = 0,
    source_len: u32 = 0,
};

pub const ra8_translate_job_span_t = extern struct {
    off: u32 = 0,
    len: u32 = 0,
};

pub const ra8_translate_job_status_t = extern struct {
    active_title_id: u32 = 0,
    active_chapter_order: u32 = 0,
    checkpoint_seq: u32 = 0,
    queued_count: u16 = 0,
    page_count: u16 = 0,
    pages_ocr_done: u16 = 0,
    pages_translated_done: u16 = 0,
    last_error: u16 = 0,
    state: u8 = 0,
    stage: u8 = 0,
    pause_reason: u8 = 0,
    resolved_lang: u8 = 0,
    has_active: u8 = 0,
    reserved0: [5]u8 = @splat(0),
};

pub const ra8_translate_job_hooks_t = extern struct {
    user: ?*anyopaque = null,
    paint: ?*const ra8_widget_paint_t = null,
    ocr_page: ?*const fn (?*anyopaque, ?*const ra8_translate_job_chapter_t, u16, u16, ?*u16, ?*u16, ?[*]ra8_translate_job_ocr_bubble_t, ?*u16, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t = null,
    translate_term: ?*const fn (?*anyopaque, u8, ?[*]const u8, usize, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t = null,
    translate_batch: ?*const fn (?*anyopaque, u8, ?[*]const u8, usize, ?[*]const ra8_translate_job_span_t, u16, ?[*]u8, usize, ?[*]ra8_translate_job_span_t) callconv(.c) ra8_err_t = null,
    load_glossary: ?*const fn (?*anyopaque, u32, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t = null,
    save_checkpoint: ?*const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) ra8_err_t = null,
    commit_chapter: ?*const fn (?*anyopaque, ?*const ra8_translate_job_chapter_t, ?[*]const u8, usize, ?[*]const u8, usize) callconv(.c) ra8_err_t = null,
};

comptime {
    if (@sizeOf(ra8_translate_det_cfg_t) != 32) @compileError("det_cfg size mismatch");
    if (@sizeOf(ra8_translate_det_bubble_t) != 20) @compileError("det_bubble size mismatch");
    if (@sizeOf(ra8_translate_det_summary_t) != 16) @compileError("det_summary size mismatch");
    if (@sizeOf(ra8_translate_ctc_charset_header_t) != 32) @compileError("ctc_hdr size mismatch");
    if (@sizeOf(ra8_translate_ctc_decode_cfg_t) != 16) @compileError("ctc_cfg size mismatch");
    if (@sizeOf(ra8_translate_det_line_t) != 16) @compileError("det_line size mismatch");
    if (@sizeOf(ra8_translate_vocab_header_t) != 36) @compileError("vocab_hdr size mismatch");
    if (@sizeOf(ra8_translate_marian_header_t) != 64) @compileError("marian_hdr size mismatch");
    if (@sizeOf(ra8_translate_sidecar_key_t) != 52) @compileError("sidecar_key size mismatch");
    if (@sizeOf(ra8_translate_sidecar_header_t) != 76) @compileError("sidecar_hdr size mismatch");
    if (@sizeOf(ra8_translate_job_chapter_t) != 68) @compileError("job_chapter size mismatch");
    if (@sizeOf(ra8_translate_job_policy_t) != 32) @compileError("job_policy size mismatch");
    if (@sizeOf(ra8_translate_job_env_t) != 4) @compileError("job_env size mismatch");
    if (@sizeOf(ra8_translate_job_ocr_bubble_t) != 24) @compileError("job_ocr_bubble size mismatch");
    if (@sizeOf(ra8_translate_job_span_t) != 8) @compileError("job_span size mismatch");
    if (@sizeOf(ra8_translate_job_status_t) != 32) @compileError("job_status size mismatch");
    if (@sizeOf(ra8_translate_ctc_result_t) != 24) @compileError("ctc_res size mismatch");
    if (@sizeOf(ra8_translate_marian_stats_t) != 16) @compileError("marian_stats size mismatch");
    if (@sizeOf(ra8_translate_overlay_style_t) != 24) @compileError("overlay_style size mismatch");
    if (@sizeOf(ra8_translate_job_hooks_t) != @sizeOf(?*anyopaque) * 8) @compileError("job_hooks size mismatch");
}
