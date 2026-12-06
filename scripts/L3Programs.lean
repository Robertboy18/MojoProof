import Lean
import MojoProof.LLVM.Quote
import MojoProof.Util.Modules

/-!
# The programs of the proved kernels' theorems, their witnesses, kinds and L3 and L4 evidence

`lake env lean --run scripts/L3Programs.lean` imports every module under `MojoProof/` and
`MojoProofTest/` (`MojoProof.Util.modulesIn`) and writes four tables under `roadmap/llvm-ir/`:
`programs.tsv`, which `scripts/roadmap_llvm.py` reads for its L3 rule (a construct is used by a
proved kernel), `scripts/roadmap_status.py` for its L2 check and `scripts/kernel_universe.py` for
the coverage page; `witnesses.tsv`, which `scripts/roadmap_status.py` reads for its L2 check;
`evidence.tsv`, which it reads for its L3 and L4 checks; and `kinds.tsv`, which
`scripts/kernel_universe.py` reads to count the theorems that state a specification apart from
the spec-free ones.

The theorems of `programs.tsv` are the L2 evidence of the kernel cards
(`roadmap/kernels/cards/*.md`, the names of their `evidence:` line's `L2:` part, read as
`scripts/roadmap_status.py` reads them) and every theorem of those modules that concludes
soundness of a corpus file's kernel.

A theorem is about the soundness terms its conclusion is (`soundTerms`): after its binders are
opened (`∀` and `→`, without unfolding a definition), the conclusion must be an application of
`MojoProof.Sem.Kernel.Sound` to all its arguments, of `MojoProof.Sem.Kernel.Safe` to all its
arguments, or of `MojoProof.Core.Kernel.Sound` to all its arguments at the machine `MojoProof.Sem.sig`
(its program a pair `(prog, fn)`), or a conjunction of conclusions; each such application whose
program (`prog`) has no bound variable is one, with its function (`fn`). A mention in a premise,
under a negation, inside another connective or another definition, or of `Kernel.Obs` (an
observation, not soundness) is no soundness term.

Each soundness term is bound to a corpus file by its program's and its function's terms, not by
the digest the program records (`boundSound`). The program must unfold, by its head at
transparency `all` (`Meta.whnfHeadPred`, so through any definitions that alias it), to a program
constant `mojo_import`'s core added and recorded with the file it read
(`MojoProof.LLVM.progFiles`, MojoProof/LLVM/Quote.lean; `boundOf`). Such a constant passed the
import's checks: its digest is the file's manifest row, and its term evaluates to the importer's
program and prints back to the file's tokens. The function must unfold the same way to the
function constant the import added for one of the file's `ptx_kernel` functions (the program's
kernel names, `kernelFns`): `Grid.start` starts the function it is given, so a theorem about
another function (one that only returns) at the kernel's program is about no corpus file. A
program that reaches no such constant (a `Program.mk` term, a mutant that keeps an imported
program's digest with another module, `Mutant.program`) is bound to no file, even when its
recorded digest is a corpus file's.

For each theorem, `programs.tsv` has one row per soundness term, `theorem, module, program, file,
sha256, entry`: the program constant it is bound to, the file (`tests/corpus/<path>`), the digest
the constant records and the **entry**, the kernel's name in the file that the function constant
records (`entryOf`; the manifest's `kernel` column and a sweep's kept row name it); a term bound
to no file has its program's term as program and `-` for file, digest and entry, and a theorem
with no soundness term `-` for all four, and a name that is no declaration also `-` for its module
(a declaration's module is the one that adds it, or else the main module). The names are Lean's,
as elaborated: a program the statement names through a namespace, an `open` or a shadowing
declaration is the constant Lean resolved it to, then unfolded. A file with two kernels has two
entries, and every table that names a run carries its entry, so a theorem about one kernel of a
file is never credited to the other.

`kinds.tsv` has, for each theorem of `programs.tsv`, one row `theorem, program, entry, kind,
witness` per soundness term (`kindRows`; the program and the entry as in `programs.tsv`, the entry
`-` for a term bound to no file), its kind by its observation and relation only (`soundKind`),
never by the theorem's name, each test unfolding by the head at default transparency (`whnfD`,
through definitions and abbreviations): `safe` when the relation is constant `True` (`isTrueRel`)
or, up to unfolding, the address check `MojoProof.Sem.Kernel.Apart w` at the program's pointer
widths (`apartAt?`, `mojo_safe`'s `n.apart`: the blocks of every run apart, a property of the
addresses; so `AddrOnly B := Kernel.Apart w B` is `safe`); `unclassified` for the check at other
widths; `summary` when the relation is, up to eta, a variable the theorem quantifies, as the
relation `R` of `mojo_kernel`'s `n.sound_of`: the block checker's reduction of soundness at every
relation to its generated premises, no specification; **`correct` only by a positive rule**: the
relation **determines the interface's declared output**, the output tensor's cells at every active
element (`projOf?`, `determines`). The chain is told each kernel's interface (`Iface`, `ifaces`:
by file digest and entry, the output's, the inputs' and the count's parameters, the float type and
the operation, read off the kernel's Mojo source); a term's **projection** is the output
argument's block, the float type, the program's layout, the count argument's bits and the launch's
extent along `x`, when the interface is told and the observation is the blocks (`fun m => some
m.blocks`), and a term with none is `unclassified` (fail closed). The relation is read
(`detRead`) as a conjunction of equations (`=`; `NaNEq` and `FinEq`, equalities up to NaN payloads
or non-finite values, fix nothing) under `∀`s over inhabited data, binding premises `e = some x`,
guards `i ≠ c` and bounds `k < n` only, an `∃` only when one conjunct gives its witness
(substituted), and it determines the projection when an equation under no guard and no binding
premise of a local has the output side (`outSide`, read without unfolding) `y` itself or `y i` at
every `i`, or the output's block `y out` (`Elem.Out`'s `B out = some (Elem.put …)`), or
`Elem.word l ft out cell y k` at every active element `k`: every element the reading leaves free
is decided inactive (not below the count, or outside the launch), or the equation is under one
bound `k < n` and every active element is below `n` (`Tile.Cells`' `∀ k (h : k < M), Elem.word … y k
= some (r ⟨k, h⟩)` at a count `BitVec.ofNat 32 M`). A lossy function of the output (`y % 2 = 0`,
`sums3 B = true`, `(B 3).map (·.size) = some 20`), the output at computed indices (`∀ i, y (2 * i) =
0`), some active cells only (three of five), an equation under a guard (`Elem.Out`'s frame, `∀ i, i
≠ 0 → y i = 0`), FloatLib's rounding (`Model.toReal o = Model.roundAt fmt r`, the real value only)
and gemv's `Tile.Loads` (a bound) determine nothing. A binding premise whose `e` mentions no local
of the reading is an **input premise** (`m.blocks out = some x` of `Elem.Out`): when one is not
decided some for every value of the statement's variables (`decidedSome`), the term needs a witness
that decides it at its inputs (`Verdict.det`, `determinedAt`), and is `unclassified` without one. A
row's **witness** is the first by name of the witnesses with the address check (`witnessOf`,
`hasCheck`, below: a run whose blocks may overlap is no evidence) whose soundness proof applies
the theorem (`chain`) at the row's program and entry, depending on no axiom but
`propext`, `Classical.choice` and `Quot.sound` (`axiomsOk`), determined at its inputs when the term
needs it; `-` for none. **A reader credits a `correct` row only with a witness**: the witness is a
proof the kernel checked of the theorem's premises (`hfn : prog.entry fn.name = some fn` among
them) and of its admission at one launch and choice (`Kernel.Sound.exists_obs`'s `adm ch ω`), so
a theorem whose admission is `fun _ _ => False`, or whose premises no closed value meets, has
none. A theorem with no soundness term has one row `-, -`, `safe`, `-`. So each conjunct of a
`Kernel.Sound … ∧ Kernel.Sound …` has its own kind at its own entry, and a reader joins the kinds
on the theorem, the program and the entry; an observation that ignores the memory (`ignoreMem :=
some 0`) or is not the blocks, a relation that ignores its argument but is no `True` (`fun _ => 1
= 1`), one whose equations hold of every value (`fun y => y = y`, `fun y => ∃ z, y = z ∧ z = z`),
an implication from `False`, an equation under a binder over `Empty`, a bound and the check at
widths `0` are `unclassified`.

`witnesses.tsv` has, for each theorem of `programs.tsv` and each name of the cards' `L3:` and `L4:`
parts, one row `theorem, witness, check, program, function, entry` per witness of it, `check`
being `apart` when the witness has the address check and `-` when not, `program`, `function` and
`entry` its run's (`runText`: the program and entry as `programs.tsv` writes them, the kernel's
function constant), or one row `theorem, -, -, -, -, -` when it has none. A witness (`witnessOf`)
is a theorem of those modules whose statement is closed and in the witness form, `L.Valid ∧ ∃ y,
Kernel.Obs prog fn L args m obs ch ω y ∧ Q y` with the same launch `L` in both conjuncts
(`witnessForm?`), read by its syntax: no definition or abbreviation around it is unfolded, and one
that hides it is refused (`whnfD` only names that refusal). Its binders (`openWitness`) are no
propositions and have closed inhabitants: an `Inhabited` instance in the empty local context
(`closedInhabited`; the address choice `Nat → Nat` and the oracle `Nat → Nat → Nat` have one). Its
proof is opened with the same binders as its statement, and its body is `⟨_, Kernel.Sound.exists_obs
h …⟩` at the launch `L`, with an observation that depends on its argument (`dependsOnArg`: the
observation at a new memory keeps it after `whnfD`, applied to every subterm in turn, `keepsVar`;
so `fun _ => some 0` behind a name is refused). So the statement holds at closed values of its
binders, the launch has a block and a thread (`L.Valid`), some complete run is observed there and
its observation meets `Q`. It witnesses the theorems `h` applies (`chain`): `h`'s head theorem,
then through a **certified conversion** (`conversionOf?`: by its shape, one `MojoProof.Core.Kernel.Sound`
premise and a `Kernel.Sound` conclusion with the same program, function, launch, arguments, memory,
admission and relation; its premise's observation and its conclusion's corresponding as in
`MojoProof.Sem.Kernel.Sound.of_sig`, whose statement unifies with the conversion's; and it is
`of_sig` itself, or its proof, after its binders' `fun`s, applies a certified conversion with the
premise exactly at that conversion's premise: a projection of a pair `⟨k, h⟩` is none) the
theorems of its premise, and through an **instance** (a theorem whose proof is another theorem
applied, `GemvSound.sound64 := kernel_sound …`) that theorem's; a case split, a `match`, an `if`, a
`fun` or a bridge that rewrites the admission or the relation ends the chain. A spec-free theorem
(kind `safe`) is witnessed only with **the address check** (`hasCheck`): `Q y` has the conjunct
`Kernel.Apart w y` at the program's pointer widths and the observation is the blocks (`fun m =>
some m.blocks`), so the observed run's blocks pass the address check
(MojoProof/Kernels/Apart.lean); at a choice whose blocks overlap (the constant `0`) every spec-free
statement observes a run, which says nothing of the kernel. So a witness whose relation is
constant `True` is refused, one with the check witnesses every theorem of its chain, and one without
it the theorems of its chain that relate the output (kind `correct` or `summary`; an `unclassified`
term, gemv's bound included, is treated as spec-free). A theorem that holds only because its
premises or its admission cannot be met, or because no run is observed (a launch with no thread),
has no witness. A witness with the check whose second component is `Exists.imp f e`, `e` the
observation and `f` `fun y h => ⟨h.1, t⟩`, is a **level witness** of the theorems `t` applies at
the run `h.1`, fully applied (`appliedAt`), when its run's memory is closed: their premises are
then met together on that run by closed proofs. A witness without the check is a level witness of
none and the kinds table's witness of none, and its rows of the witness table (check `-`) get no
credit downstream
(`scripts/roadmap_status.py`): only a run whose blocks pass the check is evidence for the kernel.

`evidence.tsv` has, for each name of the cards' `L3:` and `L4:` parts, one row `name, kind,
levels, program, file, sha256, entry` per program and function its type mentions anywhere
(`mentions`: soundness terms and `Kernel.Obs`, in premises included), bound with its function as
above (the entry `-` when unbound or when the function is open); `kind` is `theorem`, `definition`
or `other`, or `-` for a name that is no declaration. `levels` is **only what a level witness
credits** (`evidenceRows`): the union of the tokens the credit rule gives the name at each level
witness whose run's program and function are the row's (`levelCredits`, `theoremCredits`), `-` for
none. The credit rule reads the type of the name's application in the witness, at the witness's
observed blocks `y` and its run's memory `m`:
* **strictly** (`readStrict`): through `∃` (a new variable), `∧` and `→` (its premise recorded),
  without unfolding; a `∀` over data (`∀ _ : Empty, …`, `∀ k, …`) gives **nothing**: a statement
  for every value of a type is credited only at the value the witness applies it to, which is then
  in the application's type;
* its **outputs** are the `∃` values `v` an unconditional fact reads, `Elem.word l ft out cell y k =
  some v` (`readOf?`, `MojoProof.Sym.Elem.word`, all but `y` closed), from a block of `m` that is
  live and holds the read's bytes at a positive length (`readLive`: `(m.blocks out).any (fun x =>
  x.live && 0 < l.stored (.fp ft) && cell k + l.stored (.fp ft) ≤ x.size)` decided true), and that
  read the run's **output tensor** at an active element `k` (`outputAt`): `out` is the block of
  the output parameter's argument, `ft` the tensors' float type, `l` the program's layout, `cell k
  = l.stored (.fp ft) * k` decided true (the contiguous row-major layout from offset `0`) and `k`
  decided **active**, `(k : Int) < n.toInt ∧ k < L.grid .x * L.block .x` (`activeAt`) at the run's
  count argument `n` (the interface's count parameter, a 32-bit word: the IR stores element `k`
  only under `icmp slt k, sext n`) and its launch `L`, so a cell the kernel does not write (a count
  of `0`, an element past the count or the launch's threads) is no output. The chain learns which
  parameter is the output and which are the inputs from the kernel's **interface** (`Iface`,
  `ifaces`), told for each file digest and entry and read off the kernel's Mojo source (the IR's
  parameters carry no direction), and binds it at the run's arguments (`bindOf?`, `bindAt?`: each
  a pointer, or a tensor struct whose first field is one, at offset `0` of a numeral block, and the
  count's a 32-bit word); a run of a kernel whose interface is not told has no output (fail
  closed). A run keeps its launch blocks, their
  sizes and their liveness, so these are reads of the checked final blocks. Nothing else is an
  output: not `y` itself, not a value of another observation (`MojoProof.Tile.warpObs` at any
  width, a constant `fun _ => some (x + z)`), not a variable an equation names, not a read of an
  input's block, of another block holding the expected bytes or at another offset;
* each fact gives the tokens of its atom (`atomLevels`), the reference mentioning no output, no
  `∃` variable and not `y`: `L3:eq`, `L3:naneq`, `L3:fineq` (`=`, `NaNEq`, `FinEq` of an output and
  a TorchLean operation's value), `L4:round` (`Model.toReal o = Model.roundAt fmt r`), `L4:bound`
  (`|Model.toReal o - t| ≤ b` or `|t - Model.toReal o| ≤ b`) (`levelTokens`), each kept only when
  its reference is **the operation at the run's inputs** (`refBound`): its leaf tensors
  (`tensorReads`) are as many as the interface's inputs, each read at the output's element `k`,
  and the `j`-th holds there what the `j`-th input's block of the start memory `m` holds
  (`Elem.word l ft in_j cell m.blocks k = some (x_j i)` decided true), and the reference is the
  interface's operation of those reads in operand order (`opIs`: `isDefEq` at instance
  transparency to `(op x₀ x₁) a`, `op (x₀ a).toReal (x₁ a).toReal` or `Model.roundAt ft.fmt (op
  (x₀ a).toReal (x₁ a).toReal) .nearest`); so `y + y` where the inputs are `x` and `y`, the inputs
  swapped, another element and another operation (`x - y` for vadd) give nothing;
* a token is unconditional when every premise above its fact is **discharged** by the witness
  (`discharged`: decided true when closed, else, its outputs replaced by the witness's outputs at
  the same read, an unconditional fact of the witness's own reading of `t`'s type), and else
  **conditional**, written `if:` before it (`if:L3:eq`): evidence of the implication only, which
  `scripts/roadmap_status.py` credits at no level. So `vadd_real`'s `v.isFinite = true → v = (x +
  y) k ∧ …` is `L3:eq L4:round` at a witness that states the cell finite (`ElemSep.vadd_fin`) and
  `if:L3:eq if:L4:round` at one that does not; `False → …` is conditional, and `True ∧ ∀ _ :
  Empty, ∃ v, …` gives nothing.
So a kernel whose run is only a premise of another kernel's theorem gets no level, `(y, z) = (y, z)
∧ z = TorchLean.op` gives none (`z` is no output), and `|(toReal y - toReal y) - 0| ≤ 0` gives
none (its left side is no `toReal o - t`). A theorem about two entries of one file has each entry's
levels in its own row only.

`--check` writes nothing and exits with 1 unless the four tables are the committed ones.
`--self-test` imports `MojoProof.Kernels`, `MojoProof.Sem.Spec`, `MojoProof.LLVM.Mutate`,
`MojoProofTest.Kernel`, `MojoProofTest.GemvObs`, `MojoProofTest.SweepSafe` and
`MojoProofTest.ElemSep` only, elaborates a module (`selfTest`, the text of
scripts/L3SelfTest.lean.in) at the first conversion found by shape, and exits with 1 unless its
tables, verdicts, chains and refusals are the expected ones (`runSelfTest` lists them). The
expected tables and the closing message are the sections of scripts/L3SelfTest.expected
(`expected`), whose comments say what each fixture's rows show: the programs, entries,
witnesses, kinds and evidence of the outer, shadowed, mutant and void programs and of the kind,
determination, level and join fixtures. The rest are checked in `runSelfTest`: the credits of
the three level witnesses (`sep_w`: `if:L3:eq if:L4:round`, no finiteness; `fin_w`:
`L3:eq L4:round`; `empty_w`: `empty_l3`, nothing) and no level theorem at any other verdict; the
chains of a bridge, a case split (`choose_w`: `choose` only), `Kernel.Sound.map`, gemv's
observation through the conversion (the conversion only: it reaches `GemvSound.sound64` and
`GemvSound.kernel_sound`, `unclassified` and so not credited without the check, and
`kernel_sound`'s proof by cases, `GemvDet.kernel_det` at each choice's oracle family, ends the
chain) and through `wrap`, whose premise `_h` is unused and at another observation (`wrap`, then
the conversion: no credit through `_h`'s `sound64'`) and through `projConv`, whose proof is the
first projection of `⟨gemv_k, h⟩` (`projConv` only: none of `sound64'`, `GemvSound.sound64`,
`GemvSound.kernel_sound`); the refusals of a premise, a class binder whose instance proves
`False`, a statement behind an abbreviation, a constant relation, the old form, a launch with no
thread, the observation `ignoreMem` (`some 0` behind a name) and `nospec_k`'s observation
(`nospec_w`: spec-free, its relation `True`, no address check); the axiom and input premise
checks; the read check at `ElemSep.memS`'s output block (accepted), at it made dead, at an absent
block and past its end (refused); and the interface: `vadd.args 1 2 3 n` binds the output to
block 3, the inputs to blocks 1 and 2 and the count to `n`, the output check refuses a read of an
input's block, of another block, at another offset, at element `0` of a count-`0` one-thread
launch, at element `5` at count `5` and at element `6` past `L23`'s six threads, a run of the
function that only returns (a no-op kernel, whatever its blocks hold) has no interface, and the
reference check refuses `y5 + y5`, `y5 + x5`, element 1 and `x5 - y5` at vector addition's
interface and `y5 - x5` and `x5 + y5` at vector subtraction's (`ref_ok`, `ref_yy`, `ref_yx`,
`ref_1`, `ref_sub`, `ref_subyx`).
-/

open Lean

open MojoProof.Util (modulesIn)

/-- `s` without ASCII blanks at its ends. -/
def trim (s : String) : String := s.trimAscii.toString

/-- The value of `key` in a card's front matter (between its first two `---` lines), with a
` # ` comment cut off. -/
def frontKey (text key : String) : Option String := Id.run do
  let lines := text.splitOn "\n"
  if lines.head?.map trim != some "---" then return none
  for l in lines.drop 1 do
    if trim l == "---" then return none
    if l.startsWith (key ++ ":") then
      let v := (l.drop (key.length + 1)).toString
      let v := if v.startsWith "# " then "" else ((v.splitOn " # ").headD v)
      return some (trim v)
  return none

/-- The names of the part of an `evidence:` value at level `lv` (`"L2"`, `"L3"`, …; parts split
at `;`, names at `,`). -/
def levelNames (lv ev : String) : List String :=
  (ev.splitOn ";").flatMap fun part =>
    let p := trim part
    if p.startsWith (lv ++ ":") then
      ((p.drop (lv.length + 1)).toString.splitOn ",").map trim |>.filter (· ≠ "")
    else []

/-- The evidence names of the kernel cards at the levels `lvs`, sorted, without repetition. -/
def cardNamesAt (lvs : List String) : IO (Array String) := do
  let mut out := #[]
  for e in ← System.FilePath.readDir "roadmap/kernels/cards" do
    if e.path.extension == some "md" then
      if let some ev := frontKey (← IO.FS.readFile e.path) "evidence" then
        for n in lvs.flatMap (levelNames · ev) do
          unless out.contains n do out := out.push n
  return out.qsort (· < ·)

/-- The L2 evidence names of the kernel cards, sorted. -/
def cardNames : IO (Array String) := cardNamesAt ["L2"]

/-- The program and the function of a pair `P` of a program and a function, at
`MojoProof.Sem.sig`: `P`'s components when `P` is a pair `(prog, fn)`, or else when `P` unfolds to
one at reducible transparency (`whnfR`); `none` otherwise. -/
def pairParts? (P : Expr) : Meta.MetaM (Option (Expr × Expr)) := do
  let P ← if P.isAppOfArity `Prod.mk 4 then pure P else Meta.whnfR P
  return if P.isAppOfArity `Prod.mk 4 then some (P.getArg! 2, P.getArg! 3) else none

/-- What a soundness term is about: its program and its function, and its kind (`soundTerms`):
`correct`, `summary`, `safe` or `unclassified`. -/
structure SoundTerm where
  /-- The program. -/
  prog : Expr
  /-- The function. -/
  fn : Expr
  /-- The kind: `correct`, `summary`, `safe` or `unclassified`. -/
  kind : String
  /-- Whether a `correct` term needs a witness that decides its input premises (`soundKind`). -/
  needs : Bool := false

/-- Whether soundness term `s` relates the output: its kind is `correct` or `summary`. An
`unclassified` term is not known to, so the witness rule treats it as spec-free (fail closed). -/
def SoundTerm.relates (s : SoundTerm) : Bool := s.kind == "correct" || s.kind == "summary"

/-- **The dependence test.** Whether term `e` (in the local context) keeps variable `x` after
unfolding: `e` mentions `x`, and its head form `whnfD e` (unfolded by its head at default
transparency, through definitions and abbreviations: the rule `isTrueRel` reduces a relation by)
still mentions `x` and is `x`, `x` applied to arguments, a projection of a term that keeps `x`, a
`fun` whose body (at a new local) keeps `x`, a `∀` whose binder type or body (at a new local)
keeps `x` (a relation that unfolds to `∀ i < T, …`), or an application one of whose arguments
(or whose head, when no constant) keeps `x`, by the same test. Each step spends one of `fuel`
steps; at none left, or on an exception, `false`: the test fails closed. So `ignoreMem m := some
0` and `ignoreT t B := t` keep no `m` and no `B` (their unfolding drops it), `some m.blocks` and
`Option.bind (B 3) f` (stuck on `B 3`) keep them. A term that keeps `x` only where its value
cannot depend on it (inside a proof, or a branch on a decision `x = x` that does not reduce)
still counts. -/
partial def keepsVar (x : FVarId) (e : Expr) (fuel : Nat := 64) : Meta.MetaM Bool := do
  if fuel == 0 || !e.containsFVar x then return false
  try
    let e ← Meta.whnfD e
    if !e.containsFVar x then return false
    match e with
    | .fvar y => return y == x
    | .proj _ _ s => keepsVar x s (fuel - 1)
    | .mdata _ b => keepsVar x b (fuel - 1)
    | .lam n ty b bi =>
      Meta.withLocalDecl n bi ty fun z => keepsVar x (b.instantiate1 z) (fuel - 1)
    | .forallE n ty b bi =>
      if ← keepsVar x ty (fuel - 1) then return true
      Meta.withLocalDecl n bi ty fun z => keepsVar x (b.instantiate1 z) (fuel - 1)
    | .app .. =>
      let hd := e.getAppFn
      if hd == .fvar x then return true
      let subs := if hd.isConst then e.getAppArgs else #[hd] ++ e.getAppArgs
      subs.anyM (keepsVar x · (fuel - 1))
    | _ => return false
  catch _ => return false

/-- Whether function `f` depends on its argument: `f` applied to a new local of its argument's
type (its type's first binder, at reducible transparency), beta-reduced, keeps that local after
unfolding (`keepsVar`: by its head at default transparency, the rule of `isTrueRel`). So an
observation `ignoreMem` with `ignoreMem _ := some 0` does not depend on the memory, and a function
that keeps its argument but is constant by proof (`fun y => y = y`) counts as depending on it. -/
def dependsOnArg (f : Expr) : Meta.MetaM Bool := do
  Meta.forallBoundedTelescope (← Meta.whnfR (← Meta.inferType f)) (some 1) fun xs _ => do
    let some x := xs[0]? | return false
    keepsVar x.fvarId! (mkApp f x).headBeta

/-- Whether relation `r` (a soundness term's) is constant `True` by definition: `r` applied to a
new variable of its argument's type (its type's first binder, at reducible transparency),
beta-reduced, then unfolded by its head at default transparency (`whnfD`, through definitions and
abbreviations, so a named `noSpec _ := True` is unfolded), is the constant `True`. A relation
that holds of every value only by proof (`fun y => y = y`, `fun _ => True ∧ True`) is not
detected and counts as relating the output. -/
def isTrueRel (r : Expr) : Meta.MetaM Bool := do
  Meta.forallBoundedTelescope (← Meta.whnfR (← Meta.inferType r)) (some 1) fun xs _ => do
    let some x := xs[0]? | return false
    return (← Meta.whnfD (mkApp r x).headBeta).isConstOf ``True

/-- The parts of soundness term `c`: `MojoProof.Sem.Kernel.Sound` applied to its nine arguments
(the program the second, the function the third, the relation the ninth),
`MojoProof.Sem.Kernel.Safe` applied to its eight (the program, the function, and `none`: its
relation is `True`), or `MojoProof.Core.Kernel.Sound` applied to its nine at machine
`MojoProof.Sem.sig` (the components of its program, the third argument, by `pairParts?`, and the
ninth); `none` for any other term. -/
def soundParts? (c : Expr) : Meta.MetaM (Option (Expr × Expr × Option Expr)) := do
  if c.isAppOfArity `MojoProof.Sem.Kernel.Sound 9 then
    return some (c.getArg! 1, c.getArg! 2, some (c.getArg! 8))
  if c.isAppOfArity `MojoProof.Sem.Kernel.Safe 8 then
    return some (c.getArg! 1, c.getArg! 2, none)
  if c.isAppOfArity `MojoProof.Core.Kernel.Sound 9 && (c.getArg! 0).isConstOf `MojoProof.Sem.sig &&
      !(c.getArg! 2).hasLooseBVars then
    if let some (p, f) ← pairParts? (c.getArg! 2) then return some (p, f, some (c.getArg! 8))
  return none

/-- The pointer widths of program `p` by address space, `fun a => (p.layout.ptr a).1`, as
`MojoProof.Sem.Kernel.Apart` takes them (`mojo_safe`'s `n.apart`). -/
def widthsOf (p : Expr) : Meta.MetaM Expr :=
  Meta.withLocalDeclD `a (mkConst ``Nat) fun a => do
    let l ← Meta.mkAppM `MojoProof.LLVM.Program.layout #[p]
    let w ← Meta.mkAppM ``Prod.fst #[← Meta.mkAppM `MojoProof.Sem.Layout.ptr #[l, a]]
    Meta.mkLambdaFVars #[a] w

/-- Whether `w`, closed, is program `p`'s pointer widths (`widthsOf`, `isDefEq`); `false` when
either is ill-typed. -/
def isWidths (p w : Expr) : Meta.MetaM Bool := do
  if w.hasLooseBVars then return false
  try Meta.isDefEq w (← widthsOf p) catch _ => return false

/-- Whether relation `r` is **the address check** up to unfolding, at program `p`: `r` applied to a
new variable `y` of its argument's type (its type's first binder, at reducible transparency),
beta-reduced, then unfolded by its head at default transparency (`whnfHeadPred`, the transparency
of `isTrueRel`) until its head is `MojoProof.Sem.Kernel.Apart`, is `MojoProof.Sem.Kernel.Apart w y`:
`some true` when `w` is the program's pointer widths (`isWidths`, `mojo_safe`'s `n.apart`), `some
false` at other widths, and `none` when the unfolding reaches no `Kernel.Apart` at `y` (or
fails). So `Kernel.Apart w`, `fun y => Kernel.Apart w y` and a definition that unfolds to either
(`AddrOnly B := Kernel.Apart w B`) are the check. -/
def apartAt? (p r : Expr) : Meta.MetaM (Option Bool) := do
  Meta.forallBoundedTelescope (← Meta.whnfR (← Meta.inferType r)) (some 1) fun xs _ => do
    let some y := xs[0]? | return none
    let e ← try Meta.whnfHeadPred (mkApp r y).headBeta fun e =>
        return !e.consumeMData.isAppOf `MojoProof.Sem.Kernel.Apart
      catch _ => return none
    let e := e.consumeMData
    unless e.isAppOfArity `MojoProof.Sem.Kernel.Apart 2 && (e.getArg! 1).consumeMData == y do
      return none
    return some (← isWidths p (e.getArg! 0))

/-- Whether type `t` has an inhabitant the witness rule names: `t` has no free, loose bound or
meta variable, and an `Inhabited` instance of `t` is found in the empty local context (no binder
of the statement is in it), so `default`, at that instance, is a closed term of type `t`.
`Nat → Nat`, `Nat → Nat → Nat` and `TorchLean.Tensor` types have one; a class whose only instance
needs an instance of itself, or a type that mentions a binder before it, has none. -/
def closedInhabited (t : Expr) : Meta.MetaM Bool := do
  if t.hasFVar || t.hasMVar || t.hasLooseBVars then return false
  Meta.withLCtx {} {} do
    try return (← Meta.synthInstance? (← Meta.mkAppM ``Inhabited #[t])).isSome
    catch _ => return false

/-- Whether closed proposition `p` is decided true: a `Decidable p` instance is found and
`decide p` at it unfolds (`whnf` at default transparency) to `true`, so `p` has a closed
inhabitant (`of_decide_eq_true`); `false` on no instance or an exception. -/
def decidesTrue (p : Expr) : Meta.MetaM Bool := do
  try
    let inst ← Meta.synthInstance (mkApp (mkConst ``Decidable) p)
    let d ← Meta.withTransparency .default <|
      Meta.whnf (mkApp2 (mkConst ``Decidable.decide) p inst)
    return d.isConstOf ``Bool.true
  catch _ => return false

/-- The conjuncts of `q`, read through `∧` (metadata dropped, no definition unfolded). -/
partial def conjuncts (q : Expr) : List Expr :=
  let q := q.consumeMData
  if q.isAppOfArity ``And 2 then conjuncts (q.getArg! 0) ++ conjuncts (q.getArg! 1) else [q]

/-- Whether `a` is an **equation**: `Eq`, `MojoProof.Sem.NaNEq` or `MojoProof.Sem.FinEq` (equality
up to NaN payloads, up to non-finite values; MojoProof/Sem/FloatRel.lean) at its three
arguments. -/
def isEqn (a : Expr) : Bool :=
  a.isAppOfArity ``Eq 3 || a.isAppOfArity `MojoProof.Sem.NaNEq 3 ||
    a.isAppOfArity `MojoProof.Sem.FinEq 3

/-- The state of the determination rule's reading (`detRead`): the output, the locals of the
`∀`s over data read so far, those a binding premise binds, those a premise restricts and those a
bound premise bounds. -/
structure DetCtx where
  /-- The output. -/
  y : FVarId
  /-- The locals of the `∀`s over data. -/
  idx : Array Expr := #[]
  /-- The locals a binding premise binds to an input's value. -/
  bound : Array Expr := #[]
  /-- The locals a premise restricts: an equation under it must keep each in its output side. -/
  guards : Array Expr := #[]
  /-- The locals a bound premise `k < n` bounds, each with its bound `n`. -/
  below : Array (Expr × Expr) := #[]

/-- A premise the determination rule accepts (`premiseForm`). -/
inductive Premise where
  /-- `e = x` or, with `opt`, `e = some x`: local `x` bound to the value `e` gives. -/
  | bind (x e : Expr) (opt : Bool)
  /-- `i ≠ c`: index `i` other than `c`. -/
  | guard (i c : Expr)
  /-- `k < n`: index `k` below the bound `n`. -/
  | below (k n : Expr)

/-- The **premise forms** of the determination rule, of premise `p` at reading state `c`:
* a **binding premise** `e = x` or `e = some x` (either side), `x` a local of a `∀` over data
  that no premise binds yet, `e` mentioning neither the output, nor `x`, nor a bound local: it
  binds `x` to the value `e` gives (`m.blocks out = some x`);
* a **guard** `i ≠ c` (`Ne`, or `¬ (i = c)`; either side), `i` such a local, `c` mentioning
  neither the output nor `i`: the index `i` other than `c` (`b ≠ out`);
* a **bound** `k < n` (`LT.lt` at `Nat` and its instance `instLTNat`), `k` such a local, `n`
  mentioning neither the output nor a local of the reading: the index `k` below `n` (`Tile.Cells`'
  `k < M`).
`none` for any other premise (`False`, `n > k`, `k ≤ n`, `k < i` at a local `i`, a premise about
the output). -/
def premiseForm (c : DetCtx) (p : Expr) : Option Premise := Id.run do
  let p := p.consumeMData
  let free (e x : Expr) := !e.containsFVar c.y && !e.containsFVar x.fvarId! &&
    !c.bound.any (e.containsFVar ·.fvarId!)
  let open? (x : Expr) := x.isFVar && c.idx.contains x && !c.bound.contains x
  if p.isAppOfArity ``Eq 3 then
    for (s, e) in [(p.getArg! 1, p.getArg! 2), (p.getArg! 2, p.getArg! 1)] do
      let s := s.consumeMData
      let opt := s.isAppOfArity ``Option.some 2
      let x := if opt then (s.getArg! 1).consumeMData else s
      if open? x && free e x then return some (.bind x e opt)
  let ne? : Option (Expr × Expr) :=
    if p.isAppOfArity ``Ne 3 then some (p.getArg! 1, p.getArg! 2)
    else if p.isAppOfArity ``Not 1 && (p.getArg! 0).consumeMData.isAppOfArity ``Eq 3 then
      some ((p.getArg! 0).consumeMData.getArg! 1, (p.getArg! 0).consumeMData.getArg! 2)
    else none
  if let some (a, b) := ne? then
    for (i, e) in [(a, b), (b, a)] do
      let i := i.consumeMData
      if open? i && free e i then return some (.guard i e)
  if p.isAppOfArity ``LT.lt 4 && (p.getArg! 0).consumeMData.isConstOf ``Nat &&
      (p.getArg! 1).consumeMData.isConstOf ``instLTNat then
    let k := (p.getArg! 2).consumeMData
    let n := p.getArg! 3
    if open? k && !n.containsFVar c.y && !c.idx.any (n.containsFVar ·.fvarId!) then
      return some (.below k n)
  return none

/-- The program constant `mojo_import` added (`progFiles`, with its file) that program `p`
unfolds to by its head at transparency `all`, stopping at the first such constant; `none` when
the unfolding stops at another term. -/
def boundOf (files : NameMap String) (p : Expr) : Meta.MetaM (Option (Name × String)) := do
  let e ← Meta.withTransparency .all <| Meta.whnfHeadPred p fun e =>
    return !(e.constName?.any files.contains)
  return e.constName?.bind fun c => (files.find? c).map (c, ·)

/-- The elements of a list term `List.cons _ a (List.cons _ b … (List.nil _))`, as
`mojo_import`'s core writes them (`quoteArray`, `toExpr`); the elements before the first other
tail. -/
partial def listElems (e : Expr) : Array Expr :=
  if e.isAppOfArity ``List.cons 3 then #[e.getArg! 1] ++ listElems (e.getArg! 2) else #[]

/-- The function constants of the kernels of program constant `c`, as `mojo_import`'s core adds
them (`quoteProgram`): `c`'s value is `Program.mk` of its module constant and four more fields,
the last its kernel names (the names of the module's `ptx_kernel` functions,
MojoProof/LLVM/Import.lean); the module constant's value is `Module.mk` with the array of its
function constants as fifth field; the kernels are those function constants whose value is
`Func.mk` with a name (its fifth field, a string literal) among the kernel names. Empty for a
constant of another shape. -/
def kernelFns (env : Environment) (c : Name) : Array Name := Id.run do
  let value (n : Name) := (env.find? n).bind (·.value?)
  let some v := value c | return #[]
  unless v.isAppOfArity ``MojoProof.LLVM.Program.mk 5 do return #[]
  let names := (listElems (v.getArg! 4)).filterMap fun
    | .lit (.strVal s) => some s
    | _ => none
  let some mc := (v.getArg! 0).constName? | return #[]
  let some mv := value mc | return #[]
  unless mv.isAppOfArity ``MojoProof.LLVM.Module.mk 8 &&
      (mv.getArg! 4).isAppOfArity ``List.toArray 2 do return #[]
  return (listElems (mv.getArg! 4).appArg!).filterMap fun f => do
    let n ← f.constName?
    let fv ← value n
    guard (fv.isAppOfArity ``MojoProof.LLVM.Func.mk 9)
    let .lit (.strVal s) := fv.getArg! 4 | none
    guard (names.contains s)
    return n

/-- The program constant, file and kernel function constant soundness term `s` is bound to: its
program bound to a file (`boundOf`), and its function unfolding, by its head at transparency `all`
(as `boundOf`), to the function constant of one of that program's kernels (`kernelFns`); `none`
otherwise, and then a theorem about a function the importer did not add for one of the file's
kernels (one that only returns, at the kernel's program) is about no corpus file. -/
def boundSound (env : Environment) (files : NameMap String) (prog fn : Expr) :
    Meta.MetaM (Option (Name × String × Name)) := do
  let some (c, f) ← boundOf files prog | return none
  let ks := kernelFns env c
  let e ← Meta.withTransparency .all <| Meta.whnfHeadPred fn fun e =>
    return !(e.constName?.any ks.contains)
  return match e.constName? with
    | some k => if ks.contains k then some (c, f, k) else none
    | none => none

/-- The **entry** of function constant `k`: the name its `Func.mk` value records (the fifth field,
a string literal), the kernel's name in the file, as the program's kernel names list it
(`kernelFns`) and as a file's manifest row and a sweep's kept row name its kernel; `-` for a
constant of another shape. Two kernels of one file have two entries: the tables carry the entry
so that a theorem about one is credited to that one only. -/
def entryOf (env : Environment) (k : Name) : String :=
  match (env.find? k).bind (·.value?) with
  | some v =>
    if v.isAppOfArity ``MojoProof.LLVM.Func.mk 9 then
      match v.getArg! 4 with
      | .lit (.strVal s) => s
      | _ => "-"
    else "-"
  | none => "-"

/-- The digest program `p` records: `Program.sha256 p` after unfolding, if a string literal. -/
def digestOf (p : Expr) : Meta.MetaM (Option String) := do
  let e := mkApp (.const `MojoProof.LLVM.Program.sha256 []) p
  match ← Meta.withTransparency .all (Meta.whnf e) with
  | .lit (.strVal s) => return some s
  | _ => return none

/-- A kernel's **interface**: which parameter is its output tensor, which are its input tensors and
its count, their element format, and the operation it computes. The IR's parameters carry no
direction (a tensor is a `readonly byval` struct of a pointer, input or output alike) and no
operation, so the chain is told them (`ifaces`), and a kernel whose interface it is not told has
no projection (`projOf?`: no term about it is `correct`) and no binding (`bindOf?`: no level
credit), so both fail closed. -/
structure Iface where
  /-- The file's digest, as `Program.sha256` records it. -/
  sha256 : String
  /-- The kernel's name in the file (`entryOf`). -/
  entry : String
  /-- The output tensor's parameter. -/
  out : Nat
  /-- The input tensors' parameters, in the operation's operand order. -/
  ins : List Nat
  /-- The tensors' float type, a `MojoProof.LLVM.FloatTy` constructor. -/
  ft : Name
  /-- The count's parameter, when the kernel has one: a 32-bit integer `n` that the kernel
  compares, signed, with the index of the element a thread stores, storing element `k` only when
  `k < n`: the global index along `x` (`ctaid.x * ntid.x + tid.x`; `icmp slt` of the index with
  `sext n`) for the elementwise kernels, the global warp index (that index divided by 32) for
  gemv_kernel, whose warp `k` stores row `k` only when `k < n` (it returns at `icmp sge` of the
  warp index with `sext n`). Activity (`activeProp`) bounds `k` by the launch's threads along `x`,
  not by its warps, so at gemv_kernel it holds of more elements than the kernel stores: the
  determination rule then asks for more cells (fail closed), and gemv_kernel has no operation, so
  no level credit (`refBound`) reads an output there. -/
  count : Option Nat
  /-- The operation, when the kernel is elementwise: the output's element `k` is `op` of the
  inputs' elements `k`, in operand order (`HAdd.hAdd`, `HMul.hMul`, `HSub.hSub`). -/
  op : Option Name

/-- The interfaces the chain is told, each read off its kernel's Mojo source, about one file's
digest and entry: `vector_addition`, `vector_multiply` and `vector_subtraction`
(tests/gpu/vadd/vector_addition.mojo, tests/corpus/vmul/vector_multiply.mojo,
tests/corpus/vsub/vector_subtraction.mojo) take `lhs` and `rhs` at `ImmutAnyOrigin` (inputs,
parameters 0 and 1), `out` at `MutAnyOrigin` (the output, parameter 2) and the size (parameter 3,
an `Int32`, the guard `i < size`), and compute `lhs + rhs`, `lhs * rhs` and `lhs - rhs`; the
naive matmul (`matmul_kernel_naive`, launched in tests/gpu/naive/test_multistage_gemm_kernel.mojo
as `c, a, b, m, n, k`; its two corpus builds, tests/corpus/mgemm/ and
tests/corpus/mgemm_nocontract/) takes the output `c` at parameter 0 and the inputs `a` and `b` at
1 and 2, with no single count and no elementwise operation (so no level credit); `gemv_kernel`
(modular/modular@bbc13a71:max/kernels/src/linalg/gemv.mojo:178, `def gemv_kernel[`, launched in
tests/corpus/gemv/gemv_f32.mojo:45 as `c_device, a_device, b_device, Int32(M), Int32(N), Int32(K)`;
tests/corpus/gemv/, its `float32` build) takes the output `c` at parameter 0, the matrix `a` and the
vector `b` at 1 and 2 and the row count `M` at 3 (the warp guard of `Iface.count`), with no
elementwise operation (a dot product per row, so no level credit). Every tensor is of `float32` in
one contiguous row-major layout. -/
def ifaces : List Iface :=
  [⟨"8e4779ad54f40f0a4a38467397efdf29deaa0a4c39c35825e5c4eeb13b458b0c",
      "vector_addition_vector_addition6A6A_793e5fe36a195e73", 2, [0, 1],
      `MojoProof.LLVM.FloatTy.float, some 3, some ``HAdd.hAdd⟩,
    ⟨"3270cf2f35a8fe3f37cd819e17d2eea1cf948d4cc7ad6ed02d473b3e7d072fb4",
      "vector_multiply_vector_multiply6A6A_227fc544da3deaff", 2, [0, 1],
      `MojoProof.LLVM.FloatTy.float, some 3, some ``HMul.hMul⟩,
    ⟨"9c3a334431793b409af813ba0121c82a05feef604e8d50cb41ca110797576762",
      "vector_subtraction_vector_subtr6A6A_a0b4d9d2b6e652e1", 2, [0, 1],
      `MojoProof.LLVM.FloatTy.float, some 3, some ``HSub.hSub⟩,
    ⟨"d5f8c3c9d6c6b69f3a939797096e83a87f3d4d218a1e3a65231161bba3cba3f5",
      "matmul_kernel_naive_float32_float32_float32_True_16_16826c8c", 0, [1, 2],
      `MojoProof.LLVM.FloatTy.float, none, none⟩,
    ⟨"a515679fd65eff818831e10d9f62b40cba8495eddd697584402fd07cf7eb7be2",
      "matmul_kernel_naive_float32_float32_float32_True_16_16826c8c", 0, [1, 2],
      `MojoProof.LLVM.FloatTy.float, none, none⟩,
    ⟨"77d440501b55558d8735b7181881861b872832090a350ef6f48bac59597128c0",
      "gemv_kernel_float32_float32_float32_False_b79a852b", 0, [1, 2],
      `MojoProof.LLVM.FloatTy.float, some 3, none⟩]

/-- A run's **binding** of its kernel's interface (`bindAt?`): the block of the output tensor's
argument, the blocks of the input tensors' arguments in operand order, the float type, the
program's layout, the count argument's bits, the launch's extent along `x` and the operation. -/
structure Binding where
  /-- The output tensor's block. -/
  out : Nat
  /-- The input tensors' blocks, in operand order. -/
  ins : Array Nat
  /-- The float type, a `MojoProof.LLVM.FloatTy` term. -/
  ft : Expr
  /-- The program's layout, `Program.layout p`. -/
  layout : Expr
  /-- The count argument's bits (a `BitVec 32` term), when the interface has a count. -/
  count : Option Expr
  /-- The launch's extent along `x`, `L.grid .x * L.block .x` (`extentOf`). -/
  extent : Expr
  /-- The interface's operation (`Iface.op`). -/
  op : Option Name

/-- Element `i` of list term `e`, each tail unfolded by its head at default transparency
(`whnfD`) to a `List.cons`; `none` at another tail or past `fuel` tails. -/
partial def listAt? (e : Expr) (i : Nat) (fuel : Nat := 64) : Meta.MetaM (Option Expr) := do
  if fuel == 0 then return none
  let e ← Meta.whnfD e
  unless e.isAppOfArity ``List.cons 3 do return none
  if i == 0 then return some (e.getArg! 1) else listAt? (e.getArg! 2) (i - 1) (fuel - 1)

/-- The block term of argument value `a` (unfolded by its head at default transparency): `a` is a
pointer `.ptr ⟨b, off⟩` or an aggregate whose first field is one (a tensor's `byval` struct,
`Map2.args`, `Mat.args`), `off` decided `0`; `b` as the term gives it (a numeral, or a variable
of the statement); `none` otherwise. -/
def argTerm? (a : Expr) : Meta.MetaM (Option Expr) := do
  try
    let a ← Meta.whnfD a
    let a ← if a.isAppOfArity `MojoProof.Sem.Val.agg 1 then
        match ← listAt? (a.getArg! 0) 0 with
        | some p => Meta.whnfD p
        | none => return none
      else pure a
    unless a.isAppOfArity `MojoProof.Sem.Val.ptr 1 do return none
    let p ← Meta.whnfD (a.getArg! 0)
    unless p.isAppOfArity `MojoProof.Sem.Ptr.mk 2 do return none
    unless ← decidesTrue (← Meta.mkEq (p.getArg! 1) (toExpr (0 : Int))) do return none
    return some (p.getArg! 0)
  catch _ => return none

/-- The block of argument value `a`: its block term (`argTerm?`) a numeral; `none` otherwise. -/
def argBlock? (a : Expr) : Meta.MetaM (Option Nat) := do
  let some b ← argTerm? a | return none
  try Meta.evalNat (← Meta.whnfD b) catch _ => return none

/-- The bits of count argument `a` (unfolded by its head at default transparency): `a` is a
32-bit word `.bits 32 c`, and `c` is returned; `none` otherwise. -/
def countArg? (a : Expr) : Meta.MetaM (Option Expr) := do
  try
    let a ← Meta.whnfD a
    unless a.isAppOfArity `MojoProof.Sem.Val.bits 2 do return none
    unless (← Meta.evalNat (← Meta.whnfD (a.getArg! 0))) == some 32 do return none
    return some (a.getArg! 1)
  catch _ => return none

/-- The count's bits of interface `i` at argument list `args`: `some none` when `i` has no count,
`some (some c)` when its count's argument is a 32-bit word of bits `c` (`countArg?`), `none` when
it is not (fail closed). -/
def countOf? (i : Iface) (args : Expr) : Meta.MetaM (Option (Option Expr)) := do
  let some j := i.count | return some none
  let some a ← listAt? args j | return none
  let some c ← countArg? a | return none
  return some (some c)

/-- The extent of launch `L` along `x`, `L.grid .x * L.block .x`: the global indices
`ctaid.x * ntid.x + tid.x` of its threads are below it. -/
def extentOf (L : Expr) : Meta.MetaM Expr := do
  let x := mkConst `MojoProof.LLVM.Dim.x
  Meta.mkAppM ``HMul.hMul #[mkApp (← Meta.mkAppM `MojoProof.Sem.Launch.grid #[L]) x,
    mkApp (← Meta.mkAppM `MojoProof.Sem.Launch.block #[L]) x]

/-- Element `k`'s **activity** at count bits `c` and launch extent `e`, the proposition
`(k : Int) < c.toInt ∧ k < e`: below the count (the IR's guard, `icmp slt` of the global index with
the count sign-extended, so a count of `0` or a negative one has no active element) and inside
the launch's threads along `x`. -/
def activeProp (c e k : Expr) : Meta.MetaM Expr := do
  let lt ← Meta.mkAppM ``LT.lt #[mkApp (mkConst ``Int.ofNat) k, ← Meta.mkAppM ``BitVec.toInt #[c]]
  return mkApp2 (mkConst ``And) lt (← Meta.mkAppM ``LT.lt #[k, e])

/-- Whether element `k` is decided **active** (`activeProp`, `decidesTrue`); `false` when it is
not, or when the count or the extent is open. -/
def activeAt (c e k : Expr) : Meta.MetaM Bool := do
  try decidesTrue (← activeProp c e k) catch _ => return false

/-- Whether element `k` is decided **inactive** (`¬ activeProp`, `decidesTrue`); `false` when it is
active, or when the count or the extent is open. -/
def inactiveAt (c e k : Expr) : Meta.MetaM Bool := do
  try decidesTrue (mkNot (← activeProp c e k)) catch _ => return false

/-- The binding of interface `i` at program `p`, launch `L` and argument list `args` of a run
(`Kernel.Obs`'s second, fourth and fifth arguments): the blocks of its output's and its inputs'
arguments (`listAt?`, `argBlock?`), its count's bits (`countOf?`), the launch's extent
(`extentOf`) and the interface's float type and operation; `none` when a tensor's argument is no
pointer at offset `0` of a numeral block or the count's is no 32-bit word. -/
def bindAt? (i : Iface) (p L args : Expr) : Meta.MetaM (Option Binding) := do
  let some a ← listAt? args i.out | return none
  let some out ← argBlock? a | return none
  let mut ins := #[]
  for j in i.ins do
    let some a ← listAt? args j | return none
    let some b ← argBlock? a | return none
    ins := ins.push b
  let some count ← countOf? i args | return none
  return some ⟨out, ins, mkConst i.ft, ← Meta.mkAppM `MojoProof.LLVM.Program.layout #[p], count,
    ← extentOf L, i.op⟩

/-- The interface told for program `p` and function `fn` (`ifaces`): `p`'s digest (`digestOf`) and
the entry (`entryOf`) of the kernel function constant `fn` unfolds to in `p`'s file
(`boundSound`) are the interface's; `none` when either is unknown or no interface is told. -/
def ifaceOf? (p fn : Expr) : Meta.MetaM (Option Iface) := do
  let env ← getEnv
  let some (_, _, k) ← boundSound env (MojoProof.LLVM.progFiles.getState env) p fn | return none
  let some d ← digestOf p | return none
  let e := entryOf env k
  return ifaces.find? fun i => i.sha256 == d && i.entry == e

/-- The **projection** a soundness term or a run is about (`projOf?`): the interface's declared
output, the output tensor's cells. Its block (the output argument's block, as the term gives
it), its float type, the program's layout, the count's bits when the interface has a count, and
the launch's extent along `x`; element `k`'s cell is `layout.stored (.fp ft) * k` bytes into the
block (the contiguous row-major layout of `ifaces`). -/
structure Proj where
  /-- The output tensor's block. -/
  out : Expr
  /-- The float type, a `MojoProof.LLVM.FloatTy` term. -/
  ft : Expr
  /-- The program's layout. -/
  layout : Expr
  /-- The count's bits, when the interface has a count. -/
  count : Option Expr
  /-- The launch's extent along `x` (`extentOf`). -/
  extent : Expr

/-- **The projection** of a soundness term or a run at program `p`, function `fn`, launch `L`,
arguments `args` and observation `o`: the interface told for `p` and `fn` (`ifaceOf?`), when the
observation is the blocks (`o` `isDefEq` `fun m => some m.blocks`, at default transparency), the
output's argument a pointer at offset `0` (`argTerm?`; its block term the projection's `out`) and
the count's argument a 32-bit word when the interface has a count (`countOf?`); `none` otherwise
(fail closed: a kernel whose interface is not told, an observation other than the blocks, an
output argument that is no pointer at offset `0`, a count that is no 32-bit word). -/
def projOf? (p fn L args o : Expr) : Meta.MetaM (Option Proj) := do
  try
    let some i ← ifaceOf? p fn | return none
    let blocks ← Meta.withLocalDeclD `m (mkConst `MojoProof.Sem.Mem) fun m => do
      Meta.mkLambdaFVars #[m]
        (← Meta.mkAppM ``Option.some #[← Meta.mkAppM `MojoProof.Sem.Mem.blocks #[m]])
    unless ← Meta.isDefEq o blocks do return none
    let some a ← listAt? args i.out | return none
    let some out ← argTerm? a | return none
    let some count ← countOf? i args | return none
    return some ⟨out, mkConst i.ft, ← Meta.mkAppM `MojoProof.LLVM.Program.layout #[p], count,
      ← extentOf L⟩
  catch _ => return none

/-- A **range** of cells an equation under one bound premise fixes (`outSide`): the cell reads
`Elem.word layout ft out cell y k` of every `k < bound`. -/
structure CellRange where
  /-- The layout. -/
  layout : Expr
  /-- The float type. -/
  ft : Expr
  /-- The block. -/
  out : Expr
  /-- The cell of element `k`, a function of `k`. -/
  cell : Expr
  /-- The bound. -/
  bound : Expr

/-- What the determination rule's reading (`detRead`) of a proposition found: `ps`, the values
of the binding premises `e = some x` whose `e` mentions no local of the reading (the **input
premises**, which a witness must decide at its inputs, `determinedAt`); `core`, whether some
equation under no guard and no binding premise that restricts a local has an output side of the
forms `outSide` reads; and what such equations fix: the whole output (`whole`), the blocks `a`
of the output's applications `y a` (`covers`, `a` mentioning no local of the reading), the cell
reads `Elem.word l ft b cell y k` (`cells`) and the ranges of cell reads below a bound
(`ranges`). -/
structure Det where
  /-- The input premises' values. -/
  ps : Array Expr := #[]
  /-- Whether an equation under no guard and no restricting binding premise fixes something. -/
  core : Bool := false
  /-- Whether such an equation fixes the whole output. -/
  whole : Bool := false
  /-- The blocks such an equation fixes. -/
  covers : Array Expr := #[]
  /-- The cell reads such an equation fixes. -/
  cells : Array Expr := #[]
  /-- The ranges of cell reads such an equation under one bound premise fixes. -/
  ranges : Array CellRange := #[]

/-- The findings of both sides of a conjunction. -/
def Det.add (a b : Det) : Det :=
  ⟨a.ps ++ b.ps, a.core || b.core, a.whole || b.whole, a.covers ++ b.covers, a.cells ++ b.cells,
    a.ranges ++ b.ranges⟩

/-- What an equation under no guard fixes by its **output side** `s` (the side that keeps the
output `y`; metadata dropped, no definition unfolded), at reading state `c`, a positive list.
Under bound premises (`DetCtx.below`), only:
* `MojoProof.Sym.Elem.word l ft b cell y k` under exactly one, `k < n`, `k` the local it bounds,
  no premise binding `k`, none of `l`, `ft`, `b` and `cell` mentioning the output or a local of
  the reading: the cells of every element below `n` (`Det.ranges`);
and nothing else (`∀ i, i < 5 → y i = x`, which fixes five blocks only, `∀ k, k < n → y = x`,
which fixes nothing at `n = 0`, two bounds). Under none:
* `y` itself, or `y i` at a local `i` of a `∀` over data that no premise binds (the equation is
  under no guard, so no premise restricts `i`): the whole output (`Det.whole`);
* `y a`, `a` mentioning no local of the reading: block `a` (`Det.covers`);
* `MojoProof.Sym.Elem.word l ft b cell y k` (the float that cell `cell k` of block `b` holds), none
  of `l`, `ft`, `b`, `cell` and `k` mentioning the output or a local of the reading: that cell
  (`Det.cells`).
Any other output side fixes nothing (`{}`): a function of the output that loses its value
(`y % 2`, `sums3 y = true`, `(y 3).map (·.size)`, a real value `toReal`), or the output at an
index computed from a local (`y (2 * i)`, which fixes the even indices only). -/
def outSide (c : DetCtx) (s : Expr) : Det :=
  let s := s.consumeMData
  let local? (a : Expr) := c.idx.any (a.containsFVar ·.fvarId!)
  let word := s.isAppOfArity `MojoProof.Sym.Elem.word 6 && (s.getArg! 4).consumeMData == .fvar c.y
  if let some (k, n) := c.below[0]? then
    if c.below.size == 1 && word && (s.getArg! 5).consumeMData == k && !c.bound.contains k &&
        !([0, 1, 2, 3].any fun j => (s.getArg! j).containsFVar c.y || local? (s.getArg! j)) then
      { core := true, ranges := #[⟨s.getArg! 0, s.getArg! 1, s.getArg! 2, s.getArg! 3, n⟩] }
    else {}
  else if s == .fvar c.y then { core := true, whole := true }
  else if s.getAppFn.consumeMData == .fvar c.y && s.getAppNumArgs == 1 then
    let a := (s.getArg! 0).consumeMData
    if a.isFVar && c.idx.contains a && !c.bound.contains a then { core := true, whole := true }
    else if local? a then {}
    else { core := true, covers := #[a] }
  else if word &&
      !([0, 1, 2, 3, 5].any fun j => (s.getArg! j).containsFVar c.y || local? (s.getArg! j)) then
    { core := true, cells := #[s] }
  else {}

/-- Whether `t` unfolds by its head at default transparency (`whnfD`) to `Option.some _`. A cell
read (`Elem.word`) is fixed only by an equation with such a side: `none` (a missing block, or bytes
that decode to no float) or an `Option` the reader cannot resolve (another memory's read) is no
float. -/
def isSomeD (t : Expr) : Meta.MetaM Bool := do
  let t ← try Meta.whnfD t catch _ => return false
  return t.consumeMData.isAppOfArity ``Option.some 2

/-- **The determination rule's reading** of proposition `e` at state `c` (`DetCtx`; at most
`fuel` steps, then refused): `some d` when `e` is of the forms below, `d` what its equations fix
(`Det`), and `none` when not. Each proposition, metadata and head beta-redexes dropped, is:
* an **equation** (`isEqn`): one side keeps the output after unfolding (`keepsVar`) and keeps
  every guarded local (`DetCtx.guards`), the other mentions no output; and every local of a `∀`
  over data above it that no premise binds has a type with a closed inhabitant
  (`closedInhabited`: `∀ _ : Empty, y = 0` holds of every `y`). It fixes what its output side
  gives (`outSide`) when it is an `Eq` under no guard, its cells (`Det.cells`, `Det.ranges`)
  only when the other side unfolds to `some _` (`isSomeD`: `Elem.word … y k = none` fixes
  nothing); an equation under a guard, and a `NaNEq` or `FinEq` (equality up to NaN payloads, up
  to non-finite values, so not of the value), fixes nothing;
* else, unfolded by its head at default transparency (`whnfD`, the transparency of `isTrueRel`,
  through `Elem.Out` and the relation's definitions):
  * `a ∧ b`, both read;
  * `∃ z, b` with a conjunct `z = t` or `t = z` of `b` (`conjuncts`, unfolding none), `t`
    mentioning no output: the other conjuncts, `t` substituted for `z`, at least one, each
    read (a witness the reader can substitute; `∃ z, y = z ∧ z = z` has none);
  * `∀ x : T, b` over data (`T` no proposition, mentioning no output): `b` at a new local;
  * `P → b`, `P` a binding premise, a guard or a bound (`premiseForm`), `b` read under it (a
    binding premise whose `e` mentions a local restricts that local, as a guard does; a guard's
    `c` mentions no local of the reading; a bound `k < n` bounds `k`, `DetCtx.below`);
* anything else (`False`, `True`, a premise of another form, an `∃` with no substitutable
  witness, an atom no equation) refused. -/
partial def detRead (c : DetCtx) (e : Expr) (fuel : Nat) : Meta.MetaM (Option Det) := do
  if fuel == 0 then return none
  let e := e.consumeMData.headBeta
  if isEqn e then
    for x in c.idx do
      unless c.bound.contains x || (← closedInhabited (← Meta.inferType x)) do return none
    let n := e.getAppNumArgs
    let (l, r) := (e.getArg! (n - 2), e.getArg! (n - 1))
    for (s, t) in [(l, r), (r, l)] do
      if t.containsFVar c.y || !c.guards.all (s.containsFVar ·.fvarId!) then continue
      if ← keepsVar c.y s then
        unless c.guards.isEmpty && e.isAppOfArity ``Eq 3 do return some {}
        let d := outSide c s
        if !(d.cells.isEmpty && d.ranges.isEmpty) && !(← isSomeD t) then return some {}
        return some d
    return none
  let e ← try Meta.whnfD e catch _ => return none
  let e := e.consumeMData
  if e.isAppOfArity ``And 2 then
    let some a ← detRead c (e.getArg! 0) (fuel - 1) | return none
    let some b ← detRead c (e.getArg! 1) (fuel - 1) | return none
    return some (a.add b)
  if e.isAppOfArity ``Exists 2 then
    let .lam _ _ b _ := (e.getArg! 1).consumeMData | return none
    let cs := (conjuncts b).toArray
    let defining (a : Expr) : Option Expr := Id.run do
      unless a.isAppOfArity ``Eq 3 do return none
      for (z, t) in [(a.getArg! 1, a.getArg! 2), (a.getArg! 2, a.getArg! 1)] do
        if z.consumeMData == .bvar 0 && !t.hasLooseBVars && !t.containsFVar c.y then
          return some t
      return none
    let some i := cs.findIdx? (defining · |>.isSome) | return none
    let some t := defining cs[i]! | return none
    let rest := (cs.eraseIdxIfInBounds i).map (·.instantiate1 t)
    if rest.isEmpty then return none
    let mut d : Det := {}
    for a in rest do
      let some q ← detRead c a (fuel - 1) | return none
      d := d.add q
    return some d
  let .forallE n ty b bi := e | return none
  if ty.containsFVar c.y then return none
  Meta.withLocalDecl n bi ty fun h => do
    let body := b.instantiate1 h
    unless ← Meta.isProp ty do return ← detRead { c with idx := c.idx.push h } body (fuel - 1)
    match premiseForm c ty with
    | some (.bind x v opt) =>
      let used := c.idx.filter fun i => !c.bound.contains i && v.containsFVar i.fvarId!
      let c' := { c with bound := c.bound.push x, guards := c.guards ++ used }
      let some d ← detRead c' body (fuel - 1) | return none
      return some (if opt && used.isEmpty then { d with ps := d.ps.push v } else d)
    | some (.guard i k) =>
      if c.idx.any (k.consumeMData.containsFVar ·.fvarId!) then return none
      detRead { c with guards := c.guards.push i } body (fuel - 1)
    | some (.below k n) => detRead { c with below := c.below.push (k, n) } body (fuel - 1)
    | none => return none

/-- The element of cell read `w` (`Elem.word l ft b cell y k`) in projection `pj`: `k`, when `b`
is the projection's block, `ft` its float type and `l` its layout (each `isDefEq` at default
transparency), `k` a numeral, and the cell of element `k` is `k` elements into the block, `cell k =
l.stored (.fp ft) * k` decided true (`decidesTrue`); `none` otherwise. -/
def cellAt (pj : Proj) (w : Expr) : Meta.MetaM (Option Nat) := do
  try
    unless ← Meta.isDefEq (w.getArg! 2) pj.out do return none
    unless ← Meta.isDefEq (w.getArg! 1) pj.ft do return none
    unless ← Meta.isDefEq (w.getArg! 0) pj.layout do return none
    let some k ← Meta.evalNat (← Meta.whnfD (w.getArg! 5)) | return none
    let len ← Meta.mkAppM `MojoProof.Sem.Layout.stored
      #[w.getArg! 0, ← Meta.mkAppM `MojoProof.LLVM.Ty.fp #[w.getArg! 1]]
    let k' := mkNatLit k
    unless ← decidesTrue (← Meta.mkEq (mkApp (w.getArg! 3) k') (mkApp2 (mkConst ``Nat.mul) len k'))
      do return none
    return some k
  catch _ => return none

/-- Whether range `r` (`CellRange`) **covers** the active cells of projection `pj` at count bits
`cnt`: its block, float type and layout are the projection's (`isDefEq` at default transparency),
its cell of element `k` is `k` elements into the block (`cell k` `isDefEq` `l.stored (.fp ft) * k`
at a new local `k`), and every active element is below its bound `n`: the count is
`BitVec.ofNat 32 n` (`isDefEq`), whose `toInt` is at most `n` at every `n`, or `cnt.toInt ≤ n` is
decided true (`decidesTrue`); either way an active `k`, `(k : Int) < cnt.toInt` (`activeProp`), is
below `n`. So `Tile.Cells l .float p0 M r` covers the cells of a count `BitVec.ofNat 32 M` at every
`M`, and `k < 3` does not cover a count of 5. -/
def rangeCovers (pj : Proj) (cnt : Expr) (r : CellRange) : Meta.MetaM Bool := do
  try
    unless ← Meta.isDefEq r.out pj.out do return false
    unless ← Meta.isDefEq r.ft pj.ft do return false
    unless ← Meta.isDefEq r.layout pj.layout do return false
    let len ← Meta.mkAppM `MojoProof.Sem.Layout.stored
      #[r.layout, ← Meta.mkAppM `MojoProof.LLVM.Ty.fp #[r.ft]]
    let inBlock ← Meta.withLocalDeclD `k (mkConst ``Nat) fun k =>
      Meta.isDefEq (mkApp r.cell k).headBeta (mkApp2 (mkConst ``Nat.mul) len k)
    unless inBlock do return false
    if ← Meta.isDefEq cnt (← Meta.mkAppM ``BitVec.ofNat #[mkNatLit 32, r.bound]) then return true
    decidesTrue (← Meta.mkAppM ``LE.le
      #[← Meta.mkAppM ``BitVec.toInt #[cnt], mkApp (mkConst ``Int.ofNat) r.bound])
  catch _ => return false

/-- Whether reading `d` (`detRead`) **determines projection** `pj` (`projOf?`), the interface's
declared output, the output tensor's cells at its layout at every active element: an equation
under no guard fixes the whole output (`Det.whole`), or the output tensor's block (a cover
`isDefEq` `pj.out` at default transparency: the whole block, so every cell in it), or every
active cell: the count known (`Proj.count`) and a range of `d` covers them (`Det.ranges`,
`rangeCovers`), or, `M` the first element that no cell read of `d` (`Det.cells`) is at
(`cellAt`), `M` decided inactive (`inactiveAt`: not below the count, or outside the launch's
extent), so every active element, below `M`, has its cell fixed. A reading that fixes some cells
and leaves an active one free (three cells of five active, the cells below 3 at a count of 5)
determines no projection; so does one whose count or launch is open, unless it fixes the block or
a range covers the count. -/
def projDetermined (pj : Proj) (d : Det) : Meta.MetaM Bool := do
  if d.whole then return true
  if ← d.covers.anyM fun a => try Meta.isDefEq a pj.out catch _ => pure false then return true
  let some cnt := pj.count | return false
  if ← d.ranges.anyM (rangeCovers pj cnt) then return true
  let ks ← d.cells.filterMapM (cellAt pj)
  let m := ((List.range (ks.size + 1)).find? (!ks.contains ·)).getD ks.size
  inactiveAt cnt pj.extent (mkNatLit m)

/-- **The determination rule** (a positive rule: what makes a relation a specification of the
kernel's declared output): `some ps` when relation `r`, applied to a new variable `y` of its
argument's type (its type's first binder, at reducible transparency) and beta-reduced, is read
(`detRead`: conjunctions of equations, under `∀`s over inhabited data, binding premises, guards
and bounds only, an `∃` only with a substitutable witness; definitions unfolded by their head at
default transparency) and **determines projection** `pj` (`projDetermined`: an equation under no
guard whose output side is the whole output, the output tensor's block, or every active cell of
it, one by one or as a range below a bound), with `ps` the values `e` of its input premises `e =
some x` (`some #[]` when it has none); `none` when it does not. So `Elem.Out m out cell bs N` (`B
out = some (Elem.put cell bs N x)` under the input premise `m.blocks out = some x`, and `B b = some
x` for every other block `b` of `m`) determines the projection whose block is `out`, at the input
premise `m.blocks out`; `B = m.blocks` and `∀ b, B b = m.blocks b` determine every projection;
`Elem.word … B k = some v` at the cells of every active element determine it, at three of five
active elements do not; `∀ k (h : k < M), Elem.word … B k = some (r ⟨k, h⟩)` (`Tile.Cells`)
determines it at a count `BitVec.ofNat 32 M` (gemv_kernel's rows, `GemvDet.kernel_cells`), `∀ k, k <
3 → …` at a count of 5 does not. FloatLib's rounding, `Model.toReal o = Model.roundAt fmt r`, fixes
the real value only (not the sign of zero nor a NaN), so it fixes no cell; nor do gemv's `Tile.Loads
t Q f` (no substitutable witness, `Q` a bound), `True`, `fun y => y = y`, `fun y => False → y = 0`,
`fun y => ∃ z, y = z ∧ z = z`, `fun y => ∀ _ : Empty, y = 0`, a Boolean check of some cells (`sums3
B = true`), `Elem.Out`'s frame alone, `fun B => ∀ b x, b ≠ out → m.blocks b = some x → B b = some x`
(an equation under a guard), and the address check. -/
def determines (pj : Proj) (r : Expr) : Meta.MetaM (Option (Array Expr)) := do
  Meta.forallBoundedTelescope (← Meta.whnfR (← Meta.inferType r)) (some 1) fun xs _ => do
    let some y := xs[0]? | return none
    let some d ← detRead { y := y.fvarId! } (mkApp r y).headBeta 256 | return none
    unless d.core && (← projDetermined pj d) do return none
    return some d.ps

/-- Whether input premise value `e` (`determines`) is **decided some** for every value of its
free variables: no meta or loose bound variable, and `(e).isSome` unfolds (`whnf` at default
transparency) to `true`, or, `e` closed, `(e).isSome = true` is decided true (`decidesTrue`); so
the binding premise `e = some x` holds for the value `e` gives at every instance. `(mem12 A
B).blocks 1` is, for every `A` and `B` (the memory's blocks 1 to 3 do not depend on the matrices'
values); `m.blocks 1` at a variable memory `m` is not. -/
def decidedSome (e : Expr) : Meta.MetaM Bool := do
  if e.hasMVar || e.hasLooseBVars then return false
  try
    let s ← Meta.mkAppM ``Option.isSome #[e]
    if (← Meta.withTransparency .default (Meta.whnf s)).isConstOf ``Bool.true then return true
    if e.hasFVar then return false
    decidesTrue (← Meta.mkEq s (mkConst ``Bool.true))
  catch _ => return false

/-- Whether relation `r` of a witness's run, of projection `pj` (the run's, `projOf?`),
**determines the output at its inputs**: it passes the determination rule (`determines`) and each
input premise's value is decided some (`decidedSome`) for every value of the witness's variables,
so each binding premise above an equation holds at the witness's inputs; `false` with no
projection. -/
def determinedAt (pj : Option Proj) (r : Expr) : Meta.MetaM Bool := do
  let some pj := pj | return false
  let some ps ← determines pj r | return false
  ps.allM decidedSome

/-- The kind of a soundness term of program `p`, projection `pj` (`projOf?`), observation `o`
and relation `r` (`o` and `r` both `none` for `Kernel.Safe`), read from the statement, never from
a name, each test unfolding at default transparency, with whether it needs a witness: `safe` for
`Kernel.Safe`, a relation constant `True` (`isTrueRel`) or the address check at `p` up to
unfolding (`apartAt?`: the blocks of every observed run apart, a property of the addresses, no
specification); `unclassified` for the check at other widths; `summary` when the relation,
unfolded by its head (`whnfD`) and eta-reduced, is a variable the statement binds (a free variable
of the telescope `soundTerms` opens): the statement holds of every relation its premises carry, as
`mojo_kernel`'s `sound` and `sound_of` do, whose premises are the block checker's summaries of the
IR (paths, chains, invariants), so the term states no specification. **`correct`** only by this
positive rule: the observation depends on the memory (`dependsOnArg`), the term has a projection
(`pj`: the kernel's interface is told, the observation is the blocks and the output's argument is
a pointer) and the relation determines it (`determines`: the output tensor's cells at every active
element, by equations whose output side is the output, its block or its cells); it **needs a
witness** (`true`) when an input premise of the relation (`m.blocks out = some x` of `Elem.Out`) is
not decided some (`decidedSome`: at the statement's own memory, for every value of its
variables), which only a witness then decides (`kindRows`); else **`unclassified`** (an
observation that ignores the memory, `ignoreMem := some 0`, one other than the blocks, a kernel
whose interface is not told, a relation that ignores its argument, `fun _ => 1 = 1`, one whose
equations hold of every value, `fun y => y = y`, one that checks some cells by a Boolean function,
kernel22's `sums3 B = true`, one that fixes some active cells only, or one that bounds the output,
gemv's). -/
def soundKind (p : Expr) (pj : Option Proj) (o r : Option Expr) :
    Meta.MetaM (String × Bool) := do
  let some r := r | return ("safe", false)
  if ← isTrueRel r then return ("safe", false)
  match ← apartAt? p r with
  | some true => return ("safe", false)
  | some false => return ("unclassified", false)
  | none => pure ()
  if (← Meta.whnfD r).eta.isFVar then return ("summary", false)
  let some o := o | return ("unclassified", false)
  unless ← dependsOnArg o do return ("unclassified", false)
  let some pj := pj | return ("unclassified", false)
  match ← determines pj r with
  | some ps => return ("correct", !(← ps.allM decidedSome))
  | none => return ("unclassified", false)

/-- The soundness terms type `t` concludes: after the binders of `t` (opened without unfolding),
its conclusion must be a soundness term (`soundParts?`: `MojoProof.Sem.Kernel.Sound`,
`MojoProof.Sem.Kernel.Safe`, or `MojoProof.Core.Kernel.Sound` at `MojoProof.Sem.sig`), which counts
when its program has no free variable, or a conjunction, whose two sides count; anything else
concludes nothing. Each term has the kind of its observation and relation (`soundKind`:
`correct`, `summary`, `safe` or `unclassified`; the launch, the arguments and the observation the
fourth, fifth and eighth arguments of both `Sound`s, read for its projection, `projOf?`). The
binders are opened and not read: a premise (a guard of the launch, `hfn : prog.entry fn.name =
some fn`) is neither a guard nor an output premise of the relation, and is discharged only by a
witness that applies the theorem (`chain`). -/
partial def soundTerms (t : Expr) : Meta.MetaM (Array SoundTerm) :=
  Meta.forallTelescope t fun _ c => do
    let c := c.consumeMData
    if c.isAppOfArity ``And 2 then
      return (← soundTerms c.appFn!.appArg!) ++ (← soundTerms c.appArg!)
    if let some (p, f, r) ← soundParts? c then
      if p.hasFVar || p.hasMVar then return #[]
      let o := if c.isAppOfArity `MojoProof.Sem.Kernel.Safe 8 then none else some (c.getArg! 7)
      let pj ← match o with
        | some o => projOf? p f (c.getArg! 3) (c.getArg! 4) o
        | none => pure none
      let (k, nd) ← soundKind p pj o r
      return #[⟨p, f, k, nd⟩]
    return #[]

/-- A program's text: its name if a constant, else the term on one line. -/
def programText (p : Expr) : String :=
  if let .const n _ := p then n.toString
  else (toString p).map fun c => if c == '\n' || c == '\t' then ' ' else c

/-- `a` without repetition, in order. -/
def dedup (a : Array String) : Array String :=
  a.foldl (fun o r => if o.contains r then o else o.push r) #[]

/-- The rows of theorem `n`: `theorem, module, program, file, digest, entry`, one per program and
function its conclusion is about (`soundTerms`), bound to its file with its function
(`boundSound`; the entry the kernel's name in the file, `entryOf`), without repetition. -/
def rowsOf (env : Environment) (n : Name) : Meta.MetaM (Array String) := do
  let some ci := env.find? n | return #[s!"{n}\t-\t-\t-\t-\t-"]
  let mod := match env.getModuleIdxFor? n with
    | some i => env.header.moduleNames[i.toNat]!
    | none => env.mainModule
  let ss ← soundTerms ci.type
  if ss.isEmpty then return #[s!"{n}\t{mod}\t-\t-\t-\t-"]
  let files := MojoProof.LLVM.progFiles.getState env
  dedup <$> ss.mapM fun s => do
    match ← boundSound env files s.prog s.fn with
    | some (c, f, k) =>
      return s!"{n}\t{mod}\t{c}\t{f}\t{(← digestOf (mkConst c)).getD "-"}\t{entryOf env k}"
    | none => return s!"{n}\t{mod}\t{programText s.prog}\t-\t-\t-"

/-- The table's header line. -/
def header : String := "theorem\tmodule\tprogram\tfile\tsha256\tentry\n"

/-- Run `x` on environment `env`, with no heartbeat limit. -/
def runMeta {α : Type} (env : Environment) (x : Meta.MetaM α) : IO α := do
  let ctx : Core.Context := { fileName := "<L3Programs>", fileMap := default, maxHeartbeats := 0 }
  let (a, _) ← (x.run' {} {}).toIO ctx { env }
  return a

/-- `n`, or the one declaration `n` is an alias of (`addAlias`, as `mojo_safe` names an earlier
theorem of a statement it would add, or `export`) when `n` is no constant of `env`. -/
def resolveAlias (env : Environment) (n : Name) : Name :=
  if env.contains n then n else match (getAliasState env).find? n with
    | some [c] => c
    | _ => n

/-- `names` with each alias replaced by its declaration (`resolveAlias`), without repetition. -/
def resolveAll (env : Environment) (names : Array Name) : Array Name :=
  names.foldl (fun o n => let c := resolveAlias env n; if o.contains c then o else o.push c) #[]

/-- The table's text for the theorems `names`, each alias read as its declaration and one row set
for each declaration (`resolveAll`), header first, rows sorted. -/
def table (env : Environment) (names : Array Name) : IO String := do
  let rows := (← runMeta env ((resolveAll env names).flatMapM (rowsOf env))).qsort (· < ·)
  return header ++ String.join (rows.toList.map (· ++ "\n"))

/-- The theorems of the table: the cards' L2 names, each alias read as its declaration
(`resolveAll`), then every theorem of the modules `mods` that concludes soundness (`soundTerms`)
of a program bound to a corpus file with its function (`boundSound`). -/
def theorems (env : Environment) (mods : NameSet) : IO (Array Name) := do
  let mut out : Array Name := resolveAll env ((← cardNames).map String.toName)
  let files := MojoProof.LLVM.progFiles.getState env
  for i in [0:env.header.moduleNames.size] do
    if mods.contains env.header.moduleNames[i]! then
      for n in env.header.moduleData[i]!.constNames do
        if let some (.thmInfo t) := env.find? n then
          if !n.isInternal && !out.contains n then
            let bound ← runMeta env do
              (← soundTerms t.type).anyM fun s =>
                return (← boundSound env files s.prog s.fn).isSome
            if bound then out := out.push n
  return out

/-- `e` with its metadata and the `let`s at its head substituted (zeta-reduced): a head
`let x := v; b`, or `have x := v; b` (a `let` whose body's type does not depend on `x`, as Lean
elaborates `have`), applied to arguments or not, is `b` at `v` applied to them, beta-reduced, and
so on until the head is no `let`. -/
partial def zetaHead (e : Expr) : Expr :=
  let e := e.consumeMData
  match e.getAppFn.consumeMData with
  | .letE _ _ v b _ => zetaHead ((b.instantiate1 v).betaRev e.getAppRevArgs)
  | _ => e

/-- The body of `e` under its leading `fun`s, the metadata and the `let`s and `have`s at their
heads dropped and substituted (`zetaHead`), its bound variables loose. -/
partial def lamBody (e : Expr) : Expr :=
  match zetaHead e with
  | .lam _ _ b _ => lamBody b
  | e => e

/-- The `MojoProof.Sem.Kernel.Sound.exists_obs` application (13 arguments) that proof `e` is,
its head's `let`s and `have`s substituted (`zetaHead`): `e` itself, or, when `e` applies a
theorem, that theorem's value at `e`'s arguments (beta-reduced), at most `fuel` theorems deep; else
`none`. So a witness that applies a named general result (`⟨valid23, vadd_obs _ _⟩`,
`ElemObs.vadd_obs` being `exists_obs` at every oracle family and choice) is read at that
result's proof, which is definitionally the same. -/
partial def obsApp? (env : Environment) (e : Expr) (fuel : Nat := 4) : Option Expr :=
  let e := zetaHead e
  if e.isAppOfArity `MojoProof.Sem.Kernel.Sound.exists_obs 13 then some e
  else match e.getAppFn.consumeMData, env.find? e.getAppFn.consumeMData.constName with
    | .const _ us, some (.thmInfo t) =>
      if fuel == 0 then none
      else obsApp? env ((t.value.instantiateLevelParams t.levelParams us).beta e.getAppArgs)
        (fuel - 1)
    | _, _ => none

/-- The position of the soundness premise of a **conversion** of type `ty`, or `none` when `ty`
is no conversion. A conversion, by shape and not by name: after its binders (opened without
unfolding), its conclusion is `MojoProof.Sem.Kernel.Sound` applied to its nine arguments, and
exactly one binder's type is a soundness term (`soundParts?`), which is `MojoProof.Core.Kernel.Sound`
at `MojoProof.Sem.sig` whose program is the pair of the conclusion's program and function
(`pairParts?`), whose launch, arguments, memory and relation are the conclusion's (`isDefEq` at
reducible transparency), and whose admission `adm` is the conclusion's uncurried (the
conclusion's admission at new `ch` and `ω`, beta-reduced, is `adm (ch, ω)` by `isDefEq`); the
other binders are no soundness terms (a law of the observation, as the `hO` of gemv's
conversion). **The observations correspond** as in `MojoProof.Sem.Kernel.Sound.of_sig`, the one
correspondence accepted: `of_sig`'s statement, its binders new metavariables, unifies (`isDefEq`
at default transparency, first-order approximation for `?adm (ch, oracle)` and
`?obs { blocks := b }`) its conclusion with the conversion's, then its premise `h`'s type with
the binder's type, so the premise's observation of the blocks is `fun b => obs { blocks :=
b }` for the conclusion's observation `obs` of the memory, up to unfolding (a premise at an
observation `o1` and a conclusion at another `obs`, both variables, do not unify). -/
def conversionArg? (ty : Expr) : Meta.MetaM (Option Nat) :=
  Meta.forallTelescope ty fun xs c => do
    let c := c.consumeMData
    unless c.isAppOfArity `MojoProof.Sem.Kernel.Sound 9 do return none
    let same (a b : Expr) : Meta.MetaM Bool := Meta.withReducible (Meta.isDefEq a b)
    let mut found : Option Nat := none
    for i in [0:xs.size] do
      let t := (← instantiateMVars (← Meta.inferType xs[i]!)).consumeMData
      if (← soundParts? t).isNone then continue
      if found.isSome then return none
      unless t.isAppOfArity `MojoProof.Core.Kernel.Sound 9 &&
          (t.getArg! 0).isConstOf `MojoProof.Sem.sig do
        return none
      let some (p, f) ← pairParts? (t.getArg! 2) | return none
      for (a, b) in [(p, c.getArg! 1), (f, c.getArg! 2), (t.getArg! 3, c.getArg! 3),
          (t.getArg! 4, c.getArg! 4), (t.getArg! 5, c.getArg! 5), (t.getArg! 8, c.getArg! 8)] do
        unless ← same a b do return none
      let adm := t.getArg! 6
      let uncurried ← Meta.forallBoundedTelescope (← Meta.inferType (c.getArg! 6)) (some 2)
        fun cw _ => do
          let #[ch, ω] := cw | return false
          Meta.isDefEq (mkAppN (c.getArg! 6) cw).headBeta
            (mkApp adm (← Meta.mkAppM ``Prod.mk #[ch, ω]))
      unless uncurried do return none
      unless ← ofSigCorresponds t c do return none
      found := some i
    return found
where
  /-- Whether premise type `t` and conclusion `c` are `Kernel.Sound.of_sig`'s premise `h` and
  conclusion at some arguments (`isDefEq` at default transparency under `approxDefEq`, in a saved
  state; an approximation only assigns, so a success is a real instance). -/
  ofSigCorresponds (t c : Expr) : Meta.MetaM Bool := do
    unless (← getEnv).contains `MojoProof.Sem.Kernel.Sound.of_sig do return false
    let s ← saveState
    try
      let o ← Meta.mkConstWithFreshMVarLevels `MojoProof.Sem.Kernel.Sound.of_sig
      let (ms, _, oc) ← Meta.forallMetaTelescope (← Meta.inferType o)
      let some h := ms.back? | return false
      -- `?adm (ch, oracle)` and `?obs { blocks := b }` are no patterns: first-order
      -- approximation assigns `?adm` and `?obs` from the other side's head
      let ok ← Meta.approxDefEq do
        Meta.isDefEq oc c <&&> do Meta.isDefEq (← Meta.inferType h) t
      s.restore
      return ok
    catch _ =>
      s.restore
      return false

/-- The position of the soundness premise of theorem `t` at universe levels `us` when it is a
**certified conversion**: its type passes `conversionArg?` (`Kernel.Sound.of_sig`'s statement up
to unfolding), and its proof **passes the premise on** in one of two forms, read structurally:
* `t` is `MojoProof.Sem.Kernel.Sound.of_sig` itself (the base: its proof derives its conclusion
  from the premise, MojoProof/Sym/SigKernel.lean);
* `t`'s value, under exactly as many `fun`s as its statement has binders
  (`lambdaBoundedTelescope`, through no definition), its head's `let`s and `have`s substituted
  (`zetaHead`) and beta-reduced at the head, is an application of a theorem `t'` that is itself
  a certified conversion (at most `fuel` deep), whose argument at `t'`'s premise position is
  exactly the variable of `t`'s premise (metadata dropped).
Anything else is no conversion, so its premise gets no credit: a projection
(`(⟨k, h⟩ : _ ∧ _).1`, `And.left ⟨k, h⟩`), an anonymous constructor, a `match`, a cast, a `fun`
that drops the premise, or a premise used only inside another argument. -/
partial def conversionOf? (t : TheoremVal) (us : List Level) (fuel : Nat := 4) :
    Meta.MetaM (Option Nat) := do
  let ty := t.type.instantiateLevelParams t.levelParams us
  let some i ← conversionArg? ty | return none
  if t.name == `MojoProof.Sem.Kernel.Sound.of_sig then return some i
  if fuel == 0 then return none
  let n ← Meta.forallTelescope ty fun xs _ => return xs.size
  Meta.lambdaBoundedTelescope (t.value.instantiateLevelParams t.levelParams us) n fun ys b => do
    unless ys.size == n do return none
    let some y := ys[i]? | return none
    let b := (zetaHead b).headBeta
    let .const c us' := b.getAppFn.consumeMData | return none
    let some (.thmInfo t') := (← getEnv).find? c | return none
    let some j ← conversionOf? t' us' (fuel - 1) | return none
    let some a := b.getAppArgs[j]? | return none
    return if a.consumeMData == y then some i else none

/-- The theorems that soundness proof `h` applies, outermost first, at most `fuel` deep: `h`'s
head constant `T` (the `let`s and `have`s at its head substituted, `zetaHead`) when it is a
theorem, and then:
* when `T` is a certified conversion (`conversionOf?`: of `Kernel.Sound.of_sig`'s statement up
  to unfolding, `of_sig` itself or a proof that passes the premise on to a certified conversion),
  the theorems of `T`'s argument at its soundness premise, by the same rule (gemv's conversion
  at `GemvSound.sound64` gives the conversion and then `GemvSound.sound64`'s; a conversion whose
  proof is a projection of a pair of an independent proof and the premise gives no credit to
  the premise);
* else, when `T`'s value applied to `h`'s arguments (beta-reduced, `zetaHead`) is an application
  of a theorem whose type (inferred, then at reducible transparency) is a soundness term
  (`soundParts?`), `T` is an **instance** of that theorem, and the theorems of that application
  follow (`GemvSound.sound64 := kernel_sound …` gives `kernel_sound`);
* else nothing more. A `fun` (a proof by cases, a `match`, an `if`, a bridge that rewrites the
  admission or the relation), a constructor or a definition at the head of `T`'s value ends the
  chain, so a case split `choose vacuous k` credits `choose` and neither `vacuous` nor `k`, and a
  bridge `bridge (k x)` credits `bridge` only. -/
partial def chain (env : Environment) (h : Expr) (fuel : Nat := 8) (out : Array Name := #[]) :
    Meta.MetaM (Array Name) := do
  let e := zetaHead h
  let .const c us := e.getAppFn.consumeMData | return out
  let some (.thmInfo t) := env.find? c | return out
  if fuel == 0 || out.contains c then return out
  let out := out.push c
  if let some i ← conversionOf? t us then
    return ← match e.getAppArgs[i]? with
      | some a => chain env a (fuel - 1) out
      | none => pure out
  let next := zetaHead ((t.value.instantiateLevelParams t.levelParams us).beta e.getAppArgs)
  let .const c' _ := next.getAppFn.consumeMData | return out
  let some (.thmInfo _) := env.find? c' | return out
  if next.hasLooseBVars then return out
  let sound ← try
      let ty := (← instantiateMVars (← Meta.inferType next)).consumeMData
      pure ((← soundParts? ty).isSome || (← soundParts? (← Meta.whnfR ty)).isSome)
    catch _ => pure false
  if sound then chain env next (fuel - 1) out else return out

/-- `k` at the body of a witness's statement `ty` and the body of its proof `v` under the same
binders: each binder of `ty`, opened without unfolding (the `let`s and `have`s at its head
substituted, `zetaHead`, so that none hides a binder), must be no proposition (else `"a
premise"`) and have a closed inhabitant (`closedInhabited`, else `"a binder of no known
inhabitant"`); it is opened as a new local, and `v` (its head's `let`s and `have`s substituted) is
opened with it: the body of `v`'s `fun` at that local, or `v` applied to it when `v` is no
`fun`. Every binder's type has a closed inhabitant, so the statement holds at those inhabitants:
a witness that holds for every value of its binders holds at one. -/
partial def openWitness {α : Type} (ty v : Expr)
    (k : Expr → Expr → Meta.MetaM (Except String α)) : Meta.MetaM (Except String α) := do
  match zetaHead ty with
  | .forallE n t b bi =>
    if ← Meta.isProp t then return .error "a premise"
    unless ← closedInhabited t do return .error "a binder of no known inhabitant"
    Meta.withLocalDecl n bi t fun x => do
      let v' := match zetaHead v with
        | .lam _ _ bv _ => bv.instantiate1 x
        | v => (mkApp v x).headBeta
      openWitness (b.instantiate1 x) v' k
  | body => k body (zetaHead v)

/-- The launch and the observed run of a witness statement's body `b` in **the witness form**,
read syntactically (metadata dropped, no definition unfolded): `b` is
`MojoProof.Sem.Launch.Valid L ∧ ∃ y, MojoProof.Sym.Kernel.Obs prog fn L' args m obs ch ω y ∧ Q y`,
the `Kernel.Obs` application with its ten arguments, the last the bound `y` and the others
mentioning no `y`; `(L, Kernel.Obs …, Q y)` with the `∃`'s variable loose, else `none`. -/
def witnessForm? (b : Expr) : Option (Expr × Expr × Expr) := do
  let b := b.consumeMData
  guard (b.isAppOfArity ``And 2)
  let v := (b.getArg! 0).consumeMData
  guard (v.isAppOfArity `MojoProof.Sem.Launch.Valid 1)
  let ex := (b.getArg! 1).consumeMData
  guard (ex.isAppOfArity ``Exists 2)
  let .lam _ _ body _ := (ex.getArg! 1).consumeMData | none
  let body := body.consumeMData
  guard (body.isAppOfArity ``And 2)
  let o := (body.getArg! 0).consumeMData
  guard (o.isAppOfArity `MojoProof.Sym.Kernel.Obs 10)
  guard ((o.getArg! 9).consumeMData == .bvar 0)
  guard ((List.range 9).all fun i => !(o.getArg! i).hasLooseBVars)
  return (v.getArg! 0, o, body.getArg! 1)

/-- Whether a witness has **the address check**: the observation of its run `o` (a
`Kernel.Obs` application) is the blocks, `fun m => some m.blocks` (`isDefEq`), and its property
`q` of the observed `y` (the loose `bvar 0`) has a conjunct (`conjuncts`)
`MojoProof.Sem.Kernel.Apart w y` with `w` the program's pointer widths (`isWidths`): the blocks of
the observed run pass the address check (MojoProof/Kernels/Apart.lean). -/
def hasCheck (o q : Expr) : Meta.MetaM Bool := do
  let blocks ← Meta.withLocalDeclD `m (mkConst `MojoProof.Sem.Mem) fun m => do
    let bs ← Meta.mkAppM `MojoProof.Sem.Mem.blocks #[m]
    Meta.mkLambdaFVars #[m] (← Meta.mkAppM ``Option.some #[bs])
  unless ← (try Meta.isDefEq (o.getArg! 6) blocks catch _ => pure false) do return false
  (conjuncts q).anyM fun a =>
    if a.isAppOfArity `MojoProof.Sem.Kernel.Apart 2 && a.getArg! 1 == .bvar 0 then
      isWidths (o.getArg! 1) (a.getArg! 0)
    else pure false

/-- A fact of a strict reading (`readStrict`): an atom and the premises of the implications above
it. -/
structure Hyp where
  /-- The atom. -/
  atom : Expr
  /-- The premises of the implications above it, outermost first. -/
  hyps : Array Expr

/-- **The strict reader.** `k` at the `∃` locals and the facts of proposition `e` (under the
premises `hyps`), in a local context that holds the locals: through `∃` (a new local for its
variable, then its body), `∧` (both sides) and `→` or a `∀` over a proposition (a new local; its
type a premise of every fact under it); a `∀` over data (`∀ _ : Empty, …`, `∀ k, …`) gives **no
fact**: what holds for every value of a type is credited only when the witness instantiates it (a
theorem applied to that argument has the instance as its type). What is left is a fact. Metadata
and head beta-redexes are dropped; no definition is unfolded. -/
partial def readStrict {α : Type} (e : Expr) (hyps : Array Expr)
    (k : Array Expr → Array Hyp → Meta.MetaM α) : Meta.MetaM α := do
  let e := e.consumeMData.headBeta
  if e.isAppOfArity ``Exists 2 then
    if let .lam n ty b bi := (e.getArg! 1).consumeMData then
      return ← Meta.withLocalDecl n bi ty fun x =>
        readStrict (b.instantiate1 x) hyps fun xs fs => k (#[x] ++ xs) fs
  if e.isAppOfArity ``And 2 then
    return ← readStrict (e.getArg! 0) hyps fun xs1 fs1 =>
      readStrict (e.getArg! 1) hyps fun xs2 fs2 => k (xs1 ++ xs2) (fs1 ++ fs2)
  if let .forallE n ty b bi := e then
    unless ← Meta.isProp ty do return ← k #[] #[]
    return ← Meta.withLocalDecl n bi ty fun x => readStrict (b.instantiate1 x) (hyps.push ty) k
  k #[] #[⟨e, hyps⟩]

/-- The read and the output of fact atom `a`: when `a` is `Elem.word l ft out cell y k = some v`
(`MojoProof.Sym.Elem.word`, six arguments; either side), with `y` the observed blocks, `v` an `∃`
local of `xs`, and `l`, `ft`, `out`, `cell` and `k` closed: the read term and `v`. -/
def readOf? (y : Expr) (xs : Array Expr) (a : Expr) : Option (Expr × Expr) := Id.run do
  let a := a.consumeMData
  unless a.isAppOfArity ``Eq 3 do return none
  for (s, t) in [(a.getArg! 1, a.getArg! 2), (a.getArg! 2, a.getArg! 1)] do
    let s := s.consumeMData
    let t := t.consumeMData
    unless s.isAppOfArity `MojoProof.Sym.Elem.word 6 && t.isAppOfArity ``Option.some 2 do continue
    let v := (t.getArg! 1).consumeMData
    let closed (e : Expr) := !e.hasFVar && !e.hasMVar && !e.hasLooseBVars
    if v.isFVar && xs.contains v && (s.getArg! 4).consumeMData == y &&
        [0, 1, 2, 3, 5].all (fun i => closed (s.getArg! i)) then
      return some (s, v)
  return none

/-- **The read check.** Whether read `w` (`Elem.word l ft out cell y k`, `readOf?`) reads a live
block of the witnessed run's memory `m` (closed) at a positive length inside it: the proposition
`(m.blocks out).any (fun x => x.live && 0 < l.stored (.fp ft) && cell k + l.stored (.fp ft) ≤
x.size) = true` is decided true (`decidesTrue`). A run keeps its launch's blocks, their sizes and
their liveness (only an `alloca`'s block, which no launch block is, changes liveness, by its
lifetime markers, MojoProof/Sem/Thread.lean:186), so the check on `m` is the check on the
observed final blocks. A read of no block, of a dead block, of length 0 or past the block's end
gets no credit, whatever equation it meets. -/
def readLive (m w : Expr) : Meta.MetaM Bool := do
  try
    let len ← Meta.mkAppM `MojoProof.Sem.Layout.stored
      #[w.getArg! 0, ← Meta.mkAppM `MojoProof.LLVM.Ty.fp #[w.getArg! 1]]
    let start := mkApp (w.getArg! 3) (w.getArg! 5)
    let f ← Meta.withLocalDeclD `x (mkConst `MojoProof.Sem.Block) fun x => do
      let live ← Meta.mkAppM `MojoProof.Sem.Block.live #[x]
      let size ← Meta.mkAppM `MojoProof.Sem.Block.size #[x]
      let pos := mkApp2 (mkConst ``Nat.blt) (mkNatLit 0) len
      let fits := mkApp2 (mkConst ``Nat.ble) (mkApp2 (mkConst ``Nat.add) start len) size
      Meta.mkLambdaFVars #[x] (mkApp2 (mkConst ``and) live (mkApp2 (mkConst ``and) pos fits))
    let blk := mkApp (← Meta.mkAppM `MojoProof.Sem.Mem.blocks #[m]) (w.getArg! 2)
    decidesTrue (← Meta.mkEq (← Meta.mkAppM ``Option.any #[f, blk]) (mkConst ``Bool.true))
  catch _ => return false

/-- **The output check.** Whether read `w` (`Elem.word l ft out cell y k`, `readOf?`) reads the
run's output tensor at an **active** element `k`: `out` is the output argument's block
(`Binding.out`), `ft` the interface's float type and `l` the program's layout (`isDefEq` at default
transparency), the cell of element `k` is `k` elements into the block, `cell k = l.stored (.fp ft)
* k` decided true (`decidesTrue`), the contiguous row-major layout from offset `0`, and `k` is
decided active (`activeAt`: below the run's count argument, `Binding.count`, and inside its
launch's extent along `x`, `Binding.extent`). A read of an input's block, of another block holding
the expected bytes, at another offset, at an element the kernel does not store (a count of `0`, an
element past the count or past the launch's threads, whose value is the memory's own), or of a
kernel whose interface has no count gets no credit. -/
def outputAt (b : Binding) (w : Expr) : Meta.MetaM Bool := do
  try
    unless (← Meta.evalNat (← Meta.whnfD (w.getArg! 2))) == some b.out do return false
    unless ← Meta.isDefEq (w.getArg! 1) b.ft do return false
    unless ← Meta.isDefEq (w.getArg! 0) b.layout do return false
    let some c := b.count | return false
    let len ← Meta.mkAppM `MojoProof.Sem.Layout.stored
      #[w.getArg! 0, ← Meta.mkAppM `MojoProof.LLVM.Ty.fp #[w.getArg! 1]]
    let k := w.getArg! 5
    unless ← decidesTrue (← Meta.mkEq (mkApp (w.getArg! 3) k) (mkApp2 (mkConst ``Nat.mul) len k))
      do return false
    activeAt c b.extent k
  catch _ => return false

/-- Whether `e`'s type is a TorchLean tensor's: its head constant, after instantiating, is
`TorchLean.Tensor` or the structure it abbreviates, `TorchLean.Tensor.Rep`. -/
def isTensor (e : Expr) : Meta.MetaM Bool := do
  if e.hasLooseBVars then return false
  try
    let t ← instantiateMVars (← Meta.inferType e)
    let h := t.consumeMData.getAppFn
    return h.isConstOf `TorchLean.Tensor || h.isConstOf `TorchLean.Tensor.Rep
  catch _ => return false

/-- The arithmetic operators a tensor reference is built with (`+`, `-`, `*`, `/`, negation,
`max`, `min`). -/
def arithOps : List Name :=
  [``HAdd.hAdd, ``HSub.hSub, ``HMul.hMul, ``HDiv.hDiv, ``Neg.neg, ``Max.max, ``Min.min]

/-- The **leaf tensors** of tensor term `t`, in order: when `t`'s head constant is an arithmetic
operator (`arithOps`) or in the namespace `TorchLean`, the leaves of its arguments that are tensors
(`isTensor`); else `t` itself. -/
partial def tensorLeaves (t : Expr) : Meta.MetaM (Array Expr) := do
  let t := t.consumeMData
  let op := t.getAppFn.consumeMData.constName?.any fun c =>
    arithOps.contains c || (`TorchLean).isPrefixOf c
  unless op do return #[t]
  t.getAppArgs.foldlM (init := #[]) fun acc a => do
    if ← isTensor a then return acc ++ (← tensorLeaves a) else return acc

/-- The leaf tensors of reference `r`, each with the index it is read at: for each read
`TorchLean.Tensor.Rep.get t a` in `r` (a tensor applied to a coordinate, `t a`, elaborates to it),
the leaves of `t` (`tensorLeaves`) at `a`; in order. So `(x + y) i` and
`roundAt fmt ((x i).toReal + (y i).toReal)` both give `x` and `y` at `i`. -/
partial def tensorReads (r : Expr) : Meta.MetaM (Array (Expr × Expr)) := do
  let r := r.consumeMData
  if r.isAppOfArity `TorchLean.Tensor.Rep.get 5 then
    return (← tensorLeaves (r.getArg! 3)).map (·, r.getArg! 4)
  match r with
  | .app f a => return (← tensorReads f) ++ (← tensorReads a)
  | _ => return #[]

/-- Whether index `a` of a vector (its type, unfolded by its head at default transparency, `Fin n ×
PUnit`, TorchLean's coordinate of shape `[n]`) is element `k`: `(a.1).val = k` decided true. An
index of another shape is not (fail closed). -/
def indexIs (a k : Expr) : Meta.MetaM Bool := do
  try
    let ty ← Meta.whnfD (← Meta.inferType a)
    unless ty.isAppOfArity ``Prod 2 && (← Meta.whnfD (ty.getArg! 0)).isAppOfArity ``Fin 1 &&
        (← Meta.whnfD (ty.getArg! 1)).isConstOf ``PUnit do return false
    decidesTrue (← Meta.mkEq (← Meta.mkAppM ``Fin.val #[← Meta.mkAppM ``Prod.fst #[a]]) k)
  catch _ => return false

/-- **The operation check.** Whether reference `r` is operation `op` (`Iface.op`, a binary
operator's name) of the leaf reads `reads` (`tensorReads`), two, `(x₀, a₀)` and `(x₁, a₁)`, in
operand order: `r` is `isDefEq`, at **instance transparency** (`.instances`, for every form:
reducible definitions and instances unfold, so `x + y` meets `HAdd.hAdd x y` at the instance the
elaborator synthesizes, and no operation's definition unfolds into another's), to one of
* the tensor form `(op x₀ x₁) a₀` (`Tensor.Rep.get (op x₀ x₁) a₀`, the reference of `L3:eq`,
  `L3:naneq` and `L3:fineq`);
* the real form `op (x₀ a₀).toReal (x₁ a₁).toReal` (`Model.toReal`, the reference of `L4:bound`);
* the rounded form `Model.roundAt ft.fmt (op (x₀ a₀).toReal (x₁ a₁).toReal) .nearest` (FloatLib's
  rounding to nearest, ties to even, at the interface's format, the reference of `L4:round`).
A reference of another operation (`x - y` where the interface's is `+`), at another format or
rounding mode, or of other than two reads, gets no credit. -/
def opIs (op : Name) (ft : Expr) (reads : Array (Expr × Expr)) (r : Expr) : Meta.MetaM Bool := do
  let #[(x₀, a₀), (x₁, a₁)] := reads | return false
  try
    let get (x a : Expr) := Meta.mkAppM `TorchLean.Tensor.Rep.get #[x, a]
    let real (x a : Expr) := do
      Meta.mkAppM `FloatLib.Floats.Formats.BinaryInterchange.Model.toReal #[← get x a]
    let tensor ← get (← Meta.mkAppM op #[x₀, x₁]) a₀
    let re ← Meta.mkAppM op #[← real x₀ a₀, ← real x₁ a₁]
    let rounded ← Meta.mkAppM `FloatLib.Floats.Formats.BinaryInterchange.Model.roundAt
      #[← Meta.mkAppM `MojoProof.LLVM.FloatTy.fmt #[ft], re,
        mkConst `FloatLib.Floats.Formats.BinaryInterchange.Model.IEEERoundingMode.nearest]
    Meta.withTransparency .instances do
      for e in [tensor, re, rounded] do
        if ← Meta.isDefEq r e then return true
      return false
  catch _ => return false

/-- **The reference check.** Whether reference `r` of an atom about the output read `w`
(`Elem.word l ft out cell y k`) is the interface's operation applied to the run's inputs at the
start, at the same element: the interface names an operation (`Binding.op`), the leaf tensors of
`r` (`tensorReads`) are as many as the inputs (`Binding.ins`), each read at index `k` (`indexIs`),
the `j`-th, at that index, is the value the `j`-th input's block of the start memory `m` holds at
element `k`: `Elem.word l ft in_j cell m.blocks k = some (x_j i)` (`x_j i` the read
`Tensor.Rep.get x_j i`) decided true, and `r` is the operation of those reads in operand order
(`opIs`). A reference of no input (`y + y` where the inputs are `x` and `y`), of the inputs swapped
(`y - x` for `x - y`), of another operation (`x - y` for `x + y`, even where its value is the
sum's), at another element, or of a kernel whose interface names no operation gets no credit. -/
def refBound (b : Binding) (m w r : Expr) : Meta.MetaM Bool := do
  try
    let some op := b.op | return false
    let reads ← tensorReads r
    unless reads.size == b.ins.size && !reads.isEmpty do return false
    let blocks ← Meta.mkAppM `MojoProof.Sem.Mem.blocks #[m]
    let k := w.getArg! 5
    for ((x, a), blk) in reads.zip b.ins do
      unless ← indexIs a k do return false
      let word := mkAppN (mkConst `MojoProof.Sym.Elem.word)
        #[w.getArg! 0, w.getArg! 1, mkNatLit blk, w.getArg! 3, blocks, k]
      let v ← Meta.mkAppM `TorchLean.Tensor.Rep.get #[x, a]
      unless ← decidesTrue (← Meta.mkEq word (← Meta.mkAppM ``Option.some #[v])) do
        return false
    opIs op b.ft reads r
  catch _ => return false

/-- The **outputs** of a strict reading (`readStrict`: its `∃` locals `xs` and facts `fs`) at the
observed blocks `y` of a run at memory `m` and binding `b` of its kernel's interface: each `∃`
local `v` an unconditional fact reads (`readOf?`: `Elem.word l ft out cell y k = some v`, under no
premise) from a live block of `m` at a positive length (`readLive`) that is the output tensor's
element `k` (`outputAt`), with its read term; none when the interface is unknown (`b` none). No
other variable is an output: not `y` itself, not a value an observation other than the blocks
gives, not a read of an input's block. -/
def outputReads (b : Option Binding) (m y : Expr) (xs : Array Expr) (fs : Array Hyp) :
    Meta.MetaM (Array (Expr × Expr)) := do
  let some b := b | return #[]
  fs.filterMapM fun f => do
    unless f.hyps.isEmpty do return none
    let some (w, v) := readOf? y xs f.atom | return none
    return if (← readLive m w) && (← outputAt b w) then some (v, w) else none

/-- Whether premise `h` of a fact of a theorem's reading (its outputs `creads`) is **discharged**
by the witness: closed and decided true (`decidesTrue`), or, with each output `v` it mentions
replaced by an output `v'` of the witness's own reading read at the same term (`freads`, the read
terms `isDefEq`), an unconditional fact of the witness's reading `fs` (`isDefEq`). So
`Model.isFinite v = true` is discharged when the witness states `∃ v', Elem.word … y k = some v' ∧
v'.isFinite = true` at the same cell, and `n < n`, `False` or a finiteness the witness does not
state is not. -/
def discharged (fs : Array Hyp) (freads creads : Array (Expr × Expr)) (h : Expr) :
    Meta.MetaM Bool := do
  let h ← instantiateMVars h
  if !h.hasFVar then return ← decidesTrue h
  let rec go (h : Expr) : List (Expr × Expr) → Meta.MetaM Bool
    | [] => fs.anyM fun f => if f.hyps.isEmpty then Meta.isDefEq f.atom h else pure false
    | (v, w) :: rest => do
      if !h.containsFVar v.fvarId! then return ← go h rest
      freads.anyM fun (v', w') => do
        if ← Meta.isDefEq w w' then go (h.replaceFVar v v') rest else pure false
  go h creads.toList

/-- The runs of the outputs that term `e` mentions (`outs` maps each output to its run), without
repetition. -/
def runsIn (outs : Array (Expr × Nat)) (e : Expr) : Array Nat :=
  outs.foldl (fun rs (o, r) => if e.containsFVar o.fvarId! && !rs.contains r then rs.push r
    else rs) #[]
/-- Whether `e`'s value is a TorchLean operation's: its head constant is in the namespace
`TorchLean`, or it is an arithmetic operator (`+`, `-`, `*`, `/`, negation, `max`, `min`) at a
type whose head constant is (`x + y` of TorchLean tensors, applied to an index or not). -/
def torchValue (e : Expr) : Bool :=
  let torch (x : Expr) := x.getAppFn.consumeMData.constName?.any (`TorchLean).isPrefixOf
  torch e || (e.getAppFn.consumeMData.constName?.any arithOps.contains && e.getAppNumArgs > 0 &&
    torch (e.getArg! 0))

/-- FloatLib's real value of a float, `Model.toReal`. -/
def modelToReal : Name := `FloatLib.Floats.Formats.BinaryInterchange.Model.toReal
/-- FloatLib's rounding of a real to a format, `Model.roundAt`. -/
def modelRoundAt : Name := `FloatLib.Floats.Formats.BinaryInterchange.Model.roundAt
/-- FloatLib's finiteness of a float, `Model.isFinite`. -/
def modelIsFinite : Name := `FloatLib.Floats.Formats.BinaryInterchange.Model.isFinite

/-- The output and its run when `e` is an output (a variable of `outs`), or with `real`,
`Model.toReal o` (`modelToReal`, by its name) of an output `o`. -/
def outputRun? (outs : Array (Expr × Nat)) (real : Bool) (e : Expr) : Option (Expr × Nat) :=
  let e := e.consumeMData
  let run (x : Expr) := outs.find? (·.1 == x.consumeMData)
  if real then
    if e.getAppFn.consumeMData.isConstOf modelToReal && e.getAppNumArgs > 0 then run e.appArg!
    else none
  else run e

/-- The level tokens, in their order: a level and the shape of the atom that gives it. -/
def levelTokens : Array String := #["L3:eq", "L3:naneq", "L3:fineq", "L4:round", "L4:bound"]

/-- The level tokens atom `a` of a reading gives, each with the run it is about (`outs`, the
outputs `outputReads` finds; `xs` the reading's `∃` variables and the observed blocks), the output
and the reference (which `theoremCredits` checks, `refBound`). The
**reference** (the side against which the output is compared, and a bound) must mention no output
and no variable of `xs`. The accepted shapes, by head constant:
* `L3:eq`, `L3:naneq`, `L3:fineq`: `o = t`, `NaNEq o t` or `FinEq o t`
  (MojoProof/Sem/FloatRel.lean), either side, `o` an output and `t` a TorchLean operation's
  value (`torchValue`);
* `L4:round`: `Model.toReal o = Model.roundAt fmt r`, either side (the real result rounded, so
  the exact float);
* `L4:bound`: `|Model.toReal o - t| ≤ b` or `|t - Model.toReal o| ≤ b` (the output's real value
  minus the reference, or the reverse, under `abs`).
So `|(toReal o - toReal o) - 0| ≤ 0` (no side is `toReal o`), `|toReal o - toReal o| ≤ 0` (the
reference mentions `o`) and `|Blk.toReal B - 0| ≤ 0` (no `Model.toReal`) give nothing. -/
def atomLevels (outs : Array (Expr × Nat)) (xs : Array Expr) (a : Expr) :
    Array (Nat × String × Expr × Expr) := Id.run do
  let a := a.consumeMData
  let free (e : Expr) := (runsIn outs e).isEmpty && !xs.any fun z => e.containsFVar z.fvarId!
  let mut lv := #[]
  let rel? : Option String :=
    if a.isAppOfArity ``Eq 3 then some "eq"
    else if a.isAppOfArity `MojoProof.Sem.NaNEq 3 then some "naneq"
    else if a.isAppOfArity `MojoProof.Sem.FinEq 3 then some "fineq"
    else none
  if let some k := rel? then
    for (l, r) in [(a.getArg! 1, a.getArg! 2), (a.getArg! 2, a.getArg! 1)] do
      if let some (o, i) := outputRun? outs false l then
        if torchValue r && free r then lv := lv.push (i, s!"L3:{k}", o, r)
      if let some (o, i) := outputRun? outs true l then
        if k == "eq" && r.getAppFn.consumeMData.isConstOf modelRoundAt && free r then
          lv := lv.push (i, "L4:round", o, r)
  if a.isAppOfArity ``LE.le 4 then
    let l := (a.getArg! 2).consumeMData
    if l.getAppFn.consumeMData.isConstOf ``abs && l.getAppNumArgs > 0 && free (a.getArg! 3) then
      let d := l.appArg!.consumeMData
      if d.isAppOfArity ``HSub.hSub 6 then
        for (s, t) in [(d.getArg! 4, d.getArg! 5), (d.getArg! 5, d.getArg! 4)] do
          if let some (o, i) := outputRun? outs true s then
            if free t then lv := lv.push (i, "L4:bound", o, t)
  return lv

/-- **The credit rule.** The level tokens theorem application of type `cty` gets at a level
witness whose own map proves `fs` (its strict reading, `readStrict`, with outputs `freads`) at the
observed blocks `y` of a run at closed memory `m` and binding `b` of its kernel's interface: `cty`
is read strictly (`readStrict`: no fact under a `∀` over data), its outputs are the values it reads
unconditionally from live blocks of `m` at a positive length, of the output tensor's block at its
element's cell (`outputReads`, `outputAt`), and each fact gives the tokens of `atomLevels` (the
outputs one run, the reference mentioning no output, no `∃` local and not `y`) whose reference is
the operation at the inputs' blocks of `m` at the output's element (`refBound`). A token is
**unconditional** when every premise above its fact is discharged by the witness (`discharged`:
decided true when closed, else an unconditional fact of the witness at the same reads), else
**conditional**, written `if:` before it (`if:L3:eq`): an equation that holds only where a
hypothesis the witness does not prove holds (`v.isFinite = true → v = …`, when the witness does not
state the output finite) is evidence of that implication only. The unconditional tokens in their
order (`levelTokens`), then the conditional ones not also unconditional. -/
def theoremCredits (b : Option Binding) (m y : Expr) (fs : Array Hyp)
    (freads : Array (Expr × Expr)) (cty : Expr) : Meta.MetaM (Array String) :=
  readStrict cty #[] fun cxs cfs => do
    let creads ← outputReads b m y cxs cfs
    let outs := creads.map fun (v, _) => (v, 0)
    let xs := cxs.push y
    let mut un : Array String := #[]
    let mut cond : Array String := #[]
    for f in cfs do
      let mut toks : Array String := #[]
      for (_, t, o, r) in atomLevels outs xs f.atom do
        let some (_, w) := creads.find? (·.1 == o) | continue
        let some bd := b | continue
        if ← refBound bd m w r then toks := toks.push t
      if toks.isEmpty then continue
      if ← f.hyps.allM (discharged fs freads creads) then un := un ++ toks else cond := cond ++ toks
    return levelTokens.filter un.contains ++
      (levelTokens.filter fun t => cond.contains t && !un.contains t).map ("if:" ++ ·)

/-- The tokens `ts` (unconditional and `if:` ones, from several verdicts) in the table's order:
the unconditional ones in their order (`levelTokens`), then the conditional ones whose token is
not also unconditional; `-` for none. -/
def tokenText (ts : Array String) : String :=
  let un := levelTokens.filter ts.contains
  let cond := (levelTokens.filter fun t => ts.contains ("if:" ++ t) && !un.contains t).map
    ("if:" ++ ·)
  if un.isEmpty && cond.isEmpty then "-" else " ".intercalate (un ++ cond).toList

/-- A witness's verdict (`witnessOf`): the theorems it witnesses (`chain`), whether it has the
address check (`hasCheck`), the theorems it gives L3 and L4 credit to with their tokens
(`levelCredits`), and its run's program, function and entry as the tables write them
(`runText`). -/
structure Verdict where
  /-- The theorems its soundness proof applies (`chain`), as the rule credits them. -/
  ts : Array Name
  /-- Whether it has the address check. -/
  check : Bool
  /-- The theorems its map applies at its run, each with the tokens it gets there
  (`levelCredits`); none without the check. -/
  credits : Array (Name × Array String)
  /-- Its run's program, as `programs.tsv` writes it. -/
  prog : String
  /-- Its run's function: the kernel's function constant, or the term. -/
  fn : String
  /-- Its run's entry (`entryOf`: the kernel's name in its file), `-` when unbound. -/
  entry : String
  /-- Whether its relation determines the output at its inputs (`determinedAt`). -/
  det : Bool

/-- The theorems a verdict gives L3 and L4 credit to (`credits`), whatever their tokens. -/
def Verdict.levels (v : Verdict) : Array Name := v.credits.map (·.1)

/-- The program, function and entry of a run at `prog` and `fn` as the tables write them: when
both are bound to a corpus file (`boundSound`), the program constant, the kernel's function
constant the function unfolds to (`kernelFns`, by its head at transparency `all`) and its entry
(`entryOf`); else their terms (`programText`) and `-`. So `witnesses.tsv`'s program is
`programs.tsv`'s and `kinds.tsv`'s, and its entry `programs.tsv`'s. -/
def runText (env : Environment) (prog fn : Expr) : Meta.MetaM (String × String × String) := do
  let files := MojoProof.LLVM.progFiles.getState env
  let some (c, _, k) ← boundSound env files prog fn |
    return (programText prog, programText fn, "-")
  return (c.toString, k.toString, entryOf env k)

/-- The binding of the interface of run `o` (a `Kernel.Obs` application): the interface told for
its program's digest (`digestOf`) and its function's entry (`runText`) (`ifaces`), bound at its
arguments and launch (`bindAt?`); `none` when no interface is told for them. -/
def bindOf? (env : Environment) (o : Expr) : Meta.MetaM (Option Binding) := do
  try
    let some d ← digestOf (o.getArg! 1) | return none
    let (_, _, entry) ← runText env (o.getArg! 1) (o.getArg! 2)
    let some i := ifaces.find? fun i => i.sha256 == d && i.entry == entry | return none
    bindAt? i (o.getArg! 1) (o.getArg! 3) (o.getArg! 4)
  catch _ => return none

/-- The observation proof and the map of a witness's second component `e` (its head's `let`s
substituted, `zetaHead`): `(e', some f)` when it is `Exists.imp f e'` (five arguments), the map
`f` taking the observed run and its relation to the witness's `Q`; else `(e, none)`. -/
def impParts (e : Expr) : Expr × Option Expr :=
  let e' := zetaHead e
  if e'.isAppOfArity ``Exists.imp 5 then (e'.getArg! 4, some (e'.getArg! 3)) else (e, none)

/-- Whether `a` is the first projection of `h`, the run of a pair `Kernel.Obs … y ∧ R y`:
`And.left h` (three arguments) or `h.1` (`Expr.proj`), metadata dropped. -/
def isRunOf (h a : Expr) : Bool :=
  match a.consumeMData with
  | .proj ``And 0 x => x.consumeMData == h
  | a => a.isAppOfArity ``And.left 3 && a.appArg!.consumeMData == h

/-- The theorems that proof `t` applies at the run `h.1` (`isRunOf`), each with its application:
`t` (its head's `let`s substituted, `zetaHead`) is an application of a theorem to at least as
many arguments as its statement has binders (`forallTelescope`, no unfolding), one of which is
the run, or `And.intro` of two such proofs (both read). -/
partial def appliedAt (env : Environment) (h t : Expr) : Meta.MetaM (Array (Name × Expr)) := do
  let t := zetaHead t
  if t.isAppOfArity ``And.intro 4 then
    return (← appliedAt env h (t.getArg! 2)) ++ (← appliedAt env h (t.getArg! 3))
  let .const c _ := t.getAppFn.consumeMData | return #[]
  let some (.thmInfo tv) := env.find? c | return #[]
  let n ← Meta.forallTelescope tv.type fun xs _ => return xs.size
  return if t.getAppNumArgs ≥ n && t.getAppArgs.any (isRunOf h) then #[(c, t)] else #[]

/-- **The level witness rule.** The theorems the map `f` (`impParts`) of a witness with the address
check (`witnessOf` asks no other), at its run's closed memory `m`, gives L3 and L4 credit to, each
with its tokens: `f` is `fun y h => ⟨h.1, t⟩` (two `fun`s, `lambdaBoundedTelescope`; its body
`And.intro` of the run `h.1`, `isRunOf`, and a proof `t`), the theorems are those `t` applies at
the run, fully applied (`appliedAt`), and each gets the tokens of the credit rule
(`theoremCredits`) at its application's type, with the witness's own reading the strict reading
of `t`'s type (`readStrict`, `outputReads`). The witness's statement is closed and proved, so each
such theorem's premises are met **together on the witnessed run**, by closed proofs: an
impossible premise (`n < n`) has none, so a theorem whose premises cannot be met has no level
witness; a premise of an implication inside a conclusion is met only as `discharged` says. -/
def levelCredits (env : Environment) (bd : Option Binding) (m f : Expr) :
    Meta.MetaM (Array (Name × Array String)) :=
  Meta.lambdaBoundedTelescope f 2 fun ys b => do
    let #[y, h] := ys | return #[]
    let b := zetaHead b
    unless b.isAppOfArity ``And.intro 4 && isRunOf h (b.getArg! 2) do return #[]
    let t := b.getArg! 3
    let apps ← appliedAt env h t
    let fty ← instantiateMVars (← Meta.inferType t)
    readStrict fty #[] fun fxs fs => do
      let freads ← outputReads bd m y fxs fs
      apps.mapM fun (c, a) => do
        let cty ← instantiateMVars (← Meta.inferType a)
        return (c, ← theoremCredits bd m y fs freads cty)

/-- **The witness rule.** Theorem `w`, of type `ty` and value `v`, is a witness of the theorems
`chain` gives at its soundness proof when:
* its binders pass `openWitness` (none a proposition, each of a type with a closed `Inhabited`
  instance, the proof opened at the same locals);
* its statement's body is in the witness form (`witnessForm?`):
  `L.Valid ∧ ∃ y, Kernel.Obs prog fn L args m obs ch ω y ∧ Q y`, with the same launch `L` in both
  conjuncts (`isDefEq` at reducible transparency), mentioning no binder;
* its proof's body is `And.intro` of a proof of `L.Valid` and
  `MojoProof.Sem.Kernel.Sound.exists_obs` applied to its 13 arguments (the `let`s and `have`s at
  their heads substituted), directly or through named results (`obsApp?`), or `Exists.imp f` of
  that (`impParts`, `f` mapping the observed run and its relation to `Q`), at the launch `L`
  (`isDefEq`);
* the observation (`exists_obs`'s eighth argument) depends on its argument (`dependsOnArg`).

`L.Valid` holds, so the launch has a block and a thread: a kernel sound at a launch with no thread
(`launch2 0 1 1 1`, sound for any relation of the initial memory) has no witness there.

A theorem of the chain is **spec-free** when it concludes a soundness term (`soundTerms`) and none
that relates the output (kind `safe`). A spec-free theorem is witnessed only by a witness with the
address check (`hasCheck`: `Q y` has the conjunct `Kernel.Apart w y` at the program's widths
and the observation is the blocks), since a run at a choice whose blocks overlap (an address
choice no allocator gives, the constant `0` for every block) is observed by every spec-free
statement and says nothing of a run the check accepts. So: when the relation (`exists_obs`'s
ninth) is constant `True` (`isTrueRel`), `Q` is `True` and the witness is refused; otherwise,
with the check, `w` witnesses every theorem of the chain, and without it, the theorems of the
chain that are not spec-free. The verdict is the theorems and whether `w` has the check.
Otherwise `.error` with the first rule that fails: `"a premise"`, `"a binder of no known
inhabitant"`, `"a binder behind a definition"` (the body is no witness form and unfolds, by `whnfD`,
to a `∀`: a definition or abbreviation hides a binder), `"not the witness form"`, `"an open launch"`
(`L` mentions a binder), `"another launch"`, `"not the witness proof"`, `"no exists_obs"`, `"a
constant observation"`, `"no address check"` (the chain's theorems that are left are spec-free and
`w` has no check) or `"a constant relation"` (the relation `True`, and no spec-free theorem in the
chain). `whnfD` only names the refusal: a body is accepted by its syntax alone. A witness with the
check through `Exists.imp f` also gives L3 and L4 credit to the theorems `f` applies at the run
(`levelCredits`, with the credit rule's tokens), when the run's memory (`Kernel.Obs`'s sixth
argument) is closed: the launch is already, so the run is at a concrete launch and memory. **A
witness without the check gives no L3 or L4 credit**: its run's blocks may overlap (a given memory
whose blocks share bytes, or a choice that gives two blocks one address), and an output read there
says nothing of a run the check accepts. Its verdict keeps the theorems of its chain that relate
the output, with `check` false: its witness table rows have check `-`, which
`scripts/roadmap_status.py` gives no credit. -/
def witnessOf (env : Environment) (ty v : Expr) : Meta.MetaM (Except String Verdict) :=
  openWitness ty v fun b pv => do
    let some (L, o, q) := witnessForm? b |
      return .error (if (← Meta.whnfD b).isForall then "a binder behind a definition"
        else "not the witness form")
    if L.hasFVar || L.hasMVar || L.hasLooseBVars then return .error "an open launch"
    unless ← Meta.withReducible (Meta.isDefEq L (o.getArg! 3)) do return .error "another launch"
    let pb := zetaHead pv
    unless pb.isAppOfArity ``And.intro 4 do return .error "not the witness proof"
    let (e, imp) := impParts (pb.getArg! 3)
    let some h := obsApp? env e | return .error "no exists_obs"
    unless ← Meta.isDefEq (h.getArg! 3) L do return .error "another launch"
    unless ← dependsOnArg (h.getArg! 7) do return .error "a constant observation"
    let ts ← chain env (h.getArg! 9)
    let specFree (n : Name) : Meta.MetaM Bool := do
      let some ci := env.find? n | return false
      let ss ← soundTerms ci.type
      return !ss.isEmpty && !ss.any (·.relates)
    if ← isTrueRel (h.getArg! 8) then
      return .error (if ← ts.anyM specFree then "no address check" else "a constant relation")
    let mem := o.getArg! 5
    let (prog, fn, entry) ← runText env (o.getArg! 1) (o.getArg! 2)
    let pj ← projOf? (o.getArg! 1) (o.getArg! 2) (o.getArg! 3) (o.getArg! 4) (o.getArg! 6)
    let det ← determinedAt pj (h.getArg! 8)
    if ← hasCheck o q then
      let lv ← match imp with
        | some f =>
          if mem.hasFVar || mem.hasMVar then pure #[]
          else levelCredits env (← bindOf? env o) mem f
        | none => pure #[]
      return .ok ⟨ts, true, lv, prog, fn, entry, det⟩
    let rel ← ts.filterM fun n => return !(← specFree n)
    if rel.isEmpty then return .error "no address check"
    return .ok ⟨rel, false, #[], prog, fn, entry, det⟩

/-- Whether value `v` is a candidate of the witness rule: under its `fun`s (`lamBody`) it is
`MojoProof.Sem.Kernel.Sound.exists_obs` applied to 13 arguments (the old form, which the rule
refuses for its statement), or `And.intro` applied to four whose last is such an application,
directly or through named results (`obsApp?`), or `Exists.imp` of one (`impParts`) (the `let`s
and `have`s at each head substituted). -/
def candidateValue (env : Environment) (v : Expr) : Bool :=
  let b := lamBody v
  (zetaHead b).isAppOfArity `MojoProof.Sem.Kernel.Sound.exists_obs 13 ||
    (b.isAppOfArity ``And.intro 4 && (obsApp? env (impParts (b.getArg! 3)).1).isSome)

/-- The theorems of `env` that the witness rule is tried on: those of the modules `mods`, and
the main module's, whose value is a candidate (`candidateValue`), sorted by name. -/
def candidates (env : Environment) (mods : NameSet) : Array (Name × Expr × Expr) := Id.run do
  let ok (n : Name) (ci : ConstantInfo) : Option (Name × Expr × Expr) :=
    match ci with
    | .thmInfo t =>
      if !n.isInternal && candidateValue env t.value then some (n, t.type, t.value) else none
    | _ => none
  let mut out := #[]
  for i in [0:env.header.moduleNames.size] do
    if mods.contains env.header.moduleNames[i]! then
      for n in env.header.moduleData[i]!.constNames do
        if let some ci := env.find? n then
          if let some c := ok n ci then out := out.push c
  out := env.constants.foldStage2 (fun acc n ci => match ok n ci with
    | some c => acc.push c
    | none => acc) out
  return out.qsort (fun a b => a.1.lt b.1)

/-- The axioms a witness may use: `propext`, `Classical.choice` and `Quot.sound`. -/
def allowedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Whether constant `n` depends on no axiom but the allowed ones (`allowedAxioms`), by
`Lean.collectAxioms` (every constant its type and value reach): a proof through `sorryAx` or a
declared axiom proves no inhabitant. -/
def axiomsOk (n : Name) : Meta.MetaM Bool :=
  return (← Lean.collectAxioms n).all allowedAxioms.contains

/-- The witness rule's verdict on each candidate (`candidates`, `witnessOf`); an exception
raised while checking one is its verdict, as `.error`, and so is `"an axiom beyond propext,
Classical.choice and Quot.sound"` for a candidate the rule accepts whose proof depends on another
axiom (`axiomsOk`). -/
def verdicts (env : Environment) (mods : NameSet) : IO (Array (Name × Except String Verdict)) :=
  (candidates env mods).mapM fun (w, ty, v) => do
    let r ← runMeta env do
      let r ← try witnessOf env ty v
        catch e => return .error s!"error: {← e.toMessageData.toString}"
      if r matches .ok _ then
        unless ← axiomsOk w do
          return .error "an axiom beyond propext, Classical.choice and Quot.sound"
      return r
    return (w, r)

/-- The witness table's header line. -/
def witnessHeader : String := "theorem\twitness\tcheck\tprogram\tfunction\tentry\n"

/-- The witness table's text for the theorems `names`: one row `theorem, witness, check, program,
function, entry` per witness of each (a candidate whose verdict lists it, by its chain or as a
level theorem), `check` being `apart` when the witness has the address check (`hasCheck`) and `-`
when not, `program`, `function` and `entry` its run's (`runText`: as `programs.tsv` writes the
program and the entry), or one row `theorem, -, -, -, -, -` when it has none; header first, rows
sorted, without repetition. A theorem about two programs, or two entries of one file, whose
witness runs one has that program and entry in its row only. -/
def witnessTable (names : Array Name) (vs : Array (Name × Except String Verdict)) :
    String := Id.run do
  let mut rows : Array String := #[]
  for n in names do
    let ws := vs.filterMap fun (w, r) => match r with
      | .ok v => if v.ts.contains n || v.levels.contains n then some (w, v) else none
      | .error _ => none
    let rs := if ws.isEmpty then #[s!"{n}\t-\t-\t-\t-\t-"]
      else ws.map fun (w, v) =>
        s!"{n}\t{w}\t{if v.check then "apart" else "-"}\t{v.prog}\t{v.fn}\t{v.entry}"
    for r in rs do
      unless rows.contains r do rows := rows.push r
  return witnessHeader ++ String.join ((rows.qsort (· < ·)).toList.map (· ++ "\n"))

/-- The programs mentioned in `e`, anywhere, each with its function when that has no loose bound
variable, free variable or metavariable: the program and function of each soundness term in it
(`soundParts?`) and of each application of `MojoProof.Sym.Kernel.Obs` to its ten arguments (the
second and third), when the program has none of those. Without repetition. -/
partial def mentions (e : Expr) : Meta.MetaM (Array (Expr × Option Expr)) := do
  let mut out := #[]
  let pf? ← if e.isAppOfArity `MojoProof.Sym.Kernel.Obs 10 then
      pure (some (e.getArg! 1, e.getArg! 2))
    else pure ((← soundParts? e).map fun (p, f, _) => (p, f))
  let closed (x : Expr) := !x.hasLooseBVars && !x.hasFVar && !x.hasMVar
  if let some (p, f) := pf? then
    if closed p then out := out.push (p, if closed f then some f else none)
  let subs := match e with
    | .app f a => #[f, a]
    | .lam _ t b _ | .forallE _ t b _ => #[t, b]
    | .letE _ t v b _ => #[t, v, b]
    | .mdata _ b | .proj _ _ b => #[b]
    | _ => #[]
  for s in subs do
    for p in ← mentions s do
      unless out.contains p do out := out.push p
  return out

/-- The evidence table's header line. -/
def evidenceHeader : String := "name\tkind\tlevels\tprogram\tfile\tsha256\tentry\n"

/-- The rows of evidence name `n`: `name, kind, levels, program, file, digest, entry`, one per
program and function its type mentions (`mentions`), bound to its file with its function
(`boundSound`; the entry the function's, `entryOf`, `-` when unbound or open); its kind is
`theorem`, `definition` or `other` (another declaration), `-` with all else `-` when it is no
declaration; `-` for the program, file, digest, levels and entry when its type mentions none. Its
levels are **only the credit rule's at a level witness**: the union of the tokens
(`theoremCredits`; `tokenText` orders them, unconditional first, then `if:` ones) of every
verdict of `vs` (`witnessOf`) that credits `n` (`levelCredits`: a witness with the check that
applies `n` at its run, at a concrete launch and memory) and whose run's program and function
(`runText`) are the row's; `-` for none. So a theorem about two entries of one file has each
entry's levels in its own row, and a mention whose function is open gets none. -/
def evidenceRows (env : Environment) (vs : Array (Name × Except String Verdict)) (n : Name) :
    Meta.MetaM (Array String) := do
  let some ci := env.find? n | return #[s!"{n}\t-\t-\t-\t-\t-\t-"]
  let kind := match ci with
    | .thmInfo _ => "theorem"
    | .defnInfo _ => "definition"
    | _ => "other"
  let ps ← mentions ci.type
  if ps.isEmpty then return #[s!"{n}\t{kind}\t-\t-\t-\t-\t-"]
  let files := MojoProof.LLVM.progFiles.getState env
  dedup <$> ps.mapM fun (p, f) => do
    let b ← match f with
      | some f => boundSound env files p f
      | none => pure none
    let (prog, fn, entry) ← match f with
      | some f => runText env p f
      | none => pure (programText p, "-", "-")
    let toks := if f.isNone then #[] else vs.foldl (fun acc (_, r) => match r with
      | .ok v =>
        if v.prog == prog && v.fn == fn then
          acc ++ ((v.credits.find? (·.1 == n)).map (·.2)).getD #[]
        else acc
      | .error _ => acc) #[]
    let lv := tokenText toks
    match b with
    | some (c, file, _) =>
      return s!"{n}\t{kind}\t{lv}\t{c}\t{file}\t{(← digestOf (mkConst c)).getD "-"}\t{entry}"
    | none => return s!"{n}\t{kind}\t{lv}\t{programText p}\t-\t-\t{entry}"

/-- The evidence table's text for the names `names` at the witness verdicts `vs`, header first,
rows sorted. -/
def evidenceTable (env : Environment) (names : Array Name)
    (vs : Array (Name × Except String Verdict)) : IO String := do
  let rows := (← runMeta env (names.flatMapM (evidenceRows env vs))).qsort (· < ·)
  return evidenceHeader ++ String.join (rows.toList.map (· ++ "\n"))

/-- The kinds rows of theorem `n` at the witness verdicts `vs`: one row `theorem, program, entry,
kind, witness` per soundness term of its conclusion (`soundTerms`), its program and entry as in
`rowsOf` (the program constant it is bound to and its kernel's entry, `entryOf`, or its program's
term and `-`), its kind the term's (`soundKind`): `correct` (its relation determines the
interface's output tensor, `determines`), `summary` (its relation a variable of the statement,
carried by premises: `mojo_kernel`'s `sound_of`), `safe` (`Kernel.Safe`, a relation constant `True`
after unfolding, or the address check) or `unclassified`. Its **witness** is the first by name of
the verdicts of `vs` (`witnessOf`, each a theorem the kernel checked, depending on no axiom but the
three, `axiomsOk`) that have the address check (`Verdict.check`) and list `n` (`Verdict.ts`: its
soundness proof applies `n` to arguments, so the kernel checked a proof of each of `n`'s premises,
`hfn : prog.entry fn.name = some fn` among them, and `exists_obs` took a proof of `n`'s admission
at the witness's launch and choice) at the term's program and entry, and, when the term needs one
(`soundKind`: an input premise of its relation not decided some, `Elem.Out`'s `m.blocks out =
some x`), determine the output at its inputs (`Verdict.det`); `-` when none does. A `correct` term that needs a witness and has none is
`unclassified`; a `correct` term with `-` (a statement whose admission is `fun _ _ => False`, or
whose premises no witness proves) keeps its kind and gets **no credit**: a reader counts a
`correct` row only with a witness. One row `theorem, -, -, safe, -` for a theorem with no soundness
term or no declaration. Without repetition: a conjunction's two terms at two programs give a row
each, at two entries of one program a row each, at one entry with two kinds two rows. -/
def kindRows (env : Environment) (vs : Array (Name × Except String Verdict)) (n : Name) :
    Meta.MetaM (Array String) := do
  let some ci := env.find? n | return #[s!"{n}\t-\t-\tsafe\t-"]
  let ss ← soundTerms ci.type
  if ss.isEmpty then return #[s!"{n}\t-\t-\tsafe\t-"]
  let files := MojoProof.LLVM.progFiles.getState env
  dedup <$> ss.mapM fun s => do
    let (p, e) := match ← boundSound env files s.prog s.fn with
      | some (c, _, k) => (c.toString, entryOf env k)
      | none => (programText s.prog, "-")
    let ws := (vs.filterMap fun (w, r) => match r with
      | .ok v => if v.check && v.ts.contains n && v.prog == p && v.entry == e &&
          (v.det || !s.needs) then
          some w else none
      | .error _ => none).qsort Name.lt
    let kind := if s.kind == "correct" && s.needs && ws.isEmpty then "unclassified" else s.kind
    return s!"{n}\t{p}\t{e}\t{kind}\t{(ws[0]?.map toString).getD "-"}"

/-- The kinds table's header line. -/
def kindsHeader : String := "theorem\tprogram\tentry\tkind\twitness\n"

/-- The kinds table's text for the theorems `names` (those of `programs.tsv`) at the witness
verdicts `vs`: the rows of each (`kindRows`: `theorem, program, entry, kind, witness`, one per
soundness term), header first, rows sorted, without repetition. -/
def kindsTable (env : Environment) (vs : Array (Name × Except String Verdict))
    (names : Array Name) : IO String := do
  let rows ← runMeta env (names.flatMapM (kindRows env vs))
  return kindsHeader ++ String.join (((dedup rows).qsort (· < ·)).toList.map (· ++ "\n"))

/-- The corpus file of the self-test's outer program. -/
def vaddFile : String := "vadd/vadd_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll"
/-- The corpus file of the self-test's inner program. -/
def vmulFile : String :=
  "vmul/vector_multiply_vector_multiply_vector_multiply6A6A_227fc544da3deaff.nvptx.ll"

/-- The self-test's module: the text of scripts/L3SelfTest.lean.in with `{conv}` replaced by
conversion `conv` (a theorem `conversionArg?` accepts, found by shape) and `{vaddFile}` by
`vaddFile`. It holds `Outer.p.prog` (imported), `Outer.Inner.p.prog` shadowing it, `Outer.q.prog` a
mutant with its digest, theorems about them (`outer`, `both` a conjunction, `inner`, `mutant`,
`premise` a premise only, `negated`, `gpu` in `MojoProof.Core`'s form, `conj_k` a conjunction at two
programs and `nospec_k` at the relation `noSpec`), a term elaborator `wform%` that states the
witness form of a soundness proof, the witnesses in that form (`obs_w`, `have_w`, `have_k_w`,
`named_w` through `old_w`, `gemv_w` through `conv`, `wrap_w` through the wrapper `wrap`, `proj_w`
through `projConv`, a projection of `⟨gemv_k, h⟩`, `real_w`, which applies `vadd_real` at its run
without the check, and the level witnesses with the check `sep_w` and `fin_w` of `vadd_real`,
without and with the cell's finiteness, and `empty_w` of `empty_l3`), the candidates the witness
rule refuses or credits less (the module docstring), the kind fixtures `schema_k`, `ignore_k` and
`addronly_k`, the join fixtures `two_k` and `entry_k`, the determination fixtures `false_k`,
`exists_k`, `refl_k`, `empty_k` and `subst_k`, the range fixtures `range5_k`, `range3_k`,
`range7_k`, `rangeN_k`, `below_k` and `rangeBind_k`, the references `ref_ok`, `ref_yy`, `ref_yx` and
`ref_1`, and the level fixtures `vmul_extra`, `pair`, `ignore_l3`, `false_l3`, `false_in_l3`,
`sub_l4`, `fake_l4`, `obs_l3`, `lt_l3` and `empty_l3`. -/
def selfTest (conv : String) : IO String := do
  let t ← IO.FS.readFile "scripts/L3SelfTest.lean.in"
  return (t.replace "{conv}" conv).replace "{vaddFile}" vaddFile

/-- Section `name` of the self-test's expected text `t` (the text of scripts/L3SelfTest.expected):
the lines after the line `[name]` up to the next section's, blank lines and comments (`#`) left
out, each ended by a newline, with `{vaddFile}` and `{vmulFile}` replaced by the corpus files and
`{vadd}` and `{vmul}` by their digests `vadd` and `vmul`. -/
def expected (t name vadd vmul : String) : String := Id.run do
  let mut out := ""
  let mut inside := false
  for l in t.splitOn "\n" do
    if l.startsWith "[" then
      inside := l == s!"[{name}]"
    else if inside && !l.isEmpty && !l.startsWith "#" then
      out := out ++ l ++ "\n"
  return [("{vaddFile}", vaddFile), ("{vmulFile}", vmulFile), ("{vadd}", vadd),
    ("{vmul}", vmul)].foldl (fun s (k, v) => s.replace k v) out

/-- The manifest's digest of corpus file `path` (under tests/corpus). -/
def manifestDigest (path : String) : IO String := do
  for l in (← IO.FS.readFile "tests/corpus/MANIFEST.tsv").splitOn "\n" do
    if let p :: d :: _ := l.splitOn "\t" then
      if p == path then return d
  throw <| IO.userError s!"{path}: no manifest row"

/-- The conversions of `env` (`conversionOf?`), sorted by name: its theorems whose statement's
conclusion, after its binders, is `MojoProof.Sem.Kernel.Sound` and one of whose binders' types is
`MojoProof.Core.Kernel.Sound` (read syntactically first), checked by shape, by `of_sig`'s
correspondence and by their proof's use of the premise. -/
def conversions (env : Environment) : IO (Array Name) := do
  let mut out := #[]
  for (n, ci) in env.constants.toList do
    let .thmInfo t := ci | continue
    if n.isInternal || !t.type.getForallBody.isAppOf `MojoProof.Sem.Kernel.Sound then continue
    let rec binders : Expr → List Expr
      | .forallE _ d b _ => d :: binders b
      | _ => []
    unless (binders t.type).any (·.isAppOf `MojoProof.Core.Kernel.Sound) do continue
    if (← runMeta env (conversionOf? t (t.levelParams.map Level.param))).isSome then
      out := out.push n
  return out.qsort (·.lt ·)

/-- The self-test (the module docstring): exit code 0 when every table and verdict is the
expected one. -/
unsafe def runSelfTest : IO UInt32 := do
  let env ← importModules #[{ module := `MojoProof.Kernels }, { module := `MojoProof.Sem.Spec },
    { module := `MojoProof.LLVM.Mutate }, { module := `MojoProofTest.Kernel },
    { module := `MojoProofTest.GemvObs }, { module := `MojoProofTest.SweepSafe },
    { module := `MojoProofTest.ElemSep }] {}
    (trustLevel := 1024) (loadExts := true)
  let convs ← conversions env
  IO.println s!"conversions: {convs}"
  let some conv := convs[0]? | IO.eprintln "self-test failed: no conversion"; return 1
  let (env, msgs) ← Elab.process (← selfTest conv.toString) (env.setMainModule `L3Test) {}
    (fileName := "<L3Programs self-test>")
  for m in msgs.toList do
    IO.eprintln (← m.toString)
  if msgs.hasErrors then return 1
  let o (n : Name) : Name := `L3Test.Outer ++ n
  let names := (#[`outer, `both, `gpu, `premise, `negated, `mutant, `void_k, `Inner.inner].map o)
    |>.push `MojoProof.Kernels.vadd.correct
  let got ← table env names
  let vadd ← manifestDigest vaddFile
  let vmul ← manifestDigest vmulFile
  let xt ← IO.FS.readFile "scripts/L3SelfTest.expected"
  let exp (name : String) := expected xt name vadd vmul
  let want := header ++ exp "programs"
  IO.print got
  -- The mutant records the outer program's digest: the digest alone would bind it to `vadd`.
  let kept ← runMeta env (digestOf (mkConst `L3Test.Outer.q.prog))
  if got != want || kept != some vadd then
    IO.eprintln s!"self-test failed: expected\n{want}and the mutant's digest {vadd}, not {kept}"
    return 1
  -- An alias (`L3Test.Alias.outer`, an `export` of `outer`) is read as its declaration, once.
  let al := `L3Test.Alias.outer
  let alT ← table env #[al, o `outer]
  if resolveAlias env al != o `outer || alT != (← table env #[o `outer]) then
    IO.eprintln s!"self-test failed: the alias {al} is not read as {o `outer}:\n{alT}"
    return 1
  -- The witness rule on the main module's candidates only; the witness, kinds and evidence
  -- checks all run, and any failing fails the test.
  let mut ok := true
  let vs ← verdicts env {}
  let why (w : Name) : String := match vs.find? (·.1 == w) with
    | some (_, .error e) => e
    | some (_, .ok v) => if v.check then "accepted, checked" else "accepted"
    | none => "no candidate"
  let ts (w : Name) : Array Name := match vs.find? (·.1 == w) with
    | some (_, .ok v) => v.ts
    | _ => #[]
  let lvs (w : Name) : Array Name := match vs.find? (·.1 == w) with
    | some (_, .ok v) => v.levels
    | _ => #[]
  let crs (w : Name) : Array (Name × Array String) := match vs.find? (·.1 == w) with
    | some (_, .ok v) => v.credits
    | _ => #[]
  let sa := `MojoProofTest.SweepSafe.vaddS.apart
  let vr := `MojoProofTest.Kernel.vadd_real
  let wt := witnessTable ((names.push sa).push vr) vs
  let wwant := witnessHeader ++ exp "witnesses"
  IO.print wt
  -- `obs_w`'s chain `ts0` starts at `correct23` and holds `vadd.correct`.
  let ts0 := ts (o `obs_w)
  let gemv := ts (o `gemv_w)
  let chains : List (Name × Array Name) := [(o `obs_w, ts0), (o `have_w, ts0), (o `named_w, ts0),
    (o `have_k_w, #[o `have_k] ++ ts0), (o `bridge_w, #[o `bridge]),
    (o `ignore_w, #[o `ignore]), (o `remap_w, #[`MojoProof.Sem.Kernel.Sound.map]),
    (o `choose_w, #[o `choose])]
  -- `apart_w`'s chain starts at `vaddS.apart`, with the check.
  let apartT := ts (o `apart_w)
  -- gemv's chain: the conversion, `sound64` and `kernel_sound`, the theorem it is an instance of,
  -- whose proof by cases (`GemvDet.kernel_det` at each choice's oracle family) ends the chain.
  -- gemv's relation bounds the output (`unclassified`), so the witness, which has no check,
  -- credits the conversion only.
  let gemvWant := #[conv]
  let refused : List (Name × String) := [(o `outer_w, "a premise"),
    (o `gate_w, "a binder of no known inhabitant"),
    (o `bridge_gate_w, "a binder of no known inhabitant"),
    (o `have_gate_w, "a binder of no known inhabitant"), (o `have_prem_w, "a premise"),
    (o `hidden_w, "a binder behind a definition"), (o `trivial_w, "a constant relation"),
    (o `old_w, "not the witness form"), (o `zero_w, "not the witness form"),
    (o `zero_v_w, "another launch"), (o `ignore_obs_w, "a constant observation"),
    (o `nospec_w, "no address check")]
  -- Each `have` fixture has its form: a `let` under the value's `fun`s, or the statement's head.
  let isLet (e : Expr) : IO Bool := runMeta env (Meta.lambdaTelescope e fun _ b =>
    return b.consumeMData.isLet)
  let value (n : Name) : Expr := match env.find? n with
    | some (.thmInfo t) => t.value
    | _ => default
  let forms := [← isLet (value (o `have_w)), ← isLet (value (o `have_k)),
    ← isLet (value (o `have_gate_w)),
    ((env.find? (o `have_prem_w)).map (·.type.consumeMData.isLet)) == some true]
  -- `wrap`'s premise is no conversion's: the chain goes through its proof, to the conversion.
  let wrapT := ts (o `wrap_w)
  let wrapWant := #[o `wrap, conv]
  -- `projConv` returns the first projection of `⟨gemv_k, h⟩`: no credit through `h`'s `sound64'`.
  let projT := ts (o `proj_w)
  let gemvNames := [o `sound64', `MojoProofTest.GemvSound.sound64,
    `MojoProofTest.GemvSound.kernel_sound]
  -- `real_w` applies `vadd_real` at its run, without the check: `correct23`'s chain, no level.
  let realT := ts (o `real_w)
  -- `sep_w` applies `Kernel.apart_of_obs` and `vadd_real` at its run, with the check: their level
  -- witness, and `vadd.correct`'s chain.
  let sepT := ts (o `sep_w)
  let sepL := #[`MojoProof.Sem.Kernel.apart_of_obs, vr]
  -- The credit rule: `sep_w` does not prove `vadd_real`'s premise `v.isFinite = true`, so its
  -- equations are conditional there; `fin_w` proves it, so they are unconditional; `empty_w`
  -- applies `empty_l3`, whose equations are under a binder over `Empty`: no token.
  let ao := `MojoProof.Sem.Kernel.apart_of_obs
  let creds : List (Name × Array (Name × Array String)) :=
    [(o `sep_w, #[(ao, #[]), (vr, #["if:L3:eq", "if:L4:round"])]),
      (o `fin_w, #[(ao, #[]), (vr, #["L3:eq", "L4:round"])]),
      (o `empty_w, #[(ao, #[]), (o `empty_l3, #[])])]
  let levelWs := creds.map (·.1)
  for (w, _) in chains ++ [(o `gemv_w, gemv), (o `wrap_w, wrapT), (o `apart_w, apartT),
      (o `proj_w, projT), (o `real_w, realT), (o `sep_w, sepT), (o `fin_w, ts (o `fin_w)),
      (o `empty_w, ts (o `empty_w))] do
    IO.println s!"{w}: {why w} {ts w} levels {crs w}"
  for (w, _) in refused do
    IO.println s!"{w}: {why w}"
  if wt != wwant || ts0.size < 2 || ts0[0]? != some `MojoProofTest.Kernel.correct23 ||
      !ts0.contains `MojoProof.Kernels.vadd.correct || gemv != gemvWant ||
      wrapT != wrapWant || wrapT.contains (o `sound64') ||
      apartT[0]? != some sa || why (o `apart_w) != "accepted, checked" ||
      projT[0]? != some (o `projConv) || gemvNames.any projT.contains ||
      why (o `proj_w) != "accepted" || why (o `real_w) != "accepted" || realT != ts0 ||
      why (o `sep_w) != "accepted, checked" || sepT[0]? != some `MojoProof.Kernels.vadd.correct ||
      lvs (o `sep_w) != sepL || creds.any (fun (w, c) => crs w != c) ||
      levelWs.any (fun w => why w != "accepted, checked" || ts w != sepT) ||
      (vs.filter (!levelWs.contains ·.1)).any (fun (_, r) => match r with
        | .ok v => !v.levels.isEmpty
        | .error _ => false) ||
      chains.any (fun (w, want) => why w != "accepted" || ts w != want) ||
      refused.any (fun (w, r) => why w != r) || forms.any (!·) then
    IO.eprintln s!"self-test failed: expected the witness table\n{wwant}obs_w's chain {ts0} to \
      start with correct23 and hold vadd.correct, gemv_w's to be {gemvWant}, wrap_w's \
      {wrapWant} and not hold sound64', apart_w's to start with {sa}, checked, proj_w's \
      with projConv and hold none of {gemvNames}, real_w's to be obs_w's with no level theorem, \
      sep_w's to start with vadd.correct, checked, with the level theorems {sepL}, the credits \
      {creds} (fin_w and empty_w with sep_w's chain, no other witness with a level theorem), the \
      chains {chains}, the refusals {refused}, and each have fixture's let (got {forms})"
    ok := false
  -- The kinds, at the verdicts of the main module's and `ElemSep`'s candidates (the witnesses of
  -- the three elementwise theorems at concrete inputs), each row with its first witness with the
  -- address check or `-`.
  let vsK ← verdicts env (({} : NameSet).insert `MojoProofTest.ElemSep)
  let knames := names ++ #[o `conj_k, o `nospec_k, o `schema_k, o `ignore_k, o `apartw_k,
    o `apart0_k, o `addronly_k, sa, o `false_k, o `exists_k, o `refl_k, o `empty_k, o `subst_k,
    o `frame_k, o `guard_k, o `cover_k, o `mod_k, o `even_k, o `size_k, o `half_k, o `whole_k,
    o `cells3_k, o `cells5_k, o `range5_k, o `range3_k, o `range7_k, o `rangeN_k, o `below_k,
    o `rangeNone_k, o `rangeOpt_k,
    o `rangeBind_k, `MojoProofTest.Kernel.kernel22, `MojoProofTest.Kernel.correct23,
    o `entry_k, `MojoProof.Kernels.vmul.correct, `MojoProof.Kernels.vsub.correct]
  let kt ← kindsTable env vsK knames
  let kwant := kindsHeader ++ exp "kinds"
  IO.print kt
  if kt != kwant then
    IO.eprintln s!"self-test failed: expected the kinds table\n{kwant}"
    ok := false
  -- Without a witness, `vadd.correct`'s input premise `m.blocks out = some x` is decided at no
  -- inputs: `unclassified`.
  let kt0 ← kindsTable env #[] #[`MojoProof.Kernels.vadd.correct]
  if kt0 != kindsHeader ++ exp "kinds at no witness" then
    IO.eprintln s!"self-test failed: expected vadd.correct unclassified at no witness, got\n{kt0}"
    ok := false
  -- The axiom check (`axiomsOk`): `ElemSep`'s witness of `vmul.correct` uses no axiom but the
  -- three; `sorryAx` (the axiom of `sorry`) is refused, so a witness through it is no inhabitant.
  let axs ← runMeta env do
    [`MojoProofTest.ElemSep.vmul_sep, ``sorryAx].mapM axiomsOk
  IO.println s!"axiom check (vmul_sep, sorryAx): {axs}"
  if axs != [true, false] then
    IO.eprintln "self-test failed: expected the axiom check [true, false]"
    ok := false
  -- The input premise check (`decidedSome`): block 3 of `ElemSep.memS` made live or dead by a
  -- variable `b` is some for every `b`, and so is `memS`'s; its block 7 is none, and block 3 of a
  -- variable memory `m` is decided at no value of `m`.
  let somes ← runMeta env do
    Meta.withLocalDeclD `b (mkConst ``Bool) fun b => do
    Meta.withLocalDeclD `m (mkConst `MojoProof.Sem.Mem) fun m => do
      let memS := mkConst `MojoProofTest.ElemSep.memS
      let blk (m : Expr) (k : Nat) : Meta.MetaM Expr := do
        return mkApp (← Meta.mkAppM `MojoProof.Sem.Mem.blocks #[m]) (mkNatLit k)
      let live (m : Expr) := Meta.mkAppM `MojoProof.Sem.Mem.setLive #[m, mkNatLit 3, b]
      [← blk (← live memS) 3, ← blk memS 3, ← blk memS 7, ← blk (← live m) 3].mapM decidedSome
  IO.println s!"input premise check (variable flag, memS, absent block, variable memory): {somes}"
  if somes != [true, true, false, false] then
    IO.eprintln "self-test failed: expected the input premise check [true, true, false, false]"
    ok := false
  let ev ← evidenceTable env #[o `premise, o `both, `MojoProofTest.Kernel.vadd_real,
    o `vmul_extra, o `pair, o `ignore_l3, o `false_l3, o `false_in_l3, o `sub_l4, o `fake_l4,
    o `obs_l3, o `lt_l3, o `empty_l3] vs
  let ewant := evidenceHeader ++ exp "evidence"
  IO.print ev
  if ev != ewant then
    IO.eprintln s!"self-test failed: expected the evidence table\n{ewant}"
    ok := false
  -- The entry join: `two_k` is about two functions of the outer program, its kernel and the
  -- function that only returns. A verdict at the second's run only (given here) credits the
  -- second's rows only: the first's evidence row has no level and the witness table names the
  -- second function only.
  let inj : Array (Name × Except String Verdict) :=
    #[(o `inj_w, .ok ⟨#[o `two_k], true, #[(o `two_k, #["if:L3:eq", "L4:round"])],
      "L3Test.Outer.p.prog", "L3Test.Outer.void.fn", "-", true⟩)]
  let jev ← evidenceTable env #[o `two_k] inj
  let jwant := evidenceHeader ++ exp "join evidence"
  let jwt := witnessTable #[o `two_k] inj
  let jwwant := witnessHeader ++ exp "join witnesses"
  IO.print jev
  IO.print jwt
  if jev != jwant || jwt != jwwant then
    IO.eprintln s!"self-test failed: expected the join's evidence\n{jwant}and witnesses\n{jwwant}"
    ok := false
  -- The read check (`readLive`) on `vector_addition`'s output read of thread 0 at `ElemSep.memS`
  -- (block 3 live, 20 bytes), at the block made dead, at an absent block (7) and past the end
  -- (cell 5, bytes 20 to 24).
  let reads ← runMeta env do
    let nat := mkConst ``Nat
    let l ← Meta.mkAppM `MojoProof.LLVM.Program.layout #[mkConst `MojoProof.Kernels.vadd.prog]
    let cell ← Meta.withLocalDeclD `i nat fun i => do
      Meta.mkLambdaFVars #[i] (← Meta.mkAppM ``HMul.hMul #[mkNatLit 4, i])
    let memS := mkConst `MojoProofTest.ElemSep.memS
    let dead ← Meta.mkAppM `MojoProof.Sem.Mem.setLive #[memS, mkNatLit 3, mkConst ``Bool.false]
    let bs ← Meta.mkAppM `MojoProof.Sem.Mem.blocks #[memS]
    let w (out k : Nat) := mkAppN (mkConst `MojoProof.Sym.Elem.word)
      #[l, mkConst `MojoProof.LLVM.FloatTy.float, mkNatLit out, cell, bs, mkNatLit k]
    [(memS, w 3 0), (dead, w 3 0), (memS, w 7 0), (memS, w 3 5)].mapM fun (m, r) => readLive m r
  IO.println s!"read check (live, dead, absent, past the end): {reads}"
  if reads != [true, false, false, false] then
    IO.eprintln "self-test failed: expected the read check [true, false, false, false]"
    ok := false
  -- The interface binding (`bindAt?`): `vector_addition`'s arguments `vadd.args 1 2 3 5` at `L23`
  -- bind the output to block 3, the inputs to blocks 1 and 2 and the count to 5. The output check
  -- (`outputAt`) accepts the read of block 3 at cell `4 k` and refuses an input's block (1),
  -- another block (4) and another offset (`4 k + 4`); then the active elements: element 0 at
  -- count 0 on one thread (`Launch.one`: refused, the kernel stores nothing), element 0 at count 5
  -- on `L23` (accepted), element 5 there (refused: not below the count) and element 6 at count 7
  -- there (refused: past the launch's six threads). The reference check (`refBound`) at
  -- `ElemSep.memS` accepts `x5 + y5` at element 0 and refuses `y5 + y5` (no input's tensors),
  -- `y5 + x5` (swapped), element 1 and `x5 - y5` (another operation); at vector subtraction's
  -- interface it accepts `x5 - y5` and refuses `y5 - x5` (the inputs swapped, the operation not
  -- commutative) and `x5 + y5` (another operation).
  let (bound, outs, refs) ← runMeta env do
    let nat := mkConst ``Nat
    let none' : Option (Nat × Array Nat × Bool) × List Bool × List Bool := (none, [], [])
    let some i := ifaces.head? | return none'
    let some isub := ifaces[2]? | return none'
    let args (n : Nat) : Meta.MetaM Expr := do
      let bv ← Meta.mkAppM ``BitVec.ofNat #[mkNatLit 32, mkNatLit n]
      Meta.mkAppM `MojoProof.Kernels.vadd.args #[mkNatLit 1, mkNatLit 2, mkNatLit 3, bv]
    let vp := mkConst `MojoProof.Kernels.vadd.prog
    let l23 := mkConst `MojoProofTest.Kernel.L23
    let some b ← bindAt? i vp l23 (← args 5) | return none'
    let some b0 ← bindAt? i vp (mkConst `MojoProof.Sem.Launch.one) (← args 0) | return none'
    let some b7 ← bindAt? i vp l23 (← args 7) | return none'
    let some bsub ← bindAt? isub vp l23 (← args 5) | return none'
    let l ← Meta.mkAppM `MojoProof.LLVM.Program.layout #[vp]
    let cell (c : Nat) : Meta.MetaM Expr := Meta.withLocalDeclD `i nat fun i => do
      Meta.mkLambdaFVars #[i]
        (← Meta.mkAppM ``HAdd.hAdd #[← Meta.mkAppM ``HMul.hMul #[mkNatLit 4, i], mkNatLit c])
    let memS := mkConst `MojoProofTest.ElemSep.memS
    let bs ← Meta.mkAppM `MojoProof.Sem.Mem.blocks #[memS]
    let w (out : Nat) (cl : Expr) (k : Nat := 0) := mkAppN (mkConst `MojoProof.Sym.Elem.word)
      #[l, mkConst `MojoProof.LLVM.FloatTy.float, mkNatLit out, cl, bs, mkNatLit k]
    let c0 ← cell 0
    let c4 ← cell 4
    let outs ← [w 3 c0, w 1 c0, w 4 c0, w 3 c4].mapM (outputAt b)
    let act ← [(b0, 0), (b, 0), (b, 5), (b7, 6)].mapM fun (bd, k) => outputAt bd (w 3 c0 k)
    let ref (bd : Binding) (n : Name) : Meta.MetaM Bool := do
      let some r := (env.find? (o n)).bind (·.value?) | return false
      refBound bd memS (w 3 c0) r
    let refs ← [`ref_ok, `ref_yy, `ref_yx, `ref_1, `ref_sub].mapM (ref b)
    let subs ← [`ref_sub, `ref_subyx, `ref_ok].mapM (ref bsub)
    -- A run's binding (`bindOf?`, read at a `Kernel.Obs` term's program, function, launch and
    -- arguments): vadd's kernel is bound; the function that only returns, in the outer program
    -- (vadd's digest), has no interface, so a no-op run, whatever its memory's blocks hold, is
    -- bound to none and its reads are no outputs.
    let run (p f : Expr) := do
      return mkAppN (mkConst `MojoProof.Sem.Kernel.Obs)
        #[nat, p, f, l23, ← args 5, nat, nat, nat, nat, nat]
    let runs := [← run vp (mkConst `MojoProof.Kernels.vadd.fn_0),
      ← run (mkConst (o `p.prog)) (mkConst (o `void.fn))]
    let binds ← runs.mapM fun r => return ((← bindOf? env r).map (·.out)).isSome
    return (some (b.out, b.ins, b.count.isSome), outs ++ act ++ binds, refs ++ subs)
  IO.println s!"interface binding: {bound}; output check (block 3, 1, 4, offset 4; count 0 on \
    one thread, element 0, 5 at count 5 on L23, element 6 at count 7 there), then the binding \
    of vadd's run and of a no-op run: {outs}; reference check (x5 + y5, y5 + y5, y5 + x5, \
    element 1, x5 - y5; at vsub's interface x5 - y5, y5 - x5, x5 + y5): {refs}"
  if bound != some (3, #[1, 2], true) ||
      outs != [true, false, false, false, false, true, false, false, true, false] ||
      refs != [true, false, false, false, false, true, false, false] then
    IO.eprintln "self-test failed: expected the binding (3, [1, 2]) with a count, the output \
      checks [true, false, false, false], the active-element checks [false, true, false, false], \
      vadd's run bound and the no-op run not, and the reference checks [true, false, false, \
      false, false] and [true, false, false]"
    ok := false
  unless ok do return 1
  IO.println ((trim (exp "message")).replace "\n" " ")
  return 0

/-- The four tables' files. -/
def outs : List System.FilePath :=
  ["roadmap/llvm-ir/programs.tsv", "roadmap/llvm-ir/witnesses.tsv",
    "roadmap/llvm-ir/evidence.tsv", "roadmap/llvm-ir/kinds.tsv"]

/-- `--self-test`, `--check`, or with no argument writes the tables (the module docstring). -/
unsafe def main (args : List String) : IO UInt32 := do
  initSearchPath (← findSysroot)
  enableInitializersExecution
  if args == ["--self-test"] then return ← runSelfTest
  if args != [] && args != ["--check"] then
    IO.eprintln "usage: lake env lean --run scripts/L3Programs.lean [--check | --self-test]"
    return 2
  let mods := (← modulesIn "MojoProof") ++ (← modulesIn "MojoProofTest")
  let env ← importModules (mods.map ({ module := · })) {} (trustLevel := 1024) (loadExts := true)
  let set := mods.foldl NameSet.insert {}
  let names ← theorems env set
  let vs ← verdicts env set
  let evNames := resolveAll env ((← cardNamesAt ["L3", "L4"]).map String.toName)
  let texts := [← table env names, witnessTable (names ++ evNames) vs,
    ← evidenceTable env evNames vs, ← kindsTable env vs names]
  if args == ["--check"] then
    let mut ok := true
    for (out, text) in outs.zip texts do
      let old ← if ← out.pathExists then IO.FS.readFile out else pure ""
      if old != text then
        IO.eprintln s!"{out} is stale: run `lake env lean --run scripts/L3Programs.lean`"
        IO.eprint text
        ok := false
      else
        IO.println s!"{out} is current ({(text.splitOn "\n").length - 2} rows)"
    return if ok then 0 else 1
  for (out, text) in outs.zip texts do
    IO.FS.writeFile out text
    IO.println s!"wrote {out} ({(text.splitOn "\n").length - 2} rows)"
  return 0
