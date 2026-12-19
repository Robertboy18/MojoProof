import MojoProof.Kernels.FootExit
import MojoProof.Kernels.FootGuard

/-!
# The guard of a path at every thread's entry valuation, from its first block's nodes

`Kernel.Foot.entry_guard`: a path that `Kernel.entryTest` accepts meets `PathGuard` at every
thread's entry valuation of every start, for every footprint whose launch is valid, every flag
and every memory of `Kernel.Foot.Keeps`; no premise on the launch's shape, so it holds at the
2-D launches of a counted loop's footprint (`Kernel.footLoopOf`). `Kernel.Foot.guard_of_foot`
takes a footprint of `Kernel.footOf` (its readers `Kernel.wordW` and `Kernel.total` read words
under that footprint's launch test), not a counted loop's. The first block's obligations are
read on its own nodes (`Kernel.entOk`): words of integer parameters, constants, special registers
and the operations, comparisons, casts, minima, maxima and selects on them (`Kernel.entW`,
`Kernel.entW_val`); loads of `byval` copies (`Kernel.copyAt`) and the first field of a struct's;
a buffer's `getelementptr` at a word; float constants; `sitofp` and `uitofp` of words; and runs
of copies' loads. The later blocks' obligations hold at every valuation (`Kernel.freeOk`:
constants, float constants and `mem []`).

`Kernel.LoopIn` is `Kernel.SplitRest` without the guard of the path in, and
`Kernel.safe_of_split_in` is `Kernel.safe_of_split` from it when `Kernel.splitInCheck` (the split
check and `Kernel.entryIn`, `Kernel.entryTest` at the path in) holds; `mojo_split_in` is its
command. `Kernel.LoopIn` stays a per-thread premise: the rounds' guards after the header and the
latch's obligations (loads of the buffers at the counter), the rounds' places and the path out.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The width of a word in a block's own terms, at registers of known widths**, for program
`P`, kernel `fn`, register widths `rw` and the block's summary `S`, at depth `d`, of operand `v`:
an integer constant's width, a register's width `rw r`, and, at a node of `S` read at the depth
below, an integer
operation without `nuw`, `nsw`, `exact` or `disjoint` that `Kernel.binOk` accepts on two words of
its width, an `icmp` of two words of its width (1), a `trunc`, `zext` or `sext` of a word, a
minimum or maximum of two words of one width, a `select` on an `i1` word of two words of one
width, or a call of a special register (`Kernel.sregOf`, 32); `none` otherwise. A block's
nodes are numbered in its own table, so a node is read only in the block that heads the path. -/
def Kernel.regW (P : Program) (fn : Func) (rw : Nat → Option Nat) (S : Summary) :
    Nat → SVal → Option Nat
  | _, .int w _ => some w
  | _, .reg r => rw r
  | d + 1, .node j => match S.nodes[j]? with
    | some (.bin op fl w a b) =>
      if !fl.nuw && !fl.nsw && !fl.exact && !fl.disjoint && Kernel.binOk op w b &&
          Kernel.regW P fn rw S d a == some w && Kernel.regW P fn rw S d b == some w then some w
      else none
    | some (.icmp _ w a b) =>
      if Kernel.regW P fn rw S d a == some w && Kernel.regW P fn rw S d b == some w then some 1
      else none
    | some (.cast op w a) =>
      if (op == .trunc || op == .zext || op == .sext) && (Kernel.regW P fn rw S d a).isSome then
        some w
      else none
    | some (.minmax _ _ a b) => match Kernel.regW P fn rw S d a with
      | some w => if Kernel.regW P fn rw S d b == some w then some w else none
      | none => none
    | some (.select _ c a b) => match Kernel.regW P fn rw S d a with
      | some w =>
        if Kernel.regW P fn rw S d c == some 1 && Kernel.regW P fn rw S d b == some w then
          some w
        else none
      | none => none
    | some (.call _ _) => if (Kernel.sregOf P fn d [S] (.node j)).isSome then some 32 else none
    | _ => none
  | _, _ => none

/-- **A node's value in its block's table**: for every valuation `V`, table `ns` whose node `j`
is `nd`, and value `x` of `nd` on the values of the nodes before `j`, node `j` has the value `x`
on the whole table (`vals_getElem?`). -/
theorem SVal.node_eval_of {V : Valuation} {ns : List SNode} {j : Nat} {nd : SNode} {x : Val}
    (hj : ns[j]? = some nd) (h : nd.eval V (vals V (ns.take j)) = .ok x) :
    (SVal.node j).eval V (vals V ns) = .ok x := by
  simp only [SVal.eval, vals_getElem?, hj, Option.map_some, Option.getD_some]
  exact h

/-- **A word `Kernel.regW` reads has a value, a word of its width**, for every program `P`,
kernel `fn`, register widths `rw`, ordered summary `S` (`Kernel.ordered`), valid launch `L`, thread
`n` and valuation `V` of `P`, `fn` and `L.env n` whose register `r` holds a word of width `w`
wherever `rw r = some w` (`hI`): at every depth, an operand `Kernel.regW` reads at width `w`
evaluates on `S`'s node values at `V` to a word of width `w`. By induction on the depth: each
node's operands are nodes before it (`Kernel.ordered_lt`, `SVal.eval_ok_take`), an operation's
value is a word (`Kernel.binOk_intBin` without its flags), an `icmp`'s and a cast's are
(`Kernel.total_eval`), a minimum's or maximum's is one of its operands, a `select` picks an arm,
and a special register's call has its register's word (`Kernel.sregOf_eval`). -/
theorem Kernel.regW_val {P : Program} {fn : Func} {rw : Nat → Option Nat} {S : Summary}
    {L : Launch} (hv : L.Valid) {n : Nat} {V : Valuation}
    (hI : ∀ r w, rw r = some w → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (ho : Kernel.ordered S = true) :
    ∀ (d : Nat) {v : SVal} {w : Nat}, Kernel.regW P fn rw S d v = some w →
      ∃ b : BitVec w, v.eval V (vals V S.nodes) = .ok (.bits w b) := by
  intro d
  induction d with
  | zero =>
    intro v w h
    cases v with
    | int w' i =>
      simp only [Kernel.regW, Option.some.injEq] at h
      subst h
      exact ⟨_, rfl⟩
    | reg r =>
      simp only [Kernel.regW] at h
      obtain ⟨b, hb⟩ := hI r w h
      exact ⟨b, by simp [SVal.eval, hb, pure, Except.pure]⟩
    | _ => simp [Kernel.regW] at h
  | succ d ih =>
    intro v w h
    cases v with
    | int w' i =>
      simp only [Kernel.regW, Option.some.injEq] at h
      subst h
      exact ⟨_, rfl⟩
    | reg r =>
      simp only [Kernel.regW] at h
      obtain ⟨b, hb⟩ := hI r w h
      exact ⟨b, by simp [SVal.eval, hb, pure, Except.pure]⟩
    | node j =>
      cases hj : S.nodes[j]? with
      | none => simp [Kernel.regW, hj] at h
      | some nd =>
        have hlt : ∀ a ∈ nd.opnds, ∀ {w} {b : BitVec w}, a.eval V (vals V S.nodes) =
            .ok (.bits w b) → a.eval V (vals V (S.nodes.take j)) = .ok (.bits w b) :=
          fun a ha _ _ h' => SVal.eval_ok_take h' fun i hi _ => Kernel.ordered_lt ho hj (hi ▸ ha)
        cases nd with
        | bin op fl w' a b =>
          simp only [Kernel.regW, hj] at h
          obtain ⟨hc, ⟨⟩⟩ := Option.ite_none_right_eq_some.1 h
          simp only [Bool.and_eq_true, Bool.not_eq_true', beq_iff_eq] at hc
          obtain ⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, hok⟩, ha⟩, hb⟩ := hc
          obtain ⟨x, hx⟩ := ih ha
          obtain ⟨y, hy⟩ := ih hb
          have hx' := hlt a (by simp [SNode.opnds]) hx
          have hy' := hlt b (by simp [SNode.opnds]) hy
          have hyl : ∀ k c, b = .int k c → y = BitVec.ofInt w c := by
            intro k c hbk
            subst hbk
            simp only [SVal.eval] at hy
            cases hy
            rfl
          obtain ⟨u, hu, hr⟩ := Kernel.binOk_intBin (fl := fl) (a := x) hok hyl
          obtain ⟨r, rfl⟩ := hr h1 h2 h3 h4
          exact ⟨r, SVal.node_eval_of hj (by simp only [SNode.eval, hx', hy', lanes2]; exact hu)⟩
        | icmp p w' a b =>
          simp only [Kernel.regW, hj] at h
          obtain ⟨hc, ⟨⟩⟩ := Option.ite_none_right_eq_some.1 h
          simp only [Bool.and_eq_true, beq_iff_eq] at hc
          obtain ⟨x, hx⟩ := ih hc.1
          obtain ⟨y, hy⟩ := ih hc.2
          obtain ⟨c, hcv⟩ := (Kernel.total_eval (hlt a (by simp [SNode.opnds]) hx)
            (hlt b (by simp [SNode.opnds]) hy)).2.1 p
          exact ⟨c, SVal.node_eval_of hj hcv⟩
        | cast op w' a =>
          simp only [Kernel.regW, hj] at h
          obtain ⟨hc, ⟨⟩⟩ := Option.ite_none_right_eq_some.1 h
          simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq,
            Option.isSome_iff_exists] at hc
          obtain ⟨hop, w₀, ha⟩ := hc
          obtain ⟨x, hx⟩ := ih ha
          have hx' := hlt a (by simp [SNode.opnds]) hx
          obtain ⟨c, hcv⟩ :=
            (Kernel.total_eval hx' hx').2.2 op w (by simpa only [or_assoc] using hop)
          exact ⟨c, SVal.node_eval_of hj hcv⟩
        | minmax sg mx a b =>
          simp only [Kernel.regW, hj] at h
          cases ha : Kernel.regW P fn rw S d a with
          | none => simp [ha] at h
          | some w₀ =>
            simp only [ha] at h
            obtain ⟨hb, ⟨⟩⟩ := Option.ite_none_right_eq_some.1 h
            obtain ⟨x, hx⟩ := ih ha
            obtain ⟨y, hy⟩ := ih (by simpa using hb)
            have hx' := hlt a (by simp [SNode.opnds]) hx
            have hy' := hlt b (by simp [SNode.opnds]) hy
            exact ⟨if (if sg then x.slt y else x.ult y) = mx then y else x, SVal.node_eval_of hj
              (by simp [SNode.eval, hx', hy', intMinMax, strict2, bind, Except.bind, pure,
                Except.pure])⟩
        | select t c a b =>
          simp only [Kernel.regW, hj] at h
          cases ha : Kernel.regW P fn rw S d a with
          | none => simp [ha] at h
          | some w₀ =>
            simp only [ha] at h
            obtain ⟨hb, ⟨⟩⟩ := Option.ite_none_right_eq_some.1 h
            simp only [Bool.and_eq_true, beq_iff_eq] at hb
            obtain ⟨x, hx⟩ := ih ha
            obtain ⟨z, hz⟩ := ih hb.1
            obtain ⟨y, hy⟩ := ih hb.2
            have hx' := hlt a (by simp [SNode.opnds]) hx
            have hy' := hlt b (by simp [SNode.opnds]) hy
            have hz' := hlt c (by simp [SNode.opnds]) hz
            refine ⟨if z.getLsbD 0 then x else y, SVal.node_eval_of hj ?_⟩
            simp [SNode.eval, hx', hy', hz', selectV, selectV.pick, bind, Except.bind, pure,
              Except.pure, apply_ite (Val.bits w)]
        | call lbl pc =>
          simp only [Kernel.regW, hj] at h
          obtain ⟨hc, ⟨⟩⟩ := Option.ite_none_right_eq_some.1 h
          obtain ⟨⟨r, dm⟩, hs⟩ := Option.isSome_iff_exists.1 hc
          obtain ⟨c', lbl', pc', hn', hev⟩ := Kernel.sregOf_eval hs
          have hnd : Kernel.nodeOf d [S] (.node j) = some ([S], .call lbl pc) := by
            cases d <;> simp [Kernel.nodeOf, Kernel.resolve, hj]
          rw [hnd] at hn'
          cases hn'
          exact ⟨_, SVal.node_eval_of hj (hev _ hv hP hfn hE)⟩
        | _ => simp [Kernel.regW, hj] at h
    | _ => simp [Kernel.regW] at h

/-- The width of an integer parameter's register: `w` when register `r` names parameter `q` of
`fn` (`Kernel.paramOf`) of type `i<w>`, else `none`. -/
def Kernel.paramW (fn : Func) (r : Nat) : Option Nat :=
  match ((Kernel.paramOf fn r).bind fun q => fn.params[q]?.map (·.ty) : Option Ty) with
  | some (.int w) => some w
  | _ => none

/-- **The width of a word in a block's own terms**, for program `P`, kernel `fn` and the block's
summary `S`, at depth `d`, of operand `v`: `Kernel.regW` at the integer parameters' registers'
widths (`Kernel.paramW`). A block's nodes are numbered in its own table, so a node is read only
in the block that heads the path. -/
def Kernel.entW (P : Program) (fn : Func) (S : Summary) : Nat → SVal → Option Nat :=
  Kernel.regW P fn (Kernel.paramW fn) S

/-- **A word `Kernel.entW` reads has a value, a word of its width**, for every program `P`,
kernel `fn`, ordered summary `S` (`Kernel.ordered`), valid launch `L`, thread `n` and valuation
`V` of `P`, `fn` and `L.env n` whose register of each integer parameter of width `w` holds a word
of width `w` (`hI`): `Kernel.regW_val` at `Kernel.paramW`. -/
theorem Kernel.entW_val {P : Program} {fn : Func} {S : Summary} {L : Launch} (hv : L.Valid)
    {n : Nat} {V : Valuation}
    (hI : ∀ r q w, Kernel.paramOf fn r = some q → fn.params[q]?.map (·.ty) = some (.int w) →
      ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (ho : Kernel.ordered S = true) :
    ∀ (d : Nat) {v : SVal} {w : Nat}, Kernel.entW P fn S d v = some w →
      ∃ b : BitVec w, v.eval V (vals V S.nodes) = .ok (.bits w b) := by
  refine Kernel.regW_val hv (fun r w h => ?_) hP hfn hE ho
  unfold Kernel.paramW at h
  split at h
  · rename_i w' hq
    cases h
    obtain ⟨q, hq1, hq2⟩ := Option.bind_eq_some_iff.1 hq
    exact hI r q w hq1 hq2
  · cases h

/-- **Whether node `j` of a path's first block evaluates without a fault**, for program `P`,
kernel `fn`, fuel, the parameters `bs` of the footprint's buffers and the block's summary `S`: a
load of a `byval` copy (`Kernel.copyAt` in the context `[S]`), the first field
(`extractvalue … 0`) of such a load of a struct with a first field, a one-index
`getelementptr` in space 0 or 1 (`Kernel.gepSpace`) whose base `Kernel.bufParam` reads as a
parameter of `bs` and whose index is a word (`Kernel.entW`), a float constant that `floatLit`
gives, or a `sitofp` or `uitofp` to a float type of a word. -/
def Kernel.entNode (P : Program) (fn : Func) (fuel : Nat) (bs : List Nat) (S : Summary)
    (j : Nat) : Bool :=
  match S.nodes[j]? with
  | some (.load lbl pc p) => Kernel.copyAt P fn fuel [S] lbl pc p
  | some (.extract [0] (.node i)) => match S.nodes[i]? with
    | some (.load lbl pc p) => Kernel.copyAt P fn fuel [S] lbl pc p &&
      match fn.stmtAt lbl pc with
      | some ⟨_, .load _ (.struct (_ :: _)) (.mk (.ptr _) _) _, _⟩ => true
      | _ => false
    | _ => false
  | some (.gep lbl pc base idx) => Kernel.gepSpace fn lbl pc &&
    (Kernel.bufParam P.layout fn fuel [S] base).any bs.contains &&
    (Kernel.entW P fn S fuel idx).isSome
  | some (.flit ft lit) => (floatLit ft lit matches .ok _)
  | some (.castAt lbl pc _ a) => (match fn.stmtAt lbl pc with
    | some ⟨_, .cast op (.mk _ _) t, _⟩ => (op == .sitofp || op == .uitofp) && (t.elt matches .fp _)
    | _ => false) && (Kernel.entW P fn S fuel a).isSome
  | _ => false

/-- **Whether an obligation of a path's first block holds at a thread's entry**, for program `P`,
kernel `fn`, fuel, the parameters `bs` of the footprint's buffers and the block's summary `S`:
`Cond.ok x` when `x` is a word `Kernel.entW` reads, `null` or a node `Kernel.entNode` accepts;
`Cond.bool x` when `x` is a word; `Cond.mem es` when each effect of `es` is a load of a `byval`
copy (`Kernel.copyAt`). -/
def Kernel.entOk (P : Program) (fn : Func) (fuel : Nat) (bs : List Nat) (S : Summary) :
    Cond → Bool
  | .ok x => (Kernel.entW P fn S fuel x).isSome || (x matches .null) ||
    match x with
    | .node j => Kernel.entNode P fn fuel bs S j
    | _ => false
  | .bool x => (Kernel.entW P fn S fuel x).isSome
  | .mem es => es.all fun
    | .load lbl pc p => Kernel.copyAt P fn fuel [S] lbl pc p
    | _ => false

/-- **Whether an obligation holds at every valuation**, for the block's summary `S`: an integer
constant or `null` evaluates (`Cond.ok`), an integer constant is a word (`Cond.bool`), a float
constant node that `floatLit` gives evaluates, and no effect runs (`Cond.mem []`). -/
def Kernel.freeOk (S : Summary) : Cond → Bool
  | .ok (.int _ _) | .ok .null | .bool (.int _ _) | .mem [] => true
  | .ok (.node j) => match S.nodes[j]? with
    | some (.flit ft lit) => (floatLit ft lit matches .ok _)
    | _ => false
  | _ => false

/-- **An obligation `Kernel.freeOk` accepts holds at every valuation**, for every summary `S`
and valuation `V`, on `S`'s node values at `V`. -/
theorem Kernel.freeOk_holds {S : Summary} {d : Cond} (h : Kernel.freeOk S d = true)
    (V : Valuation) : d.Holds V (vals V S.nodes) := by
  cases d with
  | ok x =>
    cases x with
    | int _ _ => exact ⟨_, rfl⟩
    | null => exact ⟨_, rfl⟩
    | node j =>
      cases hj : S.nodes[j]? with
      | none => simp [Kernel.freeOk, hj] at h
      | some nd =>
        cases nd with
        | flit ft lit =>
          cases hl : floatLit ft lit with
          | error e => simp [Kernel.freeOk, hj, hl] at h
          | ok x => exact ⟨x, SVal.node_eval_of hj (by simp only [SNode.eval]; exact hl)⟩
        | _ => simp [Kernel.freeOk, hj] at h
    | reg _ => simp [Kernel.freeOk] at h
  | bool x =>
    cases x with
    | int _ _ => exact ⟨_, _, rfl⟩
    | _ => simp [Kernel.freeOk] at h
  | mem es =>
    cases es with
    | nil => exact ⟨_, rfl⟩
    | cons _ _ => simp [Kernel.freeOk] at h

/-- **A path whose blocks' obligations `Kernel.freeOk` accepts is guarded from every
valuation**, for every flag: `PathGuard` asks each block's obligations at its entry valuation,
and each holds at every valuation (`Kernel.freeOk_holds`). -/
theorem Kernel.pathGuard_free (contract : Bool) :
    ∀ {ps : List (Nat × List Cond × Summary)},
      ps.all (fun b => b.2.1.all (Kernel.freeOk b.2.2)) = true → ∀ V,
        PathGuard contract V ps
  | [], _, _ => trivial
  | [(_, ds, S)], h, V => fun d hd => Kernel.freeOk_holds
      (List.all_eq_true.1 (by simpa using h) d hd) V
  | (_, ds, S) :: (l', ds', S') :: ps, h, V => by
    rw [List.all_cons, Bool.and_eq_true] at h
    exact ⟨fun d hd => Kernel.freeOk_holds (List.all_eq_true.1 h.1 d hd) V,
      fun _ => Kernel.pathGuard_free contract h.2 _⟩

/-- **Whether a path is guarded at every thread's entry, read on its first block's nodes**, for
program `P`, kernel `fn`, fuel and the parameters `bs` of the footprint's buffers: the first
block's nodes read only nodes before them (`Kernel.ordered`), its exit is no `phi`, its effects
allocate nothing, each of its obligations passes `Kernel.entOk`, and each obligation of the
later blocks passes `Kernel.freeOk`. The empty path passes. -/
def Kernel.entryTest (P : Program) (fn : Func) (fuel : Nat) (bs : List Nat) :
    List (Nat × List Cond × Summary) → Bool
  | [] => true
  | (_, ds, S) :: E => Kernel.ordered S && !(S.exit matches .phi ..) &&
    !SEff.allocates S.effs && ds.all (Kernel.entOk P fn fuel bs S) &&
    E.all fun b => b.2.1.all (Kernel.freeOk b.2.2)

/-- **A thread's entry valuation has the start's shape at a buffer's block**, for every footprint
`F`, arguments `args` and memory `m` of `F.Pre` (`hP`), start from `m` giving grid `g` (`h`),
memory `M` of `Kernel.Foot.Keeps` at `g`'s memory (`hM`), buffer `e` of `F` whose argument names
block `cb` (`hc`), context, step count and frame: the entry valuation on `M` has `m`'s shape at
`cb` (`Kernel.Foot.Pre.start_shape`, `Grid.start_blocks`; `Kernel.Foot.Keeps` changes only the
block's bytes). The premise on the memory of `Kernel.Foot.Pre.gep_ok`. -/
theorem Kernel.Foot.entry_shape {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {T : Nat → Prop} {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem T M) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    {cb : Nat} (hc : Kernel.argBlock fn args e.param = some cb) (cx : Ctx) (n : Nat)
    (f : Frame) : m.SameShape (· = cb) (Valuation.entry cx n M f).mem := by
  obtain ⟨cb', hcb', ⟨xblk, hxblk, -⟩, -⟩ := hP.bufs e he
  rw [hc, Option.some.injEq] at hcb'
  subst hcb'
  obtain ⟨bs, hMb, -⟩ := hM.2 e he cb hc xblk (Grid.start_blocks h hxblk)
  rintro b' rfl
  rw [Kernel.Foot.Pre.start_shape hP he hc h b' rfl, Grid.start_blocks h hxblk]
  show _ = (M.blocks b').map Block.shape
  rw [hMb]
  rfl

/-- **An obligation `Kernel.entOk` accepts holds at a thread's entry valuation**, for every
footprint `F`, program `P`, kernel `fn` that is its entry of its name (`hfn`), arguments `args`
and memory `m` of `F.Pre` (`hP`) whose integer arguments are words (`hI`), valid launch `L`
(`hv`), start `(g, c)` (`h`), thread `k` of `g` (`hk`) with frame `f` (`hf`), memory `M` of
`Kernel.Foot.Keeps` at a set `T` of threads with `k` (`hM`, `hT`), step count `n`, ordered
summary `S` (`ho`) whose exit is no `phi` (`hx`) and whose effects allocate nothing (`hal`), and
obligation `d` that `Kernel.entOk` accepts at the parameters of `F`'s buffers: `d` holds at
thread `k`'s entry valuation on `M` with `S`'s node values there. A word has its value
(`Kernel.entW_val`, at the registers `Kernel.Foot.Pre.ints_regs` gives); a copy's load its
argument (`Kernel.Foot.copy_val`), and the first field of a struct's (`SNode.extract_load`); a
buffer's `getelementptr` some value on every memory of the start's shape at the buffer's block
(`Kernel.Foot.Pre.base_val`, `Kernel.Foot.Pre.gep_ok`); a float constant its literal's; an
integer-to-float cast of a word its rounding (`SNode.eval_castAt`, `intToFloat`); and a
run of copies' loads succeeds (`SEff.run_loads`). -/
theorem Kernel.Foot.entOk_holds {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args)
    (hv : L.Valid) (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat}
    (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f]) {T : Nat → Prop}
    {M : Mem} (hM : Kernel.Foot.Keeps F fn args g.mem T M) (hT : T k) (n : Nat) {fuel l : Nat}
    {ds : List Cond} {S : Summary} (ho : Kernel.ordered S = true)
    (hx : ∀ x d e, S.exit ≠ .phi x d e) (hal : SEff.allocates S.effs = false) {d : Cond}
    (hd : Kernel.entOk P fn fuel (F.bufs.map (·.param)) S d = true)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    d.Holds (Valuation.entry (c k) n M f) (vals (Valuation.entry (c k) n M f) S.nodes) := by
  obtain ⟨hn, hPr, hfn', hE, -, hregs⟩ := Kernel.start_entry h hk hf M n hfn
  have hR : ∀ r q w, Kernel.paramOf fn r = some q → fn.params[q]?.map (·.ty) = some (.int w) →
      ∃ b : BitVec w, (Valuation.entry (c k) n M f).regs r = some (.bits w b) := by
    intro r q w hq ht
    obtain ⟨b, -, hb⟩ := Kernel.Foot.Pre.ints_regs hP hI h hk hf hfn r q w hq ht
    exact ⟨b, by rw [hregs]; exact hb⟩
  have hW := Kernel.entW_val hv hR hPr hfn' hE ho
  have hMk : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x :=
    hM.1 k hT
  have hx1 : ∀ b ∈ [(l, ds, S)], ∀ x d e, b.2.2.exit ≠ .phi x d e := by
    intro b hb; rw [List.mem_singleton] at hb; subst hb; exact hx
  have ho1 : ∀ b ∈ [(l, ds, S)], Kernel.ordered b.2.2 = true := by
    intro b hb; rw [List.mem_singleton] at hb; subst hb; exact ho
  have hload : ∀ {lbl pc p}, Kernel.copyAt P fn fuel [S] lbl pc p = true →
      ∃ v, ∀ vs, (SNode.load lbl pc p).eval (Valuation.entry (c k) n M f) vs = .ok v :=
    fun hc => Kernel.Foot.copy_val hP h hk hf hMk n hc hfn
  match d, hd with
  | .bool x, hd =>
    obtain ⟨w, hw⟩ := Option.isSome_iff_exists.1 hd
    obtain ⟨b, hb⟩ := hW fuel hw
    exact ⟨w, b, hb⟩
  | .mem es, hd =>
    simp only [Kernel.entOk, List.all_eq_true] at hd
    refine SEff.run_loads (fun e he => ?_) _
    have he' := hd e he
    match e, he' with
    | .load lbl pc p, he' =>
      obtain ⟨v, hv'⟩ := hload he'
      exact ⟨lbl, pc, p, v, rfl, hv' _⟩
  | .ok x, hd =>
    simp only [Kernel.entOk, Bool.or_eq_true] at hd
    rcases hd with (hw | hnull) | hnd
    · obtain ⟨w, hw⟩ := Option.isSome_iff_exists.1 hw
      obtain ⟨b, hb⟩ := hW fuel hw
      exact ⟨_, hb⟩
    · cases x with
      | null => exact ⟨_, rfl⟩
      | _ => simp at hnull
    · cases x with
      | node j =>
        simp only [Kernel.entNode] at hnd
        split at hnd
        · rename_i lbl pc p hj
          obtain ⟨v, hv'⟩ := hload hnd
          exact ⟨v, SVal.node_eval_of hj (hv' _)⟩
        · rename_i i hj
          split at hnd
          · rename_i lbl pc p hi
            rw [Bool.and_eq_true] at hnd
            obtain ⟨hc, hst⟩ := hnd
            split at hst
            · rename_i dst vol t ts sp o al md hs
              obtain ⟨v, hv'⟩ := hload hc
              have hij : i < j := Kernel.ordered_lt ho hj (by simp [SNode.opnds])
              have hiv : (SVal.node i).eval (Valuation.entry (c k) n M f)
                  (vals (Valuation.entry (c k) n M f) (S.nodes.take j)) = .ok v :=
                SVal.eval_ok_take (SVal.node_eval_of hi (hv' _)) fun i' hi' _ => by
                  cases hi'; exact hij
              obtain ⟨y, ys, -, hy⟩ := SNode.extract_load (Valuation.stmt_of_fn hfn' hs)
                (hv' _) hiv
              exact ⟨y, SVal.node_eval_of hj hy⟩
            · cases hst
          · cases hnd
        · rename_i lbl pc base idx hj
          simp only [Bool.and_eq_true] at hnd
          obtain ⟨⟨hsp, hbp⟩, hiw⟩ := hnd
          obtain ⟨dst, fl, src, a, pv, ix, md, hst, ha⟩ := Kernel.gepSpace_some hsp
          obtain ⟨i, hbi, hbs⟩ : ∃ i, Kernel.bufParam P.layout fn fuel [S] base = some i ∧
              (F.bufs.map (·.param)).contains i = true := by
            cases hb : Kernel.bufParam P.layout fn fuel [S] base with
            | none => rw [hb] at hbp; cases hbp
            | some i => rw [hb] at hbp; exact ⟨i, rfl, hbp⟩
          obtain ⟨e', heF, rfl⟩ : ∃ e' ∈ F.bufs, e'.param = i := by simpa using hbs
          obtain ⟨w, hw⟩ := Option.isSome_iff_exists.1 hiw
          obtain ⟨b, hb⟩ := hW fuel hw
          obtain ⟨cb, hcb, hg⟩ := Kernel.Foot.Pre.gep_ok hP heF ha fl src b
          have hbase := Kernel.Foot.Pre.base_val (l := l) (ds := ds) (ps := []) hP h hk hf hMk n
            hx1 ho1 hbi hcb (Kernel.Foot.Pre.block_ne hP heF hcb) hal (fun _ h => by cases h)
            (Kernel.Foot.Keeps.space hP h hM heF hcb) hfn
          obtain ⟨v, hgv⟩ := hg _ (Kernel.Foot.entry_shape hP h hM heF hcb (c k) n f)
          have hop : ∀ y ∈ [base, idx], ∀ i', y = .node i' → i' < S.nodes.length → i' < j :=
            fun y hy i' hi' _ => Kernel.ordered_lt ho hj (by
              subst hi'; simpa [SNode.opnds] using hy)
          refine ⟨v, SVal.node_eval_of hj (SNode.eval_gep_at hfn' hPr hst
            (SVal.eval_ok_take hb (hop idx (by simp))) (SVal.eval_ok_take hbase
              (hop base (by simp))) hgv)⟩
        · rename_i ft lit hj
          cases hl : floatLit ft lit with
          | error e => simp [hl] at hnd
          | ok y => exact ⟨y, SVal.node_eval_of hj (by simp only [SNode.eval]; exact hl)⟩
        · rename_i lbl pc n' a hj
          rw [Bool.and_eq_true] at hnd
          obtain ⟨hst, hiw⟩ := hnd
          obtain ⟨w, hw⟩ := Option.isSome_iff_exists.1 hiw
          obtain ⟨b, hb⟩ := hW fuel hw
          have hb' := SVal.eval_ok_take hb fun i hi _ =>
            Kernel.ordered_lt ho hj (by subst hi; simp [SNode.opnds])
          split at hst
          · rename_i dst op s y t md hs
            rw [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, beq_iff_eq] at hst
            obtain ⟨hop, hfp⟩ := hst
            cases ht : t.elt with
            | fp fb =>
              have hc : ∀ l M' ch, ∃ v, castV l M' op s (.bits w b) t ch = .ok v := by
                intro l M' ch
                rcases hop with rfl | rfl <;>
                  simp [castV, ht, lanes, intToFloat, pure, Except.pure]
              obtain ⟨v, hv⟩ := hc (Valuation.entry (c k) n M f).ctx.prog.layout
                (Valuation.entry (c k) n M f).mem
                fun i => (Valuation.entry (c k) n M f).ctx.oracle
                  (Nat.pair ((Valuation.entry (c k) n M f).k + n') i)
              exact ⟨v, SVal.node_eval_of hj (by
                rw [SNode.eval_castAt (Valuation.stmt_of_fn hfn' hs), hb']
                exact hv)⟩
            | _ => simp [ht] at hfp
          · cases hst
        · cases hnd
      | _ => simp at hnd

/-- **A path `Kernel.entryTest` accepts is guarded at every thread's entry**, for every footprint
`F`, program `P`, kernel `fn` that is its entry of its name (`hfn`), arguments `args` and memory
`m` of `F.Pre` (`hP`) whose integer arguments are words (`hI`), valid launch `L` (`hv`; of any
shape), start `(g, c)` (`h`), thread `k` of `g` (`hk`) with frame `f` (`hf`), memory `M` of
`Kernel.Foot.Keeps` at a set `T` of threads with `k` (`hM`, `hT`), step count `n`, flag and path
that `Kernel.entryTest` accepts at the parameters of `F`'s buffers: the path meets `PathGuard`
from thread `k`'s entry valuation on `M`. Its first block's obligations hold there
(`Kernel.Foot.entOk_holds`), and the later blocks' at every valuation (`Kernel.pathGuard_free`). -/
theorem Kernel.Foot.entry_guard {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args)
    (hv : L.Valid) (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat}
    (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f]) {T : Nat → Prop}
    {M : Mem} (hM : Kernel.Foot.Keeps F fn args g.mem T M) (hT : T k) (n : Nat)
    (contract : Bool) {fuel : Nat} {p : List (Nat × List Cond × Summary)}
    (ht : Kernel.entryTest P fn fuel (F.bufs.map (·.param)) p = true)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    PathGuard contract (Valuation.entry (c k) n M f) p := by
  match p, ht with
  | [], _ => trivial
  | (l, ds, S) :: E, ht =>
    simp only [Kernel.entryTest, Bool.and_eq_true, Bool.not_eq_true'] at ht
    obtain ⟨⟨⟨⟨ho, hx⟩, hal⟩, hds⟩, hE⟩ := ht
    have hx' : ∀ x d e, S.exit ≠ .phi x d e := by
      intro x d e he
      rw [he] at hx
      cases hx
    have hd : ∀ d ∈ ds, d.Holds (Valuation.entry (c k) n M f)
        (vals (Valuation.entry (c k) n M f) S.nodes) := fun d hd' =>
      Kernel.Foot.entOk_holds (l := l) (ds := ds) hP hI hv h hk hf hM hT n ho hx' hal
        (List.all_eq_true.1 hds d hd') hfn
    match E, hE with
    | [], _ => exact hd
    | (l', ds', S') :: E', hE => exact ⟨hd, fun _ => Kernel.pathGuard_free contract hE _⟩

/-- **A counted loop's footprint's launches are valid**: for every program `P`, kernel `fn`,
flag, fuel and footprint `Fo` of `Kernel.footLoopOf` (`h`), a launch of `Fo`'s test
(`Kernel.loopLaunch`) is `Launch.Valid`. -/
theorem Kernel.footLoopOf_valid {P : Program} {fn : Func} {c : Bool} {fuel : Nat}
    {Fo : Kernel.Foot} {La : Launch} (h : Kernel.footLoopOf P fn c fuel = some Fo)
    (hLa : Fo.launch La = true) : La.Valid := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, -, -, -, -, -,
    -, -, -, -, -, -, rfl⟩ := Kernel.footLoopOf_some h
  simp only [Kernel.loopLaunch, Bool.and_eq_true] at hLa
  exact Launch.Valid.of_valid hLa.1.1

/-- **What `Kernel.safe_of_split_in` leaves**, for program `P`, kernel `fn`, footprint `Fo`,
launch `La`, arguments `args` and memory `m`: `Kernel.SplitRest` without the guard of the path
in, at `Kernel.splitOf`'s chain, loop and obligations, at every start, each thread `k` with frame
`f` and memory `M` of the invariant that walks the path in from its entry valuation meets
`Kernel.LoopRest`. -/
def Kernel.LoopIn (P : Program) (fn : Func) (Fo : Kernel.Foot) (La : Launch) (args : List Val)
    (m : Mem) : Prop :=
  ∀ C F L ds, Kernel.splitOf P fn = some (C, F, L, ds) →
    ∀ ch ω g c, Grid.start P fn La args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        WalkWith (Kernel.loopFlag P fn) (Valuation.entry (c k) 0 M f) ((C.l, C.ds, C.S) :: C.E) →
          Kernel.LoopRest (Kernel.loopFlag P fn) fn C F L ds Fo La args g.mem k
            (Valuation.entry (c k) 0 M f)

/-- **Whether a kernel's path in is guarded at every thread's entry**, for program `P` and
kernel `fn`: `Kernel.entryTest` at fuel 40 accepts the path in of `Kernel.splitOf`'s chain at
the parameters of the buffers of `Kernel.footLoopOf`'s footprint at `Kernel.loopFlag` and fuel
40; `false` when either gives none. -/
def Kernel.entryIn (P : Program) (fn : Func) : Bool :=
  match Kernel.splitOf P fn, Kernel.footLoopOf P fn (Kernel.loopFlag P fn) 40 with
  | some (C, _, _, _), some Fo =>
    Kernel.entryTest P fn 40 (Fo.bufs.map (·.param)) ((C.l, C.ds, C.S) :: C.E)
  | _, _ => false

/-- **`Kernel.SplitRest` from `Kernel.LoopIn` at a kernel `Kernel.entryIn` accepts**, for every
program `P`, kernel `fn` that is its entry of its name (`hfn`), footprint `Fo` of
`Kernel.footLoopOf` at `Kernel.loopFlag` and fuel 40 (`h`), launch `La` of `Fo`'s test (`hLa`),
and arguments and memory of `Fo.Pre` (`hP`) whose integer arguments are words (`hI`): the guard
of the path in at each thread's entry valuation is `Kernel.Foot.entry_guard` (the launch is valid
by `Kernel.footLoopOf_valid`). -/
theorem Kernel.splitRest_of_in {P : Program} {fn : Func} {Fo : Kernel.Foot} {La : Launch}
    {args : List Val} {m : Mem} (he : Kernel.entryIn P fn = true)
    (h : Kernel.footLoopOf P fn (Kernel.loopFlag P fn) 40 = some Fo) (hLa : Fo.launch La = true)
    (hP : Fo.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args)
    (hR : Kernel.LoopIn P fn Fo La args m) (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.SplitRest P fn Fo La args m := by
  intro C F L ds hso ch ω g c hst k hk M f hM hA hfr
  have ht : Kernel.entryTest P fn 40 (Fo.bufs.map (·.param)) ((C.l, C.ds, C.S) :: C.E) = true := by
    simpa only [Kernel.entryIn, hso, h] using he
  exact ⟨Kernel.Foot.entry_guard hP hI (Kernel.footLoopOf_valid h hLa) hst hk hfr hM
      (Nat.le_refl k) 0 _ ht hfn,
    hR C F L ds hso ch ω g c hst k hk M f hM hA hfr⟩

/-- **The decided premises of `Kernel.safe_of_split_in`**, for program `P` and kernel `fn`:
`Kernel.splitCheck` and `Kernel.entryIn`. -/
def Kernel.splitInCheck (P : Program) (fn : Func) : Bool :=
  Kernel.splitCheck P fn && Kernel.entryIn P fn

/-- **A kernel `Kernel.splitInCheck` accepts is safe at every launch of its footprint's test,
from `Kernel.LoopIn`**: `Kernel.safe_of_split` with `Kernel.SplitRest` from
`Kernel.splitRest_of_in`, for every program `P`, kernel `fn` that is its entry of its name
(`hfn`) and passes its check (`hf`), module globals of the start's kinds (`hg`), footprint `Fo` of
`Kernel.footLoopOf` at `Kernel.loopFlag` and fuel 40 (`h`), launch `La` of `Fo`'s test (`hLa`),
arguments and memory of `Fo.Pre` (`hP`) whose integer arguments are words (`hI`), and
admission. -/
theorem Kernel.safe_of_split_in {P : Program} {fn : Func} {Fo : Kernel.Foot} {La : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (hs : Kernel.splitInCheck P fn = true)
    (h : Kernel.footLoopOf P fn (Kernel.loopFlag P fn) 40 = some Fo) (hLa : Fo.launch La = true)
    (hP : Fo.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : Kernel.LoopIn P fn Fo La args m)
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList La.dynShared = true := by rfl) :
    Kernel.Safe P fn La args m adm (fun m => some m.blocks) := by
  rw [Kernel.splitInCheck, Bool.and_eq_true] at hs
  exact Kernel.safe_of_split hs.1 h hLa hP hI hf hg
    (Kernel.splitRest_of_in hs.2 h hLa hP hI hR hfn) hfn hsh

/-- `mojo_split_in n := P fn`: the theorem `n`, `Kernel.Safe` of kernel `fn` of program `P` at
every launch of its footprint's test (`Kernel.footLoopOf` at `Kernel.loopFlag` and fuel 40),
every arguments and memory of its caller's side whose integer arguments are words
(`Kernel.intArgsOk`), from the kernel's check, the module's globals, the shared memory at the
launch and `Kernel.LoopIn`: `Kernel.safe_of_split_in` with `Kernel.splitInCheck` decided by the
kernel (`Kernel.splitCmd`: a refused kernel fails with the command's error and adds nothing). -/
syntax (name := mojoSplitIn) "mojo_split_in " ident " := " term:max term:max : command

open Lean Elab Command in
elab_rules : command
  | `(mojo_split_in $n := $P $fn) => do
    let thm ← `(
    /-- **A kernel safe at every launch of its footprint's test, from `Kernel.LoopIn`**:
    `Kernel.safe_of_split_in` with `Kernel.splitInCheck` decided by the kernel
    (`mojo_split_in`); one kernel, every launch, arguments and memory of its footprint. -/
    theorem $n {Fo : Kernel.Foot} {La : Launch} {args : List Val} {m : Mem}
        {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
        (h : Kernel.footLoopOf $P $fn (Kernel.loopFlag $P $fn) 40 = some Fo)
        (hLa : Fo.launch La = true) (hP : Fo.Pre $fn ($P).layout args m)
        (hI : Kernel.intArgsOk $fn args = true) (hf : ($fn).check ($P).module = .ok ())
        (hg : ∀ g ∈ ($P).module.globals.toList,
          g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
        (hR : Kernel.LoopIn $P $fn Fo La args m)
        (hsh : sharedFits ($P).layout ($P).module.globals.toList La.dynShared = true) :
        Kernel.Safe $P $fn La args m adm (fun m => some m.blocks) :=
      Kernel.safe_of_split_in (by decide +kernel) h hLa hP (Kernel.intArgsOk_sound hI) hf hg hR
        (hsh := hsh))
    Kernel.splitCmd "mojo_split_in" "Kernel.splitInCheck" n (← `(Kernel.splitInCheck $P $fn))
      thm

end MojoProof.Sym
