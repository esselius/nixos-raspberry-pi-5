# NixOS on Raspberry Pi 5 with an NVMe root

Reusable NixOS modules for a Raspberry Pi 5 with an ephemeral btrfs root on
NVMe, plus a throwaway SD-card installer for `nixos-anywhere` (no kexec).

I reinstall the same Pi 5 hosts often enough that re-deriving the boot chain
each time is a tax, so the knowledge lives here once. Import a stack, set a
hostname, done. There is no default boot medium: `sd-boot` is the stock layout
that needs no patches, `nvme-boot` keeps firmware, U-Boot, and `/boot` on the
NVMe and carries a patched U-Boot until the fixes land upstream.

The build, flash, and install steps are plain `nix build`, `dd`, and
`nixos-anywhere` invocations; the quick start lists them verbatim.

## How this design got here

The goal was NixOS on a Pi 5. The root moved from SD to NVMe, and the boot and
storage layers changed several times. This is the short version, including the
branches that were built or researched and then abandoned.

| When started | Repo | Basic pattern | Outcome |
|------|------|---------------|---------|
| 2024-07 – 2026-10 | `cfg` (`adama`, `starbuck`) | `raspberry-pi-nix` + custom `hardware-rpi5`; firmware boots the kernel directly (`uboot.enable = false`); SD image built with `sdImage`, root on `NIXOS_SD` ext4; NVMe/PCIe enabled in `config.txt` but root stayed on SD; no disko | **Used** — adama and starbuck started from SD under `cfg`. |
| 2025-09 | `homelab` (scratch) | `nixos-raspberrypi` demo host on the stock SD image; no custom disk layout | **Never deployed** — scratch starter; no Pi deployment recorded. |
| 2025-10 – 11 | `hamam`, `ro`, `kfg` | `nixos-raspberrypi` + disko NVMe (FIRMWARE + ESP + ZFS), ZFS root, 4K `linuxPackages_rpi4`; `nixos-anywhere` | **Used** — starbuck is reinstalled to NVMe+ZFS; `ro` and `kfg` re-express the same stack. |
| 2026-01 | `ai`, `how` | `nixos-raspberrypi` baseline; `ai` ADRs propose NVMe/ZFS/tmpfs+impermanence, `how` is a Den scaffold with tmpfs/ZFS and a `CHANGE-ME` disk | **Never used** — proposals/scaffolds only; no deployment. |
| 2026-03 – 04 | `konfig` (`starbuck`) | Same `nixos-raspberrypi` + disko NVMe/ZFS layout, then tmpfs `/` + ZFS `/persist` with impermanence; 4K `linuxPackages_rpi4` | **Used** — starbuck adds tmpfs `/` + ZFS `/persist` with impermanence. |
| 2026-04 | `lab` (`pi-01`, `pi-02`) | `nixos-raspberrypi` + disko NVMe (firmware + ext4 root), 4K kernel, systemd-nspawn; `nixos-anywhere` | **Used** — pi-01 deployed; a simpler ext4 alternative to the ZFS line. |
| 2026-07 | `nix-config` (`starbuck`) | The same `nixos-raspberrypi` + ZFS + tmpfs/impermanence stack moved into the new fleet repo | **Used** — carried forward, no new boot design. |
| 2026-10-08 – 09 | `nix-homelab-hosts` | Drop `nixos-raspberrypi`: `nixos-hardware` Pi 5 with the vendor `linux-rpi`; SD owns firmware + U-Boot + extlinux `/boot`; NVMe btrfs root with `@root`, `@nix`, `@persist`, `@snapshots`; disko; installer variant skips kexec | **Used** — the SD-boot stack this repo extracts. |
| 2026-10-09 | `nix-homelab-hosts` | Three-partition SD: firmware + persistent rescue OS + `/boot` | **Built, never used for recovery** — every real incident still ended in a reflash; dropped for the stock two-partition SD. |
| 2026-10-09 | `nix-homelab-hosts` | Mainline `linuxPackages_latest` with vendor firmware DTBs | **Used briefly, then dropped** — `rp1_driver -22` killed USB and Ethernet; vendor `linux-rpi` since. |
| 2026-10 | `nix-config` wiki, `rpi5-bootloader` research | UEFI/EDK2 firmware + systemd-boot | **Never used** — researched only; U-Boot + extlinux stayed the path. |
| 2026-10 | `nix-homelab-hosts`, extraction | `nixos-anywhere` with kexec; USB, network, or HTTP boot | **Never used** — Pi 5 kexec is flaky, so the installer variant skips it; alternative boot media were documented only. |
| 2026-10 | `nix-homelab-hosts` | Stock U-Boot 2026.07 for NVMe boot | **Never used** — it lacks NVMe config and the address-translation fix; patched U-Boot 2026.10 was required. |
| 2026-10-24 | `nix-homelab` (rewrite) | Same SD boot + NVMe btrfs, but a persistent root and no impermanence; bootstrap with `--disko-mode mount` | **Used** — the simplified host/workload rewrite. |
| 2026-10-25 | `nixos-raspberry-pi-5` | SD-boot extracted as reusable modules; `pi5-image` flash/install CLI; installer image exported | **Used** — the CLI and demo image were later deleted; modules only. |
| 2026-10-30 | `rpi5-bootloader` → `nixos-raspberry-pi-5` | NVMe-only: EEPROM `0xf416`, firmware + patched U-Boot 2026.10 + extlinux `/boot` + btrfs root all on NVMe; SD is installer/recovery only | **Used on 4 GB; 8 GB not migrated.** |

The two stacks in this repo are the survivors of that list: `sd-boot` is the
2026-10-08 design, and `nvme-boot` is the 2026-10-30 design. `Used` means the
pattern booted on hardware at least once; several of those were later replaced
(`raspberry-pi-nix` by `nixos-raspberrypi` and then `nixos-hardware`, ZFS by
btrfs, and the tmpfs root by a btrfs subvolume reset).

## The tree

| Path | What it is |
|------|------------|
| `modules/require-boot-medium.nix` | The assertion that the stack you imported picked a boot medium. |
| `modules/boot/sd.nix` | disko description of the SD card's existing firmware and `/boot` partitions. |
| `modules/boot/nvme.nix` | The three-partition NVMe-only layout and the patched U-Boot. |
| `modules/storage.nix` | btrfs subvolumes, mount options, fstrim, auto-scrub. |
| `modules/impermanence.nix` | What persists, the per-boot root reset, optional snapper. |
| `modules/installer.nix` | Turns a configuration into the throwaway bootstrap SD image. |
| `modules/raspberry-pi-5.nix` | The two fixes the `nixos-hardware` Pi 5 profile still needs. |
| `modules/eeprom.nix` | Declarative bootloader EEPROM settings (`pi5.eeprom`) and the service that applies them. |
| `modules/eeprom-apply.sh` | Compares the declared keys with the running EEPROM; applies only on drift. |
| `modules/timesync.nix` | systemd-timesyncd, plus the clock file that survives the root reset on a board without an RTC. |
| `modules/lib/labels.nix` | Partition labels and SD geometry shared by the image and the hosts. |
| `modules/root-wipe.sh` | The initrd script that resets `@root`. |
| `pkgs/uboot-nvme/` | Patched U-Boot 2026.10 and the provenance of every patch. |
| `eeprom/` | EEPROM caveats and the manual escape hatch. |
| `flake.nix` | The public surface: modules, `mkPi5Installer`, the patched U-Boot package. |

## Flake outputs

There are two full stacks, named after the boot medium they choose. Import
exactly one.

| Import | Means |
|--------|-------|
| `nixosModules.sd-boot` | Everything, with the bootloader on the microSD card. Stock, unpatched. |
| `nixosModules.nvme-boot` | Everything, with firmware + U-Boot + `/boot` on the NVMe. No SD card at runtime. |
| `nixosModules.base` | Everything except a boot medium. Only for composing yourself. |
| `nixosModules.boot-sd` / `boot-nvme` | The granular boot modules. `boot-nvme` needs `hardware` and `storage`. |
| `nixosModules.hardware` | Pi 5 vendor kernel, firmware staging, U-Boot, EEPROM service, initrd module closure fix. |
| `nixosModules.storage` | The NVMe btrfs layout. |
| `nixosModules.impermanence` | Per-boot root reset, persisted paths, optional snapper. |
| `nixosModules.timesync` | systemd-timesyncd and the persisted clock file; enabled by `base`. |
| `nixosModules.installer` | The installer image role. Use `lib.mkPi5Installer` instead. |
| `lib.mkPi5Installer` | Builds an installer `nixosConfiguration` from a few arguments. |
| `packages.aarch64-linux.uboot-nvme` | The patched U-Boot 2026.10. |
| `packages.aarch64-linux.raspberrypi-eeprom` | The EEPROM tool and Pi 5 images used by `pi5.eeprom`. |

The module wrappers close over this flake's `nixos-hardware`, `disko`, and
`impermanence` inputs, so consumers do not pass `inputs` through `specialArgs`
or import those modules themselves. The NVMe-only path also closes over a
pinned `nixpkgs-uboot` input, because the stock U-Boot 2026.10 in the main pin
lacks the NVMe patch series and cannot boot from NVMe. Bump the main `nixpkgs`
pin deliberately; the U-Boot package comes from the separate pin until the
patches land upstream.

This flake exports no host or installer configurations: they live in the
consuming flake, where the SSH keys are real. Build an installer with
`lib.mkPi5Installer` and point `images.<name>` at its `sdImage`.

## Architecture

Two boot chains, selected explicitly in the host configuration:

```
SD boot:
  Pi 5 EEPROM -> firmware (SD p1 FAT) -> u-boot.bin -> extlinux.conf (SD p2 ext4)
              -> vendor kernel + initrd -> NVMe root (btrfs)

NVMe-only boot:
  Pi 5 EEPROM -> firmware + u-boot.bin (NVMe p1 FAT)
              -> extlinux.conf (NVMe p2 ext4) -> vendor kernel + initrd
              -> NVMe root (NVMe p3 btrfs)
```

```mermaid
flowchart LR
    sd["microSD<br/>firmware + U-Boot + extlinux"] --> kern["Vendor kernel + initrd"]
    kern --> nvme["NVMe btrfs<br/>@root · @nix · @persist"]
    nvme --> cfg["Impermanence<br/>root wipe + persisted paths"]
```

```mermaid
flowchart LR
    eeprom["EEPROM 0xf416"] --> fw["NVMe p1 FAT<br/>firmware + patched U-Boot"]
    fw --> boot["NVMe p2 ext4<br/>extlinux + kernel + initrd"]
    boot --> root["NVMe p3 btrfs<br/>@root · @nix · @persist"]
```

- **The boot path is explicit.** `base` has no boot medium; the two boot
  modules are mutually exclusive because they both claim `/boot` and
  `/boot/firmware`. Importing both is an evaluation error.
- **SD boot: microSD owns the bootloader.** The card has the stock
  two-partition `sd-image-aarch64` layout. `/boot` is rewritten by the host
  configuration on every rebuild.
- **NVMe-only boot: NVMe owns firmware, U-Boot, and `/boot`.** The SD card is
  only the installer medium. Remove it after installation; the EEPROM keeps the
  SD fallback so a reflashed installer still boots for recovery.
- **The EEPROM is declarative, but it is board state.** `pi5.eeprom` renders
  `[all]` plus the declared keys and applies them when they drift from the
  running bootloader. The EEPROM survives reinstalls and is not rolled back with
  a generation, and the installer is the only system that runs before the NVMe
  can boot, so the installer image has to carry the same settings
  (`lib.mkPi5Installer`'s `eeprom` argument).
- **NVMe owns the system and persistent state.** `@root` is reset on every
  boot; `@persist` is the only state that survives. `@nix` and `@snapshots` are
  separate subvolumes.
- **Vendor kernel, not mainline.** The `nixos-hardware` profile defaults to
  `linux-rpi`. Mainline plus the vendor firmware DTBs produced
  `rp1_driver -22` (EINVAL) probe failures on real hardware, which killed both
  USB and Ethernet. This applies to both boot paths.
- **No kexec.** The bootstrap image sets `system.nixos.variant_id =
  "installer"`, which makes `nixos-anywhere` skip kexec. Pi 5 kexec is flaky;
  SD-image boot is the supported path.
- **No U-Boot fork, but a temporary patch set for NVMe-only boot.** The SD path
  uses stock nixpkgs + `nixos-hardware` firmware staging. The NVMe path needs
  U-Boot 2026.10 with Torsten Duwe's DMA-ranges parent-walk fix and NVMe
  config, plus the upstream `boot_targets` change. These fixes are in the
  Raspberry Pi maintainer's U-Boot 2027.01 merge, but not yet in upstream
  `master` or `next`. The sandbox test is not in that merge. These patches are
  grouped by merge status in `pkgs/uboot-nvme/`; see its README for provenance
  and status.

### Design decisions

| Decision | Value | Why |
|----------|-------|-----|
| nixpkgs | `nixos-26.11`, pinned | 26.05 SD images lacked the Pi 5 boot files; 26.11 ships them, and pinning means updates happen deliberately. |
| U-Boot nixpkgs | separate `nixpkgs-uboot` pin | The main pin ships stock U-Boot 2026.10 without the NVMe inbound-address-translation series; the patched U-Boot is built from the separate pin until those patches land upstream. |
| Board support | `nixos-hardware.nixosModules.raspberry-pi-5` | Upstream profile: extlinux, BCM2712 DTB filter, NVMe/PCIe/RP1 initrd modules, firmware staging. |
| Kernel | vendor `linux-rpi` | Mainline plus the vendor firmware DTBs broke RP1 (USB + Ethernet) with `-22`/EINVAL probe failures. |
| Boot device (SD path) | microSD owns the bootloader | Stock U-Boot 2026.10 + extlinux, no board-specific boot code, no EEPROM dependency. |
| Boot device (NVMe path) | NVMe owns firmware + U-Boot + `/boot` | U-Boot 2026.10 with the NVMe patch set boots with no SD card; the SD stays a recovery fallback in the EEPROM order. |
| Filesystem | btrfs for the root | Checksums and scrubs without a third-party module constraining kernel updates; ZFS is heavier for 4/8 GB boards. |
| `/boot` filesystem | ext4 (btrfs unsupported here) | U-Boot's extlinux path reads ext4; the NVMe-only layout keeps `/boot` off the btrfs root. |
| Install | `nixos-anywhere`, kexec skipped | Pi 5 kexec is flaky; `variant_id = "installer"` makes nixos-anywhere use the SD-image boot path. |

The SD layout is deliberately the stock two-partition shape. A persistent rescue
partition was tried and dropped: every real incident still ended in a reflash,
while the extra partition added partition math and boot-order ambiguity.

### SD card layout

Created by flashing the bootstrap image. It is the installer medium for both
boot paths, and the permanent boot medium for the SD-boot path. Normal rebuilds
leave the partitions in place and rewrite `/boot`; a hard reset may touch them,
so treat the SD card as disposable.

| Partition | FS | Mount | Contents |
|-----------|----|-------|----------|
| p1 | FAT32, label `FIRMWARE` | `/boot/firmware` | GPU boot code, DTBs, overlays, `config.txt`, `u-boot.bin` |
| p2 | ext4, label `NIXOS_BOOT`, bootable | `/boot` | `extlinux.conf`, kernel, initrd per generation |

For the NVMe-only path, the SD card is only needed to boot the installer; remove
it after `nixos-anywhere` finishes. Keep the reflashed installer as a recovery
medium: the EEPROM boot order falls back to SD.

Use an 8 GB or larger microSD card. The installer's ext4 root is resized to
4 GiB so the target closure fits during `nixos-anywhere`; the built image is
about 4.3 GiB raw (1.4 GiB compressed).

### NVMe layout

The disk that carries the system. A hard reset destroys and recreates it. The
partition layout depends on the boot path.

#### SD-boot layout

One btrfs partition (`NVME_ROOT`) holding the subvolumes below. The partition is
a plain Linux filesystem; the GPT legacy-BIOS-bootable attribute is not set
because U-Boot boots from the SD card.

#### NVMe-only layout

| Partition | Size | FS | Label | Mount |
|-----------|------|----|-------|-------|
| p1 | 256 MiB | FAT32 | `FIRMWARE` | `/boot/firmware` |
| p2 | 2 GiB | ext4, legacy-BIOS-bootable | `NVME_BOOT` | `/boot` |
| p3 | rest | btrfs | `NVME_ROOT` | `/` + subvolumes |

`pi5.nvmeBoot.firmwareSize` and `pi5.nvmeBoot.bootSize` control the first two
sizes. The `/boot` partition is marked legacy-BIOS-bootable (GPT attribute bit
2), which U-Boot's extlinux bootflow expects. Keep `/boot` on ext4 or FAT, not
on the btrfs root.

`NVME_BOOT` is deliberately not `NIXOS_BOOT`: that label already names the
installer SD card's ext4 partition, and an inserted installer SD would make
`/dev/disk/by-label` lookups ambiguous during recovery.

Both layouts use the same subvolumes on the btrfs partition:

| Subvolume | Mount | Lifetime |
|-----------|-------|----------|
| `@root` | `/` | Reset to an empty subvolume at every boot |
| `@nix` | `/nix` | Persists (the Nix store) |
| `@persist` | `/persist` | Persists: `machine-id`, SSH host keys, `/var/lib/nixos`, `/var/log`, plus whatever you add |
| `@snapshots` | `/snapshots` | snapper's snapshot store for `/persist` |

Mount options are `noatime,compress=zstd,nodiscard`; `services.fstrim` batches
discards instead of paying write amplification on every freed block.

## Quick start

### 1. Add this flake as an input

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    pi5 = {
      url = "path:../nixos-raspberry-pi-5"; # or github:esselius/nixos-raspberry-pi-5
      # Use your own nixpkgs/disko/impermanence pins, or omit this to use the
      # versions this flake was tested with.
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, pi5, ... }:
  let
    # One source of truth for the board's bootloader. The NVMe-only host gets
    # these as stack defaults too, but the installer needs them explicitly: it
    # is the only system that runs before the NVMe can boot.
    eeprom = {
      enable = true;
      settings = {
        BOOT_ORDER = "0xf416"; # NVMe -> SD -> USB -> restart
        PCIE_PROBE = 1;        # non-HAT+ M.2 adapters; harmless otherwise
      };
    };

    # The boot medium is the choice, so it is the name.
    mkHost = bootModule: modules: nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [ pi5.nixosModules.${bootModule} ] ++ modules;
    };
  in {
    nixosConfigurations = {
      rpi5-8gb = mkHost "sd-boot" [ ./hosts/rpi5-8gb.nix ];
      rpi5-8gb-nvme = mkHost "nvme-boot" [
        { pi5.eeprom = eeprom; }
        ./hosts/rpi5-8gb-nvme.nix
      ];

      rpi5-bootstrap = pi5.lib.mkPi5Installer {
        hostName = "rpi5-bootstrap";
        sshAuthorizedKeys = [ "ssh-ed25519 AAAA... you@workstation" ];
        eeprom = eeprom;
        extraModules = [ { system.stateVersion = "26.11"; } ];
      };
    };

    images.rpi5-bootstrap =
      self.nixosConfigurations.rpi5-bootstrap.config.system.build.sdImage;
  };
}
```

A host module is the hostname, a state version, and your own access policy:

```nix
# hosts/rpi5-8gb.nix — the whole minimum. Everything Pi 5, NVMe, and boot
# related comes from the module.
{
  networking.hostName = "rpi5-8gb";
  system.stateVersion = "26.11";
}
```

For a non-HAT+ M.2 adapter, add the PCIe device-tree setting and the EEPROM
probe override to the host module:

```nix
hardware.raspberry-pi.configtxt.settings.pi5.dtparam = [ "pciex1" ];
pi5.eeprom.settings.PCIE_PROBE = 1;
```

`nvme-boot` already defaults `PCIE_PROBE` to `1`; the setting matters for the
installer, which needs the same `pi5.eeprom` options (see step 5).

`mkPi5Installer` wires the installer module, Raspberry Pi 5 hardware support,
and `system.stateVersion`. `eeprom` forwards `pi5.eeprom` to the image: the
installer is the only system that runs before the NVMe can boot, so the
NVMe-only path needs it (step 5). `extraModules` is where project-wide settings
(SSH, Nix settings, state version overrides) belong.

### 2. Build and flash the installer

```bash
# The installer image is an aarch64-linux derivation.
nix build .#images.rpi5-bootstrap
# → result/sd-image/*.img.zst

# Find the card with `diskutil list` (macOS) or `lsblk` (Linux).
# On macOS write to the raw disk, /dev/rdiskN: it is much faster than /dev/diskN.
zstd -dc result/sd-image/*.img.zst | sudo dd of=/dev/rdisk4 bs=4m
sync
```

Use an 8 GB or larger card. The image is about 4.3 GiB raw.

### 3. Boot the Pi and install over the network

Insert the SD card, attach the NVMe, connect Ethernet, and power on. The
installer gets an address over DHCP. From the workstation:

```bash
# Hard reset: disko destroys and recreates the NVMe.
# `--disko-mode disko` is nixos-anywhere's default; it is written out because
# the soft reset below changes it.
nixos-anywhere --flake .#rpi5-8gb --build-on auto --disko-mode disko \
  --target-host root@192.168.50.80
```

`--build-on auto` builds locally when the workstation can, and falls back to
building on the Pi. `--build-on remote` forces the Pi to build; useful from a
machine that cannot build aarch64-linux.

### 4. Soft reset (reuse the NVMe)

If the SD card or its bootloader is broken but the NVMe is fine, reflash the
installer and run:

```bash
nixos-anywhere --flake .#rpi5-8gb --build-on auto --disko-mode mount \
  --target-host root@192.168.50.80
```

`--disko-mode mount` mounts the existing NVMe filesystems and the SD card and
then rewrites the system and bootloader without destroying the NVMe.

If the NVMe previously held a ZFS pool, disko may skip `mkfs.btrfs` because the
installer has ZFS disabled and cannot destroy the pool. Discard the disk from
the booted installer first, then run the hard reset:

```bash
ssh root@192.168.50.80 'sudo blkdiscard -f /dev/nvme0n1'
```

### 5. NVMe-only path (no SD card at runtime)

For a host using `nixosModules.nvme-boot`, the flow is the same until the
install, plus the EEPROM configuration. The installed host gets
`BOOT_ORDER=0xf416` and `PCIE_PROBE=1` as stack defaults, but the installer is
the system that actually runs first, so it needs the same settings. That is what
the `eeprom` argument above is for:

```nix
rpi5-bootstrap = pi5.lib.mkPi5Installer {
  # ...
  eeprom = {
    enable = true;
    settings = {
      BOOT_ORDER = "0xf416"; # NVMe -> SD -> USB -> restart
      PCIE_PROBE = 1;
    };
  };
};
```

The installer applies them on its first boot, before `nixos-anywhere` connects.
On a Pi 5 the update goes through flashrom immediately; the new boot order takes
effect on the next power cycle.

```bash
# The SD card is only the installer medium now.
nixos-anywhere --flake .#rpi5-8gb-nvme --build-on auto --disko-mode disko \
  --target-host root@<installer-ip>
```

If you would rather not let the installer touch the EEPROM, apply the settings
by hand from the booted installer and leave `eeprom.enable` off in the image;
`eeprom/README.md` has the commands.

Power off, remove the SD card, and power on. The firmware should report
`Boot mode: NVME (06)`, then U-Boot boots `nvme#0...part_2` with extlinux. Keep
the reflashed installer; with the SD inserted, U-Boot's configured boot order
scans MMC before NVMe, so the installer boots for recovery. See
`eeprom/README.md` for the bootloader details and the HAT+ caveat.

Because the NVMe-only stack declares only the NVMe's three partitions, disko and
`nixos-anywhere` put firmware, U-Boot, extlinux, the kernel, and the btrfs root
all on the NVMe; the installer SD is not part of the mount set.

## Module reference

`base` is `hardware` + `storage` + `impermanence` + `timesync`, and deliberately
has no boot medium. `sd-boot` and `nvme-boot` are `base` plus one boot module.
If you import `storage`, `boot-sd`, `boot-nvme`, or `impermanence` individually,
also import `hardware` for actual hardware support, and make sure the storage
modules agree on subvolume names and mount points. `boot-nvme` also needs
`storage`, because it adds the firmware and `/boot` partitions to that module's
NVMe layout.
`impermanence` expects a mounted persist filesystem, and derives its root
device, root subvolume, persist path, and snapshot mount from `storage` unless
you set them yourself.

`boot-sd` and `boot-nvme` are mutually exclusive: both claim `/boot` and
`/boot/firmware`.

### `pi5.nvme`

| Option | Default | Notes |
|--------|---------|-------|
| `device` | `"/dev/nvme0n1"` | Whole disk; `/dev/disk/by-id/...` is recommended with multiple NVMe devices. |
| `partitionLabel` | `"NVME_ROOT"` | Used by the initrd root reset, not the kernel device name. |
| `mountOptions` | `[ "noatime" "compress=zstd" "nodiscard" ]` | Applied to every subvolume. |
| `subvolumes` | `@root→/`, `@nix→/nix`, `@persist→/persist`, `@snapshots→/snapshots` | Subvolume name to mount point. |
| `partitions` | `{ }` | Extra GPT partitions, keyed by name. `boot-nvme` adds `firmware` and `boot` here; the `root` partition is always present and not defined through this option. |

The module also enables `services.fstrim` and scrubs the `@persist` mount.
`pi5.nvme.partitions` is the seam between the storage layout and a boot medium:
`boot-nvme` contributes its partitions to the same disk instead of replacing
the disko definition.

### `pi5.sdBoot`

| Option | Default | Notes |
|--------|---------|-------|
| `device` | `"/dev/mmcblk0"` | Pi 5 SD slot. |
| `firmwareLabel` | `"FIRMWARE"` | Must match the installer's FAT volume label. |
| `rootLabel` | `"NIXOS_BOOT"` | Must match `pi5.installer.rootVolumeLabel`. |

The mounts are fixed at `/boot/firmware` (vfat) and `/boot` (ext4), matching
`generic-extlinux-compatible` and the stock sd-image layout. The partitions are
mounted by filesystem label, not by `mmcblk0pN`.

This description exists so disko can mount the SD's existing partitions and give
the bootloader install its `/boot` and `/boot/firmware`. It has `destroy =
false`, and a `preCreateHook` that refuses to create a partition table or run
`mkfs` on anything that is not already a two-partition MBR SD with the expected
vfat/ext4 labels. A blank or damaged SD must be reflashed; use `--disko-mode mount`
for a soft reset. A hard reset still touches the SD (as a disposable installer
medium).

### `pi5.nvmeBoot`

| Option | Default | Notes |
|--------|---------|-------|
| `ubootPackage` | set by `nixosModules.nvme-boot` | Must be U-Boot 2026.10+ with the NVMe patch set. |
| `firmwareSize` | `256` | MiB FAT firmware partition. |
| `bootSize` | `"2G"` | ext4 `/boot` partition; size for `configurationLimit` generations. |
| `firmwareLabel` | `"FIRMWARE"` | GPT partition label and FAT label. |
| `bootLabel` | `"NVME_BOOT"` | GPT partition label and ext4 label. |
| `configurationLimit` | `8` | Applied to `boot.loader.generic-extlinux-compatible`. |

The module adds the firmware and `/boot` partitions to `storage`'s NVMe layout,
giving the three-partition NVMe-only disk. It mounts `/boot` and
`/boot/firmware` from the NVMe, stages the patched U-Boot, and turns on
`generic-extlinux-compatible`. It asserts that
U-Boot is at least 2026.10, that `pi5.sdBoot` is not imported, and that the
firmware path is `/boot/firmware`.

The flake's `nixosModules.boot-nvme` wrapper sets `ubootPackage` to
`packages.aarch64-linux.uboot-nvme`; direct importers of `modules/boot/nvme.nix`
must set it themselves. The package is built from the `nixpkgs-uboot` input and
the patches in `pkgs/uboot-nvme/`.

### `pi5.eeprom`

| Option | Default | Notes |
|--------|---------|-------|
| `enable` | `false`; `true` in `nvme-boot` | Run the apply service at boot and when the settings change. |
| `package` | `pkgs.raspberrypi-eeprom` | Also selects the bootloader version: `rpi-eeprom-config --apply` merges the settings into this package's newest image. |
| `settings` | `{}`; `BOOT_ORDER=0xf416`, `PCIE_PROBE=1` in `nvme-boot` | `KEY=value` bootloader overrides, rendered under `[all]`. Booleans become `1`/`0`; integers decimal; strings verbatim. |

`enable` is opt-in except in `nvme-boot`, where the NVMe-first boot order is
what the stack means. The module is in `nixosModules.hardware`, so the installer
has the same options; `lib.mkPi5Installer` forwards its `eeprom` argument to
them.

The service is a oneshot that calls `rpi-eeprom-config --apply` **only when a
declared key differs** from the running configuration. Keys are compared
case-insensitively, so `0xF416` does not re-flash on every boot. On BCM2712
`rpi-eeprom-update` defaults to an immediate flashrom update, so the SPI EEPROM
is written during activation rather than staged for the next boot; the new
settings take effect on the next power cycle. A failed write leaves
`recovery.bin` on `/boot/firmware`, which is the bootloader's own rollback path.

The 26.11 pin ships the `-2712` EEPROM release, which includes the Pi 5
bootloader images. The package decides the bootloader version as well as the
config, so bump the pin (or `pi5.eeprom.package`) deliberately.

### `pi5.timesync`

| Option | Default | Notes |
|--------|---------|-------|
| `enable` | `false`; `true` in `base` | Run systemd-timesyncd and, when impermanence is imported, persist its clock file. |
| `persistClock` | `true` | Keep `/var/lib/systemd/timesync` under `pi5.impermanence.persistPath`. |

The Pi 5 has no real-time clock, and the btrfs root is reset on every boot.
NixOS enables systemd-timesyncd by default outside containers, but its clock file
lives on `@root` and would disappear with the reset. The module keeps that
directory in `pi5.impermanence.extraDirectories`, so the clock starts close to
the last known time and converges quickly once the network is up.

Set `pi5.timesync.enable = false` to opt out. NTP servers stay on the NixOS
options (`services.timesyncd.servers`, `services.timesyncd.fallbackServers`, or
`networking.timeServers`).

### `pi5.impermanence`

| Option | Default | Notes |
|--------|---------|-------|
| `persistPath` | the mount point of `@persist` | Derived from `pi5.nvme.subvolumes`; `"/persist"` when `storage` is not imported. |
| `rootDevice` | `/dev/disk/by-partlabel/<nvme.partitionLabel>` | btrfs top level used by the initrd reset; override when not using `storage`. |
| `rootSubvolume` | the subvolume mounted at `/` | Derived from `pi5.nvme.subvolumes`; `"@root"` when `storage` is not imported. |
| `resetRoot` | `true` | Disable only for a deliberately mutable root. |
| `directories` | `/var/lib/nixos`, `/var/log` | Replaces the defaults when set. |
| `extraDirectories` | `[]` | Appended after `directories`; use this to add service state. |
| `files` | `machine-id`, SSH host keys | Replaces the defaults when set. |
| `extraFiles` | `[]` | Appended after `files`. |
| `snapshots.enable` | `false` | Snapper is site policy, not a hardware requirement. |
| `snapshots.subvolume` | `"@snapshots"` | Bind-mounted at `<persistPath>/.snapshots`. |
| `snapshots.mountPath` | `null` | Derived from `pi5.nvme.subvolumes`; set explicitly without `storage`. |
| `snapshots.timeline.{hourly,daily,weekly,monthly,quarterly,yearly}` | `8`, `7`, `0`, `3`, `0`, `0` | Retention counts; `0` disables a bucket. |

The storage layout owns the subvolume names; this module owns what is persisted.
When `storage` is imported, `persistPath` and `rootSubvolume` come from
`pi5.nvme.subvolumes` and cannot drift from it.

`base` (and therefore both full stacks) does not enable snapshots. Set
`pi5.impermanence.snapshots.enable = true` in the project/host layer to opt in.

### `pi5.installer`

| Option | Default | Notes |
|--------|---------|-------|
| `hostName` | `"pi5-bootstrap"` | |
| `sshAuthorizedKeys` | `[]` | Required in practice; evaluation fails if the effective root key list is empty. |
| `adminUser` | `"admin"` | Passwordless sudo + SSH. |
| `consoleAutologin` | `true` | |
| `permitRootLogin` | `"prohibit-password"` | `nixos-anywhere` needs root SSH on installer variants. |
| `firmwareSize` | `256` | MiB. |
| `rootVolumeLabel` | `"NIXOS_BOOT"` | Installer SD ext4 label; matches `pi5.sdBoot.rootLabel` for SD-boot targets. |
| `rootFilesystemSize` | `"4G"` | Resized before image assembly so the target closure fits. |
| `extraPackages` | `[]` | Added to the installer environment (`vim` is always included). |

The installer disables ZFS (`boot.supportedFilesystems.zfs = false`). nixpkgs'
`sd-image-aarch64.nix` pulls in the base profile, which enables ZFS; `zfs-kernel`
needs the kernel's `dev` output, which is not in the binary caches, so leaving
it on forces a full `linux-rpi` build for every installer image.

### Hardware options

`nixosModules.hardware` sets:

```nix
hardware.raspberry-pi.firmware = {
  enable = true;        # refresh /boot/firmware on every switch
  uboot.enable = true;  # chainload U-Boot from config.txt
};
```

`nixos-hardware` exposes the rest of the firmware staging options
(`hardware.raspberry-pi.firmware.path`, `.package`, `.uboot.package`,
`.useGenerationDeviceTree`, and `hardware.raspberry-pi.configtxt.*`).

`pi5.nvmeBoot` sets `.uboot.package` to the patched U-Boot 2026.10 and keeps the
firmware path at `/boot/firmware`. It does not set board-specific PCIe options;
for non-HAT+ adapters, add
`hardware.raspberry-pi.configtxt.settings.pi5.dtparam = [ "pciex1" ];` and
EEPROM `PCIE_PROBE=1`.

The module also applies the `makeModulesClosure` overlay with `allowMissing =
true`: the vendor kernel does not build every module the Raspberry Pi 5
profile's initrd asks for (for example `tpm-crb`), and without the overlay the
initrd build fails on the first missing module.

## Recovery

| Symptom | Fix | NVMe impact |
|---------|-----|-------------|
| SD card or bootloader broken, NVMe fine | reflash the installer, then soft reset (`--disko-mode mount`) | none |
| Want a genuinely clean slate | reflash the installer, then hard reset (`--disko-mode disko`) | destroyed |
| Host does not boot after a bad activation | select the previous generation at the U-Boot/extlinux prompt on SD p2 or NVMe p2 | none |
| NVMe-only host needs the installer | insert the reflashed SD; U-Boot scans MMC before NVMe | none |
| NVMe-only host, installer SD lost | reflash a fresh installer SD and boot it | none |
| EEPROM config invalid (`recovery.bin` loop or no boot) | bootloader-recovery SD card; see `eeprom/README.md` | none |

No manual chroot or `switch-to-configuration boot` dance is needed on any of
these: the boot medium's partitions are declared in disko, so the bootloader
install step writes into them in the same `nixos-anywhere` run. With
`--disko-mode disko` the NVMe is recreated and the SD is mounted for the
bootloader install; with `--disko-mode mount` both disks are only mounted.

## Hard-won details

These are the non-obvious parts that make the design work. Keep them in mind
before "simplifying" the modules.

### The bootloader-install caveat

`nixos-anywhere` only auto-mounts filesystems that **disko** declares; it has no
flag to mount arbitrary extra filesystems. If disko only knows about the NVMe,
the bootloader install writes `extlinux.conf` and kernels into `@root/boot` on
the NVMe instead of onto the SD card. The generation may boot once by luck, and
then the next boot's impermanence reset deletes `@root` and the bootloader with
it.

`pi5.sdBoot` describes the SD card's **existing** FAT + ext4 partitions. That
makes `nixos-anywhere --disko-mode mount` mount both disks and lets the
bootloader step succeed automatically. It is intended for mount mode; in create
mode its `preCreateHook` verifies that the disk is already the expected
two-partition MBR layout and aborts otherwise, so a blank or damaged SD is
reflashed rather than silently repartitioned. `destroy = false` keeps the disk
out of disko's destroy stage as well.

### NVMe-only boot mechanics

1. **U-Boot 2026.10 is required.** The flake pins a separate `nixpkgs-uboot`
   input and applies Torsten Duwe's series (DMA-ranges parent walk, sandbox
   test, NVMe defconfig) plus the upstream change adding NVMe to
   `boot_targets` in `rpi.env`. As of 2026-12-06, those three fixes are in the
   Raspberry Pi maintainer's U-Boot 2027.01 merge, but not in upstream
   `master`, `next`, or `v2027.01-rc1` through `rc3`; the sandbox test is
   absent from that merge. Keep the patches on the pinned build; details and
   links are in `pkgs/uboot-nvme/README.md`.
   `packages.aarch64-linux.uboot-nvme` exposes the build.
2. **The EEPROM is declarative, and the installer has to carry it.** The
   installed `nvme-boot` host declares `BOOT_ORDER=0xf416` (NVMe → SD → USB →
   restart) and `PCIE_PROBE=1` through `pi5.eeprom`, but it cannot boot the first
   time to apply them. `lib.mkPi5Installer`'s `eeprom` argument puts the same
   settings on the installer, which is the only system that runs before the NVMe
   boots. Keep the two in sync; they are one let-binding in the consuming flake.
3. **Partition priorities are load-bearing.** disko creates partitions in
   priority order. `firmware = 100`, `boot = 200`, `root = 9001`. Without the
   explicit priorities, `/boot` takes the first 2 GiB and the 8 MiB..264 MiB
   firmware partition overlaps it.
4. **`/boot` is ext4 and legacy-BIOS-bootable.** U-Boot's extlinux bootflow reads
   ext4, and the GPT attribute bit 2 marks the partition bootable. Do not put
   `/boot` on btrfs.
5. **U-Boot scans MMC before NVMe.** The upstream patch sets
   `boot_targets=mmc usb nvme pxe dhcp`: MMC and USB precede NVMe, and
   network boot follows it. An inserted installer SD therefore takes
   precedence for recovery; a bootable USB device also takes precedence over
   NVMe. Remove the SD for normal NVMe-only boots.
6. **No `boot-sd` module in the NVMe-only stack.** The NVMe-only layout declares
   `/boot` and `/boot/firmware` from the NVMe, so `nixos-anywhere` mounts them
   from the target disk. Adding `boot-sd` as well would give disko two `/boot`
   definitions and is rejected by an assertion.
7. **The hardware proof used `resetRoot = false`.** The 2026-10-30 4 GB bring-up
   disabled the per-boot `@root` reset to isolate the boot-chain change. The root
   wipe only touches the btrfs partition, but re-enable it deliberately and
   verify that `/boot`, `/nix`, and `/persist` survive.

### EEPROM mechanics

`systemd.services.pi5-eeprom` runs `modules/eeprom-apply.sh` once per boot and
again when the rendered config changes. The details that keep it safe:

1. **Compare before flashing.** The script reads the running configuration with
   `rpi-eeprom-config` and applies only when a declared key differs. Applying
   unconditionally would write the SPI EEPROM on every boot. The comparison is
   case-insensitive so a hexadecimal value that comes back in a different case
   does not look like drift.
2. **It writes the SPI EEPROM, not files for the next boot.** On BCM2712,
   `rpi-eeprom-update` defaults to an immediate flashrom update, and the nixpkgs
   package does not ship `rpi-eeprom-ab`, so the AB path is not used. The write
   happens during activation; the new settings take effect on the next power
   cycle.
3. **The package selects the bootloader version too.** `rpi-eeprom-config
   --apply` merges the config into the newest image in `pi5.eeprom.package`, so
   changing the package pin also changes the bootloader. The 26.11 pin ships
   the `-2712` release, which includes the Pi 5 images.
4. **Settings are overrides, not a complete config.** A key removed from
   `pi5.eeprom.settings` is left alone on the board; set the bootloader's default
   value explicitly to revert it. The EEPROM is board state: it survives
   reinstalls and is not undone by a rollback.
5. **Failures are recoverable, but only with a recovery SD.** A power cut during
   the flash leaves `recovery.bin` on `/boot/firmware`, which the bootloader
   retries. An invalid image needs a bootloader-recovery SD card; a valid config
   always falls back to SD.

### Root-wipe mechanics

`boot.initrd.systemd.services.root-wipe` runs before `sysroot.mount`, deletes
`@root`, and recreates it empty. Several details are load-bearing:

1. **`RemainAfterExit = true` is required.** Without it, systemd started the unit
   twice per boot. Two near-simultaneous mount + delete/create sequences against
   the same btrfs device reliably hung the entire boot with no further console
   output.
2. **Mount the top level with `subvol=/`.** Mounting the filesystem's default
   subvolume would make `/btrfs_tmp/@root` resolve inside that subvolume instead
   of the top level.
3. **Fail closed.** The unit is `RequiredBy=sysroot.mount`, not merely wanted, so
   a failed wipe stops the boot instead of mounting a partially wiped root.
4. **Delete nested subvolumes first, to a fixed point.** systemd auto-creates
   `@root/srv`, `@root/var/lib/portables`, `@root/var/lib/machines`, `@root/tmp`,
   and `@root/var/tmp` on first boot. `btrfs subvolume list` is parent-first, so
   the script repeats deletion passes until no more progress is made. The child
   list lives in `/run`, not on the btrfs top level.
5. **The initrd shell has no `awk`.** It also does not reliably support bash
   arrays or process substitution. The module parses `btrfs subvolume list` with
   a POSIX `while read` loop; do not replace it with a "nicer" pipeline.
6. **Do not mark `/boot` or `/boot/firmware` `neededForBoot`.** U-Boot has already
   loaded the kernel and initrd before Linux starts. Forcing initrd to probe
   SD/MMC while NVMe PCIe enumeration is happening contributed to early-boot
   hangs.
7. **Assertions guard the catastrophic cases:** `@nix` must mount at `/nix`,
   exactly one subvolume must mount at `/`, and the persist/snapshot mounts must
   be declared btrfs filesystems. `checks.assertions` matches their messages, so
   a renamed option cannot silently disable a guard.

### Vendor kernel and module closure

The profile's vendor kernel is deliberate; see the architecture section. The
`makeModulesClosure` overlay with `allowMissing = true` is also required: the
initrd wants modules the vendor kernel fork does not build. This is independent
of `hardware.enableAllHardware`.

### disko's legacy-table warning

Evaluating any host prints disko's "legacy table is outdated" warning for the SD
card. The SD is MBR/msdos, and disko's newer `gpt` type addresses partitions by
GPT partlabel, so it cannot describe this disk. disko offers no way to silence
just this warning (nix-community/disko#812). It is harmless because the SD
description is mount-only.

### No kexec / root SSH on the installer

`nixos-anywhere` hardcodes root SSH for targets with `system.nixos.variant_id =
"installer"`, and there is no flag to override it. The installer therefore
allows root SSH with keys. This is acceptable because the image is throwaway and
reflashed before every use. Skipping kexec (for Pi 5 stability) and disabling
root SSH on the installer are mutually exclusive.

### Unchecked hardware assumptions

- U-Boot v2026.10's stock `rpi_arm64_defconfig` lacks NVMe support. As of
  2026-12-06, the DMA-ranges fix and NVMe config are in the Raspberry Pi
  maintainer's U-Boot 2027.01 merge, but not in upstream `master` or `next`;
  the sandbox test is not in that merge. The NVMe-only path therefore keeps
  the patch set in `pkgs/uboot-nvme/` and a secondary `nixpkgs-uboot` pin.
  Remove both once the pinned U-Boot release contains the fixes and compatible
  boot-order behavior.
- Some M.2 HATs have NVMe adapter/EEPROM quirks. The 4 GB proof used a non-HAT+
  adapter that needed `PCIE_PROBE=1` and `dtparam=pciex1`; HAT+ carriers may not.
  Validate on your carrier.
- The 8 GB board has not been migrated to the NVMe-only layout. The hardware
  proof is on a disposable 4 GB board; treat a first install from this repository
  as a bring-up.
- Use the 27 W USB-C PSU and active cooling for sustained load on either board.
- The vendor kernel is not in a public Hydra jobset. A `nix flake update` that
  bumps `nixos-hardware` can mean a long local `linux-rpi` build; update inputs
  deliberately and warm your binary cache.

## Development

```bash
nix develop        # provides nixos-anywhere, zstd, shellcheck, nixfmt, fd
nix flake check   # eval-all + assertions + fmt + shellcheck
nix fmt
```

`nix flake check` evaluates an installer configuration, the two stack
configurations the `checks` build for assertion testing, and the negative
assertion cases, but does not build the aarch64-linux system or image. Build
those with an aarch64-linux builder:

```bash
# from the consuming flake, which owns the real installer image:
nix build .#images.<name>
nix build .#checks.aarch64-linux.uboot-nvme
nix build .#checks.aarch64-linux.eeprom
```

`packages.aarch64-linux.uboot-nvme` exposes the patched U-Boot for manual
inspection:

```bash
nix build .#packages.aarch64-linux.uboot-nvme
strings result/u-boot.bin | grep -E '^boot_targets=|preboot=|U-Boot 2026'
```

### Verification status

- The previous revision passed `nix flake check` on an Apple Silicon macOS host
  (eval-all, formatting, shellcheck, and the assertion cases). Its
  `checks.aarch64-linux.uboot-nvme` also built and passed on aarch64 Linux.
  The updated U-Boot derivation and check still need to be built.
- The bootstrap image built from these modules completed through an
  aarch64-linux builder: a 4.26 GiB raw image, 1.41 GiB compressed. The FAT
  partition contains the Pi 5 DTBs, `u-boot.bin`, and a `config.txt` with
  `kernel=u-boot.bin` and `arm_64bit=1`; the ext4 partition contains
  `extlinux.conf` pointing at the vendor `linux-rpi` kernel and initrd (6.18.50
  at extraction time).
- The earlier U-Boot build tested on hardware in `2026-10-30-rpi5-bootloader`
  used the DMA-ranges parent walk and removed `boot_targets`. The replacement
  upstream boot-target patch separately records a 4 GB hardware test, but the
  exact current derivation has not been tested on hardware. Its expected
  strings include `preboot=pci enum; usb start; nvme scan;` and
  `boot_targets=mmc usb nvme pxe dhcp`.
- The EEPROM config is rendered and checked at evaluation time
  (`checks.aarch64-linux.eeprom`), and `modules/eeprom-apply.sh` is
  shellchecked. The flashrom path has **not** been run on hardware from this
  module; the 2026-10-30 bring-up applied the same settings by hand.
- The SD-boot design and the individual mechanics were verified on real hardware
  in the source project: vendor kernel boot with RP1 (USB + Ethernet) alive,
  NVMe enumerated on PCIe, the full impermanence mount tree, the root-wipe
  `RemainAfterExit` fix across consecutive clean reboots, `nixos-anywhere` hard
  reset and `--disko-mode mount` soft reset, and a `/` marker disappearing after
  reboot while the `/persist` marker survived.
- The NVMe-only chain was verified on a disposable 4 GB board in
  `2026-10-30-rpi5-bootloader`: EEPROM `BOOT_ORDER=0xf416`, `PCIE_PROBE=1`,
  `dtparam=pciex1`; SD removed, firmware `Boot mode: NVME (06)`, U-Boot booted
  `nvme#0.blk#1.bootdev.part_2` with extlinux, root on NVMe btrfs, no failed
  units; a generation switch and rollback survived reboot; with the installer SD
  inserted U-Boot booted `mmc@fff000.bootdev.part_2` and the installer, proving
  the recovery path.

**The extracted modules have not yet been booted on hardware.** Treat a first
install from this repository as a bring-up test.

## Out of scope

Application workloads: incus, WireGuard, Unbound/DNS, sops, the caching layer,
Grafana Alloy, the NVMe SMART wear collector, and host inventory conveniences.
Those are application or fleet concerns, not the Pi 5 + NVMe boot layer.
