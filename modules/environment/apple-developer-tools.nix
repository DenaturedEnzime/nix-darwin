{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Apple's /usr/bin shims exec `$DEVELOPER_DIR/usr/bin/xcrun <tool> <args>`.
  # Direct xcrun calls start with options such as `--show-sdk-path`.
  xcrunBlocker = pkgs.writeShellScript "apple-developer-tools-xcrun-blocker" ''
    tool=xcrun
    case "''${1-}" in
      "" | -* | */*) ;;
      *) if [ -x "/usr/bin/$1" ]; then tool=$1; fi ;;
    esac
    {
      printf '%s\n' "$tool: blocked by environment.appleDeveloperTools.block."
      printf '%s\n' "If a Nix package provides this command, add it to environment.systemPackages or your development shell."
      printf '%s\n' "To use an installed Xcode or Command Line Tools instead, set DEVELOPER_DIR to its path."
    } >&2
    exit 127
  '';

  blockedDeveloperDir = pkgs.linkFarm "apple-developer-tools-disabled" [
    {
      name = "usr/bin/xcrun";
      path = xcrunBlocker;
    }
  ];
in
{
  meta.maintainers = [
    lib.maintainers.gordon01 or "gordon01"
  ];

  options.environment.appleDeveloperTools.block = lib.mkOption {
    type = lib.types.bool;
    default = false;
    example = true;
    description = ''
      Whether to block Apple's developer-tool shims to avoid the macOS
      Command Line Tools install or update prompt.
      The stub points users to Nix-provided tools.
      This option does not change {env}`PATH` or uninstall Xcode.
      Nix-managed tools that do not rely on Apple's developer tools remain
      available.

      This sets {env}`DEVELOPER_DIR` to the stub, and also selects the stub
      with {command}`xcode-select` for all users, unless Xcode or the Command
      Line Tools are already selected or in their default location.

      To use installed tools anyway, set {env}`DEVELOPER_DIR` to their path, for
      example `DEVELOPER_DIR=/Library/Developer/CommandLineTools /usr/bin/git`.
      Tools installed after the stub was first selected, even while this option
      was disabled, may also need selecting with {command}`xcode-select --switch`.

      New shells need to be started for changes to take effect. After disabling
      this option, log out and back in, as newly started apps otherwise keep
      the old {env}`DEVELOPER_DIR`.
    '';
  };

  config = lib.mkIf config.environment.appleDeveloperTools.block {
    system.requiresPrimaryUser = [ "environment.appleDeveloperTools.block" ];
    environment.variables.DEVELOPER_DIR = "${blockedDeveloperDir}";
    launchd.user.envVariables.DEVELOPER_DIR = "${blockedDeveloperDir}";

    # Selected through `/etc` so that `xcode-select` always uses the current stub,
    # and ignores the selection once this option is disabled.
    environment.etc."apple-developer-tools-disabled".source = blockedDeveloperDir;

    system.activationScripts.appleDeveloperTools.text = ''
      if ! xcode-select --print-path &> /dev/null; then
        echo >&2 "blocking Apple's developer tools..."
        xcode-select --switch /etc/apple-developer-tools-disabled \
          || echo >&2 "warning: failed to select the Apple developer tools stub"
      fi
    '';
  };
}
