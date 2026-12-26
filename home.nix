# ~/nix-config/home.nix
{ config, pkgs, inputs, ... }: let
  # Mac 沉浸式窗口切换：SUPER+F
  # ws1 存放浮动窗口，ws2+ 存放全屏窗口
  # 启动器包装：先切到 ws1，再执行应用（让 workspace=1 的 floating 规则立即生效）
  ws1-launcher = pkgs.writeShellScriptBin "ws1-launcher" ''
    #!/usr/bin/env bash
    hyprctl dispatch 'hl.dsp.focus({ workspace = 1 })' >/dev/null 2>&1
    exec "$@"
  '';
  hyprshot-region = pkgs.writeShellScriptBin "hyprshot-region" ''
    #!/usr/bin/env bash
    # 区域截图：记住上次选区 + satty 编辑微调

    LOG="/tmp/hyprshot-region.log"
    exec 2>>"$LOG"
    echo "=== $(date) ===" >> "$LOG"

    GEOM_FILE="$HOME/.cache/hyprshot-last-geom"
    SAVE_DIR="$HOME/Pictures/Screenshots"
    mkdir -p "$SAVE_DIR" 2>>"$LOG" || true

    # 提示上次选区
    if [ -f "$GEOM_FILE" ]; then
        LAST_GEOM=$(cat "$GEOM_FILE")
        notify-send -t 2000 "截图 | 上次选区" "$LAST_GEOM" 2>>"$LOG" || true
        echo "last geom: $LAST_GEOM" >> "$LOG"
    fi

    # 选择区域
    GEOM=$(slurp -f "%x,%y %wx%h" -d 2>>"$LOG") || exit 0
    if [ -z "$GEOM" ]; then
        echo "cancelled" >> "$LOG"
        exit 0
    fi
    echo "geom: $GEOM" >> "$LOG"

    # 保存选区
    echo "$GEOM" > "$GEOM_FILE"

    # 截图
    FILE="$SAVE_DIR/$(date +%Y%m%d_%H%M%S).png"
    if ! grim -g "$GEOM" "$FILE" 2>>"$LOG"; then
        notify-send -t 3000 "截图失败" "grim 执行出错，查看 $LOG" 2>>"$LOG" || true
        exit 1
    fi
    echo "saved: $FILE" >> "$LOG"

    # 复制到剪贴板
    wl-copy < "$FILE" 2>>"$LOG" || echo "wl-copy failed" >> "$LOG"

    # 打开 satty 标注/裁剪/微调
    if command -v satty &>/dev/null; then
        echo "launching satty..." >> "$LOG"
        satty -f "$FILE" -o "$FILE" \
            --fullscreen \
            --early-exit \
            --actions-on-enter save-to-clipboard,save-to-file,exit \
            --actions-on-right-click save-to-clipboard,exit \
            --disable-notifications \
            2>>"$LOG" &
        echo "satty pid: $!" >> "$LOG"
    else
        echo "satty not found in PATH" >> "$LOG"
        notify-send -t 3000 "satty 未安装" "rebuild 后即可使用标注功能" 2>>"$LOG" || true
    fi
  '';
  hypr-fullscreen = pkgs.writeShellScriptBin "hypr-fullscreen" ''
    #!/usr/bin/env bash
    # ws1 存放浮动窗口，ws2+ 存放全屏窗口
    # SUPER+F：浮动窗口→找空ws全屏 / 全屏窗口→退出回ws1
    WIN_ADDR=$(hyprctl activewindow -j 2>/dev/null | jq -r '.address')
    if [ -z "$WIN_ADDR" ] || [ "$WIN_ADDR" = "null" ]; then
      WIN_ADDR=$(hyprctl clients -j 2>/dev/null | jq -r '.[0].address')
    fi
    [ -z "$WIN_ADDR" ] || [ "$WIN_ADDR" = "null" ] && exit 0

    hyprctl dispatch "hl.dsp.focus({ window = 'address:$WIN_ADDR' })" 2>/dev/null
    sleep 0.1

    WIN_INFO=$(hyprctl clients -j 2>/dev/null | jq -r --arg a "$WIN_ADDR" '
      .[] | select(.address == $a) | "FS=\(.fullscreen)|CLASS=\(.class)"
    ')
    [ -z "$WIN_INFO" ] && exit 0
    FS=$(echo "$WIN_INFO" | cut -d'|' -f1 | cut -d= -f2)
    WIN_CLASS=$(echo "$WIN_INFO" | cut -d'|' -f2 | cut -d= -f2)

    # Chrome 用 client=0 保留标签栏（仅 Hyprland 层面全屏，不通知客户端）
    if [ "$WIN_CLASS" = "google-chrome" ] || [ "$WIN_CLASS" = "chromium-browser" ]; then
      FULLSCREEN_ARGS="internal = 2, client = 0"
    else
      FULLSCREEN_ARGS="internal = 2, client = 2"
    fi

    if [ "$FS" != "0" ]; then
      # EXIT：退出全屏
      hyprctl dispatch 'hl.dsp.window.fullscreen_state({ internal = 0, client = 0 })' 2>/dev/null
      sleep 0.2
      FS_NOW=$(hyprctl clients -j 2>/dev/null | jq -r --arg a "$WIN_ADDR" '
        .[] | select(.address == $a) | .fullscreen
      ')
      if [ "$FS_NOW" != "0" ]; then
        hyprctl dispatch 'hl.dsp.window.fullscreen_state({ internal = 0, client = 0 })' 2>/dev/null
        sleep 0.2
      fi
      hyprctl dispatch 'hl.dsp.window.move({ workspace = 1 })' 2>/dev/null
      sleep 0.2
      FLOAT_NOW=$(hyprctl clients -j 2>/dev/null | jq -r --arg a "$WIN_ADDR" '
        .[] | select(.address == $a) | .floating
      ')
      if [ "$FLOAT_NOW" = "false" ]; then
        hyprctl dispatch "hl.dsp.window.float({ action = 'toggle' })" 2>/dev/null
      fi
    else
      # ENTER：找空 ws
      WS_INFO=$(hyprctl workspaces -j 2>/dev/null)
      EXISTING_WS=$(echo "$WS_INFO" | jq '[.[].id | tonumber] | sort')
      NEW_WS=2
      while echo "$EXISTING_WS" | jq -e --argjson w "$NEW_WS" 'index($w)' > /dev/null 2>&1; do
        NEW_WS=$((NEW_WS + 1))
      done
      hyprctl dispatch "hl.dsp.window.move({ workspace = $NEW_WS })" 2>/dev/null
      sleep 0.3
      hyprctl dispatch "hl.dsp.window.fullscreen_state({ $FULLSCREEN_ARGS })" 2>/dev/null
    fi
  '';
in {
  home.username = "janlely";
  home.homeDirectory = "/home/janlely";
  fonts.fontconfig.enable = true;
  home.packages = with pkgs; [
    curl wget google-chrome virt-manager
    vulkan-tools vulkan-loader mesa-demos
    neovim htop ripgrep fd bat eza
    fnm qwen-code wl-clipboard fzf
    rofi rofimoji unipicker wofi
    xdg-desktop-portal xdg-desktop-portal-hyprland
    grim libnotify jq
    pkgs.nerd-fonts.jetbrains-mono
    pkgs.nerd-fonts.fira-code
    noto-fonts noto-fonts-cjk-sans
    noto-fonts-color-emoji font-awesome
    pkgs.wpsoffice pkgs.obsidian
    pkgs.syncthing pkgs.socat
    pkgs.wechat pkgs.proxychains-ng
    pkgs.stack pkgs.zellij
    pkgs.localsend pkgs.pi-coding-agent
    nomacs tauon hypr-fullscreen ws1-launcher hyprshot-region slurp satty
    pkgs.retroarch
    pkgs.uv
    unzip
    vlc tinymediamanager
    thunar
  ];

  services.syncthing.enable = true;
  programs.yazi.enable = true;
  programs.git = {
    enable = true;
    settings = { user.name = "janlely"; user.email = "janlely@163.com"; core.editor = "nvim"; };
  };
  programs.fish = {
    enable = true;
    shellAliases = {
      ll = "eza -l"; vim = "nvim";
      update = "sudo nixos-rebuild switch --flake ~/nix-config#janlely-nixos";
      clearboot = "sudo nix profile wipe-history --profile /nix/var/nix/profiles/system && sudo nix store gc && sudo nixos-rebuild boot --flake ~/nix-config#janlely-nixos";
    };
    interactiveShellInit = ''
      eval (fnm env --use-on-cd --shell fish --corepack-enabled | string collect)
      if command -v fzf >/dev/null 2>&1
        eval (fzf --fish | string collect)
      end
      set -q fish_user_key_bindings; and eval (fish_user_key_bindings)
      set -gx PATH "$HOME/.local/bin" $PATH
    '';
  };
  home.stateVersion = "26.11";
  home.sessionVariables = {
    MUTTER_DEBUG_DISABLE_HW_CURSORS = "1";
    WLR_NO_HARDWARE_CURSORS = "1";
    GSK_RENDERER = "ngl";
  };
  home.pointerCursor = {
    gtk.enable = true; x11.enable = true;
    enable = true;
    name = "Bibata-Modern-Ice"; package = pkgs.bibata-cursors; size = 24;
  };
  wayland.windowManager.hyprland = {
    enable = true;
    extraConfig = builtins.readFile ./hyprland.lua;
  };
    programs.hyprlock = {
    enable = true;
    settings = {
      general = { disable_loading_bar = false; grace = 300; hide_cursor = false; no_fade_in = false; };
      background = [{ path = "screenshot"; blur_passes = 3; blur_size = 8; color = "rgba(0, 0, 0, 0.5)"; }];
      input-field = [{ size = "300, 50"; outline_thickness = 2; dots_size = 0.2; dots_spacing = 0.2; dots_center = true; outer_color = "rgba(255, 255, 255, 0.3)"; inner_color = "rgba(0, 0, 0, 0.5)"; font_color = "rgb(255, 255, 255)"; fade_on_empty = false; placeholder_text = "输入密码..."; hide_input = false; position = "0, -120"; halign = "center"; valign = "center"; }];
      label = [{ text = "$TIME"; color = "rgba(255, 255, 255, 0.9)"; font_size = 80; position = "0, 200"; halign = "center"; valign = "center"; }];
    };
  };
  #programs.wezterm = { enable = true; };
  #xdg.configFile."wezterm" = { source = ./wezterm-config; recursive = true; };
  home.activation = {
    createPiDir = config.lib.dag.entryAfter ["writeBoundary"] ''
      $DRY_RUN_CMD mkdir -p $HOME/.pi/agent
      $DRY_RUN_CMD chmod 700 $HOME/.pi/agent
    '';
  };

  xdg.desktopEntries.my-app = {
    name = "CC-Switch";
    comment = "CC-Switch";
    exec = "/home/janlely/cc-switch/CC-Switch-v4.0.40-Linux-x86_64.AppImage";
    icon = "/home/janlely/cc-switch/icon.png"; # 可选
    categories = [ "Utility" ];
    terminal = false;
  };


}
