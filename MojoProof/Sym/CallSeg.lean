import MojoProof.Sym.Path

/-!
# A segment of a block that ends at a call of a defined function

A call of a function the module defines (one with blocks) is one step that pushes the callee's
frame (`exec` gives `.call`, `step` pushes the frame, MojoProof/Sem/Thread.lean), and the callee's
`ret void` is one step back to the caller at the position after the call. So the block checker's
summary of a whole block (`summarize`), whose statements are one step each, does not reach past
such a call; a segment ends at it, as at a lifetime marker (MojoProof/Sym/Segment.lean,
`summarizeLife`), and the callee runs on its own frame along a path of its blocks, which the path
checker covers like any other function's (`Block.sound_retWith`, MojoProof/Sym/Path.lean, under the
caller's frame). This module has the segment's checker and its theorem:

* `SState.callOf`: the defined function a call statement calls, with its argument terms, when the
  call is one the semantics takes without a fault before it pushes the frame: no metadata that
  `checkMd` refuses, no fast-math flags, no call-site attributes, a callee of the module with
  blocks, a `void` result, as many parameters as arguments and none with attributes (so `exec`
  passes the arguments' values unchanged, `withAttrs_nil`, and no `byval` parameter), whose check
  before a call passes (`Func.callPreBad`) and whose attributes and body `Func.check` accepts (the
  check `step` makes at the call); every argument has an entry (`SState.tvOp`).
* `summarizeCall P fn lbl p0 p1`: the statements at positions `p0 ≤ pc < p1` of block `lbl` by the
  checker's statement case (`SState.run`, with `fmul contract` when the flag `contract` is on),
  ending at such a call at `p1`: the state after them, the callee and the argument terms.
* `exec_call_def`, `step_call_def`: `exec` of such a call is `.call` of the callee on the
  arguments' values, and the step there pushes the callee's frame, at its entry block, position 0,
  with its parameters' registers set to the arguments' values, no `alloca` block, and the caller's
  frame recording the call's position, unless the callee is `norecurse` and already on the stack
  (undefined behavior, LangRef "Function Attributes", `norecurse`).
* `Seg.call`: for every program, from a valuation meeting the segment's obligations (each argument
  term evaluates, the effects run, the statements' obligations), the thread's steps run the
  statements before the call and the step at the call pushes the callee's frame as above.
  `callOf_some` unfolds `SState.callOf`; `summarizeCall_find`: the callee is the module's first
  function of its name, the one the call finds; `calleeRegs` is the callee frame's registers on
  entry, `Ty.isVoid` the result test.
* Two lemmas the segment checker of collectives uses too (MojoProof/Sym/Segment.lean): terms that
  each evaluate have values (`SVal.mapM_ok`), and `withAttrs` with no attribute keeps every
  argument (`mapM_withAttrs_nil`).

LangRef, "'call' Instruction", Semantics: "The 'call' instruction is used to cause control flow
to transfer to a specified function, with its incoming arguments bound to the specified values.
Upon a 'ret' instruction in the called function, control flow continues with the instruction
after the function call, and the return value of the function is bound to the result argument."
Only callees with a `void` result are taken: the path checker's exit `Exit.ret` is `ret void`.

Scope: every program, function, block, positions and caller frames (`Seg.call`); the callee's own
run and the return are `Piece.throughTo`'s (MojoProof/Sym/Segment.lean), along any path the path
checker accepts from the callee's entry block. A callee that itself calls a defined function is
not summarized here (the block checker refuses the call in its blocks).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- Type `t` is `void`: a match the kernel reduces (`Ty`'s derived `BEq` it does not). -/
def _root_.MojoProof.LLVM.Ty.isVoid : Ty → Bool
  | .void => true
  | _ => false

/-- The defined function that statement `st` calls from state `σ`, with its argument terms:
`st`'s metadata passes `checkMd`, and it calls, with no fast-math flags and no call-site
attributes, a function of `P` with blocks and a `void` result, whose parameters, as many as the
arguments, have no attributes, whose check before a call of the statement's result type passes
(`Func.callPreBad`) and whose attributes and body `Func.check` accepts; and every argument has an
entry (`SState.tvOp`). `none` otherwise. -/
def SState.callOf (P : Program) (σ : SState) (st : Stmt) : Option (Func × List SVal) :=
  if st.checkMd.isOk then
    match st.inst with
    | .call fm ty (.fn g) args =>
      match P.module.funcs.find? (·.name == g) with
      | some fd =>
        if (fm == {}) && !fd.blocks.isEmpty && fd.ret.isVoid &&
            fd.params.length == args.length && fd.params.all (·.attrs.isEmpty) &&
            args.all (·.2.isEmpty) && (fd.callPreBad fm ty args).isNone &&
            (fd.check P.module).isOk then
          (args.mapM fun a => σ.tvOp a.1).map fun xs => (fd, xs)
        else none
      | none => none
    | _ => none
  else none

/-- The statements at positions `p0 ≤ pc < p1` of block `lbl` of `fn`, run as `summarizeTo` runs
them (from `SState.start` with the `alloca` flag `alloca`, with `fmul contract` when `contract`),
ending at the call of a defined function at position `p1` (`SState.callOf`): the state after them,
the callee and the argument terms. The segment's obligations are that each argument term
evaluates, that the state's effects run, and the state's. `none` when `p1 < p0`, the block has
no statement at `p1`, a statement before it is outside the fragment, or the statement at `p1` is
not such a call. -/
def summarizeCall (P : Program) (fn : Func) (lbl p0 p1 : Nat) (alloca : Bool := false)
    (contract : Bool := false) :
    Option (SState × Func × List SVal) :=
  match fn.blocks.find? (·.label == lbl) with
  | some b => match b.stmts[p1]? with
    | some st => if p0 ≤ p1 then
        match SState.run contract P lbl p0 ((b.stmts.toList.drop p0).take (p1 - p0)) 0
            { SState.start fn lbl p0 b with alloca } with
        | some σ => (σ.callOf P st).map fun r => (σ, r.1, r.2)
        | none => none
      else none
    | none => none
  | none => none

/-- Terms that each evaluate have values. -/
theorem SVal.mapM_ok {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {xs : List SVal}, (∀ x ∈ xs, ∃ v, x.eval V vs = .ok v) →
      ∃ ws, xs.mapM (·.eval V vs) = .ok ws
  | [], _ => ⟨[], rfl⟩
  | x :: xs, h => by
    obtain ⟨w, hw⟩ := h x List.mem_cons_self
    obtain ⟨ws, hws⟩ := SVal.mapM_ok fun y hy => h y (List.mem_cons_of_mem x hy)
    exact ⟨w :: ws, by simp only [List.mapM_cons, hw, hws, bind, Except.bind, pure, Except.pure]⟩

/-- For every layout and memory, the arguments `exec` passes to a declaration whose parameters,
as many as the arguments, have no attributes, with no call-site attributes, are the arguments'
values: `withAttrs` with no attribute keeps each (`withAttrs_nil`). -/
theorem mapM_withAttrs_nil {l : Layout} {m : Mem} {s : Scope} {ps : List Param}
    {args : List (TValue × List Attr)} {vs : List Val} (hp : ps.all (·.attrs.isEmpty) = true)
    (ha : args.all (·.2.isEmpty) = true) (hl : ps.length = args.length)
    (hv : args.mapM (fun a => evalTV s a.1) = .ok vs) :
    ((ps.zip vs).zip args).mapM
      (fun x => withAttrs l m x.1.1.ty (x.1.1.attrs ++ x.2.2) x.1.2) = .ok vs :=
  mapM_withAttrs_keep (fun p h v => by
    rw [List.isEmpty_iff.1 (List.all_eq_true.1 hp p h)]
    exact withAttrs_nil ..) ha hl hv

/-- The registers of a callee's frame on entry: each parameter's register holds the argument at its
position (the first parameter of that name), as `step` sets them. -/
def calleeRegs (g : Func) (ws : List Val) : Nat → Option Val :=
  fun r => ((g.params.zip ws).find? (·.1.name == some r)).map (·.2)

/-- `exec` of a call of a defined function: for every context, scope, step count and frame, a
statement whose metadata `checkMd` accepts that calls, with no fast-math flags and no call-site
attributes, a function of `c.prog` with blocks, as many parameters as arguments and none with
attributes, whose check before a call (`Func.callPreBad`) passes, on arguments with values `vs`,
is `.call` of the function on `vs` (`withAttrs` with no attribute keeps each value). -/
theorem exec_call_def {c : Ctx} {s : Scope} {k : Nat} {f : Frame} {st : Stmt}
    {fm ty g args fd vs}
    (hmd : st.checkMd = .ok ()) (hi : st.inst = .call fm ty (.fn g) args)
    (hfn : c.prog.module.funcs.find? (·.name == g) = some fd) (hfm : (fm == {}) = true)
    (hd : fd.blocks.isEmpty = false) (hl : fd.params.length = args.length)
    (hpa : fd.params.all (·.attrs.isEmpty) = true) (has : args.all (·.2.isEmpty) = true)
    (hp : fd.callPreBad fm ty args = none)
    (hv : args.mapM (fun a => evalTV s a.1) = .ok vs) :
    exec c s k f st = .ok (.call fd vs) := by
  have hna : args.all (·.2.all (· == .flag "noundef")) = true :=
    List.all_eq_true.2 fun a ha => by
      have h := List.all_eq_true.1 has a ha
      simp only [List.isEmpty_iff] at h
      simp [h]
  have hwa := mapM_withAttrs_nil (l := c.prog.layout) (m := s.mem) hpa has hl hv
  have hfm' : fm = {} := beq_iff_eq.1 hfm
  subst hfm'
  simp only [exec, hmd, hi, hfn, hp, hv, hna, hwa, hd, hfm, Bool.true_or, bind,
    Except.bind, pure, Except.pure, ↓reduceIte, Bool.not_false, Bool.or_false,
    bne_self_eq_false]
  split
  · rename_i hb
    exfalso
    obtain ⟨p, hp', hb'⟩ := List.any_eq_true.1 hb
    have h := List.all_eq_true.1 hpa p hp'
    rw [List.isEmpty_iff] at h
    rw [h] at hb'
    simp at hb'
  · rfl

/-- A step of a frame at a statement whose `exec` calls a defined function: for every context,
frame `fi` above frames `rest`, step count and memory, when `exec` gives `.call fd vs`, `fd`'s first
block is `e`, `Func.check` accepts `fd` in `c.prog`'s module and, if `fd` is `norecurse`, no frame
of the stack runs a function of its name, the step pushes `fd`'s frame at `e`, position 0, with
`calleeRegs fd vs`, no `fmul contract` operands and no `alloca` block, its caller's register the
statement's result, its outer blocks `fi`'s, above `fi` recording the call's position. -/
theorem step_call_def {c : Ctx} {fi : Frame} {rest : List Frame} {k : Nat} {m : Mem}
    {b : LLVM.Block} {st : Stmt} {fd : Func} {vs : List Val} {e : LLVM.Block}
    (hb : fi.fn.blocks.find? (·.label == fi.label) = some b) (hst : b.stmts[fi.pc]? = some st)
    (he : exec c (c.scope m fi k) k fi st = .ok (.call fd vs)) (he0 : fd.blocks[0]? = some e)
    (hc : fd.check c.prog.module = .ok ())
    (hrec : (fd.attrs c.prog.module).contains (.flag "norecurse") = true →
      (fi :: rest).any (·.fn.name == fd.name) = false) :
    step c ⟨fi :: rest, k⟩ m = .ok (.next
      ⟨{ fn := fd, label := e.label, pc := 0, regs := calleeRegs fd vs,
          prods := fun _ => none, allocas := [], dest := st.res,
          outer := fi.allocas ++ fi.outer } ::
        { fi with calls := (fi.label, fi.pc) :: fi.calls } :: rest, k + 1⟩ m) := by
  obtain ⟨hpc, rfl⟩ := Array.getElem?_eq_some_iff.1 hst
  have hr : ((fd.attrs c.prog.module).contains (.flag "norecurse") &&
      (fi :: rest).any (·.fn.name == fd.name)) = false := by
    cases h : (fd.attrs c.prog.module).contains (.flag "norecurse")
    · rfl
    · rw [hrec h]; rfl
  simp only [step, hb, hpc, ↓reduceDIte, he, he0, hc, hr, bind, Except.bind, pure, Except.pure,
    Bool.false_eq_true, ↓reduceIte]
  rfl

/-- What `SState.callOf` gives: the statement's metadata passes, it calls function `fd` of `P` by
name with no fast-math flags and arguments `args` whose terms are `xs`, and `fd` meets the
conditions. -/
theorem callOf_some {P : Program} {σ : SState} {st : Stmt} {fd : Func} {xs : List SVal}
    (h : σ.callOf P st = some (fd, xs)) :
    st.checkMd = .ok () ∧ ∃ fm ty g args, st.inst = .call fm ty (.fn g) args ∧
      P.module.funcs.find? (·.name == g) = some fd ∧ (fm == {}) = true ∧
      fd.blocks.isEmpty = false ∧ fd.params.length = args.length ∧
      fd.params.all (·.attrs.isEmpty) = true ∧ args.all (·.2.isEmpty) = true ∧
      fd.callPreBad fm ty args = none ∧ fd.check P.module = .ok () ∧
      args.mapM (fun a => σ.tvOp a.1) = some xs := by
  unfold SState.callOf at h
  split at h
  · rename_i hmd
    split at h
    · rename_i fm ty g args hi
      split at h
      · rename_i fd' hfd
        split at h
        · rename_i hcond
          obtain ⟨xs', hxs, he⟩ := Option.map_eq_some_iff.1 h
          obtain ⟨rfl, rfl⟩ := Prod.mk.inj he
          simp only [Bool.and_eq_true, Bool.not_eq_true'] at hcond
          obtain ⟨⟨⟨⟨⟨⟨⟨hfm, hd⟩, -⟩, hlp⟩, hpa⟩, has⟩, hpb⟩, hc⟩ := hcond
          exact ⟨isOk_unit hmd, fm, ty, g, args, hi, hfd, hfm, hd, beq_iff_eq.1 hlp, hpa, has,
            Option.isNone_iff_eq_none.1 hpb, isOk_unit hc, hxs⟩
        · cases h
      · cases h
    · cases h
  · cases h

/-- The callee `summarizeCall` gives is the module's first function of its name, the one the call
finds: for every program, function, block, positions, flag, state, callee and argument terms. -/
theorem summarizeCall_find {P : Program} {fn : Func} {lbl p0 p1 : Nat} {alloca contract : Bool}
    {σ : SState} {g : Func} {xs : List SVal}
    (hS : summarizeCall P fn lbl p0 p1 alloca contract = some (σ, g, xs)) :
    P.module.funcs.find? (·.name == g.name) = some g := by
  unfold summarizeCall at hS
  split at hS
  · split at hS
    · rename_i st _
      split at hS
      · split at hS
        · obtain ⟨r, hr, he⟩ := Option.map_eq_some_iff.1 hS
          obtain ⟨-, h2⟩ := Prod.mk.inj he
          obtain ⟨g', xs'⟩ := r
          obtain ⟨rfl, rfl⟩ := Prod.mk.inj h2
          obtain ⟨-, -, -, gn, -, -, hfd, -⟩ := callOf_some hr
          have h := Array.find?_some hfd
          have hn : g'.name = gn := beq_iff_eq.1 h
          rw [hn]
          exact hfd
        · cases hS
      · cases hS
    · cases hS
  · cases hS

/-- **Soundness of a segment that ends at a call of a defined function**, for every program,
function, block, positions `p0` and `p1`, flag `alloca`, state `σ`, callee `g` and argument terms
`xs` that `summarizeCall` gives, every context `c` of the program and thread whose innermost frame
`f` (above frames `rest`) runs `fn` at block `lbl` and position `p0`, with memory `m`: `p0 ≤ p1`,
and if each argument term evaluates, `σ`'s effects run and `σ`'s obligations hold under the entry
valuation `V`, the thread's steps reach, at step count `t.k + (p1 - p0)`, a frame `fe` at position
`p1` of block `lbl` of `fn`, with `σ`'s `alloca` blocks (`SEff.blocks`) followed by `f`'s, `f`'s
caller's register and `σ`'s registers and `fmul contract` operands (`regVal`, `regProdIn`), on the
memory `me` the effects make; the argument terms have values `ws`; `g` has a first block; and, if
`g` is `norecurse` only when no frame of the stack runs a function of its name, the step there
pushes `g`'s frame `fc` (at its first block's label, position 0, with `calleeRegs g ws`, no
`fmul contract` operands and no `alloca` block) above `fe` recording the call's position. -/
theorem Seg.call {P : Program} {fn : Func} {lbl p0 p1 : Nat} {alloca contract : Bool}
    {σ : SState} {g : Func} {xs : List SVal}
    (hS : summarizeCall P fn lbl p0 p1 alloca contract = some (σ, g, xs))
    {c : Ctx} (hP : c.prog = P) {t : Thread} {m : Mem} {f : Frame} {rest : List Frame}
    (ht : t.frames = f :: rest) (hfn : f.fn = fn) (hl : f.label = lbl) (hp : f.pc = p0)
    (hds : ∀ d ∈ xs.map Cond.ok ++ .mem σ.effs :: σ.obls, d.Holds (Valuation.entry c t.k m f)
      (vals (Valuation.entry c t.k m f) σ.nodes)) :
    p0 ≤ p1 ∧ ∃ fe me ws, Steps c t m ⟨fe :: rest, t.k + (p1 - p0)⟩ me ∧ fe.fn = fn ∧
      fe.label = lbl ∧ fe.pc = p1 ∧
      fe.allocas = SEff.blocks (Valuation.entry c t.k m f) σ.effs ++ f.allocas ∧ fe.dest = f.dest ∧
      (∀ r, fe.regs r = regVal (Valuation.entry c t.k m f)
        (vals (Valuation.entry c t.k m f) σ.nodes) σ.regs r) ∧
      (∀ r, fe.prods r = regProdIn (Valuation.entry c t.k m f)
        (vals (Valuation.entry c t.k m f) σ.nodes) σ.nodes σ.regs r) ∧
      SEff.run (Valuation.entry c t.k m f) (vals (Valuation.entry c t.k m f) σ.nodes) σ.effs =
        .ok me ∧
      xs.mapM (·.eval (Valuation.entry c t.k m f) (vals (Valuation.entry c t.k m f) σ.nodes)) =
        .ok ws ∧
      (((g.attrs c.prog.module).contains (.flag "norecurse") = true →
          (fe :: rest).any (·.fn.name == g.name) = false) →
        ∃ fc, step c ⟨fe :: rest, t.k + (p1 - p0)⟩ me = .ok (.next
            ⟨fc :: { fe with calls := (fe.label, fe.pc) :: fe.calls } :: rest,
              t.k + (p1 - p0) + 1⟩ me) ∧
          fc.fn = g ∧ (g.blocks[0]?.map (·.label)) = some fc.label ∧ fc.pc = 0 ∧
          fc.regs = calleeRegs g ws ∧ fc.prods = (fun _ => none) ∧ fc.allocas = []) := by
  subst hP hfn hl hp
  obtain ⟨frames, k⟩ := t
  obtain rfl : frames = f :: rest := ht
  unfold summarizeCall at hS
  split at hS
  · rename_i b hb
    split at hS
    · rename_i st hst
      split at hS
      · rename_i h01
        split at hS
        · rename_i σ' hσ
          obtain ⟨r, hr, he⟩ := Option.map_eq_some_iff.1 hS
          obtain ⟨rfl, h2⟩ := Prod.mk.inj he
          obtain ⟨g', xs'⟩ := r
          obtain ⟨rfl, rfl⟩ := Prod.mk.inj h2
          obtain ⟨hmd, fm, ty, gn, args, hi, hfd, hfm, hd, hlp, hpa, has, hpb, hc, hxs⟩ :=
            callOf_some hr
          obtain ⟨-, -, ⟨ns, hns⟩, -⟩ := SState.run_mono hσ
          have hR0 : Rel (Valuation.entry c k m f) (vals (Valuation.entry c k m f) σ'.nodes) f
              { SState.start f.fn f.label f.pc b with alloca } f m := by
            rw [hns]; exact Rel.startAt
          have hG : Good (Valuation.entry c k m f) (vals (Valuation.entry c k m f) σ'.nodes) σ' :=
            ⟨fun d hd => hds d (List.mem_append.2 (Or.inr (List.mem_cons_of_mem _ hd))),
              hds (.mem σ'.effs) (List.mem_append.2 (Or.inr List.mem_cons_self)),
              [], (List.append_nil _).symm⟩
          obtain ⟨⟨fe, me, hSt, hR, hpc⟩, -, -⟩ := SState.run_ptrs
            (V := Valuation.entry c k m f) (rest := rest) (p0 := f.pc) hb rfl rfl
            ((b.stmts.toList.drop f.pc).take (p1 - f.pc)) 0 _ σ' f m k (List.take_prefix _ _)
            rfl rfl hR0 hσ hG
          have hlt := (Array.getElem?_eq_some_iff.1 hst).1
          have hlen : ((b.stmts.toList.drop f.pc).take (p1 - f.pc)).length = p1 - f.pc := by
            simp only [List.length_take, List.length_drop, Array.length_toList]
            omega
          rw [hlen] at hSt hpc
          have hpc' : fe.pc = p1 := by rw [hpc, Nat.add_sub_cancel' h01]
          obtain ⟨ws, hws⟩ := SVal.mapM_ok (V := Valuation.entry c k m f)
            (vs := vals (Valuation.entry c k m f) σ'.nodes) fun x hx =>
            hds (.ok x) (List.mem_append.2 (Or.inl (List.mem_map.2 ⟨x, hx, rfl⟩)))
          refine ⟨h01, fe, me, ws, hSt, hR.fn, hR.label, hpc', hR.allocas, hR.dest, hR.regs,
            hR.prods, hR.mem, hws, fun hrec => ?_⟩
          have hex := exec_call_def (c := c) (s := c.scope me fe (k + (p1 - f.pc)))
            (k := k + (p1 - f.pc)) (f := fe) hmd hi hfd hfm hd hlp hpa has hpb
            (SState.args_eval hR rfl hxs hws)
          have hb' : fe.fn.blocks.find? (·.label == fe.label) = some b := by
            rw [hR.fn, hR.label]; exact hb
          have hst' : b.stmts[fe.pc]? = some st := by rw [hpc']; exact hst
          obtain ⟨e, he0⟩ : ∃ e, g'.blocks[0]? = some e := by
            have hpos : 0 < g'.blocks.size := by
              rcases Nat.eq_zero_or_pos g'.blocks.size with h0 | h0
              · exfalso
                have : g'.blocks.isEmpty = true := Array.isEmpty_iff_size_eq_zero.2 h0
                rw [this] at hd
                cases hd
              · exact h0
            exact ⟨_, Array.getElem?_eq_getElem hpos⟩
          exact ⟨_, step_call_def hb' hst' hex he0 hc hrec, rfl, by rw [he0]; rfl, rfl, rfl, rfl,
            rfl⟩
        · cases hS
      · cases hS
    · cases hS
  · cases hS

end MojoProof.Sym
