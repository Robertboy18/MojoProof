import MojoProof.Kernels.FootPart
import MojoProof.Kernels.FootReq
import MojoProof.Sym.Rollback
import FloatLib.Floats.Formats.BinaryInterchange.Arithmetic.SignedSemantics.Commutation

/-!
# The sum of two buffers at a required block, at every float format

Triton's elementwise adds of two vectors (`%0`, `%1`) into a third (`%2`) at a count `%3` load
each element as a word, `bitcast` it to the format's float, add with one `fadd` at the format and
store the sum's `bitcast` back: at every format, the facts about one path and the kernel theorem
are one statement, the format, the word width, the element's bytes and the `fadd`'s oracle number
its parameters.

* `mojo_add_parts n := paths, P, fn, ft, w, b, key, C, e, u, v` (a command): the theorem `n` that
  each path of `paths` of kernel `fn` of program `P` is a `Ret` to `Elem` after one more thread or
  one the run parts from (`Kernel.Parts`), at each thread of a launch of blocks of `C = 2 ^ e`
  threads, for the bytes `Elem.map2` of `Model.add` at `u` and `v` (`x` and `y` in either order)
  at the float type `ft`, the words of `w` bits and `b` bytes of the elements and the oracle
  number `key`: the premise of `Kernel.rets_of_bufs` at one thread, by `mojo_part` and
  `Elem.map2`'s first case. The statement is the one each file proved by hand. An order `u`, `v`
  other than the `fadd`'s of the one store that may write `%2`'s buffer on `paths` is refused
  first, naming its block (`Kernel.addOrderMsg`); one such store at two or more orders, or two or
  more such stores, are named in a note (`Kernel.addNote`).
* `Kernel.Foot.sound_add`: for every program, kernel and footprint of its paths at a required block
  of `C` threads, `C` dividing `2 ^ 31` (`Kernel.Foot.req_shape`), whose buffers are the two inputs
  and the output of `%3` elements of `b` bytes, the kernel theorem against TorchLean's `x + y` when
  the kernel stores `x + y` or `y + x` (`mojo_add_parts` at `x`, `y` or `y`, `x`):
  `Kernel.sound_ptrs_add` at `Kernel.rets_of_bufs`, each element's `y + x` the `x + y` by FloatLib's
  `Model.add_comm_of_not_isNaN` at the format.

The instances are the commands and kernel theorems at tests/triton/vadd_b128.ll
(MojoProofTest/TritonFoot.lean) and at the adds with `other` of tests/triton/vadd_other_f32.ll,
vadd_other_f16.ll and vadd_other_bf16.ll (MojoProofTest/TritonOther.lean). Nothing here is
trusted.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem FloatLib.Floats.Formats.BinaryInterchange

/-- **`mojo_add_parts n := paths, P, fn, ft, w, b, key, C, e, u, v`**: the theorem `n` (with the
docstring given) that for every valid launch with one dimension, blocks of `C` threads and at
most `2 ^ 31` threads, distinct blocks `xa`, `xb`, `xo`, count `xn ≤ N` below `2 ^ 31`, vectors
`x`, `y` of `N` floats of type `ft`, thread `k` of the launch, context of program `P` with thread
`k`'s registers, identity and oracle `ω k`, memories `m₀`, `m` and frame of kernel `fn` whose `%0`
to `%2` point to `xa`, `xb`, `xo` and whose `%3` is `xn`, on which `xa`, `xb` are read-only and
`xo` a writable buffer of `xn` elements of `b` bytes, `b`-aligned, each with its address plus
`xn * b` at most `2 ^` the width of space 1's pointers, `xa`, `xb` hold `x`, `y` as the words of
`w` bits of their floats, and `m` of `Elem` after `k` threads from `m₀` for the bytes
`Elem.map2` of `Model.add` at `u`, `v` and the oracle number `key`: each path of `paths` is a
`Ret` to `Elem` after `k + 1` threads or one the run parts from (`Kernel.Parts`). The proof:
the thread's index `ctaid.x * 2 ^ e + tid.x` is `k` (`Launch.oneDim_thread`, `C = 2 ^ e`),
`mojo_part`, then the stored bytes by `Valuation.into_k` and `Elem.map2`'s first case. The
statement's bound names are those written (`u` and `v` name two of them: `x`, `y` in either order),
its hypotheses' names hygienic. Before the theorem, `u`, `v` are checked against the one store
that may write `%2`'s buffer on `paths`, when it stores the `bitcast` of an `fadd` of elements
loaded from `%0` (`x`) and `%1` (`y`): another order is refused with the store's block and order
(`Kernel.addOrderMsg`), not left to the proof. When the one store is recognized at two or more
orders on `paths`, or two or more stores may write it, a note names the site and its orders, or
the sites (`Kernel.addNote`), and no order is refused. -/
syntax (name := mojoAddParts) (docComment)? "mojo_add_parts " ident " := " term ", " term ", "
  term ", " term ", " num ", " num ", " term ", " num ", " num ", " ident ", " ident : command

/-- The instruction that defines local `r` of `fn`, with its block's label: the first in the
blocks' order. -/
def Kernel.defOf (fn : Func) (r : Nat) : Option (Nat × Inst) :=
  fn.blocks.findSome? fun blk => blk.stmts.findSome? fun s =>
    if s.res == some r then some (blk.label, s.inst) else none

/-- The parameter whose buffer pointer local `g` of `fn` addresses: `g` when it is a parameter's
name (the pointer itself), else the base of the `getelementptr` that defines `g` when that is a
parameter's name. `none` for any other definition. -/
def Kernel.bufOf (fn : Func) (g : Nat) : Option Nat :=
  if fn.params.any (·.name == some g) then some g else
  match Kernel.defOf fn g with
  | some (_, .gep _ _ (.mk _ (.loc q)) _) =>
    if fn.params.any (·.name == some q) then some q else none
  | _ => none

/-- The block before `lbl` on the block labels `bs`, when `lbl` is on `bs` exactly once and not
first: the predecessor a `phi` of `lbl` reads on `bs` (LangRef's "'phi' Instruction"). -/
def Kernel.predOn (bs : List Nat) (lbl : Nat) : Option Nat :=
  if bs.count lbl == 1 then ((bs.zip bs.tail).find? (·.2 == lbl)).map (·.1) else none

/-- The parameter whose buffer local `r` of `fn` is loaded from on the block labels `bs`, read on
the syntax within `fuel` steps: through `bitcast`s, at a `phi` the incoming value of its block's
predecessor on `bs` (`Kernel.predOn`), at a `load` the buffer of its pointer (`Kernel.bufOf`).
`none` where the chain is none of these: a constant, a `phi` of a block not on `bs` once, a load
of a pointer `Kernel.bufOf` does not read. -/
def Kernel.loadedOn (fn : Func) (bs : List Nat) : Nat → Nat → Option Nat
  | 0, _ => none
  | fuel + 1, r => match Kernel.defOf fn r with
    | some (_, .cast .bitcast (.mk _ (.loc a)) _) => Kernel.loadedOn fn bs fuel a
    | some (lbl, .phi _ inc) => do
      match inc.find? (·.2 == (← Kernel.predOn bs lbl)) with
      | some (.loc a, _) => Kernel.loadedOn fn bs fuel a
      | _ => none
    | some (_, .load _ _ (.mk _ (.loc g)) _) => Kernel.bufOf fn g
    | _ => none

/-- A necessary test for the block labels `bs` to be consecutive blocks of a run of `fn`, from any
block, labels repeating or not: `false` when a conditional branch of a block of `bs` to the next
one decides its condition one way and a later one the other way, no block from the first's next
to the later one defining the condition (a local keeps its value until its instruction runs
again: a `phi` of a block between gives a new one), else `true`. It reads no condition's value:
the true edge of `br i1 false` passes. -/
def Kernel.feasible (fn : Func) (bs : List Nat) : Bool :=
  ((bs.zip bs.tail).foldl (init := some ([] : List (Nat × Bool))) fun known? (a, b) => do
    let known ← known?
    match fn.blocks.find? (·.label == a) with
    | none => pure known
    | some blk =>
      let known := known.filter fun (c, _) => !blk.stmts.any (·.res == some c)
      match blk.term with
      | .condBr (.loc c) t f =>
        if t == f then pure known
        else if b == t then if known.contains (c, false) then none else pure ((c, true) :: known)
        else if b == f then if known.contains (c, true) then none else pure ((c, false) :: known)
        else pure known
      | _ => pure known).isSome

/-- The stores of `fn` in the blocks of `bs` that may write `%2`'s buffer, in order, each with its
site (its block's label and its index in the block's statements): each store except those into
`%0`'s or `%1`'s buffer (`Kernel.bufOf`), the two the theorem separates from `%2`'s (`hne`), so a
store into another parameter's buffer or one whose buffer `Kernel.bufOf` does not read (through a
global or a constant) is one. With each site, the parameters whose
elements the `fadd` adds, its first operand's first, when it stores into `%2`'s buffer the
`bitcast` of an `fadd` of elements loaded from parameters' buffers on `bs` (`Kernel.loadedOn`, 8
steps), else `none`. -/
def Kernel.storesOn (fn : Func) (bs : List Nat) : List ((Nat × Nat) × Option (Nat × Nat)) :=
  bs.flatMap fun lbl => ((fn.blocks.find? (·.label == lbl)).map (·.stmts.toList)).getD []
    |>.zipIdx.filterMap fun (s, i) => match s.inst with
    | .store _ (.mk _ v) (.mk _ p) _ =>
      let buf := match p with | .loc g => Kernel.bufOf fn g | _ => none
      if buf == some 0 || buf == some 1 then none else
      some <| ((lbl, i), if buf != some 2 then none else match v with
      | .loc w => match Kernel.defOf fn w with
        | some (_, .cast .bitcast (.mk _ (.loc r)) _) => match Kernel.defOf fn r with
          | some (_, .fbin .fadd _ _ (.loc a) (.loc b)) => do
            pure (← Kernel.loadedOn fn bs 8 a, ← Kernel.loadedOn fn bs 8 b)
          | _ => none
        | _ => none
      | _ => none)
    | _ => none

/-- The stores of `fn` that may write `%2`'s buffer on the block labels `bss` that
`Kernel.feasible` passes (`Kernel.storesOn` at each), by site in the order first reached: each
site once (on two paths, or twice on a path whose labels repeat, it is one store), with each
order recognized there on those paths once, in the order first reached. -/
def Kernel.addStores (fn : Func) (bss : List (List Nat)) :
    List ((Nat × Nat) × List (Option (Nat × Nat))) :=
  let ss := ((bss.filter (Kernel.feasible fn)).flatMap (Kernel.storesOn fn)).eraseDups
  (ss.map (·.1)).eraseDups.map fun t =>
    (t, ss.filterMap fun (t', o) => if t' == t then some o else none)

/-- The store of `fn` the block labels `bss` of the command's paths reach: the one store that may
write `%2`'s buffer there (`Kernel.addStores`), with its block's label and order, when it is
recognized at one order on every path that reaches it, else `none` (no store, two or more, or one
not recognized or recognized at two orders). The theorem's `Elem` is about `%2`'s block, which no
other store writes. -/
def Kernel.addStored (fn : Func) (bss : List (List Nat)) : Option (Nat × Nat × Nat) :=
  match Kernel.addStores fn bss with
  | [((lbl, _), [some (a, b)])] => some (lbl, a, b)
  | _ => none

/-- The name `mojo_add_parts` gives the element of parameter `j`'s buffer: `"x"` for `%0`, `"y"`
for `%1`, else `"%j"`. -/
def Kernel.addName (j : Nat) : String := if j == 0 then "x" else if j == 1 then "y" else s!"%{j}"

/-- `mojo_add_parts`' check of the operand order `u`, `v` (`"x"` and `"y"` the elements of `%0`
and `%1`) against the store of `fn` the block labels `bss` reach (`Kernel.addStored`): the error
naming the store's block and its order when they differ, else `""` (also when `Kernel.addStored`
gives `none`). -/
def Kernel.addOrderMsg (fn : Func) (bss : List (List Nat)) (u v : String) : String :=
  match Kernel.addStored fn bss with
  | some (lbl, a, b) =>
    if Kernel.addName a == u && Kernel.addName b == v then ""
    else s!"mojo_add_parts: the store at block {lbl} stores {Kernel.addName a} + \
      {Kernel.addName b} (the fadd of the elements loaded from %{a} and %{b}), not {u} + {v}"
  | none => ""

/-- `mojo_add_parts`' note when the block labels `bss` reach one store that may write `%2`'s
buffer at two or more orders (`Kernel.addStores`: `x + y` on one path and `y + x` on another, say,
or one not recognized), naming its site and each order; when they reach two or more such stores,
naming each site; else `""`. The command logs it and attempts the theorem: the order check names
no store then (`Kernel.addOrderMsg` is `""`). -/
def Kernel.addNote (fn : Func) (bss : List (List Nat)) : String :=
  match Kernel.addStores fn bss with
  | [((l, i), os@(_ :: _ :: _))] =>
    let ords := os.map fun
      | some (a, b) => s!"{Kernel.addName a} + {Kernel.addName b}"
      | none => "a value not recognized"
    s!"mojo_add_parts: the store at block {l} statement {i}, the one that may write %2's buffer \
      on the paths, stores {", ".intercalate ords} on different paths: the operand order is not \
      checked"
  | ss@(_ :: _ :: _) =>
    s!"mojo_add_parts: {ss.length} stores may write %2's buffer on the paths, at \
      {", ".intercalate (ss.map fun ((l, i), _) => s!"block {l} statement {i}")}: the operand \
      order is not checked"
  | _ => ""

open Lean Elab Command Meta in
/-- The theorem `mojo_add_parts` states and proves (its expansion, `elabMojoAddParts`). -/
def mojoAddPartsThm : Macro
  | `($[$doc?:docComment]? mojo_add_parts $n := $paths, $P, $fn, $ft, $w, $b, $key, $C, $e, $u,
      $v) => do
    -- The statement's bound names are the written statements' (no macro scope, `u` and `v` name
    -- two of them); its hypotheses' names are hygienic.
    let [N, x, y, L, xa, xb, xo, xn, k, c, ω, m₀, m, f, i, blk, p] :=
      [`N, `x, `y, `L, `xa, `xb, `xo, `xn, `k, `c, `ω, `m₀, `m, `f, `i, `blk, `p].map Lean.mkIdent
      | Lean.Macro.throwUnsupported
    `($[$doc?:docComment]? theorem $n {$N : Nat}
        {$x $y : TorchLean.Tensor (Model (FloatTy.fmt $ft)) [$N]} {$L : Launch} (hL : ($L).Valid)
        (hg : ($L).grid .y = 1 ∧ ($L).grid .z = 1)
        (hb : ($L).block .y = 1 ∧ ($L).block .z = 1) (hB : ($L).block .x = $C)
        (hvol : volume ($L).grid * volume ($L).block ≤ 2 ^ 31) {$xa $xb $xo $xn : Nat}
        (hne : $xa ≠ $xb ∧ $xa ≠ $xo ∧ $xb ≠ $xo) (hnN : $xn ≤ $N) (h31 : $xn < 2 ^ 31)
        {$k : Nat} (hk : $k < volume ($L).grid * volume ($L).block)
        {$c : Ctx} (hcp : ($c).prog = $P) (hce : ($c).env = ($L).env $k)
        (hcw : ($c).who = ⟨$k, $k / volume ($L).block⟩) {$ω : Nat → Nat → Nat}
        (hco : ($c).oracle = $ω $k) {$m₀ $m : Mem} {$f : Frame} (hf : ($f).fn = $fn)
        (hr0 : ($f).regs 0 = some (.ptr ⟨$xa, 0⟩)) (hr1 : ($f).regs 1 = some (.ptr ⟨$xb, 0⟩))
        (hr2 : ($f).regs 2 = some (.ptr ⟨$xo, 0⟩))
        (hr3 : ($f).regs 3 = some (.bits 32 (BitVec.ofNat 32 $xn)))
        (hA : ($m).Buffer $xa ($xn * $b) $b false) (hB' : ($m).Buffer $xb ($xn * $b) $b false)
        (hO : ($m).Buffer $xo ($xn * $b) $b true)
        (hx : ($m).Holds ($P).layout $xa (.int $w) (Val.ofFloat $ft)
          (rowMajor ($P).layout (.int $w) 0) $x)
        (hy : ($m).Holds ($P).layout $xb (.int $w) (Val.ofFloat $ft)
          (rowMajor ($P).layout (.int $w) 0) $y)
        (hGa : ∃ $blk:ident, ($m).blocks $xa = some $blk ∧
          ($blk).addr + $xn * $b ≤ 2 ^ (($P).layout.ptr 1).1)
        (hGb : ∃ $blk:ident, ($m).blocks $xb = some $blk ∧
          ($blk).addr + $xn * $b ≤ 2 ^ (($P).layout.ptr 1).1)
        (hGo : ∃ $blk:ident, ($m).blocks $xo = some $blk ∧
          ($blk).addr + $xn * $b ≤ 2 ^ (($P).layout.ptr 1).1)
        (hE : Elem $m₀ $xo $b (fun $i => $b * $i)
          (Elem.map2 ($P).layout $ft Model.add (fun $k => $ω $k $key / 3) $u $v $xn) $k $m) :
        ∀ $p:ident ∈ $paths, Ret (Valuation.entry $c 0 $m $f)
          (Elem $m₀ $xo $b (fun $i => $b * $i)
            (Elem.map2 ($P).layout $ft Model.add (fun $k => $ω $k $key / 3) $u $v $xn)
            ($k + 1)) $p ∨
          Kernel.Parts false (Valuation.entry $c 0 $m $f) $p := by
        obtain ⟨hidx, htid⟩ := Launch.oneDim_thread hL hg hb hB hk
        have hi : (($L).env $k).sreg .ctaid .x * 2 ^ $e + (($L).env $k).sreg .tid .x = $k := by
          omega
        mojo_part
        simp only [Valuation.into_k, Valuation.entry, hco, hi]
        unfold Elem.map2
        rw [dite_eq_left ⟨by omega, by omega⟩]
        rfl)
  | _ => Lean.Macro.throwUnsupported

open Lean Elab Command Meta in
/-- `mojo_add_parts`: the operand order `u`, `v` checked against the kernel's store first
(`Kernel.addOrderMsg` at the evaluated `fn` and the block labels of the evaluated `paths`), an error
naming the store when they differ, else the theorem (`mojoAddPartsThm`), after a logged note
naming the site and its orders when the one store that may write `%2`'s buffer is recognized at
two or more, or the sites when two or more stores may write it (`Kernel.addNote`). A refusal (the
theorem's proof failing among them) restores the environment from before the command
(`rollback`): it adds nothing. -/
@[command_elab mojoAddParts] unsafe def elabMojoAddParts : CommandElab := fun stx => rollback do
  let `($[$_:docComment]? mojo_add_parts $_ := $paths, $_, $fn, $_, $_, $_, $_, $_, $_, $u,
      $v) := stx
    | throwUnsupportedSyntax
  let (f, bss) ← liftTermElabM do
    let e ← Term.elabTermEnsuringType fn (mkConst ``Func)
    let ls ← `(List.map (List.map Prod.fst) $paths)
    let lt := mkApp (mkConst ``List [0]) (mkApp (mkConst ``List [0]) (mkConst ``Nat))
    let el ← Term.elabTermEnsuringType ls lt
    Term.synthesizeSyntheticMVarsNoPostponing
    pure (← evalExpr Func (mkConst ``Func) (← instantiateMVars e),
      ← evalExpr (List (List Nat)) lt (← instantiateMVars el))
  let note := Kernel.addNote f bss
  unless note.isEmpty do logInfo note
  let msg := Kernel.addOrderMsg f bss u.getId.toString v.getId.toString
  unless msg.isEmpty do throwError msg
  elabCommand (← liftMacroM (mojoAddPartsThm stx))

/-- **The kernel theorem of a store of the sum of two buffers, against TorchLean's `x + y`, at a
required block**: for every program `P`, kernel `fn`, footprint `F` that `Kernel.footOf P fn
fpaths` gives, float type `ft` with words of `w` bits, element bytes `b`, paths `paths`, oracle
number `key` and block size `C` dividing `2 ^ 31`, under the facts of the kernel each instance
checks by evaluation:
* the launch check reads the block `(C, 1, 1)` and the stride is `C` (`hs`, `ha`, `hm`, `hv`,
  `hd`, `hC`, `Kernel.Foot.req_shape`'s premises);
* `F`'s buffers are, in some order (`List.Perm`), `%0`, `%1` read-only and `%2` written, each of
  `%3` elements of `b` bytes, `b`-aligned, in space 1 (`hbufs`), and `%0` to `%2` are pointer
  parameters (`hq`);
* a float of `ft` is stored in `b` bytes and has a word's size (`hst`, `hsz`, `hw`);
* `paths` cover the entry (`hcov`) and pass the tree check (`ht`), each parameter `j` is named
  `%j` (`hn`) and none is `byval` (`hbv`), `fn` passes its check (`hchk`), the module has no
  globals (`hglob`), every dynamic shared size is placeable (`hsh`), `fn` is `P`'s entry
  (`hfn`) and a pointer's struct `{ ptr, {} }` has a codec (`hcod`);
* each path of `paths` is a `Ret` to `Elem` after one more thread, or one the run parts from, for
  the bytes `Elem.map2` of `Model.add` at `l` and `r` (`hpart`, `mojo_add_parts`' statement at
  `l`, `r` and blocks of `C` threads), the `fadd`'s operands `x`, `y` in either order (`hlr`, by
  `rfl`):

then for every count `N`, vectors `x`, `y` of `N` floats of `ft`, launch `L` that passes `F`'s
launch test with at least `N` threads, blocks `xa` (`x`), `xb` (`y`), `xo`, last two arguments
`v₄`, `v₅`, memory `m` of `F`'s caller's side (`Kernel.Foot.Pre`) whose blocks `xa` and `xb`
hold `x` and `y` row-major (`Mem.Holds` at `.fp ft`), no NaN in `x + y` and every oracle `ω`,
the kernel is sound at every address choice and `ω` (`Kernel.Sound`) for the observation of
block `xo` as a tensor at the offsets `b * i`, the observed tensor TorchLean's sum of the tensors
`m` holds in blocks `xa` and `xb`. By `Kernel.sound_ptrs_add` at `Kernel.rets_of_bufs`, the
buffers from `Kernel.Foot.Pre.buffer`, the start from `Kernel.Foot.Pre.start`, and each element's
`l + r` the `x + y`, at `y + x` by FloatLib's `Model.add_comm_of_not_isNaN` at `ft.fmt`, no summand
being a NaN where the sum is none (`Model.isNaN_add_of_isNaN`). -/
theorem Kernel.Foot.sound_add {P : Program} {fn : Func}
    {fpaths paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {ft : FloatTy}
    {w b key C : Nat} {s : String} (hF : Kernel.footOf P fn fpaths = some F)
    (hcov : coversEntry P fn paths = true) {N : Nat}
    {x y l r : TorchLean.Tensor (Model ft.fmt) [N]}
    (hpart : ∀ {L : Launch}, L.Valid → (L.grid .y = 1 ∧ L.grid .z = 1) →
      (L.block .y = 1 ∧ L.block .z = 1) → L.block .x = C →
      volume L.grid * volume L.block ≤ 2 ^ 31 → ∀ {xa xb xo xn : Nat},
      (xa ≠ xb ∧ xa ≠ xo ∧ xb ≠ xo) → xn ≤ N → xn < 2 ^ 31 → ∀ {k : Nat},
      k < volume L.grid * volume L.block → ∀ {c : Ctx}, c.prog = P → c.env = L.env k →
      c.who = ⟨k, k / volume L.block⟩ → ∀ {ω : Nat → Nat → Nat}, c.oracle = ω k →
      ∀ {m₀ m : Mem} {f : Frame}, f.fn = fn → f.regs 0 = some (.ptr ⟨xa, 0⟩) →
      f.regs 1 = some (.ptr ⟨xb, 0⟩) → f.regs 2 = some (.ptr ⟨xo, 0⟩) →
      f.regs 3 = some (.bits 32 (BitVec.ofNat 32 xn)) →
      m.Buffer xa (xn * b) b false → m.Buffer xb (xn * b) b false → m.Buffer xo (xn * b) b true →
      m.Holds P.layout xa (.int w) (Val.ofFloat ft) (rowMajor P.layout (.int w) 0) x →
      m.Holds P.layout xb (.int w) (Val.ofFloat ft) (rowMajor P.layout (.int w) 0) y →
      (∃ blk, m.blocks xa = some blk ∧ blk.addr + xn * b ≤ 2 ^ (P.layout.ptr 1).1) →
      (∃ blk, m.blocks xb = some blk ∧ blk.addr + xn * b ≤ 2 ^ (P.layout.ptr 1).1) →
      (∃ blk, m.blocks xo = some blk ∧ blk.addr + xn * b ≤ 2 ^ (P.layout.ptr 1).1) →
      Elem m₀ xo b (fun i => b * i)
        (Elem.map2 P.layout ft Model.add (fun k => ω k key / 3) l r xn) k m →
      ∀ p ∈ paths, Ret (Valuation.entry c 0 m f)
        (Elem m₀ xo b (fun i => b * i)
          (Elem.map2 P.layout ft Model.add (fun k => ω k key / 3) l r xn) (k + 1)) p ∨
        Kernel.Parts false (Valuation.entry c 0 m f) p)
    {L : Launch} (hL : F.launch L = true) (hN : N ≤ volume L.grid * volume L.block)
    {xa xb xo : Nat} {v₄ v₅ : Val} {m : Mem}
    (hP : F.Pre fn P.layout
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m)
    (hx : m.Holds P.layout xa (.fp ft) (Val.ofFloat ft) (rowMajor P.layout (.fp ft) 0) x)
    (hy : m.Holds P.layout xb (.fp ft) (Val.ofFloat ft) (rowMajor P.layout (.fp ft) 0) y)
    (hnan : ∀ i, (x i + y i).isNaN = false) (ω : Nat → Nat → Nat)
    (hs : Kernel.fnStride fn = some C := by decide +kernel)
    (ha : fn.annots P.module = .ok [] := by rfl)
    (hm : fn.strAttr P.module "nvvm.maxntid" = none := by rfl)
    (hv : fn.strAttr P.module "nvvm.reqntid" = some s := by rfl)
    (hd : ntidDims s = some (C, 1, 1) := by decide +kernel) (hC : C ∣ 2 ^ 31 := by decide)
    (hbufs : F.bufs.Perm [⟨0, .mul (.word 3) (.const b), b, true, false, 1, false, none⟩,
      ⟨1, .mul (.word 3) (.const b), b, true, false, 1, false, none⟩,
      ⟨2, .mul (.word 3) (.const b), b, false, true, 1, false, none⟩] := by decide +kernel)
    (hq : ∀ i, i < 3 → (fn.params[i]?.map Param.pointer) = some true := by decide +kernel)
    (hst : P.layout.stored (.fp ft) = b := by decide +kernel)
    (hsz : P.layout.size (.int ft.fmt.bitWidth) = P.layout.size (.fp ft) := by decide +kernel)
    (hw : ft.fmt.bitWidth = w := by decide +kernel)
    (ht : Kernel.treeOk paths = true := by decide +kernel)
    (hn : (List.range fn.params.length).all
      (fun j => (fn.params[j]?.bind Param.name) == some j) = true := by decide +kernel)
    (hbv : ∀ p ∈ fn.params, p.byval? = none := by decide +kernel)
    (hchk : (fn.check P.module).toBool = true := by decide +kernel)
    (hglob : P.module.globals.toList = [] := by rfl)
    (hsh : ∀ d, sharedFits P.layout P.module.globals.toList d = true := by exact fun _ => rfl)
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hcod : P.layout.Codec (.struct [.ptr 0, .struct []]) fun p => .agg [.ptr p, .agg []] := by
      exact Layout.Codec.ptrArg _ 0 (by decide +kernel) (by decide +kernel) rfl rfl rfl)
    (hlr : l = x ∧ r = y ∨ l = y ∧ r = x := by
      first | exact .inl ⟨rfl, rfl⟩ | exact .inr ⟨rfl, rfl⟩) :
    Kernel.Sound P fn L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m
      (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor P.layout xo (.fp ft) (Val.ofFloat ft)
        (fun i : TorchLean.Shape.Coord [N] => b * i.1.val))
      (fun t => ∃ u v, m.tensor P.layout xa (.fp ft) (Val.ofFloat ft)
          (rowMajor P.layout (.fp ft) 0) = some u ∧
        m.tensor P.layout xb (.fp ft) (Val.ofFloat ft) (rowMajor P.layout (.fp ft) 0) = some v ∧
          t = u + v) := by
  replace hw : ft.fmt.bitWidth = w := hw
  replace hst : P.layout.stored (.fp ft) = b := hst
  replace hglob : P.module.globals.toList = [] := hglob
  replace hbufs : F.bufs.Perm [⟨0, .mul (.word 3) (.const b), b, true, false, 1, false, none⟩,
      ⟨1, .mul (.word 3) (.const b), b, true, false, 1, false, none⟩,
      ⟨2, .mul (.word 3) (.const b), b, false, true, 1, false, none⟩] := hbufs
  replace hq : ∀ i, i < 3 → (fn.params[i]?.map Param.pointer) = some true := hq
  replace hn : (List.range fn.params.length).all
      (fun j => (fn.params[j]?.bind Param.name) == some j) = true := hn
  replace hchk : (fn.check P.module).toBool = true := hchk
  replace hlr : l = x ∧ r = y ∨ l = y ∧ r = x := hlr
  subst hw
  obtain ⟨hL', hg, hb, hB, hvol⟩ := Kernel.Foot.req_shape hF hL hs ha hm hv hd hC
  have h31 : N < 2 ^ 31 := by have := Nat.pos_of_dvd_of_pos hC (by decide); omega
  generalize hargs : [Val.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄,
    v₅] = args at hP ⊢
  have harg : ∀ i c, i < 3 → args[i]? = some (.ptr ⟨c, 0⟩) →
      Kernel.argBlock fn args i = some c := by
    intro i c hi hc
    have h := hq i hi
    unfold Kernel.argBlock
    cases hp : fn.params[i]? with
    | none => simp [hp] at h
    | some q => simp only [hp, Option.map_some, Option.some.injEq] at h; simp [hc, h]
  have hext : (Kernel.Extent.mul (.word 3) (.const b)).eval args = N * b := by
    subst hargs
    simp only [Kernel.Extent.eval, Kernel.wordArg, List.getElem?_cons_succ,
      List.getElem?_cons_zero, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (show N < 2 ^ 32 by omega)]
  have hbuf : ∀ (i : Nat) (r wr : Bool) (c : Nat),
      (⟨i, .mul (.word 3) (.const b), b, r, wr, 1, false, none⟩ : Kernel.FootBuf) ∈ F.bufs →
      Kernel.argBlock fn args i = some c →
      m.Buffer c (N * b) b wr ∧
        ∃ blk, m.blocks c = some blk ∧ blk.addr + N * b ≤ 2 ^ (P.layout.ptr 1).1 := by
    intro i r wr c he hc
    have h := Kernel.Foot.Pre.buffer hP he hc
    simp only [hext] at h
    exact ⟨h.1, h.2 (by trivial)⟩
  have ha0 := harg 0 xa (by decide) (by rw [← hargs]; rfl)
  have ha1 := harg 1 xb (by decide) (by rw [← hargs]; rfl)
  have ha2 := harg 2 xo (by decide) (by rw [← hargs]; rfl)
  obtain ⟨hA, hGa⟩ := hbuf 0 true false xa (hbufs.mem_iff.2 (by simp)) ha0
  obtain ⟨hB', hGb⟩ := hbuf 1 true false xb (hbufs.mem_iff.2 (by simp)) ha1
  obtain ⟨hO, hGo⟩ := hbuf 2 false true xo (hbufs.mem_iff.2 (by simp)) ha2
  have hne : xa ≠ xb ∧ xa ≠ xo ∧ xb ≠ xo := by
    have hap := (hbufs.map fun e => Kernel.argBlock fn args e.param).nodup_iff.1 hP.apart
    simp only [List.map_cons, List.map_nil, ha0, ha1, ha2] at hap
    simp [List.nodup_cons] at hap
    omega
  have H : Kernel.Rets P fn L args m xo b (fun i => b * i)
      (Elem.map2 P.layout ft Model.add (fun k => ω k key / 3) l r N) paths ω :=
    Kernel.rets_of_bufs ht hne.2.1 hne.2.2 hA hB' hO ((Mem.Holds.int_iff_fp hsz).2 hx)
      ((Mem.Holds.int_iff_fp hsz).2 hy) hGa hGb hGo
      fun _ hk _ hcp hce hcw hco _ _ _ hf hr hA' hB'' hO' hx' hy' hGa' hGb' hGo' hE =>
        hpart hL' hg hb hB (by omega) hne (Nat.le_refl N) h31 hk hcp hce hcw hco hf
          (hr 0 _ (by rw [← hargs]; rfl)) (hr 1 _ (by rw [← hargs]; rfl))
          (hr 2 _ (by rw [← hargs]; rfl)) (hr 3 _ (by rw [← hargs]; rfl)) hA' hB'' hO' hx' hy'
          hGa' hGb' hGo' hE
  -- The store's `l + r` is `x + y` at each element: at `y + x`, a NaN summand would make `x + y`
  -- a NaN.
  have hc : ∀ i, l i + r i = x i + y i := by
    intro i
    obtain ⟨hl, hr⟩ | ⟨hl, hr⟩ := hlr <;> rw [hl, hr]
    exact Model.add_comm_of_not_isNaN (y i) (x i) fun h => Bool.false_ne_true
      ((hnan i).symm.trans (Model.isNaN_add_of_isNaN (x := x i) (y := y i) (.inl h.2)))
  have hck : fn.check P.module = .ok () := by
    revert hchk
    cases fn.check P.module with
    | ok u => intro _; rfl
    | error _ => intro h; cases h
  obtain ⟨blk, hblk, -, -, -, -, hsb, -⟩ := hO
  have hS := Kernel.sound_ptrs_add (T := .struct [.ptr 0, .struct []]) (z := .agg []) hcov
    (fun j p h => by
      have := List.all_eq_true.1 hn j (List.mem_range.2 (List.getElem?_eq_some_iff.1 h).1)
      rw [h] at this
      simpa using this) hbv hcod hP (o := xo)
    ⟨⟨2, .mul (.word 3) (.const b), b, false, true, 1, false, none⟩, hbufs.mem_iff.2 (by simp),
      ha2⟩
    (fun ch => Kernel.Foot.Pre.start hF hL hP hck
      (fun g hg => by rw [hglob] at hg; cases hg) ch ω hfn (hsh _))
    (ft := ft) (cell := fun i => b * i) (by rw [hst]; exact apart_mul b) (x := l) (y := r)
    (oc := fun k => ω k key / 3) ⟨blk, hblk, fun i hi => by
      rw [hst]
      show b * i + b ≤ blk.size
      have := Nat.mul_le_mul_left b (show i + 1 ≤ N from hi)
      rw [Nat.mul_succ] at this
      have := Nat.mul_comm N b
      omega⟩ hN (fun i => by rw [hc i]; exact hnan i) (by rw [hst]; exact H) hfn
  have hS' := hS.map (f := some) (R' := fun t => ∃ u v,
      m.tensor P.layout xa (.fp ft) (Val.ofFloat ft) (rowMajor P.layout (.fp ft) 0) = some u ∧
      m.tensor P.layout xb (.fp ft) (Val.ofFloat ft) (rowMajor P.layout (.fp ft) 0) = some v ∧
        t = u + v)
    fun t ht => ⟨t, rfl, x, y, Mem.tensor_eq (Layout.Codec.float _ _) hx,
      Mem.tensor_eq (Layout.Codec.float _ _) hy, ht.trans (TorchLean.Tensor.ext fun i => by
        rw [TorchLean.Tensor.add_apply, TorchLean.Tensor.add_apply]; exact hc i)⟩
  simpa only [Option.bind_fun_some] using hS'

end MojoProof.Sym
