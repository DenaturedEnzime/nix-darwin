{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.screenSharing;

  service = "system/com.apple.screensharing";
  preferences = "/Library/Preferences/com.apple.RemoteManagement";
  vncSettings = "/Library/Preferences/com.apple.VNCSettings.txt";

  usePassword = cfg.enable == true && cfg.passwordFile != null;

  # Prints the password in the given file the way macOS stores it: 16 bytes in
  # hexadecimal, each XORed with a fixed value. `kickstart -setvncpw` does the
  # same, but takes the password as an argument, which every user can see.
  convertPassword = pkgs.writeShellScript "screen-sharing-password" ''
    # Handle the password as bytes
    LC_ALL=C

    fail() {
      printf >&2 '\e[1;31merror: services.screenSharing.passwordFile: %s\e[0m\n' "$1"
      exit 1
    }

    [[ -r "$1" ]] || fail "$1 doesn't exist or can't be read"

    password=
    IFS= read -r password < "$1"
    [[ -n "$password" ]] || fail "the first line of $1 is empty"
    # VNC viewers don't agree on how to encode anything else
    [[ "$password" != *[!\ -~]* ]] || fail "the password in $1 has characters other than printable ASCII"

    password=''${password:0:8}
    for i in {0..15}; do
      printf -v byte %d "'""''${password:i:1}"
      printf %02X $((byte ^ (23 + i * 29) & 255))
    done
  '';
in
{
  meta.maintainers = [
    lib.maintainers.Enzime or "Enzime"
  ];

  options.services.screenSharing = {
    enable = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = null;
      description = ''
        Whether to enable macOS's built-in Screen Sharing.

        The default is null which means let macOS manage Screen Sharing and
        its settings.

        macOS may refuse connections or only let viewers watch until Screen
        Sharing has been turned off and on once in System Settings > General >
        Sharing, which gives it permission to record and control the screen.

        `false` also turns off password logins for VNC viewers and deletes
        their password.
      '';
    };

    passwordFile = lib.mkOption {
      type = lib.types.nullOr lib.types.externalPath;
      default = null;
      example = "/run/secrets/vnc-password";
      description = ''
        File with the password for VNC viewers on its first line, in printable
        ASCII. VNC only uses the first 8 characters.

        `null` turns password logins off and deletes the password. Logging in
        with a macOS account works either way.

        The file is read during activation, so it has to exist by then. If a
        secret manager only creates it later in the same activation, activate
        once before setting this option.

        VNC passwords are weak, and macOS stores this one in a form that root
        can reverse. Consider {option}`services.screenSharing.localOnly`.
      '';
    };

    localOnly = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to only accept connections from this Mac. This includes
        connections that something on this Mac forwards, such as
        {command}`ssh -L`.

        macOS closes other connections before asking for a login, but still
        listens on all interfaces, so the port looks open from other devices.
      '';
    };
  };

  config = lib.mkIf (cfg.enable != null) {
    # Last, so that a problem with the password doesn't keep other services from
    # being updated
    system.activationScripts.launchd.text = lib.mkAfter ''
      echo "configuring Screen Sharing..." >&2

      screenSharingPreference() {
        # macOS ignores these preferences if they aren't booleans, while
        # `defaults read` also prints 1 for the integer and the string
        if [[
          "$(defaults read-type ${preferences} "$1" 2> /dev/null)" == "Type is boolean"
          && "$(defaults read ${preferences} "$1" 2> /dev/null)" == 1
        ]]; then
          echo true
        else
          echo false
        fi
      }

      stopScreenSharing() {
        # Keeps it off, also after a reboot, if activation fails before it's
        # enabled again
        launchctl disable ${service}

        if launchctl print ${service} &> /dev/null; then
          launchctl bootout ${service} || true
          for _ in {1..50}; do
            launchctl print ${service} &> /dev/null || return 0
            sleep 0.2
          done
          printf >&2 '\e[1;31merror: Screen Sharing is still running, not changing its settings\e[0m\n'
          exit 1
        fi
      }

      # Fails before anything is changed if there's a problem with the password
      screenSharingPassword=${lib.optionalString usePassword "$(${convertPassword} ${lib.escapeShellArg cfg.passwordFile})"}
      ${lib.optionalString (!cfg.enable) ''

        stopScreenSharing
      ''}
      if [[
        "$(screenSharingPreference VNCOnlyLocalConnections)" != ${lib.boolToString cfg.localOnly}
        || "$(screenSharingPreference VNCLegacyConnectionsEnabled)" != ${lib.boolToString usePassword}
        || "$(cat ${vncSettings} 2> /dev/null)" != "$screenSharingPassword"
      ]]; then
        # While it runs it keeps using the old settings, and so do open sessions
        stopScreenSharing

        defaults write ${preferences} VNCOnlyLocalConnections -bool ${lib.boolToString cfg.localOnly}
        rm -f ${vncSettings}
        ${lib.optionalString usePassword ''
          (umask 077; printf %s "$screenSharingPassword" > ${vncSettings})
        ''}
        defaults write ${preferences} VNCLegacyConnectionsEnabled -bool ${lib.boolToString usePassword}
      fi
      ${lib.optionalString cfg.enable ''

        launchctl enable ${service}
        if ! launchctl print ${service} &> /dev/null; then
          launchctl bootstrap system /System/Library/LaunchDaemons/com.apple.screensharing.plist
        fi
      ''}
    '';
  };
}
