//! Pure-Zig C-ABI bindings for reflow + board bringup.

pub const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

pub const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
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
    img_loader: ?*const anyopaque = null,
    img_loader_ctx: ?*anyopaque = null,
    img_arena: ?*anyopaque = null,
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

comptime {
    if (@sizeOf(Reflow) != 836512) @compileError("Reflow size mismatch");
    if (@offsetOf(Reflow, "glyphs") != 147628) @compileError("Reflow.glyphs offset mismatch");
    if (@offsetOf(Reflow, "glyph_count") != 802988) @compileError("Reflow.glyph_count offset mismatch");
    if (@offsetOf(Reflow, "page_count") != 805040) @compileError("Reflow.page_count offset mismatch");
    if (@offsetOf(Reflow, "link_target_count") != 809156) @compileError("Reflow.link_target_count offset mismatch");
    if (@offsetOf(Reflow, "link_rects") != 809160) @compileError("Reflow.link_rects offset mismatch");
    if (@offsetOf(Reflow, "link_rect_count") != 821448) @compileError("Reflow.link_rect_count offset mismatch");
    if (@offsetOf(Reflow, "glyph_atlas") != 836504) @compileError("Reflow.glyph_atlas offset mismatch");
    if (@sizeOf(ReflowGlyph) != 20) @compileError("ReflowGlyph size mismatch");
    if (@sizeOf(ReflowLinkRect) != 24) @compileError("ReflowLinkRect size mismatch");
}
