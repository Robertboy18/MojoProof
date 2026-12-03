import MojoProofTest.SymLoop

/-!
# The paths' derivation refuses a missing label and a missing exit

`mojo_kernel` derives a kernel's paths over the exits of its blocks' summaries by one function,
`kernelLoops` (MojoProof/Sym/KernelCmd.lean). A block whose exit branches to a label that no
block of the function has, and a block with no exit among the exits given, are refused before
any path is derived, each with its block (and the label) named; read as before, the label would
be a block past the last and its missing exit a `ret`, a path ending there. `mojo_kernel` gives
`kernelLoops` one exit for each block, from the blocks' summaries, and the summaries already
refuse a branch to a label no block has, so through the command the derivation's refusals are not
reached: their tests call `kernelLoops` itself. The cases:

* `lost`: SymLoop's `cnt` with its header's branch out of the loop sent to label 7, which no
  block of it has: `mojo_kernel` refuses it at the header's summary, with no loop clause
  (`lost0`) and with the loop clause at its header (`lost1`), the message pinned; neither adds a
  declaration.
* `kernelLoops` of `cnt` at its header with exits written here (`cntExits`: the entry's `br`
  into the header, the header's branch to the body or the exit, the back edge, the `ret`):
  derived, one loop with its round `1 → 2` and its path out `1 → 3` (the control); the last
  exit left out: refused at block 3, the message pinned; the header's branch to the exit sent to
  label 7: refused at block 1, the label named.

Each test covers the program and exits named, not every program.
-/

namespace MojoProofTest.LoopsRefuse

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymLoop

/-- `cnt` with its header's branch out of the loop sent to label 7, which no block has: the
header `1` branches to the body `2` or to label 7. -/
def lost : Func :=
  { cnt with
    name := "lost"
    blocks := cnt.blocks.set! 1 ⟨1, cnt.blocks[1]!.stmts, .condBr (.loc 6) 2 7⟩ }

/-- The program of `lost` alone. -/
def lostP : Program := .ofFunc lost

-- `lost0`: no loop clause; the header's summary refuses the branch to label 7.
/--
error: mojo_kernel: block %hdr (block 1 of lost) is outside the checker's fragment
-/
#guard_msgs in
mojo_kernel lost0 := lostP lost

-- `lost1`: the loop clause at the header; refused alike, before the loop is read.
/--
error: mojo_kernel: block %hdr (block 1 of lost) is outside the checker's fragment
-/
#guard_msgs in
mojo_kernel lost1 := lostP lost
  loop 1 := (fun _ => True) (fun _ _ _ => True) (fun _ => 0) (fun _ _ => True)

-- A refused command adds nothing: none of these names is declared.
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for c in [`lost0.b0, `lost0.paths, `lost1.b0, `lost1.paths, `lost1.loops] do
    if (← Lean.getEnv).contains (`MojoProofTest.LoopsRefuse ++ c) then
      throwError "{c} is declared"

/-- The exits of `cnt`'s four blocks, by block number: the entry's branch into the header, the
header's branch to the body or the exit, the back edge, the `ret`. -/
def cntExits : Array Exit := #[.br 1, .cond (.int 1 1) 2 3, .br 1, .ret]

/-- `kernelLoops`' outcome at `cnt`'s header with exits `xs`: its message, or the paths. -/
def derived (xs : Array Exit) : String :=
  match kernelLoops cnt xs [1] with
  | .error e => e.text (kernelBlockText cnt "cnt") [1]
  | .ok (ps, en?, loops) => s!"derived {ps} {en?} {loops}"

-- The control: every block's exit there, every label a block's.
#guard derived cntExits == "derived [] (some [0]) [(1, ([1, 2], [1, 3]))]"

/-- info: "mojo_kernel: block %exit (block 3 of cnt) has no exit among the summaries' exits: its paths are not derived" -/
#guard_msgs in
#eval derived (cntExits.pop)

/-- info: "mojo_kernel: block %hdr (block 1 of cnt) branches to label 7, which no block of the function has: its paths are not derived" -/
#guard_msgs in
#eval derived (cntExits.set! 1 (.cond (.int 1 1) 2 7))

end MojoProofTest.LoopsRefuse
