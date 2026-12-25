{ config, pkgs, ... }:

let
  # `--print-path` fails if $selected is empty. Any other call is printed and
  # fails, as that shouldn't stop activation.
  xcode-select = pkgs.writeShellScriptBin "xcode-select" ''
    if [[ $1 == --print-path ]]; then
      [[ -n $selected ]]
    else
      echo "$@"
      exit 1
    fi
  '';

  activation = pkgs.writeText "apple-developer-tools-activation" config.system.activationScripts.appleDeveloperTools.text;
in

{
  system.primaryUser = "test-apple-developer-tools-user";
  environment.appleDeveloperTools.block = true;

  test = ''
    developerDir=${config.environment.variables.DEVELOPER_DIR}
    echo checking DEVELOPER_DIR in shell and launchd environments >&2
    grep -F "export DEVELOPER_DIR=\"$developerDir\"" ${config.system.build.setEnvironment}
    grep -F "launchctl setenv DEVELOPER_DIR '$developerDir'" ${config.out}/activate

    echo checking the stub is selected through /etc in /activate >&2
    test "$(readlink ${config.out}/etc/apple-developer-tools-disabled)" = "$developerDir"
    grep -F "xcode-select --switch /etc/apple-developer-tools-disabled" ${config.out}/activate

    # $1: the selected developer directory, if any
    activate() {
      selected=$1 PATH=${xcode-select}/bin:$PATH bash -e -o pipefail ${activation}
    }

    echo checking activation selects the stub if nothing is selected >&2
    calls=$(activate "")
    test "$calls" = "--switch /etc/apple-developer-tools-disabled"

    echo checking activation keeps an existing selection >&2
    calls=$(activate /Applications/Xcode.app/Contents/Developer)
    test -z "$calls"

    expectBlocked() {
      tool=$1
      shift
      status=0
      "$@" > stdout 2> stderr || status=$?
      test "$status" -eq 127
      test ! -s stdout
      grep -F "$tool: blocked by environment.appleDeveloperTools.block." stderr
    }

    echo checking the stub names the requested tool >&2
    expectBlocked xcrun "$developerDir/usr/bin/xcrun" --show-sdk-path
    expectBlocked xcrun "$developerDir/usr/bin/xcrun" not-an-apple-tool
    expectBlocked xcrun "$developerDir/usr/bin/xcrun"

    # Apple's shims aren't available in the Nix sandbox
    if [[ -x /usr/bin/git ]]; then
      expectBlocked git "$developerDir/usr/bin/xcrun" git --version

      echo checking an Apple shim dispatches to the stub >&2
      DEVELOPER_DIR="$developerDir" expectBlocked git /usr/bin/git --version
    fi
  '';
}
