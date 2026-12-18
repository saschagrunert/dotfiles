{ pkgs, ... }:
{
  time.timeZone = "Europe/Berlin";

  # A console font that stays readable on 4K
  console = {
    packages = [ pkgs.terminus_font ];
    font = "ter-v32n";
  };
}
