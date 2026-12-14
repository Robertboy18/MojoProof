/-!
# The entry check's tactic

`mojo_entry` proves the entry check `P.entry fn.name = some fn` (`Program.entry`: `fn` is the
module's ptx_kernel definition of its name). It is the default of every theorem's entry
premise `hfn` and the argument that `mojo_kernel`, `mojo_foot` and `mojo_safe` pass for it. The
module imports nothing, so that MojoProof/Sym/Start.lean, the lowest module with such a default,
can import it.
-/

namespace MojoProof.Sym

/-- **`mojo_entry`**: closes the goal by `rfl`, else by `rfl` at all transparency
(`with_unfolding_all rfl`, which unfolds a module whose functions are mapped by `Array.map`, a
well-founded loop that `rfl` does not unfold), else fails with "the entry check (Program.entry at
the kernel's name) is not decided". It is written for the entry check `P.entry fn.name = some fn`
and tries nothing else, at any goal. -/
macro "mojo_entry" : tactic => `(tactic|
  first
  | rfl
  | with_unfolding_all rfl
  | fail "the entry check (Program.entry at the kernel's name) is not decided")

end MojoProof.Sym
