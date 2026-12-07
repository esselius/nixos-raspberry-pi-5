{
  config,
  lib,
  options,
  ...
}:
let
  cfg = config.pi5.timesync;

  # The impermanence module is optional: this file also works on its own, where
  # there is no pi5.impermanence option to extend.
  hasImpermanence = options.pi5 ? impermanence;

  # systemd-timesyncd saves the last known time here. The Pi 5 has no RTC and
  # @root is reset on every boot, so this is the only clock state that can
  # survive a reboot.
  clockDirectory = "/var/lib/systemd/timesync";
in
{
  options.pi5.timesync = {
    enable = lib.mkEnableOption ''
      systemd-timesyncd, the NTP client for a board without a real-time clock
    '';

    persistClock = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Persist systemd-timesyncd's clock file
        ({file}`/var/lib/systemd/timesync`) through
        {option}`pi5.impermanence.persistPath`.

        The Pi 5 has no RTC, and the root subvolume is reset on every boot.
        Without this directory the clock starts from scratch each boot and only
        converges once the network is up. It has no effect unless the
        impermanence module is imported.
      '';
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      # NixOS already defaults this to true outside containers, but an explicit
      # definition keeps the intent here and survives changes to that default.
      services.timesyncd.enable = lib.mkDefault true;
    })

    (lib.mkIf (cfg.enable && cfg.persistClock && hasImpermanence) {
      pi5.impermanence.extraDirectories = [ clockDirectory ];
    })
  ];
}
