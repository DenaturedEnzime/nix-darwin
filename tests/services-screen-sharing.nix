{ config, ... }:

{
  services.screenSharing = {
    enable = true;
    localOnly = true;
    passwordFile = "/run/secrets/vnc password";
  };

  test = ''
    echo >&2 "checking the order of the Screen Sharing setup in /activate"
    sed -n '/^echo "configuring Screen Sharing/,/^launchctl bootstrap\|^  launchctl bootstrap/p' ${config.out}/activate > setup
    line() {
      grep -nF -- "$1" setup | tail -n 1 | cut -d : -f 1
    }
    order=(
      "$(line "-screen-sharing-password '/run/secrets/vnc password')")"
      "$(line '  stopScreenSharing')"
      "$(line 'VNCOnlyLocalConnections -bool true')"
      "$(line '"$screenSharingPassword" > /Library/Preferences/com.apple.VNCSettings.txt')"
      "$(line 'VNCLegacyConnectionsEnabled -bool true')"
      "$(line 'launchctl enable system/com.apple.screensharing')"
      "$(line 'launchctl bootstrap system /System/Library/LaunchDaemons/com.apple.screensharing.plist')"
    )
    previous=0
    for number in "''${order[@]}"; do
      test "$number" -gt "$previous"
      previous=$number
    done

    echo >&2 "checking the password conversion"
    convert=$(grep -o '/nix/store/[^ ]*-screen-sharing-password' setup)
    converts() {
      printf "$1" > password
      test "$("$convert" password)" = "$2"
    }
    converts 'abc\n' 7656326E8BA8C5E2FF1C39567390ADCA
    converts 'Abcd2345\n' 5656320AB99BF1D7FF1C39567390ADCA
    converts 'Abcd2345 is longer' 5656320AB99BF1D7FF1C39567390ADCA
    converts ' \\"$*~\n' 3768734AA1D6C5E2FF1C39567390ADCA

    echo >&2 "checking that unusable passwords are refused"
    refuses() {
      printf "$1" > password
      (! "$convert" password > converted 2> error)
      test ! -s converted
      grep -F "$2" error
    }
    refuses "" 'is empty'
    refuses '\nabc' 'is empty'
    refuses 'p\303\244ss' 'printable ASCII'
    refuses 'abc\r\n' 'printable ASCII'
    (! "$convert" missing 2> error)
    grep -F "doesn't exist" error
  '';
}
