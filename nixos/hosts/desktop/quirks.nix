# Workarounds for the hardware of this machine
{
  config,
  pkgs,
  modulesPath,
  ...
}:
let
  acpPaths = "${config.services.pipewire.package}/share/alsa-card-profile/mixer/paths";
  # Copy a mixer path with the given boost element pinned at 0 dB.
  noBoost =
    jack:
    pkgs.runCommand "analog-input-${jack}-mic.conf" { } ''
      awk -v element="[Element ${pkgs.lib.toSentenceCase jack} Mic Boost]" '
        /^\[/ { boost = ($0 == element) }
        boost && /^volume = merge$/ { print "volume = zero"; done = 1; next }
        boost && /^override-map/ { next }
        { print }
        END { exit !done }
      ' ${acpPaths}/analog-input-${jack}-mic.conf > $out
    '';
in
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  # PipeWire folds the codec's +30 dB mic boost into the input slider, so
  # 100% means +60 dB on the ALC897 mic jacks and the headset mic clips. Keep
  # the boost at 0 dB and leave only the capture stage on the slider, so 100%
  # is +30 dB. The include needs the common file alongside.
  environment.etc = {
    "alsa-card-profile/mixer/paths/analog-input-front-mic.conf".source = noBoost "front";
    "alsa-card-profile/mixer/paths/analog-input-rear-mic.conf".source = noBoost "rear";
    "alsa-card-profile/mixer/paths/analog-input-mic.conf.common".source =
      "${acpPaths}/analog-input-mic.conf.common";
  };

  # The flight yoke announces a mixer it does not implement. Keeping it in
  # the graph makes wireplumber poll that mixer and the kernel log
  # "sticky mixer values" a few times per second. It has no audio use, and
  # dropping it also frees ALSA card 0 and keeps it out of the mixer UIs.
  services.pipewire.wireplumber.extraConfig."11-ignore-velocityone-flight" = {
    "monitor.alsa.rules" = [
      {
        matches = [
          {
            "device.name" = "alsa_card.usb-Turtle_Beach_VelocityOne_Flight_VelocityOne_Flight-02";
          }
        ];
        actions.update-props."device.disabled" = true;
      }
    ];
  };

  services.udev.extraRules = ''
    # The CPU package energy counter for waybar/power. Readable by wheel only,
    # since the counter leaks information about the running code (PLATYPUS).
    SUBSYSTEM=="powercap", KERNEL=="intel-rapl:0", ACTION=="add", RUN+="${pkgs.coreutils}/bin/chgrp wheel /sys/class/powercap/%k/energy_uj", RUN+="${pkgs.coreutils}/bin/chmod g+r /sys/class/powercap/%k/energy_uj"

    # The second HID interface of the Turtle Beach VelocityOne Flight yoke fails
    # once polled, and usbhid then resets the whole device about every second
    # until nothing has it open. Any program opening its event node starts that,
    # for example Chrome when a page calls navigator.getGamepads().
    ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", ATTRS{idVendor}=="10f5", ATTRS{idProduct}=="7001", ATTR{bInterfaceNumber}=="01", ATTR{authorized}="0"
  '';
}
