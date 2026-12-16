import MojoProof.LLVM.Import

/-!
# Import: what an imported program's intrinsic registry and names are

Theorems about `Module.check` (MojoProof/LLVM/Import.lean), the importer's last step: its intrinsic
registry holds each declaration of the module under its name with the member `Intrinsic.ofDecl`
reads (`Module.check_intrinsics`), so a declaration of `llvm.lifetime.start.p0` is looked up as
`.lifetime true` and no other name is (`Module.check_lifetimeStart`, `Module.check_lookup_name`,
`Module.check_lookup_lifetime`), and an imported module holds no name LangRef reserves
(`Module.check_reservedBad`).
-/

namespace MojoProof.LLVM

/-- An `Except` `mapM` that succeeds pairs its input and output lists: each output is `f` of an
input, and each input's `f` is an output. -/
private theorem mapM_ok {α β ε : Type} {f : α → Except ε β} :
    ∀ {l : List α} {ys : List β}, l.mapM f = .ok ys →
      (∀ y ∈ ys, ∃ x ∈ l, f x = .ok y) ∧ (∀ x ∈ l, ∃ y ∈ ys, f x = .ok y)
  | [], ys, h => by
    simp only [List.mapM_nil, pure, Except.pure, Except.ok.injEq] at h; subst h; simp
  | a :: l, ys, h => by
    simp only [List.mapM_cons, bind, Except.bind, pure, Except.pure] at h
    split at h
    · cases h
    · rename_i b hb
      split at h
      · cases h
      · rename_i bs hbs
        simp only [Except.ok.injEq] at h; subst h
        obtain ⟨ih1, ih2⟩ := mapM_ok hbs
        constructor
        · intro y hy
          rcases List.mem_cons.mp hy with rfl | hy
          · exact ⟨a, List.mem_cons_self, hb⟩
          · obtain ⟨x, hx, hfx⟩ := ih1 y hy
            exact ⟨x, List.mem_cons_of_mem _ hx, hfx⟩
        · intro x hx
          rcases List.mem_cons.mp hx with rfl | hx
          · exact ⟨b, List.mem_cons_self, hb⟩
          · obtain ⟨y, hy, hfy⟩ := ih2 x hx
            exact ⟨y, List.mem_cons_of_mem _ hy, hfy⟩

/-- `Module.check`'s intrinsic registry: each entry is a declaration (a function with no blocks)
of the module, under its name, with the member `Intrinsic.ofDecl` reads from its name and
signature; and each declaration of the module has an entry under its name. -/
theorem Module.check_intrinsics {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) :
    (∀ p ∈ P.intrinsics, ∃ f ∈ m.funcs.toList, f.blocks.isEmpty ∧ f.name = p.1 ∧
      Intrinsic.ofDecl f.name f.ret (f.params.map (·.ty)) = some p.2) ∧
    (∀ f ∈ m.funcs.toList, f.blocks.isEmpty → ∃ i, (f.name, i) ∈ P.intrinsics) := by
  unfold Module.check at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  repeat' split at h
  all_goals (try (cases h; done))
  all_goals (try contradiction)
  simp only [Except.ok.injEq] at h; subst h
  obtain ⟨h1, h2⟩ := mapM_ok ‹_›
  constructor
  · intro p hp
    obtain ⟨f, hf, hfp⟩ := h1 p hp
    obtain ⟨hf', hb⟩ := List.mem_filter.mp hf
    repeat' split at hfp
    all_goals (try contradiction)
    simp only [Except.ok.injEq] at hfp; subst hfp; exact ⟨f, hf', hb, rfl, ‹_›⟩
  · intro f hf hb
    obtain ⟨p, hp, hfp⟩ := h2 f (List.mem_filter.mpr ⟨hf, hb⟩)
    repeat' split at hfp
    all_goals (try contradiction)
    simp only [Except.ok.injEq] at hfp; subst hfp; exact ⟨_, hp⟩

/-- An association list whose entries under `k` all hold `v`, and that has one, looks `k` up to
`v`. -/
private theorem lookup_const {α : Type} {k : String} {v : α} :
    ∀ {l : List (String × α)}, (∀ p ∈ l, p.1 = k → p.2 = v) → (∃ w, (k, w) ∈ l) →
      l.lookup k = some v
  | [], _, ⟨_, hw⟩ => by cases hw
  | (a, b) :: l, h, ⟨w, hw⟩ => by
    by_cases hk : a = k
    · subst hk
      simp only [List.lookup_cons, beq_self_eq_true]
      exact congrArg some (h _ List.mem_cons_self rfl)
    · have hk' : (k == a) = false := beq_false_of_ne (Ne.symm hk)
      simp only [List.lookup_cons, hk']
      refine lookup_const (fun p hp => h p (List.mem_cons_of_mem _ hp)) ⟨w, ?_⟩
      rcases List.mem_cons.mp hw with hw | hw
      · cases hw; exact absurd rfl hk
      · exact hw

/-- On an imported program, the registry looks `llvm.lifetime.start.p0` up to `lifetime true`
when the module declares it (`Module.check_intrinsics`, `Intrinsic.ofDecl_lifetimeStart`). -/
theorem Module.check_lifetimeStart {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) {f : Func} (hf : f ∈ m.funcs.toList) (hb : f.blocks.isEmpty)
    (hn : f.name = "llvm.lifetime.start.p0") :
    P.intrinsics.lookup "llvm.lifetime.start.p0" = some (.lifetime true) := by
  obtain ⟨h1, h2⟩ := Module.check_intrinsics h
  obtain ⟨i, hi⟩ := h2 f hf hb
  refine lookup_const (fun p hp hk => ?_) ⟨i, hn ▸ hi⟩
  obtain ⟨g, -, -, hg, hgp⟩ := h1 p hp
  rw [hg, hk] at hgp
  exact Intrinsic.ofDecl_lifetimeStart hgp

/-- On an imported program, the registry looks a name up to `lifetime true` only when the name is
`llvm.lifetime.start.p0`: each entry is a declaration's, whose member `Intrinsic.ofDecl` takes by
the declaration's name (`Module.check_intrinsics`, `Intrinsic.name_lifetimeStart`). -/
theorem Module.check_lookup_name {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) {g : String} (hl : P.intrinsics.lookup g = some (.lifetime true)) :
    g = "llvm.lifetime.start.p0" := by
  obtain ⟨l₁, l₂, hl, -⟩ := List.lookup_eq_some_iff.1 hl
  obtain ⟨f, -, -, hg, hgp⟩ :=
    (Module.check_intrinsics h).1 _ (hl ▸ List.mem_append_right l₁ List.mem_cons_self)
  have hc := List.find?_some hgp
  simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at hc
  rw [hg] at hc
  rcases hc.1 with hc | hc
  · rw [Intrinsic.name_lifetimeStart.mpr rfl] at hc
    exact (Option.some.inj hc).symm
  · simp [Intrinsic.amdName] at hc

/-- On an imported program, the registry looks a declaration's name up to `lifetime true` exactly
when the name is `llvm.lifetime.start.p0` (`Module.check_lookup_name`,
`Module.check_lifetimeStart`). -/
theorem Module.check_lookup_lifetime {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) {f : Func} (hf : f ∈ m.funcs.toList) (hb : f.blocks.isEmpty) :
    P.intrinsics.lookup f.name = some (.lifetime true) ↔ f.name = "llvm.lifetime.start.p0" :=
  ⟨Module.check_lookup_name h, fun hn => hn ▸ Module.check_lifetimeStart h hf hb hn⟩

/-- An imported module holds no name LangRef reserves (`Module.reservedBad`, the importer's first
rule after the data layout): no defined function in the namespace `llvm.`, no global in it. -/
theorem Module.check_reservedBad {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) : m.reservedBad = none := by
  unfold Module.check at h
  simp only [bind, Except.bind] at h
  split at h
  · cases h
  · split at h
    · cases h
    · rename_i hn
      cases hr : m.reservedBad with
      | none => rfl
      | some e => exact absurd (by rw [hr]; rfl) (hn e)

end MojoProof.LLVM
