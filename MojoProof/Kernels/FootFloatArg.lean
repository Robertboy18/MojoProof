import MojoProof.Kernels.Foot
import MojoProof.Sym.DagRun

/-!
# Float scalar parameters read as floats of the path's start

`Kernel.floatAt` (MojoProof/Kernels/Foot.lean) reads a register that no block of the path sets
as a float of type `ft` when its list `acc` has the register at `ft`, and `Kernel.floatAt_val`
(MojoProof/Kernels/FootHold.lean) asks of the path's start that each such register hold a word of
its type's width (`hacc`). Here the float scalar parameters of a kernel are such a list, with
the caller's premise that their arguments are floats of their types, for every program and
kernel:

* `Kernel.floatParamAt`, `Kernel.floatParams`: the parameters of float type with no `byval`, each
  with its register (the first parameter of that name).
* `Kernel.FloatArgs`: the footprint premise on a float scalar parameter, that its argument is a
  word of its type's width (neither `poison` nor `undef`, nor a value of another width).
* `Kernel.Foot.Pre.float_regs`: at every start every thread's frame holds such a word in each
  float scalar parameter's register (`Thread.start_regs`, through `Kernel.launchArgs_kept`).
* `Kernel.floatParams_run`: a run of one frame keeps those registers (`FrameSteps.regs_param`).
* `Kernel.floatParams_acc`: `Kernel.floatAt_val`'s `hacc` at `acc ++ Kernel.floatParams fn`
  from `hacc` at `acc` and the parameters' words.

What is not here: a footprint reader that adds `Kernel.floatParams fn` to its floats, and a
footprint field for `Kernel.FloatArgs`; the readers of Foot.lean pass their own `acc`.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The float scalar parameter at position `i`**, of kernel `fn`: `some (r, ft)` when parameter
`i` has type `.fp ft`, no `byval` attribute and the name `r`, which no earlier parameter has;
`none` otherwise. -/
def Kernel.floatParamAt (fn : Func) (i : Nat) : Option (Nat × FloatTy) :=
  match fn.params[i]? with
  | some ⟨.fp ft, attrs, some r⟩ =>
    if (⟨.fp ft, attrs, some r⟩ : Param).byval?.isNone &&
        (fn.params.take i).all (·.name != some r) then some (r, ft) else none
  | _ => none

/-- **The float scalar parameters of a kernel**, each register with its float type: the results
of `Kernel.floatParamAt` at the positions of `fn`'s parameters. -/
def Kernel.floatParams (fn : Func) : List (Nat × FloatTy) :=
  (List.range fn.params.length).filterMap (Kernel.floatParamAt fn)

/-- **The footprint premise on float scalar parameters**: the argument at the position of each
float scalar parameter (`Kernel.floatParamAt`) of type `ft` is a word of `ft`'s width. -/
def Kernel.FloatArgs (fn : Func) (args : List Val) : Prop :=
  ∀ i r ft, Kernel.floatParamAt fn i = some (r, ft) →
    ∃ b : BitVec ft.fmt.bitWidth, args[i]? = some (.bits _ b)

/-- **What `Kernel.floatParamAt` checks**: when it gives `(r, ft)` at `i`, parameter `i` is a `p`
of type `.fp ft` named `r` with no `byval` type, and no parameter before it is named `r`. -/
theorem Kernel.floatParamAt_some {fn : Func} {i r : Nat} {ft : FloatTy}
    (h : Kernel.floatParamAt fn i = some (r, ft)) :
    ∃ p, fn.params[i]? = some p ∧ p.ty = .fp ft ∧ p.name = some r ∧ p.byval? = none ∧
      (fn.params.take i).all (·.name != some r) = true := by
  unfold Kernel.floatParamAt at h
  split at h
  · rename_i ft' attrs r' hp
    split at h
    · rename_i hc
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      simp only [Bool.and_eq_true, Option.isNone_iff_eq_none] at hc
      exact ⟨_, hp, rfl, rfl, hc.1, hc.2⟩
    · cases h
  · cases h

/-- **Each thread starts with a float in each float scalar parameter's register**, for every
program `P`, kernel `fn` that is its entry of its name (`hfn`), footprint `F`, arguments `args`
and memory `m` of its caller's side (`Kernel.Foot.Pre`) whose float scalar arguments are words of
their types' widths (`Kernel.FloatArgs`), launch, address choice and oracle whose start gives grid
`g`: every thread of `g` runs with one frame `f` whose register of each `(r, ft)` of
`Kernel.floatParams fn` holds a word of `ft`'s width, the argument itself. The parameter has no
`byval`, so the start installs its argument there (`Kernel.launchArgs_kept` at the field `attrs`,
`Kernel.start_args_at`, `Thread.start_regs`). -/
theorem Kernel.Foot.Pre.float_regs {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m) (hA : Kernel.FloatArgs fn args)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧
      ∀ r ft, (r, ft) ∈ Kernel.floatParams fn →
        ∃ b : BitVec ft.fmt.bitWidth, f.regs r = some (.bits _ b) := by
  intro k hk
  obtain ⟨m₁, m₂, ws, t, hk₁, hl, ht, hg⟩ :=
    Kernel.start_args_at (R := m.KeepsBlocks) (fun h hk => Mem.KeepsBlocks.allocNext h hk)
      (Mem.KeepsBlocks.refl m) h hfn k hk
  obtain ⟨f, hf, hr⟩ := Thread.start_regs ht
  refine ⟨t, f, hg, hf, fun r ft hm => ?_⟩
  obtain ⟨i, -, hi⟩ := List.mem_filterMap.1 hm
  obtain ⟨p, hp, -, hpn, hn, htake⟩ := Kernel.floatParamAt_some hi
  obtain ⟨b, hv⟩ := hA i r ft hi
  have hmem : (p, Val.bits _ b) ∈ fn.params.zip args :=
    List.mem_of_getElem? (List.getElem?_zip_eq_some.2 ⟨hp, hv⟩)
  have hw := Kernel.launchArgs_kept hl hp hv hn fun m' hm' =>
    hP.attrs p _ hmem (Kernel.byval_none hn) m' (hk₁.trans hm')
  exact ⟨b, hr i p _ r hp hpn htake hw⟩

/-- **A run of one frame keeps the float scalar parameters' words**, for every context `c` and
run `FrameSteps c t m w t' m'` of one frame from a thread whose frames are `f :: rest`, with
`f`'s function accepted by the single-definition check (`Func.ssa`): when `f` holds a word of
`ft`'s width in the register of each `(r, ft)` of `Kernel.floatParams f.fn`, so does the frame
`f'` the run ends at (`FrameSteps.regs_param`: no statement has a parameter's name as its
result). -/
theorem Kernel.floatParams_run {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f : Frame} {rest : List Frame} (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hs : f.fn.ssa = true)
    (hr : ∀ r ft, (r, ft) ∈ Kernel.floatParams f.fn →
      ∃ b : BitVec ft.fmt.bitWidth, f.regs r = some (.bits _ b)) :
    ∀ f', t'.frames = f' :: rest → ∀ r ft, (r, ft) ∈ Kernel.floatParams f.fn →
      ∃ b : BitVec ft.fmt.bitWidth, f'.regs r = some (.bits _ b) := by
  intro f' hf' r ft hm
  obtain ⟨i, -, hi⟩ := List.mem_filterMap.1 hm
  obtain ⟨p, hp, -, hpn, -, -⟩ := Kernel.floatParamAt_some hi
  obtain ⟨f'', h'', he⟩ :=
    h.regs_param hf hs (List.mem_filterMap.2 ⟨p, List.mem_of_getElem? hp, hpn⟩)
  rw [hf'] at h''
  obtain ⟨rfl, -⟩ := List.cons.inj h''
  obtain ⟨b, hb⟩ := hr r ft hm
  exact ⟨b, he.trans hb⟩

/-- **`Kernel.floatAt_val`'s premise on the path's start at the float scalar parameters**, for
every list `acc` of floats, kernel `fn`, valuation `V`, float casts flag `cv` and float type `ft`:
`hacc` at `acc ++ Kernel.floatParams fn` from `hacc` at `acc` and a word of its type's width in
each float scalar parameter's register (`Kernel.Foot.Pre.float_regs` at the start,
`Kernel.floatParams_run` along a run). -/
theorem Kernel.floatParams_acc {acc : List (Nat × FloatTy)} {fn : Func} {V : Valuation}
    {cv : Bool} {ft : FloatTy}
    (ha : ∀ r ft', (r, ft') ∈ acc → (cv = true ∨ ft' = ft) →
      ∃ b : BitVec ft'.fmt.bitWidth, V.regs r = some (.bits _ b))
    (hp : ∀ r ft', (r, ft') ∈ Kernel.floatParams fn →
      ∃ b : BitVec ft'.fmt.bitWidth, V.regs r = some (.bits _ b)) :
    ∀ r ft', (r, ft') ∈ acc ++ Kernel.floatParams fn → (cv = true ∨ ft' = ft) →
      ∃ b : BitVec ft'.fmt.bitWidth, V.regs r = some (.bits _ b) := by
  intro r ft' hm hc
  rcases List.mem_append.1 hm with hm | hm
  · exact ha r ft' hm hc
  · exact hp r ft' hm

end MojoProof.Sym
