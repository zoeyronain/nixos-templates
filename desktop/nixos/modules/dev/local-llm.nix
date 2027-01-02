# A language model that runs on this machine: llama.cpp's server with Qwen4-35B-A3B on the
# NVIDIA card, for OpenCode and VS Code's chat. Only this machine can reach it
# (http://127.0.0.1:8090, with a small web chat).
#
# Runs in the normal Hyprland session only. The iGPU session must leave the card free for the
# Windows VM, and "any GPU" may not have the card. Logging out stops it.
# After `idleSeconds` without a question the model leaves the card, so games get the memory
# back; the next question loads it again. By hand: systemctl --user stop|start llama
#
# Nvidia's Cascade-3-30B-A3B was tried on 2027-01-02: slower, and it solved one of four ai-bench
# tasks where Qwen4 solved all four.
#
# The model (35 GB) is not in the Nix store. Without the files the service does not start;
# the README ("Local language model") has the download command.
{
  flake.modules.homeManager.dev = {
    config,
    lib,
    pkgs,
    ...
  }: let
    port = 8090;
    url = "http://127.0.0.1:${toString port}/v1";
    id = "qwen4-35b-a3b";
    name = "Qwen4 35B (local)";
    context = 65536;
    # Thinking counts too: with 8192 Qwen4 was cut off in the middle of a longer coding task.
    maxOutput = 16384;
    idleSeconds = 600;
    model = "${config.home.homeDirectory}/models/Qwen4-35B-A3B-UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf";

    # Prebuilt in cache.nixos-cuda.org (modules/hardware/cuda.nix).
    llama-cpp = pkgs.llama-cpp.override {cudaSupport = true;};

    # Only the normal session sets AQ_DRM_DEVICES to the NVIDIA card (modules/hardware/vfio.nix).
    # Asked from the running session itself: systemd's copy of the variable may be from another session.
    onNvidiaSession = pkgs.writeShellScript "llama-session-check" ''
      for pid in $(${pkgs.procps}/bin/pgrep -u "$(${pkgs.coreutils}/bin/id -u)" -x start-hyprland); do
        ${pkgs.gnugrep}/bin/grep -qszx 'AQ_DRM_DEVICES=/dev/dri/dgpu' "/proc/$pid/environ" && exit 0
      done
      echo "Not the NVIDIA Hyprland session, leaving the card alone."
      exit 1
    '';

    # llama-server wants "--name value", not "--name=value".
    flag = name: {
      option = "--${name}";
      sep = null;
      explicitBool = false;
    };
    flags = lib.cli.toCommandLineShell flag {
      inherit model port;
      alias = id;
      host = "127.0.0.1";
      ctx-size = context;
      parallel = 1;
      sleep-idle-seconds = idleSeconds;
      jinja = true;
      # By default any website open in a browser may use the server.
      cors-origins = "localhost";
      # Measured on 2027-01-02 (RTX 4080 SUPER, 9950X) with Firefox and the desktop open:
      # about 85 tokens/s and 2.5 GB of the card left. The experts stay in RAM (21 GB) and the
      # card keeps the busiest ones in a cache. Too big a cache fails to load. 16 threads
      # instead of 8, a smaller cache and mmap together gave 33-48 tokens/s.
      n-gpu-layers = 99;
      n-cpu-moe = 99;
      moe-cache-mib = 5120;
      load-mode = "none";
      threads = 8;
      # The model guesses its own next 2 tokens, slightly faster.
      spec-type = "draft-mtp";
      spec-draft-n-max = 2;
      flash-attn = "on";
      # The model card's values for thinking mode.
      temp = "1.0";
      top-p = "0.95";
      top-k = 20;
      min-p = "0.0";
    };

    # VS Code rewrites this file itself, so it stays a normal file and only this entry is set.
    vscodeProvider = pkgs.writeText "vscode-local-model.json" (builtins.toJSON {
      name = "llama.cpp";
      vendor = "customendpoint";
      apiType = "chat-completions";
      models = [
        {
          inherit id name;
          url = "${url}/chat/completions";
          toolCalling = true;
          vision = false;
          maxInputTokens = context - maxOutput;
          maxOutputTokens = maxOutput;
        }
      ];
    });
  in {
    home.packages = [llama-cpp];

    systemd.user.services.llama = {
      Unit = {
        Description = "Local language model (llama.cpp)";
        PartOf = ["hyprland-session.target"];
        After = ["hyprland-session.target"];
        ConditionPathExists = model;
        # E.g. a game has the card's memory: give up instead of loading again and again.
        StartLimitIntervalSec = 300;
        StartLimitBurst = 3;
      };
      Service = {
        ExecCondition = "${onNvidiaSession}";
        ExecStart = "${llama-cpp}/bin/llama-server ${flags}";
        Restart = "on-failure";
        RestartSec = 10;
        # The desktop goes first when the processor is busy.
        Nice = 5;
      };
      Install.WantedBy = ["hyprland-session.target"];
    };

    programs.opencode = {
      enable = true;
      settings = {
        model = "local/${id}";
        providers.local = {
          name = "llama.cpp";
          package = "@opencode/ai/providers/openai-compatible";
          settings.baseURL = url;
          models.${id} = {
            inherit name;
            modelID = id;
            capabilities = {
              tools = true;
              input = ["text"];
              output = ["text"];
            };
            limit = {
              inherit context;
              output = maxOutput;
            };
            compatibility.reasoningField = "reasoning_content";
          };
        };
      };
    };

    # Without this, new chats can start on Copilot's "Auto", which sends the code to the cloud.
    programs.vscode.profiles.default.userSettings."chat.defaultModel" = id;

    programs.vscode.profiles.default.extensions = [
      # OpenCode's own extension, not in nixpkgs. To bump: new version + hash.
      (pkgs.vscode-utils.extensionFromVscodeMarketplace {
        publisher = "sst-dev";
        name = "opencode";
        version = "1.0.1";
        hash = "sha256-NyBnZDfgDY97F/9v22gTe9VwnuVy7SZc10ahxwpy3sY=";
      })
    ];

    home.activation.vscodeLocalModel = lib.hm.dag.entryAfter ["linkGeneration"] ''
      f="$HOME/.config/Code/User/chatLanguageModels.json"
      run mkdir -p "$(dirname "$f")"
      [ -s "$f" ] || run sh -c 'echo "[]" > "$1"' _ "$f"
      # Left alone when it is not plain JSON (VS Code allows comments in it).
      if new="$(${pkgs.jq}/bin/jq --slurpfile p ${vscodeProvider} \
        'map(select(.name != $p[0].name)) + $p' "$f" 2>/dev/null)"; then
        run sh -c 'printf "%s\n" "$2" > "$1"' _ "$f" "$new"
      else
        echo "chatLanguageModels.json is not plain JSON, local model not added" >&2
      fi
    '';
  };
}
