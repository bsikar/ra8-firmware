//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Curated SOUP and open-asset component registry for CycloneDX SBOM generation.

pub const prov_commit_pinned = "commit-pinned";
pub const prov_archive_pinned = "archive-pinned";
pub const prov_version_header = "version-header";
pub const prov_not_vendored = "not-vendored";
pub const prov_dep_pinned = "dependency-pinned-lockfile";
pub const prov_proprietary = "proprietary-unresolved";
pub const prov_open_asset = "open-asset-versioned";

pub const Pair = struct { path: []const u8, note: []const u8 };

pub const Component = struct {
    key: []const u8,
    name: []const u8,
    version: []const u8,
    ctype: []const u8,
    url: []const u8,
    path: []const u8,
    provenance: []const u8,
    description: []const u8,
    group: ?[]const u8 = null,
    purl: ?[]const u8 = null,
    spdx: ?[]const u8 = null,
    license_name: ?[]const u8 = null,
    license_note: ?[]const u8 = null,
    license_original: ?[]const u8 = null,
    license_election: ?[]const u8 = null,
    license_file: ?[]const u8 = null,
    upstream_commit: ?[]const u8 = null,
    upstream_transport: []const u8 = "git",
    upstream_repo: ?[]const u8 = null,
    upstream_ref: ?[]const u8 = null,
    upstream_archive_sha256: ?[]const u8 = null,
    copyright: ?[]const u8 = null,
    modified: bool = false,
    scope: []const u8 = "required",
    probe_file: ?[]const u8 = null,
    probe_re: ?[]const u8 = null,
    probe_prefix: ?[]const u8 = null,
    expected_version: ?[]const u8 = null,
    release_basis: ?[]const u8 = null,
    release_basis_commit: ?[]const u8 = null,
    release_basis_distance: ?u32 = null,
    dep_pin_spec: ?[]const u8 = null,
    extra_notes: []const []const u8 = &.{},
};

pub const registry = [_]Component{
    .{
        .key = "esp-hosted-mcu",
        .name = "Espressif esp-hosted-mcu (network_adapter co-processor firmware)",
        .version = "FW 2.12.11 (network_adapter) @ git 949bb30, esp-idf v5.5.4",
        .ctype = "firmware",
        .url = "https://github.com/espressif/esp-hosted-mcu",
        .path = "coprocessor/esp32c6/esp-hosted-mcu",
        .provenance = "not-vendored",
        .description = "ESP32-C6 wireless co-processor firmware; runs on the C6, not in the RA8 image.",
        .group = "espressif",
        .purl = "pkg:github/espressif/esp-hosted-mcu@949bb30612747a3bd9e402eda8d01fbfa1f8503e",
        .spdx = "Apache-2.0",
        .license_note = "Built from source at flash time onto the ESP32-C6; not linked into the RA8 firmware binary.",
        .upstream_commit = "949bb30612747a3bd9e402eda8d01fbfa1f8503e",
        .modified = false,
        .scope = "excluded",
        .extra_notes = &.{
            "NOT vendored: coprocessor/esp32c6/build.sh fetches the pinned upstream commit at build time into the git-ignored coprocessor/esp32c6/esp-hosted-mcu/. The build recipe, pins, and proven sdkconfig.defaults are the record; the image is the unmodified pinned upstream (no patches, no first-party components); see coprocessor/esp32c6/README.md and docs/third_party/esp-hosted.md.",
            "Co-processor firmware: it runs on the ESP32-C6, not on the RA8D2, and is not part of the RA8 linked image -- hence scope=excluded. The image is the pinned esp-hosted-mcu upstream built unmodified.",
            "esp-idf toolchain pinned at v5.5.4; firmware version 2.12.11.",
        },
    },
    .{
        .key = "ethos-u-vela",
        .name = "Arm Ethos-U Vela (offline NPU model compiler)",
        .version = "5.1.0",
        .ctype = "application",
        .url = "https://gitlab.arm.com/artificial-intelligence/ethos-u/ethos-u-vela",
        .path = "pyproject.toml",
        .provenance = "dependency-pinned-lockfile",
        .description = "Host-side .tflite -> Ethos-U55 command-stream compiler; never linked into firmware.",
        .group = "arm",
        .purl = "pkg:pypi/ethos-u-vela@5.1.0",
        .spdx = "Apache-2.0",
        .license_note = "Build-time host tool installed into a throwaway uv environment; not linked into the RA8 firmware binary.",
        .dep_pin_spec = "\"ethos-u-vela==5.1.0\"",
        .scope = "excluded",
        .extra_notes = &.{
            "NOT vendored: pinned as the `vela` dependency group in pyproject.toml and resolved by uv.lock; scripts/dev/setup_python.sh installs it into the git-ignored .venv and check_python_lock_policy.py holds the pin. Usage notes in tools/vela/README.md; qualification in docs/third_party/vela.md.",
            "Host build tool: it shapes a build input (the Ethos-U command stream) but is not part of the RA8 linked image -- hence scope=excluded. Recorded here so the SBOM-driven osv-scan issues a pkg:pypi query for the pin; PyPI is an OSV-supported ecosystem, so this purl resolves advisories today, unlike pkg:github purls, which OSV resolves only by commit range.",
        },
    },
    .{
        .key = "fonts/RA8UISans",
        .name = "DejaVu Sans (RA8 UI regular and bold raster sources)",
        .version = "2.37",
        .ctype = "data",
        .url = "https://github.com/dejavu-fonts/dejavu-fonts",
        .path = "libs/os/fw_fonts/RA8UISans",
        .provenance = "open-asset-versioned",
        .description = "Open sans source outlines rasterized into native-size UI display atlases.",
        .group = "dejavu-fonts",
        .purl = "pkg:github/dejavu-fonts/dejavu-fonts",
        .spdx = "Bitstream-Vera",
        .license_file = "libs/os/fw_fonts/DejaVu-LICENSE.txt",
        .upstream_commit = "0eda8a319c08835009849583cd090bb5b141ce25",
        .upstream_ref = "version_2_37",
        .copyright = "Copyright (c) 2003 by Bitstream, Inc. All Rights Reserved. DejaVu changes are in public domain.",
        .extra_notes = &.{
            "The regular and bold DejaVu Sans TTF sources are renamed RA8UISans-Regular.ttf and RA8UISans-Bold.ttf. The Bitstream Vera notice allows redistribution and requires modified fonts to use names that do not contain Bitstream or Vera.",
            "The 38 px and 68 px Latin-1 and the 120 px clock glyph atlases are deterministically generated from these sources plus Literata using scripts/gen/display_atlases.py; the generated tables are in libs/os/fw_gfx/src/internal/display_atlases/.",
        },
    },
    .{
        .key = "fonts/Literata",
        .name = "Literata (Literata-Regular.ttf)",
        .version = "3.103 (TTF name table)",
        .ctype = "data",
        .url = "https://github.com/googlefonts/literata",
        .path = "libs/os/fw_fonts/Literata-Regular.ttf",
        .provenance = "open-asset-versioned",
        .description = "Reading-body serif font, rasterized at runtime by reflow.",
        .group = "googlefonts",
        .purl = "pkg:github/googlefonts/literata",
        .spdx = "OFL-1.1",
        .license_file = "libs/os/fw_fonts/Literata-OFL.txt",
        .upstream_commit = "0c2761b727a1b3a7cffd313c37f0f5163dfc7a63",
        .upstream_ref = "3.103",
        .copyright = "Copyright 2017 The Literata Project Authors (https://github.com/googlefonts/literata).",
        .extra_notes = &.{
            "SIL Open Font License 1.1 -- open and redistributable. Static Regular instance from the googlefonts/literata upstream; the shipped OFL.txt is libs/os/fw_fonts/Literata-OFL.txt.",
            "Also bundled: libs/os/fw_fonts/literata_latin1.ttf and the baked libs/os/fw_fonts/literata_latin1.zig (Latin-1 subset). Same provenance.",
            "Replaces the previously bundled proprietary Adobe Arno Pro face (a redistribution blocker); see THIRD_PARTY_LICENSES.md.",
        },
    },
};
