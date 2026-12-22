//! Pure-Zig structs, constants, and library externs for ereader_ui.

pub const k_ra8_ok: u32 = 0;

pub const k_panel_width_px: u16 = 1024;
pub const k_panel_height_px: u16 = 600;
pub const k_er_fb_w: u16 = k_panel_width_px;
pub const k_er_fb_h: u16 = k_panel_height_px;
pub const k_er_settle_ms: u32 = 500;
pub const k_er_frame_ms: u32 = 25;
pub const k_er_led_every: u32 = 16;

pub const k_er_paper: u32 = 0xFFFFFF;
pub const k_er_ink: u32 = 0x000000;
pub const k_er_ink_muted: u32 = 0x555555;
pub const k_er_rule: u32 = 0xAAAAAA;
pub const k_er_rule_soft: u32 = 0xCCCCCC;
pub const k_er_fill: u32 = 0xDDDDDD;
pub const k_er_fill_deep: u32 = 0x888888;

pub const k_er_statusbar_h: i32 = 64;
pub const k_er_footer_h: i32 = 56;
pub const k_er_nav_h: i32 = 88;
pub const k_er_toolbar_h: i32 = 72;
pub const k_er_margin_x: i32 = 64;
pub const k_er_pad_ui: i32 = 32;
pub const k_er_body_gap: i32 = 24;
pub const k_er_line_h: i32 = 26;
pub const k_er_glyph_w: i32 = 8;
pub const k_er_glyph_h: i32 = 16;
pub const k_er_text_inset_y: i32 = 24;
pub const k_er_text_pad: i32 = 6;
pub const k_er_hair: i32 = 1;
pub const k_er_border_w: i16 = 2;
pub const k_er_progress_h: i32 = 6;
pub const k_er_progress_gap: i32 = 12;
pub const k_er_blank_lines: i32 = 2;
pub const k_er_grid_cols: u8 = 2;
pub const k_er_grid_gap: i16 = 28;
pub const k_er_tile_gap: i16 = 8;
pub const k_er_card_label_h: i16 = 20;
pub const k_er_card_bar_h: i16 = 8;
pub const k_er_count_w: i16 = 200;

pub const k_er_page_current: i32 = 12;
pub const k_er_page_total: i32 = 248;
pub const k_er_pct_full: i32 = 100;
pub const k_er_max_nodes: usize = 64;

pub const k_er_screen_library: u16 = 1;
pub const k_er_screen_reading: u16 = 2;
pub const k_er_screen_keyboard: u16 = 3;

pub const k_er_act_none: u16 = 0;
pub const k_er_act_open_book: u16 = 1;
pub const k_er_act_nav: u16 = 2;
pub const k_er_act_search: u16 = 3;
pub const k_er_act_key_base: u16 = 100;

pub const k_er_touch_channel: u8 = 0;
pub const k_er_touch_max_points: u8 = 1;
pub const k_ra8_touch_irq_pin_unset: u8 = 32;

pub const k_er_nag_h: i32 = 72;
pub const k_er_nag_margin: i32 = 24;
pub const k_er_nag_top: i32 = 96;
pub const k_er_nag_text_dx: i32 = 28;
pub const k_er_nag_text_dy: i32 = 28;
pub const k_er_nag_dec_max: usize = 4;
pub const k_er_nag_dec_ten: u8 = 10;
pub const k_er_nag_line_max: usize = 48;
pub const k_er_batt_every: u32 = 40;

pub const k_er_nag_low_bg: u32 = 0x555555;
pub const k_er_nag_crit_bg: u32 = 0x000000;
pub const k_er_nag_text: u32 = 0xFFFFFF;

pub const k_er_max_targets: usize = 32;
pub const k_er_back_w: i32 = 240;
pub const k_er_page_back_cap: usize = 16;

pub const k_er_font_cap: usize = 512 * 1024;
pub const k_er_reflow_px: u16 = 22;
pub const k_er_spi_chan: u8 = 0;
pub const k_er_reflow_ink: u32 = 0xFF101010;
pub const k_er_reflow_link: u32 = 0xFF2A52BE;
pub const k_er_img_arena: usize = 2 * 1024 * 1024;
pub const k_er_glyph_cell_px: usize = 64;
pub const k_er_glyph_cell_bytes: usize = k_er_glyph_cell_px * k_er_glyph_cell_px;
pub const k_er_glyph_cells: usize = 256;
pub const k_er_glyph_buckets: usize = 512;

pub const k_er_fig_gray8_cap: usize = 512 * 1024;
pub const k_er_zoom_strip_rows: usize = 16;
pub const k_er_zoom_scale_max: u8 = 4;
pub const k_er_fig_dim_half: u32 = 2;
pub const k_er_chapter_none: u32 = 0xFFFFFFFF;
pub const k_er_clean_every: u16 = 8;

pub const k_ra8_board_led_blue: u8 = 0;
pub const k_ra8_board_led_red: u8 = 2;
pub const k_ra8_board_sw1: u8 = 0;
pub const k_ra8_board_sw2: u8 = 1;
pub const k_ra8_board_bringup_led1: u32 = 1;
pub const k_ra8_board_bringup_led3: u32 = 4;
pub const k_ra8_board_pmod2_spi_sck: u16 = 1537;
pub const k_ra8_board_pmod2_spi_cipo: u16 = 1538;
pub const k_ra8_board_pmod2_spi_copi: u16 = 1539;
pub const k_ra8_board_pmod2_spi_cs: u16 = 1540;
pub const k_ra8_clock_id_pclka: u8 = 3;
pub const k_ra8_pin_none: u16 = 65535;
pub const k_ra8_level_low: u8 = 0;
pub const k_ra8_level_high: u8 = 1;

pub const k_display_pixfmt_rgb565: u8 = 0;
pub const k_display_pixfmt_rgb888: u8 = 1;
pub const k_display_refresh_fast: u8 = 0;
pub const k_display_refresh_quality: u8 = 1;
pub const k_display_policy_fast_clean: u8 = 2;
pub const k_display_event_open: u8 = 0;
pub const k_display_event_turn: u8 = 1;
pub const k_display_event_chapter: u8 = 2;

pub const k_ra8_gfx_format_rgb565: u8 = 2;
pub const k_ra8_gfx_format_rgb888: u8 = 3;
pub const k_ra8_err_invalid_arg: u32 = 1;
pub const k_ra8_err_not_supported: u32 = 7;

pub const k_ra8_box_none: i16 = -1;
pub const k_ra8_box_no_colour: u32 = 0;
pub const k_ra8_box_stack_v: u8 = 0;
pub const k_ra8_box_stack_h: u8 = 1;
pub const k_ra8_box_grid: u8 = 2;
pub const k_ra8_box_leaf: u8 = 3;
pub const k_ra8_widget_axis_col: u8 = 0;
pub const k_ra8_widget_refresh_quality: u8 = 2;

pub const k_ra8_kbd_layer_numbers: u8 = 1;
pub const k_ra8_kbd_layer_symbols: u8 = 2;
pub const k_ra8_kbd_key_char: u8 = 0;
pub const k_ra8_kbd_key_space: u8 = 1;
pub const k_ra8_kbd_key_backspace: u8 = 2;
pub const k_ra8_kbd_key_enter: u8 = 3;
pub const k_ra8_kbd_key_shift: u8 = 4;
pub const k_ra8_kbd_key_layer: u8 = 5;
pub const k_ra8_kbd_text_max: u32 = 64;

pub const k_ra8_batt_nag_none: u8 = 0;
pub const k_ra8_batt_nag_critical: u8 = 2;
pub const k_ra8_batt_low_pct: u8 = 20;
pub const k_ra8_batt_rearm_margin: u8 = 3;
pub const k_ra8_fuelgauge_default_addr_7b: u8 = 54;

pub const k_reflow_href_empty: u8 = 0;
pub const k_reflow_href_fragment: u8 = 1;
pub const k_reflow_href_chapter: u8 = 2;
pub const k_reflow_href_chapter_fragment: u8 = 3;

pub const k_zoom_scale_min: u8 = 1;
pub const k_zoom_refresh_fast: u8 = 0;
pub const k_zoom_policy_responsive: u8 = 0;
pub const k_zoom_popup_act_none: u8 = 0;
pub const k_zoom_popup_act_redrawn: u8 = 1;
pub const k_zoom_popup_act_closed: u8 = 2;

pub const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

pub const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const GlcdcTiming = extern struct {
    h_active: u16 = 1024,
    h_front: u16 = 160,
    h_back: u16 = 160,
    h_sync: u16 = 4,
    v_active: u16 = 600,
    v_front: u16 = 12,
    v_back: u16 = 23,
    v_sync: u16 = 3,
};

pub const DisplayCfg = extern struct {
    iface: *const anyopaque,
    framebuffer: *anyopaque,
    framebuffer_bytes: u32,
    width_px: u16,
    height_px: u16,
    pixfmt: u8,
    panel_timing: ?*const anyopaque,
};

pub const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};

pub const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const DisplayPolicy = extern struct {
    kind: u8 = 0,
    clean_every: u16 = 0,
    turns_since_clean: u16 = 0,
};

pub const DisplayPolicyDecision = extern struct {
    hint: u8 = 0,
    full_update: bool = false,
};

pub const GfxSurface = extern struct {
    pixels: ?*anyopaque,
    w: u16,
    h: u16,
    stride_bytes: u32,
    fmt: u8,
};

pub const Ra8UiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const Ra8UiTarget = extern struct {
    rect: Ra8UiRect = .{},
    action_id: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8UiNav = extern struct {
    stack: [8]u16 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
    depth: u8 = 0,
    reserved: [3]u8 = .{ 0, 0, 0 },
};

pub const Ra8Box = extern struct {
    kind: u8 = 0,
    grid_cols: u8 = 0,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = 0,
    first_child: i32 = 0,
    next: i32 = 0,
    rect: Ra8UiRect = .{},
};

pub const Ra8BoxTree = extern struct {
    nodes: ?[*]Ra8Box = null,
    cap: u16 = 0,
    count: u16 = 0,
};

pub const Ra8WidgetEvent = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    button_id: u16 = 0,
    x: i32 = 0,
    y: i32 = 0,
};

pub const Ra8WidgetVtable = extern struct {
    measure: ?*const fn (w: *Ra8Widget, avail_w: i32, avail_h: i32, out_w: *i32, out_h: *i32) callconv(.c) void = null,
    render: ?*const fn (w: *Ra8Widget) callconv(.c) void = null,
    on_input: ?*const fn (w: *Ra8Widget, ev: *const Ra8WidgetEvent) callconv(.c) bool = null,
};

pub const Ra8Widget = extern struct {
    vt: ?*const Ra8WidgetVtable = null,
    ctx: ?*anyopaque = null,
    rect: Ra8UiRect = .{},
    fixed: i16 = 0,
    flex: u16 = 0,
    action_id: u16 = 0,
    refresh: u8 = 0,
    visible: bool = false,
    dirty: bool = false,
};

pub const Ra8AppVtable = extern struct {
    init: ?*const fn (a: *Ra8App) callconv(.c) u32 = null,
    on_enter: ?*const fn (a: *Ra8App) callconv(.c) void = null,
    tick: ?*const fn (a: *Ra8App) callconv(.c) void = null,
    render: ?*const fn (a: *const Ra8App) callconv(.c) void = null,
    on_input: ?*const fn (a: *Ra8App, ev: *const Ra8WidgetEvent) callconv(.c) bool = null,
    on_leave: ?*const fn (a: *Ra8App) callconv(.c) void = null,
    deinit: ?*const fn (a: *Ra8App) callconv(.c) void = null,
};

pub const Ra8App = extern struct {
    vt: ?*const Ra8AppVtable = null,
    ctx: ?*anyopaque = null,
    id: u16 = 0,
    name: ?[*:0]const u8 = null,
    removable: bool = false,
    initialized: bool = false,
};

pub const Ra8AppRegistry = extern struct {
    apps: ?[*]?*Ra8App = null,
    cap: u16 = 0,
    count: u16 = 0,
    active: i16 = 0,
};

pub const Ra8KbdKey = extern struct {
    rect: Ra8UiRect = .{},
    ch_lower: u8 = 0,
    ch_upper: u8 = 0,
    kind: u8 = 0,
    aux: u8 = 0,
};

pub const Ra8KbdLayout = extern struct {
    keys: [40]Ra8KbdKey = @splat(.{}),
    count: u8 = 0,
    shift: bool = false,
    layer: u8 = 0,
    frame: Ra8UiRect = .{},
};

pub const Ra8KbdText = extern struct {
    buf: [64]u8 = @splat(0),
    len: u8 = 0,
    committed: bool = false,
};

pub const Ra8BattMonitor = extern struct {
    low_raised: bool = false,
    critical_raised: bool = false,
};

pub const Ra8I2cBusOps = extern struct {
    write: ?*const anyopaque = null,
    read: ?*const anyopaque = null,
    transfer: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoI2cBus = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FuelgaugeCfg = extern struct {
    bus: Ra8I2cBusOps = .{},
    target_7b: u8 = 0,
};

pub const Ra8FuelgaugeState = extern struct {
    vcell_mv: u16 = 0,
    crate_raw: i16 = 0,
    soc_pct: u8 = 0,
    charging: bool = false,
};

pub const Ra8Fuelgauge = extern struct {
    bus: Ra8I2cBusOps = .{},
    target_7b: u8 = 0,
    opened: bool = false,
};

pub const Ra8TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

pub const Ra8BoardTouchCfg = extern struct {
    max_points: u8 = 1,
    irq_pin: u8 = 32,
};

pub const Ra8PinInterface = extern struct {
    output_init: ?*const anyopaque = null,
    input_init: ?*const anyopaque = null,
    write: ?*const anyopaque = null,
    read: ?*const fn (ctx: ?*anyopaque, pin: u16, out_level: *u8) callconv(.c) u32 = null,
    toggle: ?*const anyopaque = null,
    release: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8SdfontCfg = extern struct {
    spi_channel: u8 = 0,
    sck: u16 = 0,
    cipo: u16 = 0,
    copi: u16 = 0,
    cs: u16 = 0,
    pclka_hz: u32 = 0,
    filename: ?[*:0]const u8 = null,
    provision_blob: ?[*]const u8 = null,
    provision_len: u32 = 0,
};

pub const Ra8ImgArena = extern struct {
    base: ?*anyopaque = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub const KeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const Ra8GlyphKey = extern struct {
    glyph_id: u32 = 0,
    face_id: u16 = 0,
    size_px: u16 = 0,
    mode: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8GlyphDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const Ra8GlyphAtlas = extern struct {
    opaque_bytes: [104]u8 align(4) = @splat(0),
};

pub const ReflowGlyphAtlasStorage = extern struct {
    cell_mem: [*]u8,
    cell_bytes: u32,
    cell_count: u32,
    meta: [*]KeycacheCell,
    keys: [*]Ra8GlyphKey,
    dims: [*]Ra8GlyphDims,
    buckets: [*]i32,
    bucket_count: u32,
};

pub const ReflowToken = extern struct {
    kind: u8 = 0,
    tag: u8 = 0,
    style: u8 = 0,
    reserved: u8 = 0,
    text_off: u32 = 0,
    text_len: u32 = 0,
    color: u32 = 0,
    css_font_px: u16 = 0,
    reserved16: u16 = 0,
};

pub const ReflowGlyph = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    cp: i32 = 0,
    color: u32 = 0,
    font_px: u16 = 0,
    style: u8 = 0,
    reserved: u8 = 0,
};

pub const ReflowPage = extern struct {
    glyph_first: u32 = 0,
    glyph_count: u32 = 0,
};

pub const ReflowImageBox = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
    src_off: u32 = 0,
    src_len: u32 = 0,
    page_index: u32 = 0,
    reserved: u32 = 0,
};

pub const ReflowLinkTarget = extern struct {
    href_off: u32 = 0,
    href_len: u32 = 0,
};

pub const ReflowLinkRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
    target: u32 = 0,
    page_index: u32 = 0,
};

pub const ReflowAnchor = extern struct {
    id_off: u32 = 0,
    id_len: u32 = 0,
    page_index: u32 = 0,
    y: i32 = 0,
};

pub const ReflowFace = extern struct {
    blob: ?[*]const u8 = null,
    len: usize = 0,
    css_face_idx: u8 = 0,
    pad8: [7]u8 = .{ 0, 0, 0, 0, 0, 0, 0 },
};

pub const ReflowImageLoaderFn = ?*const fn (
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: u32,
    out_bytes: *?[*]const u8,
    out_len: *usize,
) callconv(.c) u32;

pub const Reflow = extern struct {
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    font_px: u16 = 0,
    reserved16: u16 = 0,
    body_color: u32 = 0,
    link_color: u32 = 0,
    font_data: ?[*]const u8 = null,
    font_len: usize = 0,
    faces: [8]ReflowFace = @splat(.{}),
    face_count: u8 = 0,
    xhtml_buf: ?[*]const u8 = null,
    xhtml_len: usize = 0,
    tokens: [4096]ReflowToken = @splat(.{}),
    token_count: u32 = 0,
    text_pool: [65536]u8 = @splat(0),
    text_pool_used: u32 = 0,
    glyphs: [32768]ReflowGlyph = @splat(.{}),
    glyph_count: u32 = 0,
    pages: [256]ReflowPage = @splat(.{}),
    page_count: u32 = 0,
    img_loader: ReflowImageLoaderFn = null,
    img_loader_ctx: ?*anyopaque = null,
    img_arena: ?*Ra8ImgArena = null,
    css_loader: ?*const anyopaque = null,
    css_loader_ctx: ?*anyopaque = null,
    image_boxes: [64]ReflowImageBox = @splat(.{}),
    image_box_count: u32 = 0,
    link_targets: [255]ReflowLinkTarget = @splat(.{}),
    link_target_count: u32 = 0,
    link_rects: [512]ReflowLinkRect = @splat(.{}),
    link_rect_count: u32 = 0,
    anchors: [256]ReflowAnchor = @splat(.{}),
    anchor_count: u32 = 0,
    css_opaque: [10952]u8 align(4) = @splat(0),
    glyph_atlas: ?*anyopaque = null,
    in_use: u8 = 0,
    reserved8: [3]u8 = .{ 0, 0, 0 },
};

pub const ZoomSource = extern struct {
    read: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    width: u32 = 0,
    height: u32 = 0,
};

pub const ZoomScratch = extern struct {
    row: ?[*]u8 = null,
    row_cap: u32 = 0,
    strip: ?[*]u8 = null,
    strip_cap: u32 = 0,
    @"packed": ?[*]u8 = null,
    packed_cap: u32 = 0,
};

pub const ZoomPresent = extern struct {
    rect: Ra8UiRect = .{},
    refresh: u8 = 0,
    present: bool = false,
};

pub const ZoomMemSrc = extern struct {
    pixels: ?[*]const u8 = null,
    width: u32 = 0,
    height: u32 = 0,
    stride: u32 = 0,
};

pub const ZoomView = extern struct {
    src: ZoomSource = .{},
    scratch: ZoomScratch = .{},
    dst: Ra8UiRect = .{},
    anchor_x: i32 = 0,
    anchor_y: i32 = 0,
    last_input_ms: u32 = 0,
    settle_ms: u16 = 0,
    strip_rows: u16 = 0,
    scale: u8 = 0,
    scale_max: u8 = 0,
    policy: u8 = 0,
    pending_kind: u8 = 0,
    pending: bool = false,
    settle_armed: bool = false,
    active: bool = false,
    tone: ?*const anyopaque = null,
};

pub const ZoomPopupCfg = extern struct {
    src: ZoomSource = .{},
    scratch: ZoomScratch = .{},
    fb_w: u16 = 0,
    fb_h: u16 = 0,
    bar_h: u16 = 0,
    close_w: u16 = 0,
    edge_band: u16 = 0,
    scale: u8 = 0,
    scale_max: u8 = 0,
    policy: u8 = 0,
    settle_ms: u16 = 0,
    focus_x: i32 = 0,
    focus_y: i32 = 0,
    tone: ?*const anyopaque = null,
};

pub const ZoomPopup = extern struct {
    view: ZoomView = .{},
    fb_w: u16 = 0,
    fb_h: u16 = 0,
    bar_h: u16 = 0,
    close_w: u16 = 0,
    edge_band: u16 = 0,
    chrome_dirty: bool = false,
    active: bool = false,
};

comptime {
    if (@sizeOf(Reflow) != 836512) @compileError("Reflow size");
    if (@sizeOf(ZoomPopup) != 96) @compileError("ZoomPopup size");
    if (@offsetOf(ZoomPopup, "active") != 95) @compileError("ZoomPopup.active");
    if (@sizeOf(ZoomView) != 84) @compileError("ZoomView size");
    if (@offsetOf(ZoomView, "scale") != 72) @compileError("ZoomView.scale");
    if (@sizeOf(ZoomPopupCfg) != 68) @compileError("ZoomPopupCfg size");
    if (@sizeOf(ZoomPresent) != 20) @compileError("ZoomPresent size");
    if (@sizeOf(Ra8Box) != 48) @compileError("Ra8Box size");
    if (@sizeOf(Ra8KbdLayout) != 820) @compileError("Ra8KbdLayout size");
    if (@sizeOf(Ra8KbdText) != 66) @compileError("Ra8KbdText size");
    if (@sizeOf(Ra8ImgArena) != 20) @compileError("Ra8ImgArena size");
    if (@sizeOf(Ra8GlyphAtlas) != 104) @compileError("Ra8GlyphAtlas size");
    if (@sizeOf(ReflowGlyphAtlasStorage) != 32) @compileError("ReflowGlyphAtlasStorage size");
    if (@sizeOf(DisplayPolicy) != 6) @compileError("DisplayPolicy size");
    if (@sizeOf(DisplayPolicyDecision) != 2) @compileError("DisplayPolicyDecision size");
    if (@sizeOf(Ra8App) != 20) @compileError("Ra8App size");
    if (@sizeOf(Ra8Widget) != 36) @compileError("Ra8Widget size");
    if (@sizeOf(Ra8Fuelgauge) != 20) @compileError("Ra8Fuelgauge size");
    if (@sizeOf(Ra8SdfontCfg) != 28) @compileError("Ra8SdfontCfg size");
}

pub extern const k_display_backend_lcd_ra8_glcdc: anyopaque;
pub extern const fw_gfx_font_8x16: anyopaque;
pub extern const g_ra8_font_literata_latin1: [1]u8;
pub extern const g_ra8_font_literata_latin1_len: c_uint;

pub extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
pub extern fn ra8_board_led_on(led: u8) u32;
pub extern fn ra8_board_led_toggle(led: u8) u32;
pub extern fn ra8_board_touch_open(cfg: *const Ra8BoardTouchCfg) u32;
pub extern fn ra8_board_sw_init(sw: u8) u32;
pub extern fn ra8_board_sw_pin(sw: u8, out_pin: *u16) u32;
pub extern fn ra8_pin_interface_default() *const Ra8PinInterface;
pub inline fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cgc_get_clock_hz(id, out_hz));
}
pub inline fn ra8_sdramc_init() u32 {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
pub extern fn ra8_time_ms() u32;
pub extern fn ra8_delay_ms(ms: u32) void;
pub inline fn ra8_touch_read(out_points: [*]Ra8TouchPoint, max_count: u8, got_count: *u8) u32 {
    const Abi = struct {
        extern fn ra8_touch_read(out_points: [*]Ra8TouchPoint, max_count: u8, got_count: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_touch_read(out_points, max_count, got_count));
}

pub inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_init(cfg, out_handle));
}
pub inline fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) u32 {
    const Abi = struct {
        extern fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_framebuffer(d, out));
}
pub inline fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) u32 {
    const Abi = struct {
        extern fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_flush(d, rect, hint));
}
pub extern fn display_full_rect(d: *const anyopaque) DisplayRect;
pub inline fn display_policy_init(p: *DisplayPolicy, kind: u8, clean_every: u16) u32 {
    const Abi = struct {
        extern fn display_policy_init(p: *DisplayPolicy, kind: u8, clean_every: u16) callconv(.c) u16;
    };
    return @intCast(Abi.display_policy_init(p, kind, clean_every));
}
pub inline fn display_policy_decide(p: *DisplayPolicy, event: u8, out: *DisplayPolicyDecision) u32 {
    const Abi = struct {
        extern fn display_policy_decide(p: *DisplayPolicy, event: u8, out: *DisplayPolicyDecision) callconv(.c) u16;
    };
    return @intCast(Abi.display_policy_decide(p, event, out));
}
pub inline fn display_policy_full_rect(w: u16, h: u16, out: *DisplayRect) u32 {
    const Abi = struct {
        extern fn display_policy_full_rect(w: u16, h: u16, out: *DisplayRect) callconv(.c) u16;
    };
    return @intCast(Abi.display_policy_full_rect(w, h, out));
}

pub inline fn fw_gfx_init_surface(s: *const GfxSurface) u32 {
    const Abi = struct {
        extern fn fw_gfx_init_surface(s: *const GfxSurface) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init_surface(s));
}
pub inline fn fw_gfx_clear(color: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
pub inline fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) u32 {
    const Abi = struct {
        extern fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_set_clip(x, y, w, h));
}
pub inline fn fw_gfx_reset_clip() u32 {
    const Abi = struct {
        extern fn fw_gfx_reset_clip() callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_reset_clip());
}
pub inline fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_line(x0, y0, x1, y1, color));
}
pub inline fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) u32 {
    const Abi = struct {
        extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_rect(x, y, w, h, color, filled));
}
pub inline fn fw_gfx_circle(cx: i32, cy: i32, r: i32, color: u32, filled: bool) u32 {
    const Abi = struct {
        extern fn fw_gfx_circle(cx: i32, cy: i32, r: i32, color: u32, filled: bool) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_circle(cx, cy, r, color, filled));
}
pub inline fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_out(x, y, str, font, fg, bg));
}
pub inline fn fw_gfx_text_size(str: [*:0]const u8, font: *const anyopaque, out_w: *u32, out_h: *u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_text_size(str: [*:0]const u8, font: *const anyopaque, out_w: *u32, out_h: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_size(str, font, out_w, out_h));
}

pub extern fn fw_ui_rect_contains(r: *const Ra8UiRect, px: i32, py: i32) bool;
pub inline fn fw_ui_hit_test(targets: [*]const Ra8UiTarget, count: u16, px: i32, py: i32, out_action: *u16, out_hit: *bool) u32 {
    const Abi = struct {
        extern fn fw_ui_hit_test(targets: [*]const Ra8UiTarget, count: u16, px: i32, py: i32, out_action: *u16, out_hit: *bool) callconv(.c) u16;
    };
    return @intCast(Abi.fw_ui_hit_test(targets, count, px, py, out_action, out_hit));
}
pub inline fn fw_ui_nav_init(nav: *Ra8UiNav, root_screen: u16) u32 {
    const Abi = struct {
        extern fn fw_ui_nav_init(nav: *Ra8UiNav, root_screen: u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_ui_nav_init(nav, root_screen));
}
pub inline fn fw_ui_nav_push(nav: *Ra8UiNav, screen: u16) u32 {
    const Abi = struct {
        extern fn fw_ui_nav_push(nav: *Ra8UiNav, screen: u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_ui_nav_push(nav, screen));
}
pub inline fn fw_ui_nav_pop(nav: *Ra8UiNav, out_screen: *u16) u32 {
    const Abi = struct {
        extern fn fw_ui_nav_pop(nav: *Ra8UiNav, out_screen: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_ui_nav_pop(nav, out_screen));
}
pub inline fn fw_ui_nav_top(nav: *const Ra8UiNav, out_screen: *u16) u32 {
    const Abi = struct {
        extern fn fw_ui_nav_top(nav: *const Ra8UiNav, out_screen: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_ui_nav_top(nav, out_screen));
}

pub extern fn fw_box_tree_init(tree: *Ra8BoxTree, storage: [*]Ra8Box, cap: u16) u32;
pub extern fn fw_box_add(tree: *Ra8BoxTree, parent: i16, node: *const Ra8Box) i16;
pub extern fn fw_box_layout(tree: *Ra8BoxTree, root: i16, frame: *const Ra8UiRect) u32;

pub inline fn fw_widget_layout_stack(widgets: [*]Ra8Widget, count: u16, frame: *const Ra8UiRect, axis: u8, gap: i16, pad: i16, box_scratch: [*]Ra8Box, box_cap: u16) u32 {
    const Abi = struct {
        extern fn fw_widget_layout_stack(widgets: [*]Ra8Widget, count: u16, frame: *const Ra8UiRect, axis: u8, gap: i16, pad: i16, box_scratch: [*]Ra8Box, box_cap: u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_widget_layout_stack(widgets, count, frame, axis, gap, pad, box_scratch, box_cap));
}
pub inline fn fw_widget_invalidate(w: *Ra8Widget, refresh: u8) u32 {
    const Abi = struct {
        extern fn fw_widget_invalidate(w: *Ra8Widget, refresh: u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_widget_invalidate(w, refresh));
}
pub inline fn fw_widget_render_dirty(widgets: [*]Ra8Widget, count: u16) u32 {
    const Abi = struct {
        extern fn fw_widget_render_dirty(widgets: [*]Ra8Widget, count: u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_widget_render_dirty(widgets, count));
}

pub inline fn fw_app_registry_init(reg: *Ra8AppRegistry, storage: [*]?*Ra8App, cap: u16) u32 {
    const Abi = struct {
        extern fn fw_app_registry_init(reg: *Ra8AppRegistry, storage: [*]?*Ra8App, cap: u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_app_registry_init(reg, storage, cap));
}
pub inline fn fw_app_register(reg: *Ra8AppRegistry, app: *Ra8App) u32 {
    const Abi = struct {
        extern fn fw_app_register(reg: *Ra8AppRegistry, app: *Ra8App) callconv(.c) u16;
    };
    return @intCast(Abi.fw_app_register(reg, app));
}
pub inline fn fw_app_launch(reg: *Ra8AppRegistry, id: u16) u32 {
    const Abi = struct {
        extern fn fw_app_launch(reg: *Ra8AppRegistry, id: u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_app_launch(reg, id));
}
pub inline fn fw_app_render(reg: *Ra8AppRegistry) u32 {
    const Abi = struct {
        extern fn fw_app_render(reg: *Ra8AppRegistry) callconv(.c) u16;
    };
    return @intCast(Abi.fw_app_render(reg));
}

pub inline fn ra8_kbd_layout_init(kb: *Ra8KbdLayout, frame: *const Ra8UiRect) u32 {
    const Abi = struct {
        extern fn ra8_kbd_layout_init(kb: *Ra8KbdLayout, frame: *const Ra8UiRect) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_kbd_layout_init(kb, frame));
}
pub extern fn ra8_kbd_key_glyph(kb: *const Ra8KbdLayout, key_idx: u8) u8;
pub inline fn ra8_kbd_text_init(t: *Ra8KbdText) u32 {
    const Abi = struct {
        extern fn ra8_kbd_text_init(t: *Ra8KbdText) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_kbd_text_init(t));
}
pub inline fn ra8_kbd_apply(t: *Ra8KbdText, kb: *Ra8KbdLayout, key_idx: u8) u32 {
    const Abi = struct {
        extern fn ra8_kbd_apply(t: *Ra8KbdText, kb: *Ra8KbdLayout, key_idx: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_kbd_apply(t, kb, key_idx));
}

pub inline fn fw_batt_monitor_init(mon: *Ra8BattMonitor) u32 {
    const Abi = struct {
        extern fn fw_batt_monitor_init(mon: *Ra8BattMonitor) callconv(.c) u16;
    };
    return @intCast(Abi.fw_batt_monitor_init(mon));
}
pub inline fn fw_batt_update(mon: *Ra8BattMonitor, soc_pct: u8, charging: bool, out_nag: *u8) u32 {
    const Abi = struct {
        extern fn fw_batt_update(mon: *Ra8BattMonitor, soc_pct: u8, charging: bool, out_nag: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_batt_update(mon, soc_pct, charging, out_nag));
}
pub inline fn ra8_io_i2c_bus_bind_i3c(bus: *Ra8IoI2cBus, channel: u8) u32 {
    const Abi = struct {
        extern fn ra8_io_i2c_bus_bind_i3c(bus: *Ra8IoI2cBus, channel: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_i2c_bus_bind_i3c(bus, channel));
}
pub inline fn ra8_io_i2c_bus_as_ops(bus: *const Ra8IoI2cBus, out: *Ra8I2cBusOps) u32 {
    const Abi = struct {
        extern fn ra8_io_i2c_bus_as_ops(bus: *const Ra8IoI2cBus, out: *Ra8I2cBusOps) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_i2c_bus_as_ops(bus, out));
}
pub inline fn ra8_fuelgauge_open(fg: *Ra8Fuelgauge, cfg: *const Ra8FuelgaugeCfg) u32 {
    const Abi = struct {
        extern fn ra8_fuelgauge_open(fg: *Ra8Fuelgauge, cfg: *const Ra8FuelgaugeCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fuelgauge_open(fg, cfg));
}
pub inline fn ra8_fuelgauge_read(fg: *Ra8Fuelgauge, out: *Ra8FuelgaugeState) u32 {
    const Abi = struct {
        extern fn ra8_fuelgauge_read(fg: *Ra8Fuelgauge, out: *Ra8FuelgaugeState) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fuelgauge_read(fg, out));
}
pub inline fn ra8_sdfont_load(cfg: *const Ra8SdfontCfg, buf: [*]u8, cap: u32, out_len: *u32, out_source: ?*u8) u32 {
    const Abi = struct {
        extern fn ra8_sdfont_load(cfg: *const Ra8SdfontCfg, buf: [*]u8, cap: u32, out_len: *u32, out_source: ?*u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdfont_load(cfg, buf, cap, out_len, out_source));
}

pub extern fn ra8_img_decode_gray8(arena: *Ra8ImgArena, bytes: [*]const u8, len: usize, dst: [*]u8, dst_cap: usize, out_w: *u32, out_h: *u32) u32;
pub inline fn zoom_mem_src_init(out: *ZoomMemSrc, pixels: [*]const u8, width: u32, height: u32, stride: u32) u32 {
    const Abi = struct {
        extern fn zoom_mem_src_init(out: *ZoomMemSrc, pixels: [*]const u8, width: u32, height: u32, stride: u32) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_mem_src_init(out, pixels, width, height, stride));
}
pub inline fn zoom_mem_src_bind(src: *const ZoomMemSrc, out: *ZoomSource) u32 {
    const Abi = struct {
        extern fn zoom_mem_src_bind(src: *const ZoomMemSrc, out: *ZoomSource) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_mem_src_bind(src, out));
}
pub inline fn zoom_popup_open(p: *ZoomPopup, cfg: *const ZoomPopupCfg) u32 {
    const Abi = struct {
        extern fn zoom_popup_open(p: *ZoomPopup, cfg: *const ZoomPopupCfg) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_popup_open(p, cfg));
}
pub extern fn zoom_popup_active(p: *const ZoomPopup) bool;
pub inline fn zoom_popup_tap(p: *ZoomPopup, x: i32, y: i32, now_ms: u32, out_action: *u8) u32 {
    const Abi = struct {
        extern fn zoom_popup_tap(p: *ZoomPopup, x: i32, y: i32, now_ms: u32, out_action: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_popup_tap(p, x, y, now_ms, out_action));
}
pub extern fn zoom_popup_tick(p: *ZoomPopup, now_ms: u32) bool;
pub inline fn zoom_popup_present(p: *ZoomPopup, out: *ZoomPresent) u32 {
    const Abi = struct {
        extern fn zoom_popup_present(p: *ZoomPopup, out: *ZoomPresent) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_popup_present(p, out));
}
pub inline fn zoom_popup_render(p: *ZoomPopup) u32 {
    const Abi = struct {
        extern fn zoom_popup_render(p: *ZoomPopup) callconv(.c) u16;
    };
    return @intCast(Abi.zoom_popup_render(p));
}

pub extern fn reflow_init(viewport_w: u16, viewport_h: u16, font_data: [*]const u8, font_len: usize, font_px: u16, body_color: u32, link_color: u32, out_engine: *Reflow) u32;
pub extern fn reflow_close(engine: *Reflow) u32;
pub extern fn reflow_set_image_loader(engine: *Reflow, loader: ReflowImageLoaderFn, ctx: ?*anyopaque, arena: *Ra8ImgArena) u32;
pub extern fn reflow_set_glyph_atlas(engine: *Reflow, atlas: *Ra8GlyphAtlas, storage: *const ReflowGlyphAtlasStorage) u32;
pub extern fn reflow_hit_test_link(engine: *const Reflow, page_idx: u32, x: i32, y: i32, out_href_off: *u32, out_href_len: *u32) u32;
pub extern fn reflow_hit_test_image(engine: *const Reflow, page_idx: u32, x: i32, y: i32, out_index: *u32) u32;
pub extern fn reflow_find_anchor(engine: *const Reflow, id: [*]const u8, id_len: u32, out_page: *u32) u32;
pub extern fn reflow_href_split(href: [*]const u8, len: u32, out_kind: *u8, out_path_len: *u32, out_frag_off: *u32, out_frag_len: *u32) u32;
pub extern fn reflow_layout_chapter(engine: *Reflow, xhtml_buf: [*]const u8, xhtml_len: usize, out_total_pages: *u32) u32;
pub extern fn reflow_render_page_at(engine: *const Reflow, page_idx: u32, origin_x: i32, origin_y: i32) u32;
