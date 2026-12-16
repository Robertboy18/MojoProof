import MojoProof.Sem.ContractOff
import MojoProof.LLVM.ImportThm
import MojoProof.Sym.Exec

/-!
# The lifetime start read by the program's registry, and the statements in that reading

`lifetimeStarted` reads a call of `llvm.lifetime.start.p0` by the callee's name. Before it did, it
read the callee by the program's intrinsic registry, a reading that needs the context. This module
keeps that reading, `MojoProof.Sem.lifetimeStartedCtx`, and shows on every program the importer
builds that the two agree:
* `MojoProof.Sem.lifetimeStartedCtx_eq`: on a program imported from `m` (`m.check sha = .ok
  c.prog`) and a function whose calls `Func.callsBad` passes in `m`, the registry's reading is the
  callee's name, from `Func.callsBad_target`, `Module.check_reservedBad`,
  `Module.check_lifetimeStart` and `Module.check_lookup_name`;
* `MojoProof.Sem.lifetimeStartedCtx_contractOff`: removing the flags keeps the registry's reading,
  in a program of the same intrinsics, imported or not (`lifetimeStarted_contractOff`'s statement
  in the old reading, proved on its own, since it holds without the import);
* `MojoProof.Sym.exec_alloca_ctx`: `exec_alloca`'s statement in the old reading, with the import
  and `Func.callsBad` hypotheses, as a corollary of `exec_alloca` through
  `lifetimeStartedCtx_eq`.
`MojoProofTest.GemvEntryRun` states `SEff.apply_alloca_at`'s old form the same way. These are
tests of the library's lemmas at the old reading, not library declarations: no theorem of the
library reads `lifetimeStartedCtx`.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- The function calls, on register `r`, a callee the program's registry looks up to `lifetime
true`: how `lifetimeStarted` read the call before it read the callee by its name. On an imported
program and a function whose calls `Func.callsBad` passes, the two agree (`lifetimeStartedCtx_eq`),
so the statements written with this reading follow from those with `lifetimeStarted`. -/
def lifetimeStartedCtx (c : Ctx) (fn : Func) (r : Nat) : Bool :=
  fn.blocks.any fun b => b.stmts.any fun st => match st.inst with
    | .call _ _ (.fn g) [(.mk _ (.loc r'), _)] =>
      r' == r && (c.prog.intrinsics.lookup g matches some (.lifetime true))
    | _ => false

/-- `Array.any` of two tests that agree on every member of the array. -/
private theorem any_congr_mem {α : Type} {xs : Array α} {p q : α → Bool}
    (h : ∀ x ∈ xs, p x = q x) : xs.any p = xs.any q :=
  Bool.eq_iff_iff.2 (by
    simp only [Array.any_eq_true]
    exact ⟨fun ⟨i, hi, hp⟩ => ⟨i, hi, h _ (Array.getElem_mem hi) ▸ hp⟩,
      fun ⟨i, hi, hq⟩ => ⟨i, hi, (h _ (Array.getElem_mem hi)).symm ▸ hq⟩⟩)

/-- On a program imported from `m` and a function whose calls `Func.callsBad` passes in `m`, the
registry's reading of the lifetime start is the callee's name: each call's callee names a function
of `m` (`Func.callsBad_target`); `llvm.lifetime.start.p0` names a declaration, as `m` defines no
function in the namespace `llvm.` (`Module.check_reservedBad`), which the registry looks up to
`lifetime true` (`Module.check_lifetimeStart`); and the registry looks no other name up to it
(`Module.check_lookup_name`). -/
theorem lifetimeStartedCtx_eq {m : Module} {sha : String} {c : Ctx} (h : m.check sha = .ok c.prog)
    {fn : Func} (hc : fn.callsBad m = none) : lifetimeStartedCtx c fn = lifetimeStarted fn := by
  have hg : ∀ g, (∃ d, m.funcs.find? (·.name == g) = some d) →
      (c.prog.intrinsics.lookup g matches some (.lifetime true)) =
        (g == "llvm.lifetime.start.p0") := by
    intro g ⟨d, hd⟩
    by_cases hn : g = "llvm.lifetime.start.p0"
    · subst hn
      have hdm : d ∈ m.funcs.toList := Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hd)
      have hdn : d.name = "llvm.lifetime.start.p0" := by simpa using Array.find?_some hd
      have hb : d.blocks.isEmpty := by
        have hr0 : m.funcs.toList.findSome? Func.reservedBad = none := by
          have hm := Module.check_reservedBad h
          unfold Module.reservedBad at hm
          cases hf : m.funcs.toList.findSome? Func.reservedBad with
          | none => rfl
          | some e => simp [hf, Option.orElse] at hm
        have hr := List.findSome?_eq_none_iff.1 hr0 d hdm
        have hp : "llvm.".toList.isPrefixOf "llvm.lifetime.start.p0".toList = true := by decide
        unfold Func.reservedBad at hr
        rw [hdn, hp] at hr
        cases he : d.blocks.isEmpty
        · rw [he] at hr; cases hr
        · rfl
      rw [Module.check_lifetimeStart h hdm hb hdn]
      simp
    · rw [beq_false_of_ne hn]
      split
      · rename_i heq; exact absurd (Module.check_lookup_name h heq) hn
      · rfl
  funext r
  unfold lifetimeStartedCtx lifetimeStarted
  refine any_congr_mem fun b hb => any_congr_mem fun st hs => ?_
  split
  · rename_i g _ _ _ heq
    simp only [heq, hg g (Func.callsBad_target hc hb hs heq)]
  · rename_i hne
    split
    · rename_i heq
      exact absurd heq (hne _ _ _ _ _ _)
    · rfl

/-- The flags removed keep the calls of `llvm.lifetime.start` read by the program's registry
(`lifetimeStartedCtx`), in a program of the same intrinsics: `lifetimeStarted_contractOff`'s
statement in the reading before `lifetimeStarted` read the callee by its name. -/
theorem lifetimeStartedCtx_contractOff (c : Ctx) {Q : Program}
    (hi : Q.intrinsics = c.prog.intrinsics) (o : Nat → Nat) (fn : Func) :
    lifetimeStartedCtx { c with prog := Q, oracle := o } fn.contractOff =
      lifetimeStartedCtx c fn := by
  funext r
  simp only [lifetimeStartedCtx, Func.contractOff_blocks, Array.any_map,
    LLVM.Block.contractOff_stmts, Function.comp_def, hi]
  congr 1; funext b; congr 1; funext st
  obtain ⟨_, i, _⟩ := st
  cases i <;> rfl

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- `exec_alloca` with the liveness read by the program's registry (`lifetimeStartedCtx`, the
reading before `lifetimeStarted` read the callee by its name), on a program imported from `m` and
a frame whose function's calls `Func.callsBad` passes in `m`: the two readings agree there
(`lifetimeStartedCtx_eq`). -/
theorem exec_alloca_ctx {m : Module} {sha : String} {c : Ctx} {s : Scope} {k : Nat} {f : Frame}
    {st : Stmt} {t : Ty} {cnt : Option TValue} {al : Option Nat} {n : Nat}
    (h : m.check sha = .ok c.prog) (hc : f.fn.callsBad m = none)
    (hmd : st.checkMd = .ok ()) (hi : st.inst = .alloca t cnt al) (hn1 : cnt = none → n = 1)
    (hn : ∀ ct cv, cnt = some (.mk ct cv) →
      ∃ (w : Nat) (b : BitVec w), evalV s ct cv = .ok (.bits w b) ∧ b.toNat = n)
    (hb : (s.mem.blocks (s.mem.fresh c.who.thread k)).isSome = false)
    (hp : c.prog.layout.allocaFits t al n = true) :
    exec c s k f st = .ok (.next { f.set st.res (some (.ptr ⟨s.mem.fresh c.who.thread k, 0⟩))
        none with pc := f.pc + 1, allocas := s.mem.fresh c.who.thread k :: f.allocas }
      (s.mem.alloc c.prog.layout c.prog.layout.allocaSpace (n * c.prog.layout.size t)
        (c.prog.layout.alignOf al t) (!(st.res.any (lifetimeStartedCtx c f.fn))) false
        (.thread c.who.thread)
        (place (c.prog.layout.ptr c.prog.layout.allocaSpace).1 (c.prog.layout.alignOf al t)
          (n * c.prog.layout.size t) (c.prog.layout.allocaSpace == 0) (c.addr (Nat.pair k 0)))
        (place (c.prog.layout.ptr 0).1 (c.prog.layout.alignOf al t) (n * c.prog.layout.size t)
          true (c.addr (Nat.pair k 1)))
        (num := some (s.mem.fresh c.who.thread k))).1) := by
  rw [lifetimeStartedCtx_eq h hc]; exact exec_alloca hmd hi hn1 hn hb hp

end MojoProof.Sym
