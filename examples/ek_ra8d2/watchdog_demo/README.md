# watchdog_demo

Round-trips the IWDT and the reset-cause machinery: log the latched cause on
boot (power-on, IWDT, or other), refresh the IWDT for half a minute with LED1
toggling per refresh, then deliberately stop feeding it. The counter underflows,
the chip resets, and the next boot reads back `iwdt` -- so a pass depends on the
reset actually firing *and* on the cause flag being read correctly afterwards.

The IWDT period is not configurable at runtime: it comes from the OFS0
option-setting register written at flash time. This app carries no
`linker_script.ld` of its own, so the app build falls back to the board map
`libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld`, and a linker script only *places*
the OFS0 word at its fixed MRAM address. The word itself is
emitted by the ra8_hal Zig words unit (`libs/hal/ra8_hal/src/ofs_words.zig`),
whose in-tree default is the erased `0xFFFFFFFF`, so no window value is
asserted here: a deployment sets one via that app's ra8_hal build options. That flash-time
fixed period is the difference between this app and `wdt_window_demo`, which
drives the separate WWDT.
