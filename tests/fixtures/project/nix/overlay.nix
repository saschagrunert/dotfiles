# Adds a package, so make devshell-test sees whether the overlay is applied
_: prev: {
  fixture-dep = prev.hello;
}
