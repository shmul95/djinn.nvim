# home-manager.nix — structure mirrors shmulvim's home-manager.nix, minus nvf
# SECURITY: no option holds a secret VALUE. api_key_env is the NAME of an env var; api_key_file is a PATH string to a runtime secret file (never a Nix path literal: that would copy the secret into the world-readable store).
# SECURITY: never log request payloads or headers — they may carry API keys.
{ self }: { config, lib, pkgs, options, ... }:
let
  inherit (lib) mkEnableOption mkIf mkMerge mkAfter mkOption types optionalAttrs;
  cfg = config.programs.djinn;
  plugin = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
  # The cascade lives here, in the dependent. If shmulvim's module is not
  # imported at all (true standalone djinn), treat it as disabled rather than
  # throwing on an absent option.
  shmulvimCfg =
    if options.programs ? shmulvim
    then config.programs.shmulvim
    else { enable = false; };
  # SAFE Nix->Lua serialization: JSON payload inside a Lua long-bracket string
  # whose bracket level is chosen so the closing delimiter can never occur in
  # the payload (otherwise a value containing e.g. ']==]' terminates the string
  # early and the remainder executes as Lua at editor startup).
  setupJson = builtins.toJSON ({
    model = cfg.model; base_url = cfg.base_url; keymap = cfg.keymap;
    api_key_env = cfg.api_key_env; curl_bin = cfg.curl_bin; budgets = cfg.budgets;
  } // optionalAttrs (cfg.api_key_file != null) { api_key_file = cfg.api_key_file; });
  # least n >= 0 such that ']' + n*'=' + ']' is not a substring of setupJson
  brLen = let
    go = n: if lib.hasInfix ("]${lib.concatStringsSep "" (lib.genList (_: "=") n)}]") setupJson then go (n + 1) else n;
  in go 0;
  br = lib.concatStringsSep "" (lib.genList (_: "=") brLen);
in {
  options.programs.djinn = {
    enable = mkEnableOption "djinn.nvim AI function generation" // { default = false; };
    model = mkOption { type = types.str; default = "claude-haiku-4-5"; description = "Anthropic model id"; };
    base_url = mkOption { type = types.str; default = "https://api.anthropic.com"; description = "API root; set for Anthropic-compatible providers (e.g. https://api.deepseek.com/anthropic)"; };
    keymap = mkOption { type = types.str; default = "<leader>d"; description = "Primary trigger keymap (normal mode only)"; };
    api_key_env = mkOption { type = types.str; default = "ANTHROPIC_API_KEY"; description = "NAME of the env var holding the API key — never a key value"; };
    api_key_file = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = ''
        Path STRING to a file holding the API key, read at request time (a runtime
        path supplied by the host, for example a decrypted secret). The module never
        reads the file; only the path is written to the generated config. Never a Nix
        path literal: that copies the secret into the world-readable store. The
        env var named by api_key_env wins when set and non-empty. File permissions
        (owner-only, e.g. 0400) are the host's responsibility. ${"$"}{NAME} and $NAME
        environment references in the path are expanded by the plugin at request time.
      '';
    };
    curl_bin = mkOption { type = types.str; default = lib.getExe pkgs.curl; description = "Absolute path to curl"; };
    budgets = mkOption {
      type = types.submodule { options = {
        context_tokens = mkOption { type = types.ints.positive; default = 4000; description = "Token budget for packed context"; };
        max_output_tokens = mkOption { type = types.ints.positive; default = 1024; description = "Token budget for generated output"; };
      }; };
      default = {};
      description = "Token budgets (no secrets, ints only)";
    };
  };
  config = mkMerge [
    (mkIf (cfg.enable && shmulvimCfg.enable)
      (optionalAttrs (options.programs ? shmulvim) {
        programs.shmulvim.extraConfig = mkAfter ''
          vim.opt.runtimepath:prepend("${plugin}")
          require("djinn").setup(vim.json.decode([${br}[${setupJson}]${br}]))
        '';
      }))
    {
      assertions = [
        {
          assertion = cfg.api_key_file == null || !(lib.hasInfix "/nix/store/" cfg.api_key_file);
          message = "programs.djinn: api_key_file must not reference /nix/store: that is a copy of a secret in the world-readable store; pass the runtime path instead";
        }
        {
          assertion = cfg.api_key_file == null || cfg.api_key_file != "";
          message = "programs.djinn: api_key_file must not be the empty string; use null to leave it unset";
        }
      ];
      warnings = lib.optional
        (cfg.enable && options.programs ? shmulvim && !shmulvimCfg.enable)
        "programs.djinn.enable is true but programs.shmulvim.enable is false; djinn will not be injected into shmulvim.";
    }
  ];
}
