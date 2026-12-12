# kirin on NixOS: `kirin.enable = true; kirin.user = "name";` is all it
# takes. The module turns on what the shell runs on (Hyprland, sound,
# network, Bluetooth, power, polkit, portals, fonts…) and starts the session
# through greetd; everything it turns on is a default (mkDefault), so the
# system's own config wins wherever it says otherwise.
#
# The shell itself (Quickshell config, Hyprland config) isn't in the store:
# it's the checkout in ~/.kirin, a git repository to change and commit (a
# fork's too: kirin.repo). Each login runs `kirin init` first, which clones
# it if it isn't there (or copies this source, offline), links it into the
# home directory (install/manifest.toml) and makes the default colours.
#
# Compiled parts are built here: Hyprland and the titlebar plugin from
# kirin's own nixpkgs (the plugin must match Hyprland exactly); Quickshell
# and its video module from the system's (the module must match its Qt).
# A plugin of your own from ~/.kirin: `kirin plugins build`.
{ self, nixpkgs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.kirin;
  system = pkgs.stdenv.hostPlatform.system;
  upstream = nixpkgs.legacyPackages.${system};
  manifest = builtins.fromTOML (builtins.readFile ../install/manifest.toml);
  # What Neovim opens (in the preferred terminal): text, logs, configs and code.
  textTypes = [
    "text/plain"
    "text/markdown"
    "text/x-log"
    "text/x-readme"
    "application/x-zerosize"
    "application/json"
    "application/toml"
    "application/x-yaml"
    "application/yaml"
    "text/x-ini"
    "application/xml"
    "text/xml"
    "text/x-nix"
    "application/x-desktop"
    "text/x-python"
    "text/x-python3"
    "application/x-shellscript"
    "text/x-csrc"
    "text/x-chdr"
    "text/x-c++src"
    "text/x-c++hdr"
    "application/javascript"
    "text/javascript"
    "text/css"
    "text/x-lua"
    "text/rust"
    "text/x-go"
    "text/x-makefile"
    "text/x-cmake"
  ];
  attr = name: lib.getAttrFromPath (lib.splitString "." name) pkgs;

  # Sources copied on their own (builtins.path), not as part of kirin's
  # tree: rebuilt only when they change, not with every commit of kirin
  # (a new titlebar plugin means logging out to load it).
  own = name: path: builtins.path { inherit name path; };
  kirinBars = upstream.callPackage ./pkgs/kirin-bars.nix {
    src = own "kirin-bars-src" ../plugins/bars;
  };
  kirinVideo = pkgs.callPackage ./pkgs/kirin-video.nix {
    src = own "kirin-video-src" ../plugins/video;
  };
  quickshell = pkgs.callPackage ./pkgs/quickshell-multimedia.nix {
    extraQmlModules = [ kirinVideo ];
  };
  kirinCli = pkgs.callPackage ./pkgs/kirin-cli.nix { src = own "kirin-cli-src" ../cli; };

  # What to share when an app asks to see the screen: kirin's picker
  # (quickshell modules/picker), run by xdg-desktop-portal-hyprland
  # (config/hypr/xdph.conf). It asks the shell over IPC and waits for the
  # answer file; without the shell, Hyprland's own picker.
  sharePicker = pkgs.writeShellScriptBin "kirin-share-picker" ''
    allow=false
    [ "''${1:-}" = --allow-token ] && allow=true
    answer="''${XDG_RUNTIME_DIR:-/tmp}/kirin-share-$$"
    rm -f "$answer"
    if ! env -u LD_LIBRARY_PATH ${quickshell}/bin/qs -c kirin ipc call picker open "$answer" "$allow" "''${XDPH_WINDOW_SHARING_LIST:-}" > /dev/null 2>&1; then
      exec hyprland-share-picker "$@"
    fi
    # Two minutes at most (the portal waits for this).
    for _ in $(${pkgs.coreutils}/bin/seq 1200); do
      if [ -e "$answer" ]; then
        ${pkgs.coreutils}/bin/cat "$answer"
        rm -f "$answer"
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 0.1
    done
    env -u LD_LIBRARY_PATH ${quickshell}/bin/qs -c kirin ipc call picker cancel > /dev/null 2>&1
    exit 1
  '';

  # The session greetd starts: the checkout and links first (Hyprland reads
  # its config as it starts), then Hyprland. A failed init doesn't keep the
  # session from starting.
  session = pkgs.writeShellScript "kirin-session" ''
    export KIRIN_DIR="$HOME/${cfg.path}"
    export KIRIN_REPO=${lib.escapeShellArg cfg.repo}
    export KIRIN_SOURCE=${self}
    ${kirinCli}/bin/kirin init --session > "''${XDG_RUNTIME_DIR:-/tmp}/kirin-init.log" 2>&1 || true
    exec start-hyprland > /dev/null 2>&1
  '';
in
{
  imports = [
    ./boot.nix
    ./battery.nix
    ./sleep.nix
    ./hibernation.nix
    (import ./update.nix { inherit self; })
  ];

  options.kirin = {
    enable = lib.mkEnableOption "the kirin shell";

    user = lib.mkOption {
      type = lib.types.str;
      description = "The user whose session greetd starts (kirin's lock screen is the login).";
    };

    path = lib.mkOption {
      type = lib.types.str;
      default = ".kirin";
      description = "The checkout of kirin, relative to the home directory.";
    };

    fonts.microsoft = lib.mkEnableOption ''
      Microsoft's core fonts (Arial, Times New Roman, Courier New, Verdana…;
      unfree: needs nixpkgs.config.allowUnfree). Without them, Liberation
      stands in at the same metrics'';

    repo = lib.mkOption {
      type = lib.types.str;
      default = "https://github.com/AleXxi1337/kirin.git";
      description = "The repository cloned into kirin.path on the first login (a fork, say).";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.hyprland = {
      enable = true;
      package = upstream.hyprland;
      portalPackage = upstream.xdg-desktop-portal-hyprland;
    };

    # The polkit agent (password prompts for system actions) is kirin's
    # shell itself (quickshell modules/polkit): no other one is started.

    # The titlebar plugin (config/hypr/hyprland.lua loads it).
    environment.etc."kirin/plugins.lua".text = ''
      hl.plugin.load("${kirinBars}/lib/kirin-bars.so")
    '';

    environment.systemPackages = map attr manifest.packages.nixos ++ [
      quickshell
      kirinCli
      sharePicker
      (pkgs.callPackage ./pkgs/yaru-sounds.nix { })
      (pkgs.callPackage ./pkgs/papirus-symbolic.nix { })
    ];
    # App symbols for the bar (share/kirin/symbols).
    environment.pathsToLink = [ "/share/kirin" ];

    # Photos and videos open in kirin's viewer (`kirin view`; its desktop
    # file, linked into ~/.local/share/applications, lists the types).
    # A default: a config's own xdg.mime.defaultApplications comes first.
    xdg.mime.defaultApplications =
      let
        desktop = builtins.readFile ../share/applications/kirin-viewer.desktop;
        line = lib.findFirst (l: lib.hasPrefix "MimeType=" l) "MimeType=" (lib.splitString "\n" desktop);
        types = lib.filter (t: t != "") (lib.splitString ";" (lib.removePrefix "MimeType=" line));
      in
      lib.genAttrs types (_: lib.mkDefault "kirin-viewer.desktop")
      # Text, configs and code in Neovim (CSV stays a sheet's).
      // lib.genAttrs textTypes (_: lib.mkDefault "nvim.desktop")
      # Folders in Files (else whichever app lists them first: VS Code…).
      // {
        "inode/directory" = lib.mkDefault "org.gnome.Nautilus.desktop";
      };
    # Those its desktop file doesn't name it opens too ("Open With").
    xdg.mime.addedAssociations = lib.genAttrs textTypes (_: lib.mkDefault [ "nvim.desktop" ]);

    # Files' context menu uses the user's XDG terminal preference too.
    programs.nautilus-open-any-terminal = {
      enable = lib.mkDefault true;
      terminal = lib.mkDefault "custom";
    };

    # Files' defaults: folders as a list, at its middle size. Only defaults
    # (not locked): what's changed in Files itself is kept.
    programs.dconf = {
      enable = true;
      profiles.user.databases = [
        {
          settings = {
            "com/github/stunkymonkey/nautilus-open-any-terminal" = {
              custom-local-command = "xdg-terminal-exec --dir=%s";
              custom-remote-command = "xdg-terminal-exec -- %s";
            };
            "org/gnome/nautilus/preferences".default-folder-viewer = "list-view";
            "org/gnome/nautilus/list-view".default-zoom-level = "medium";
          };
        }
      ];
    };

    # Apps that run in a terminal (Terminal=true: Neovim, btop…) open in
    # the user's preferred terminal, with kitty as the initial fallback.
    xdg.terminal-exec = {
      enable = lib.mkDefault true;
      settings.default = lib.mkDefault [ "kitty.desktop" ];
    };

    # Fonts: the manifest's, not NixOS's defaults (DejaVu, FreeFont, TeX
    # Gyre, Unifont came before Noto in the fallbacks: Hebrew, Arabic and
    # Thai in other styles, emoji in black and white).
    # Above NixOS's own default (graphical-desktop.nix), below a config's.
    fonts.enableDefaultPackages = lib.mkOverride 900 false;
    fonts.packages = map attr manifest.fonts.nixos ++ lib.optional cfg.fonts.microsoft pkgs.corefonts;
    # Each with its fallbacks: other scripts from Noto (Hebrew and Arabic
    # named, else DejaVu Sans, which fontconfig always loads, and the
    # Microsoft fonts come first), CJK in its Japanese forms, emoji last
    # (else digits and # would be emoji).
    fonts.fontconfig.defaultFonts = {
      sansSerif = lib.mkDefault [
        "Roboto"
        "Noto Sans"
        "Noto Sans Hebrew"
        "Noto Sans Arabic"
        "Noto Sans CJK JP"
        "Noto Color Emoji"
      ];
      serif = lib.mkDefault [
        "Noto Serif"
        "Noto Serif Hebrew"
        "Noto Naskh Arabic"
        "Noto Serif CJK JP"
        "Noto Color Emoji"
      ];
      monospace = lib.mkDefault [
        "JetBrainsMono Nerd Font"
        "Noto Sans Mono"
        "Noto Sans Hebrew"
        "Noto Sans Arabic"
        "Noto Sans Mono CJK JP"
        "Noto Color Emoji"
      ];
      emoji = lib.mkDefault [ "Noto Color Emoji" ];
    };
    # system-ui, ui-monospace, -apple-system, Segoe UI… as the above.
    fonts.fontconfig.localConf = lib.mkDefault (
      builtins.readFile ../install/fontconfig/kirin-aliases.conf
    );

    # The login: greetd starts the session at once; kirin shows its lock
    # screen, which checks the password through this PAM service.
    services.greetd = {
      enable = true;
      settings.default_session = {
        command = "${session}";
        user = cfg.user;
      };
    };
    security.pam.services.kirin = { };

    # What the shell talks to.
    security.polkit.enable = true;
    security.rtkit.enable = lib.mkDefault true;
    services.pipewire = {
      enable = lib.mkDefault true;
      alsa.enable = lib.mkDefault true;
      pulse.enable = lib.mkDefault true;
    };
    networking.networkmanager.enable = lib.mkDefault true;
    hardware.bluetooth.enable = lib.mkDefault true;
    services.upower.enable = lib.mkDefault true;
    services.power-profiles-daemon.enable = lib.mkDefault true;
    services.udisks2.enable = lib.mkDefault true;
    services.printing.enable = lib.mkDefault true;
    services.gvfs.enable = lib.mkDefault true;
    # The home folders (`kirin init` makes them, xdg-user-dirs-update, and
    # puts them in Files' sidebar): the usual ones, no desktop (kirin has no
    # icons on it), templates, public or projects folders.
    environment.etc."xdg/user-dirs.defaults".text = lib.mkDefault ''
      DOWNLOAD=Downloads
      DOCUMENTS=Documents
      MUSIC=Music
      PICTURES=Pictures
      VIDEOS=Videos
    '';
    xdg.portal = {
      enable = lib.mkDefault true;
      # File choosers for apps that ask the portal.
      extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    };

    users.users.${cfg.user}.extraGroups = [ "networkmanager" ];
  };
}
