# Reference to the flake of a jj repository, for any nix command.
#
# Nix copies a plain directory whole, .jj/ included. Read through jj's git
# store, it copies only the tracked files of the working copy's commit.
def jj-flake [
  directory: path = "@flakeDirectory@" # the root of a jj workspace
] {
  let rev = (^jj -R $directory log -r @ --no-graph -T commit_id)
  let store = (^jj -R $directory git root)
  # The store's HEAD points at a missing branch, so the ref has to be named.
  $"git+file://($store)?ref=refs/jj/keep/($rev)&rev=($rev)"
}

# Update every input of the system flake, or only the ones named.
def flake-update [...inputs: string] {
  let lock = ("@flakeDirectory@" | path join flake.lock)
  ^nix flake update ...$inputs --flake (jj-flake) --output-lock-file $lock
}
