{ config, ... }:

{
  services.screenSharing = {
    enable = false;
    passwordFile = "/run/secrets/vnc-password";
  };

  test = ''
    echo >&2 "checking that Screen Sharing is turned off in /activate"
    grep '^stopScreenSharing$' ${config.out}/activate
    grep 'launchctl disable system/com.apple.screensharing' ${config.out}/activate
    grep 'launchctl bootout system/com.apple.screensharing' ${config.out}/activate
    (! grep 'launchctl enable system/com.apple.screensharing' ${config.out}/activate)
    (! grep 'launchctl bootstrap system .*com.apple.screensharing' ${config.out}/activate)

    echo >&2 "checking that password logins are turned off in /activate"
    grep 'VNCLegacyConnectionsEnabled -bool false' ${config.out}/activate
    grep 'rm -f /Library/Preferences/com.apple.VNCSettings.txt' ${config.out}/activate
    (! grep '/run/secrets/vnc-password' ${config.out}/activate)
  '';
}
