{
  config,
  pkgs,
  username,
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

  systemd = {
    services.chrome-graceful-shutdown = {
      description = "Gracefully stop Chrome before shutdown";
      wantedBy = [ "multi-user.target" ];
      after = [ "greetd.service" ];
      restartIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = username;
        ExecStop = pkgs.writeShellScript "stop-chrome" ''
          main_pid=$(${pkgs.procps}/bin/pgrep --oldest --exact chrome) || true
          if [ -n "$main_pid" ]; then
            kill -SIGTERM "$main_pid"
            ${pkgs.coreutils}/bin/timeout 30 ${pkgs.procps}/bin/pidwait --exact chrome || true
          fi
        '';
        TimeoutStopSec = 45;
      };
    };

    # Dumping a crashed process writes its whole address space to disk before
    # compressing it, which stalls the machine for minutes on large ones. Only
    # ProcessSizeMax skips that write, Storage just drops the result.
    coredump.settings.Coredump = {
      Storage = "none";
      ProcessSizeMax = 0;
    };

    # A switch would restart PipeWire under its running clients, which drops
    # audio and makes waybar's pulseaudio module abort. Instead, an update
    # takes effect when the user manager starts again: at a login after every
    # session (tmux and SSH included) has ended, or a reboot. To apply it right
    # away, run `systemctl --user restart pipewire pipewire-pulse wireplumber`
    # followed by `swaymsg reload`, which brings back the bar the restart
    # crashes. Their sockets are only restarted together with the services, so
    # they stay as well.
    user.services = {
      pipewire.restartIfChanged = false;
      pipewire-pulse.restartIfChanged = false;
      wireplumber.restartIfChanged = false;
    };

    # Order every login session before the Chrome stop hook, so it runs before
    # the session is torn down. The drop-in applies to all session-N.scope
    # units, whatever number greetd's session gets.
    units."session-.scope" = {
      overrideStrategy = "asDropin";
      text = ''
        [Unit]
        Before=chrome-graceful-shutdown.service
      '';
    };
  };

  services = {
    blueman.enable = true;

    fail2ban = {
      enable = true;
      jails.sshd.settings = {
        maxretry = 3;
        findtime = 600;
        bantime = 3600;
      };
    };

    greetd = {
      enable = true;
      settings = {
        default_session = {
          command = "${config.programs.sway.package}/bin/sway";
          user = username;
        };
      };
    };

    fstrim.enable = true;
    fwupd.enable = true;

    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
      wireplumber.extraConfig = {
        "10-disable-bluez-seat-monitoring" = {
          "wireplumber.profiles".main."monitor.bluez.seat-monitoring" = "disabled";
        };

        # The flight yoke announces a mixer it does not implement. Keeping it in
        # the graph makes wireplumber poll that mixer and the kernel log
        # "sticky mixer values" a few times per second. It has no audio use, and
        # dropping it also frees ALSA card 0 and keeps it out of the mixer UIs.
        "11-ignore-velocityone-flight" = {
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
      };
    };

    journald.settings.Journal = {
      RateLimitBurst = 3000;
      SystemMaxUse = "500M";
    };

    openssh = {
      enable = true;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        X11Forwarding = false;
        # Termius on iOS does not answer the DA1 query, so fish would wait 10s
        SetEnv = "fish_features=no-query-term";
      };
    };

    earlyoom = {
      enable = true;
      freeMemThreshold = 5;
      freeSwapThreshold = 10;
      enableNotifications = true;
    };
    sysstat.enable = true;

    ratbagd.enable = true;
  };
}
