# Pins djinn's module contract (cascade in the dependent, option inventory,
# api_key_file guards) so a parent flake (shmulvim) can import it safely.
# Returns a derivation that fails on any false check.
{ self, pkgs }:
let
  lib = pkgs.lib;
  stubShmulvim = enable: {
    options.programs.shmulvim = {
      enable = lib.mkOption { type = lib.types.bool; default = enable; };
      extraConfig = lib.mkOption { type = lib.types.lines; default = ""; };
    };
  };
  base = {
    options.warnings = lib.mkOption { type = lib.types.listOf lib.types.str; default = [ ]; };
    options.assertions = lib.mkOption { type = lib.types.listOf lib.types.unspecified; default = [ ]; };
    config._module.args.pkgs = pkgs;
  };
  mk = mods: lib.evalModules { modules = [ self.homeManagerModules.default base ] ++ mods; };
  failed = m: map (a: a.message) (builtins.filter (a: !a.assertion) m.config.assertions);
  extra = m: m.config.programs.shmulvim.extraConfig;

  on = mk [ (stubShmulvim true) { programs.djinn.enable = true; } ];
  off = mk [ (stubShmulvim false) { programs.djinn.enable = true; } ];
  alone = mk [ { programs.djinn.enable = true; } ];
  store = mk [ { programs.djinn.api_key_file = "/nix/store/x"; } ];
  empty = mk [ { programs.djinn.api_key_file = ""; } ];
  runtime = mk [ { programs.djinn.api_key_file = "/run/agenix/djinn"; } ];
  unset = mk [ { programs.djinn.api_key_file = null; } ];

  inventory = lib.filter (s: s != "") (lib.splitString "\n" (builtins.readFile ./options-inventory.txt));
  declared = lib.sort (a: b: a < b) (builtins.attrNames (mk [ ]).options.programs.djinn);

  checks = [
    { ok = lib.hasInfix ''require("djinn")'' (extra on); msg = "shmulvim on: extraConfig has require(djinn)"; }
    { ok = extra off == ""; msg = "shmulvim off: extraConfig empty"; }
    { ok = lib.any (lib.hasInfix "programs.shmulvim.enable is false") off.config.warnings; msg = "shmulvim off: warning emitted"; }
    { ok = (builtins.tryEval (builtins.deepSeq alone.config.assertions alone.config.warnings)).success; msg = "no shmulvim option: evaluates"; }
    { ok = alone.config.warnings == [ ]; msg = "no shmulvim option: no warning"; }
    { ok = !(alone.config.programs ? shmulvim); msg = "no shmulvim option: nothing injected"; }
    { ok = declared == inventory; msg = "option inventory unchanged (${toString declared})"; }
    { ok = lib.any (lib.hasInfix "/nix/store") (failed store); msg = "api_key_file /nix/store rejected"; }
    { ok = lib.any (lib.hasInfix "empty string") (failed empty); msg = "api_key_file empty string rejected"; }
    { ok = failed runtime == [ ]; msg = "api_key_file runtime path accepted"; }
    { ok = failed unset == [ ]; msg = "api_key_file null accepted"; }
  ];
  bad = map (c: c.msg) (builtins.filter (c: !c.ok) checks);
in
pkgs.runCommand "djinn-tree-compat" { } ''
  ${lib.optionalString (bad != [ ]) ''
    printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" bad)} >&2
    exit 1
  ''}
  echo "ok: ${toString (builtins.length checks)} checks" > $out
''
