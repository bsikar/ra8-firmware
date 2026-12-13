//! Pure page-turn + input-region decisions for the e-reader.

pub const ErDir = enum(i8) {
    prev = -1,
    none = 0,
    next = 1,
};

pub const k_er_pt_thirds: i32 = 3;
pub const k_er_page_last: u32 = 0xFFFFFFFF;

pub fn tapToDir(x: i32, width: i32) ErDir {
    if (width <= 0) return .none;
    const third = @divTrunc(width, k_er_pt_thirds);
    if (x >= width - third) return .next;
    if (x < third) return .prev;
    return .none;
}

pub fn buttonsToDir(sw1_pressed: bool, sw2_pressed: bool) ErDir {
    if (sw1_pressed) return .prev;
    if (sw2_pressed) return .next;
    return .none;
}

pub fn step(
    chapter: u32,
    page: u32,
    pages: u32,
    ch_count: u32,
    dir: ErDir,
    out_chap: *u32,
    out_page: *u32,
    out_crossed: *bool,
) bool {
    out_chap.* = chapter;
    out_page.* = page;
    out_crossed.* = false;
    switch (dir) {
        .next => {
            if (page + 1 < pages) {
                out_page.* = page + 1;
                return true;
            }
            if (chapter + 1 < ch_count) {
                out_chap.* = chapter + 1;
                out_page.* = 0;
                out_crossed.* = true;
                return true;
            }
            return false;
        },
        .prev => {
            if (page > 0) {
                out_page.* = page - 1;
                return true;
            }
            if (chapter > 0) {
                out_chap.* = chapter - 1;
                out_page.* = k_er_page_last;
                out_crossed.* = true;
                return true;
            }
            return false;
        },
        .none => return false,
    }
}
