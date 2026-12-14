import Lean

/-!
# A refused command adds nothing: `rollback`

Lean keeps a declaration that a command adds before it fails: an error thrown after `addDecl`
leaves the declaration in the environment, and a proof that fails under error recovery is admitted
by `sorryAx` and logged, and its theorem is added. `rollback k` runs the command's elaboration `k`
and, when `k` throws or logs an error, restores the environment from before `k`, so that nothing
`k` added stays; the messages stay, and the error is never hidden. The declaring commands
(`mojo_kernel`, `mojo_safe`, `mojo_foot`, `mojo_add_parts`, the entry check `mojo_safe` and
`mojo_foot` run, `sym_summary_family`, `sym_segs` and `import_spec`) run under it.

This module is executable code with no theorems.
-/

open Lean Elab Command

namespace MojoProof.Sym

/-- **A refused command adds nothing.** Runs `k` with `Elab.async` off, so that every error of a
proof that `k` elaborates (a theorem's, by `elabCommand`, among them) is logged before `k` returns,
and the messages from before `k` set aside. If `k` throws, it restores the environment from before
`k` and throws the error again; if `k` returns with an error among its messages, it restores the
environment and ends the command (`throwAbortCommand`, which no one logs again). Every message,
from before `k` and from `k`, stays. -/
def rollback {α : Type} (k : CommandElabM α) : CommandElabM α := do
  let env ← getEnv
  let msgs ← modifyGet fun s => (s.messages, { s with messages := {} })
  let restore (failed : Bool) : CommandElabM Unit := do
    if failed then setEnv env
    modify fun s => { s with messages := msgs ++ s.messages }
  let a ← try withScope (fun sc => { sc with opts := Elab.async.set sc.opts false }) k
    catch e =>
      restore true
      throw e
  let failed := (← get).messages.hasErrors
  restore failed
  if failed then throwAbortCommand
  pure a

end MojoProof.Sym
