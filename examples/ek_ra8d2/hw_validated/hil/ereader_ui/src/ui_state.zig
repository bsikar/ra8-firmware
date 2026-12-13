//! Shared static content tables, state, and exported HIL telemetry for ereader_ui.

const abi = @import("ui_abi.zig");

pub const ErBook = struct {
    title: [*:0]const u8,
    author: [*:0]const u8,
    pct: u16,
};

pub const ErChapter = struct {
    xhtml: []const u8,
    href: []const u8,
};

pub const ErLoc = struct {
    chapter: u32 = 0,
    page: u32 = 0,
};

pub const k_er_wordmark: [*:0]const u8 = "PAPYR";
pub const k_er_wordmark_advance_chars: i32 = 6;
pub const k_er_lib_heading: [*:0]const u8 = "PAPYR   Library";
pub const k_er_status_right: [*:0]const u8 = "10:24   98%";
pub const k_er_search_hint: [*:0]const u8 = "Search";
pub const k_er_count_text: [*:0]const u8 = "6 books";
pub const k_er_book_title: [*:0]const u8 = "The Time Machine";
pub const k_er_page_label: [*:0]const u8 = "Page 12 of 248";
pub const k_er_chapter: [*:0]const u8 = "I";

pub const k_er_nav_items = [_][*:0]const u8{ "Library", "Store", "Notes", "Settings" };

pub const k_er_books = [_]ErBook{
    .{ .title = "The Time Machine", .author = "H. G. Wells", .pct = 5 },
    .{ .title = "Frankenstein", .author = "Mary Shelley", .pct = 100 },
    .{ .title = "Pride and Prejudice", .author = "Jane Austen", .pct = 42 },
    .{ .title = "Moby-Dick", .author = "Herman Melville", .pct = 12 },
    .{ .title = "The Republic", .author = "Plato", .pct = 68 },
    .{ .title = "Meditations", .author = "M. Aurelius", .pct = 30 },
};

pub const k_er_body_lines = [_][*:0]const u8{
    "The Time Traveller (for so it will be convenient to speak of him)",
    "was expounding a recondite matter to us. His pale grey eyes shone",
    "and twinkled, and his usually pale face was flushed and animated.",
    "",
    "The fire burnt brightly, and the soft radiance of the incandescent",
    "lights in the lilies of silver caught the bubbles that flashed and",
    "passed in our glasses. Our chairs, being his patents, embraced and",
    "caressed us rather than submitted to be sat upon -- there was that",
    "luxurious after-dinner atmosphere when thought roams gracefully free",
    "of the trammels of precision.",
};

const k_er_chapter_xhtml =
    "<html><head><style>h1 { text-align: center; color: maroon; }" ++
    ".byline { text-align: right; text-decoration: underline; color: #808080; font-size: 14px; }" ++
    ".lead { font-size: 130%; } .draft { display: none; }" ++
    " p.lead { color: navy; }</style></head>" ++
    "<body><h1>The Time Machine</h1>" ++
    "<p class=\"draft\">INTERNAL DRAFT -- NOT FOR DISTRIBUTION</p>" ++
    "<p class=\"byline\">by H. G. Wells</p>" ++
    "<img src=\"logo.svg\"/>" ++
    "<p class=\"lead\">The Time Traveller (for so it will be convenient to speak of him) was " ++
    "expounding a recondite matter to us. See the " ++
    "<a href=\"#note\">editor's note</a> for context. His pale grey eyes shone " ++
    "and twinkled, and his usually pale face was flushed and animated.</p>" ++
    "<p>The fire burnt brightly, and the soft radiance of the incandescent lights " ++
    "in the lilies of silver caught the bubbles that flashed and passed in our " ++
    "glasses. Our chairs, being his patents, embraced and caressed us rather than " ++
    "submitted to be sat upon, and thought roamed gracefully free of the trammels " ++
    "of precision.</p>" ++
    "<p id=\"note\">Editor's note: this passage introduces the frame narrator " ++
    "before the Traveller's account begins. <a href=\"ch2.xhtml\">Continue to " ++
    "Chapter II</a>.</p></body></html>";

const k_er_chapter2_xhtml =
    "<html><body><h1>Chapter II</h1>" ++
    "<img src=\"figure.png\"/>" ++
    "<p>The Machine, said the Time Traveller, holding the lamp aloft, is the thing " ++
    "I have been at work upon these many years; and now at last it is built.</p>" ++
    "<p>He took one of the small octahedral things from the table and handed it to " ++
    "us. <a href=\"ch1.xhtml\">Back to Chapter I</a>.</p></body></html>";

pub const k_er_spine = [_]ErChapter{
    .{ .xhtml = k_er_chapter_xhtml, .href = "ch1.xhtml" },
    .{ .xhtml = k_er_chapter2_xhtml, .href = "ch2.xhtml" },
};

pub var s_framebuffer: [@as(usize, abi.k_er_fb_h) * abi.k_er_fb_w]u16 align(64) linksection(".sdram_data") = undefined;
pub var s_font_buf: [abi.k_er_font_cap]u8 linksection(".sdram_data") = undefined;
pub var s_img_arena_buf: [abi.k_er_img_arena]u8 linksection(".sdram_data") = undefined;

pub var s_display: ?*anyopaque = null;
pub var s_fb: abi.DisplayFb = .{};
pub var s_nav: abi.Ra8UiNav = .{};
pub var s_targets: [abi.k_er_max_targets]abi.Ra8UiTarget = @splat(.{});
pub var s_target_count: u16 = 0;
pub var s_kb: abi.Ra8KbdLayout = .{};
pub var s_query: abi.Ra8KbdText = .{};

pub var s_chapter_idx: u32 = 0;
pub var s_reading_page: u32 = 0;
pub var s_reading_pages: u32 = 1;

pub var s_reflow_engine: abi.Reflow = .{};
pub var s_reflow_open: bool = false;
pub var s_reflow_chapter: u32 = abi.k_er_chapter_none;
pub var s_reflow_w: i32 = 0;
pub var s_reflow_h: i32 = 0;
pub var s_font_len: u32 = 0;
pub var s_have_font: bool = false;

pub var s_loc_back: [abi.k_er_page_back_cap]ErLoc = @splat(.{});
pub var s_loc_back_count: u32 = 0;

pub var s_batt_mon: abi.Ra8BattMonitor = .{};
pub var s_batt_nag: u8 = abi.k_ra8_batt_nag_none;
pub var s_batt_soc: u8 = 0;
pub var s_nag_region_only: bool = false;
pub var s_pending_event: u8 = abi.k_display_event_chapter;

pub export var g_er_cur_page: u32 = 0;
pub export var g_er_turns: u32 = 0;
pub export var g_er_last_hint: u32 = 0;
pub export var g_er_loop_ticks: u32 = 0;
pub export var g_er_fig_active: u32 = 0;
pub export var g_er_fig_scale: u32 = 0;
