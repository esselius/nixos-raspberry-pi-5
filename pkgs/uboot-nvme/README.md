# U-Boot Raspberry Pi 5 NVMe patches

`default.nix` builds U-Boot 2026.10 from the `nixpkgs-uboot` pin with the
patches in this directory, in their original application order:

- `rpi-maintainer-2027.01/` contains the DMA fix and NVMe config patches,
  whose changes are in the Raspberry Pi maintainer merge for U-Boot 2027.01.
- `not-in-rpi-maintainer-merge/` contains the sandbox test and the local
  boot-targets removal, neither of which is in that merge.

The patches in the first directory come from Torsten Duwe's original series;
they are not cherry-picked commit files. As of 2026-12-06, neither of those
changes is in the released U-Boot tags `v2027.01-rc1` through `v2027.01-rc3`.

These patches enable NVMe boot on the Raspberry Pi 5 with U-Boot 2026.10. They
are a temporary bridge until the fixes reach the U-Boot release used by the
pinned nixpkgs. Do not present them as original work.

Upstream status, as of 2026-12-06:

- `rpi-maintainer-2027.01/0001-core-skip-parent-device-nodes.patch` — Torsten Duwe's
  `[PATCH 1/8] core: skip parent device nodes without a DT reference when
  looking for dma-ranges` from “Almost complete Raspberry Pi 5 support”
  (Patchwork series 525225, 2026-09-25). The approach carries
  `Suggested-by: Neil Armstrong`. The core fix is commit
  [3f37989](https://github.com/u-boot/u-boot/commit/3f37989add093d03869b143249f7c4268e87c75c)
  and is included in the Raspberry Pi maintainer merge for U-Boot 2027.01,
  [a72b942](https://github.com/u-boot/u-boot/commit/a72b942535eac8929a9dfc20ec92f1d06ec9ee54).
  It is not yet in upstream `master` or `next`.
- `not-in-rpi-maintainer-merge/0002-test-dma-ranges-ut.patch` — the sandbox test from the same
  series (patch 2/8). This test is not included in that maintainer merge.
- `rpi-maintainer-2027.01/0003-configs-enable-nvme.patch` — `rpi_arm64_defconfig` changes from
  the same series (patch 3/8): `CONFIG_NVME_PCI=y` and `nvme scan` in
  `CONFIG_PREBOOT`. These changes are also in the Raspberry Pi maintainer
  merge, but not yet in upstream `master` or `next`.
- `not-in-rpi-maintainer-merge/0003-rpi-env-drop-boot-targets.patch` — follow-up by Peter Esselius:
  delete `boot_targets` from `board/raspberrypi/rpi/rpi.env` so bootstd uses
  its standard bootdev priority order. Upstream instead has a related change,
  [cf6425a](https://github.com/u-boot/u-boot/commit/cf6425a834002274967b083a900d43fc31dde36a),
  which adds NVMe after MMC and USB in `boot_targets`; it is included in the
  same maintainer merge but is not yet in `master` or `next`.

The maintainer merge is not yet in the mainline branches, and its board-env
change differs from this local patch. Keep the patch set for the pinned
U-Boot 2026.10 build until the needed fixes and boot behavior are available in
the release used by nixpkgs.

The exact four-patch build was tested on a Raspberry Pi 5 (4 GB) with the SD
card removed:

- EEPROM `BOOT_ORDER=0xf416`, `PCIE_PROBE=1`
- firmware loaded U-Boot 2026.10 from the NVMe FAT partition
- U-Boot booted `nvme#0.blk#1.bootdev.part_2` with extlinux
- root on the NVMe btrfs partition, no failed units
- with the installer SD inserted, U-Boot still booted the SD first (recovery)

The source of that test is the `2026-10-30-rpi5-bootloader` repository. When
the pinned U-Boot release includes the DMA-ranges fix, NVMe config, and
compatible boot-order behavior, delete these patches and the `nixpkgs-uboot`
input, then remove the `pi5.nvmeBoot.ubootPackage` default from the flake
wrapper.
