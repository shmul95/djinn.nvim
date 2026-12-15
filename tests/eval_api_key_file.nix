# Eval proof for programs.djinn.api_key_file (SEC-01). Prints "ok" or throws.
let
  self = builtins.getFlake (toString ./..);
  lib = self.inputs.nixpkgs.lib;
  pkgs = self.inputs.nixpkgs.legacyPackages.x86_64-linux;
  mk = extra: lib.evalModules {
    modules = [
      self.homeManagerModules.default
      {
        options.warnings = lib.mkOption { type = lib.types.listOf lib.types.str; default = [ ]; };
        options.assertions = lib.mkOption { type = lib.types.listOf lib.types.unspecified; default = [ ]; };
        options.programs.shmulvim = {
          enable = lib.mkOption { type = lib.types.bool; default = true; };
          extraConfig = lib.mkOption { type = lib.types.lines; default = ""; };
        };
        config._module.args.pkgs = pkgs;
      }
      { programs.djinn.enable = true; }
      extra
    ];
  };
  failed = m: map (a: a.message) (builtins.filter (a: !a.assertion) m.config.assertions);
  extra = m: m.config.programs.shmulvim.extraConfig;
  dflt = mk { };
  good = mk { programs.djinn.api_key_file = "/run/secrets/djinn-key"; };
  store = mk { programs.djinn.api_key_file = "/nix/store/abc-key"; };
  empty = mk { programs.djinn.api_key_file = ""; };
  checks = [
    { ok = failed dflt == [ ]; msg = "default: no failed assertions"; }
    { ok = !(lib.hasInfix "api_key_file" (extra dflt)); msg = "default: api_key_file omitted from setup JSON"; }
    { ok = failed good == [ ]; msg = "runtime path: accepted"; }
    { ok = lib.hasInfix ''"api_key_file":"/run/secrets/djinn-key"'' (extra good); msg = "runtime path: path (only) in setup JSON"; }
    { ok = lib.any (lib.hasInfix "/nix/store") (failed store); msg = "store path: rejected"; }
    { ok = lib.any (lib.hasInfix "empty string") (failed empty); msg = "empty string: rejected"; }
  ];
  bad = map (c: c.msg) (builtins.filter (c: !c.ok) checks);
in
if bad == [ ] then "ok" else throw ("eval_api_key_file failed: " + lib.concatStringsSep "; " bad)
