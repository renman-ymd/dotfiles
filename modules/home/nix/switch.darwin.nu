# Build the system flake and switch to it. Flags go to darwin-rebuild.
def --wrapped darwin-switch [...flags: string] {
  ^sudo darwin-rebuild switch --flake (jj-flake) ...$flags
}
