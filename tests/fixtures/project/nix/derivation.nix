# A project derivation for make devshell-test. It is only evaluated, never built.
{ pkgs, lib }:
pkgs.stdenv.mkDerivation {
  pname = "fixture";
  version = "0";
  src = lib.cleanSource ./..;
  nativeBuildInputs = [ pkgs.pkg-config ];
  buildInputs = [ pkgs.fixture-dep ];
}
