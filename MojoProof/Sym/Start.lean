import MojoProof.Sem.Grid
import MojoProof.Sym.Entry

/-!
# When a launch starts: `Grid.start` returns a grid

`Grid.start` (MojoProof/Sem/Grid.lean) faults or returns the start's grid and contexts. Every
result here is for every program, kernel, launch, argument values, memory, address choice and
oracle.

* `Mem.FreeAbove` (no block of the memory has a number from `next` on), `foldlM_res`,
  `allocNext_res` and `shared_res` are in MojoProof/Sem/Grid.lean, with their names, so that the
  semantics' own start results use them.
* `launchArgs_res`: on a memory with `Mem.FreeAbove` the arguments of a thread (`launchArgs`)
  are made when every `byval` copy can be placed and has no padding, of a type the semantics
  stores (`Func.byvalPlaced`, `Layout.encodes`), every
  `byval(T)` parameter's argument encodes as a `T` (`Layout.encode`) and every other
  parameter's attributes accept its argument on every memory that keeps the first memory's
  blocks (`withAttrs`, `Mem.KeepsBlocks`); `launchArgs_res_at`: the same at the memories of any
  property that every launch allocation keeps and the first memory has, a memory of which it
  returns.
* `Grid.start_ok`: the launch starts when the kernel is the module's ptx_kernel definition of
  its name (`Program.entry`) and passes its check (`Func.check`), the launch passes
  `Func.checkLaunch` (as many arguments as parameters, the block within the kernel's launch
  limits), the caller's memory is closed for the arguments (`Mem.Closed`), the globals and
  arguments are as above, the shared memory has addresses (`sharedFits`) and the kernel's `byval`
  copies have nonzero addresses. No premise is about the address
  choice or the oracle: `Grid.start` checks neither. The attributes are asked to accept only on
  the memories that keep the caller's blocks. `Grid.start_ok_at`: the same at the memories of any
  property that every launch allocation keeps and the caller's memory has (`Grid.start_ok` is
  its case at `Mem.KeepsBlocks`).
* `foldlM_range'_inv` (MojoProof/Sem/Grid.lean): an invariant indexed by the next number of a
  fold over consecutive numbers that succeeds, a case of `foldlM_idx_inv` (the same file), an
  invariant indexed by the position of a fold over any list that succeeds.
* `Grid.start_args`: the start's grid has `volume L.grid * volume L.block` threads, each at the
  start of the kernel with the arguments `launchArgs` makes for it, whose blocks the grid's memory
  keeps.
* `Param.byval?`, `byvalBlock`, `LaunchArg`: a parameter's `byval` type, the block `launchArgs`
  makes for such an argument, and what it makes for each parameter. `foldlM_zipIdx_inv`: an
  invariant indexed by the position of a fold over a list with its indices (`foldlM_idx_inv` at
  the list `xs.zipIdx`).
  `launchArgs_byval`: every value `launchArgs` makes is its `LaunchArg` in the memory it returns.
  `Thread.start_regs`: a started thread's frame holds each argument in the register its
  parameter names, for the first parameter naming it.
* `Mem.KeepsBlocks m m'`: every block of `m` is, unchanged, a block of `m'`; every launch
  allocation keeps it (`Mem.KeepsBlocks.allocNext`), and it is reflexive and transitive.
  `Kernel.launchArgs_kept`: the value `launchArgs` makes for a parameter with no `byval`
  (`Kernel.byval_none`) is what its attributes give on every memory that keeps the caller's
  blocks. `Kernel.start_args_at`: `Grid.start_args` with an invariant of the memories each
  thread's arguments are made from, which every launch allocation keeps.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- **A memory keeps another's blocks**: for every memories `m` and `m'`, every block of `m` is,
unchanged, a block of `m'`. Every launch allocation that succeeds keeps it
(`Mem.KeepsBlocks.allocNext`), so every memory at which `Grid.start` reads a parameter's
attributes keeps the caller's blocks (`Sym.Grid.start_ok_at`). -/
def Mem.KeepsBlocks (m m' : Mem) : Prop := ∀ c x, m.blocks c = some x → m'.blocks c = some x

/-- Every memory keeps its own blocks. -/
theorem Mem.KeepsBlocks.refl (m : Mem) : m.KeepsBlocks m := fun _ _ h => h

/-- A launch allocation that succeeds keeps the blocks a memory keeps (`Mem.allocNext_blocks`). -/
theorem Mem.KeepsBlocks.allocNext {l : Layout} {m m₁ m₂ : Mem} {space size align : Nat}
    {live readOnly : Bool} {owner : Owner} {addr gaddr : Nat} {init : List MemByte} {d : Nat}
    (h : m₁.allocNext l space size align live readOnly owner addr gaddr init = .ok (m₂, d))
    (hk : m.KeepsBlocks m₁) : m.KeepsBlocks m₂ :=
  fun _ _ hx => Mem.allocNext_blocks h (hk _ _ hx)

/-- **A memory keeps the blocks a memory it keeps keeps**: for every memories `m`, `m₁`, `m₂`, if
`m₁` keeps `m`'s blocks and `m₂` keeps `m₁`'s, `m₂` keeps `m`'s. -/
theorem Mem.KeepsBlocks.trans {m m₁ m₂ : Mem} (h₁ : m.KeepsBlocks m₁) (h₂ : m₁.KeepsBlocks m₂) :
    m.KeepsBlocks m₂ :=
  fun c x hx => h₂ c x (h₁ c x hx)

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The arguments of a thread are made, at the memories of an invariant.** For every layout,
memory `m` with `Mem.FreeAbove`, thread number, kernel `fn`, argument values `args`, address
choice and property `R` of memories that every launch allocation that succeeds keeps
(`Mem.allocNext`) and that holds at `m`: if every `byval` copy can be placed (`Func.byvalPlaced`),
the argument of every parameter with an attribute `byval(T)` encodes as a `T` (`Layout.encode`),
and the attributes of every parameter with no `byval` accept its argument on every memory of `R`
(`withAttrs`; `launchArgs` evaluates them at the memory its fold has reached, which is of `R`),
then `launchArgs` returns `.ok`, with a memory with `Mem.FreeAbove` and of `R`.
`launchArgs_res` is its case at the property that every memory has. -/
theorem launchArgs_res_at {l : Layout} {m : Mem} {n : Nat} {fn : Func} {args : List Val}
    {ch : Nat → Nat} {x : Except Fault (Mem × List Val)} {R : Mem → Prop}
    (hR : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext l space size align live readOnly owner addr gaddr init = .ok (m', d) →
        R m → R m')
    (hbv : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
      (l.encode t v).isSome)
    (hpl : ∀ p v, (p, v) ∈ fn.params.zip args → (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m : Mem, R m → ∃ v', withAttrs l m p.ty p.attrs v = .ok v')
    (h : m.FreeAbove) (hm : R m) (hal : fn.byvalPlaced l args = true)
    (hx : launchArgs l m n fn args ch = x) :
    ∃ r, x = .ok r ∧ r.1.FreeAbove ∧ R r.1 := by
  unfold launchArgs at hx
  split at hx
  swap
  · contradiction
  refine foldlM_res (P := fun r => r.1.FreeAbove ∧ R r.1)
    (Q := fun pv => pv.1 ∈ fn.params.zip args)
    (fun b pvi y hq hb hy => ?_) _ _ x (fun a ha => List.fst_mem_of_mem_zipIdx ha) ⟨h, hm⟩ hx
  obtain ⟨m1, acc⟩ := b
  obtain ⟨⟨p, v⟩, i⟩ := pvi
  obtain ⟨hb, hbR⟩ := hb
  simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hy
  split at hy
  · rename_i t ht
    obtain ⟨a, ha, hfa⟩ := List.exists_of_findSome?_eq_some ht
    have hbt : Attr.ty "byval" t ∈ p.attrs := by
      split at hfa
      · cases hfa
        exact ha
      · cases hfa
    have hs := hbv p v hq t hbt
    split at hy
    · split at hy
      · rename_i e he
        obtain ⟨r, hr, -⟩ := allocNext_res hb he
        cases hr
      · rename_i w hw
        obtain ⟨r, hr, hA⟩ := allocNext_res hb hw
        cases hr
        exact ⟨_, hy.symm, hA, hR hw hbR⟩
    · rename_i hn
      obtain ⟨bs, hbs⟩ := Option.isSome_iff_exists.1 hs
      exact absurd hbs (hn bs)
  · rename_i hn
    have hnb : ∀ t, Attr.ty "byval" t ∉ p.attrs := fun t ht => by
      have := List.findSome?_eq_none_iff.1 hn _ ht
      simp at this
    obtain ⟨v', hv'⟩ := hpl p v hq hnb m1 hbR
    split at hy
    · rename_i e he
      rw [hv'] at he
      cases he
    · exact ⟨_, hy.symm, hb, hbR⟩

/-- **The arguments of a thread are made.** For every layout, memory with `Mem.FreeAbove`, thread
number, kernel `fn`, argument values `args` and address choice: if every `byval` copy has a
nonzero address LangRef's rules for allocated objects allow and its type has no padding and is
one the semantics stores (`Func.byvalPlaced`, for pointers of `w` bits in address space 0), the
argument of every
parameter with an attribute
`byval(T)` encodes as a `T` (`Layout.encode`), and the attributes of every parameter with no
`byval` accept its argument on every memory that keeps `m`'s blocks (`withAttrs`,
`Mem.KeepsBlocks`), then `launchArgs` returns `.ok`, with a memory with `Mem.FreeAbove`. It is
`launchArgs_res_at` at `m.KeepsBlocks`. -/
theorem launchArgs_res {l : Layout} {m : Mem} {n : Nat} {fn : Func} {args : List Val}
    {ch : Nat → Nat} {x : Except Fault (Mem × List Val)}
    (hbv : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
      (l.encode t v).isSome)
    (hpl : ∀ p v, (p, v) ∈ fn.params.zip args → (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m', m.KeepsBlocks m' → ∃ v', withAttrs l m' p.ty p.attrs v = .ok v')
    (h : m.FreeAbove) (hal : fn.byvalPlaced l args = true) (hx : launchArgs l m n fn args ch = x) :
    ∃ r, x = .ok r ∧ r.1.FreeAbove := by
  obtain ⟨r, hr, hA, -⟩ := launchArgs_res_at (R := m.KeepsBlocks)
    (fun h hk => Mem.KeepsBlocks.allocNext h hk) hbv hpl h (Mem.KeepsBlocks.refl m) hal hx
  exact ⟨r, hr, hA⟩

/-- **The launch starts, with the attributes read at the memories of an invariant.** For every
program `prog`, kernel `fn`, launch `L`, argument values `args`, memory `m`, address choice `ch`,
oracle and property `R` of memories that every launch allocation that succeeds keeps
(`Mem.allocNext`) and that holds at `m`: `Grid.start` returns a grid and contexts (`.ok`) under
the premises of `Grid.start_ok` with its premise on the attributes asked only at the memories of
`R`: the attributes of every parameter with no `byval` accept its argument on every memory of `R`
(the start allocates the shared memory and each thread's copies from `m` by `Mem.allocNext` alone,
so every memory at which `launchArgs` reads the attributes is of `R`). `Grid.start_ok` is its case
at `R` the memories that keep `m`'s blocks, where the attributes are read only where the caller's
blocks are (as in `Sym.Kernel.Foot.Pre.start`). -/
theorem Grid.start_ok_at {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {R : Mem → Prop}
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) (hf : fn.check prog.module = .ok ())
    (hk : fn.checkLaunch prog.module L.block args.length = .ok ()) (hC : m.Closed args)
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext prog.layout space size align live readOnly owner addr gaddr init =
        .ok (m', d) → R m → R m')
    (hm : R m)
    (hbv : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
      (prog.layout.encode t v).isSome)
    (hpl : ∀ p v, (p, v) ∈ fn.params.zip args → (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m : Mem, R m → ∃ v', withAttrs prog.layout m p.ty p.attrs v = .ok v')
    (hal : fn.byvalPlaced prog.layout args = true)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl)
    (hty : fn.checkArgs prog.layout m args = .ok () := by rfl) :
    ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) := by
  have hb := (Program.entry_body hfn).2
  cases hs : Grid.start prog fn L args m ch oracle with
  | ok r => exact ⟨r.1, r.2, rfl⟩
  | error e =>
    exfalso
    unfold Grid.start at hs
    simp only [bind, Except.bind, hfn, hf, hk, Mem.checkClosed_of_closed hC, hty,
      sharedCheck_ok hsh] at hs
    split at hs
    · rename_i e' he
      obtain ⟨r, hr, -⟩ := sharedFold_res hg _ _ hC.above he
      cases hr
    · rename_i v1 h1
      obtain ⟨r1, hr1, hA1⟩ := sharedFold_res hg _ _ hC.above h1
      cases hr1
      have hR1 : R v1.1 := foldlM_inv (P := fun r => R r.1) (fun b k b' hy hb' => by
          simp only [pure, Except.pure] at hy
          split at hy
          · cases hy
          · rename_i v hv
            cases hy
            exact shared_inv hR hv hb') _ _ h1 hm
      split at hs
      · rename_i e' he
        obtain ⟨r, hr, -⟩ := foldlM_res (P := fun r => r.1.FreeAbove ∧ R r.1)
          (Q := fun _ => True)
          (fun b k y _ hb' hy => by
            simp only [pure, Except.pure] at hy
            split at hy
            · rename_i e he
              obtain ⟨r, hr, -⟩ := launchArgs_res_at hR hbv hpl hb'.1 hb'.2 hal he
              cases hr
            · rename_i v hv
              obtain ⟨r, hr, hA', hR'⟩ := launchArgs_res_at hR hbv hpl hb'.1 hb'.2 hal hv
              cases hr
              split at hy
              · rename_i e he
                unfold Thread.start at he
                rw [Array.getElem?_eq_getElem hb] at he
                cases he
              · exact ⟨_, hy.symm, hA', hR'⟩) _ _ _ (fun _ _ => trivial) ⟨hA1, hR1⟩ he
        cases hr
      · cases hs

/-- **The launch starts.** For every program `prog`, kernel `fn`, launch `L`, argument values
`args`, memory `m`, address choice `ch` and oracle: `Grid.start` returns a grid and contexts
(`.ok`) if
* `fn` passes its check against the module (`Func.check`);
* the launch passes `Func.checkLaunch`: as many arguments as parameters, and the block within
  the kernel's launch limits;
* `m` is closed for `args` (`Mem.Closed`);
* every global of the module is in address space 3 and either has no initializer and is not
  `constant` or is initialized with `undef` (`shared`);
* the argument of every `byval(T)` parameter encodes as a `T`, and the attributes of every other
  parameter accept its argument on every memory that keeps `m`'s blocks (`Mem.KeepsBlocks`;
  `launchArgs` reads them at such memories alone, and a `nonnull` or `align` pointer to a block
  of `m` faults on a memory without it, `Mem.addr`);
* every `byval` copy has a nonzero address LangRef's rules for allocated objects allow and its
  type has no padding and is one the semantics stores (`Func.byvalPlaced`, for pointers of `w`
  bits in address space 0;
  `launchArgs`);
* `fn` is the module's `ptx_kernel` definition of its name (`Program.entry`, so it has a body for
  `Thread.start`, `Program.entry_body`), by `rfl` at a concrete module;
* every block of the shared memory has an address (`sharedFits`, checked by `sharedCheck`), by
  `rfl` at a concrete module;
* the arguments pass the start's argument check (`Func.checkArgs`: each a value of its
  parameter's type, or of `T` for `byval(T)`, naming no block of another address space at that
  type), by `rfl` at a concrete module whose pointer parameters are generic (`ptr`, which
  reads no block) and arguments given by their constructors.

It is `Grid.start_ok_at` at `m.KeepsBlocks`. -/
theorem Grid.start_ok {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) (hf : fn.check prog.module = .ok ())
    (hk : fn.checkLaunch prog.module L.block args.length = .ok ()) (hC : m.Closed args)
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hbv : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
      (prog.layout.encode t v).isSome)
    (hpl : ∀ p v, (p, v) ∈ fn.params.zip args → (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m', m.KeepsBlocks m' → ∃ v', withAttrs prog.layout m' p.ty p.attrs v = .ok v')
    (hal : fn.byvalPlaced prog.layout args = true)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl)
    (hty : fn.checkArgs prog.layout m args = .ok () := by rfl) :
    ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) :=
  Grid.start_ok_at (R := m.KeepsBlocks) ch oracle hf hk hC hg
    (fun h hk => Mem.KeepsBlocks.allocNext h hk) (Mem.KeepsBlocks.refl m) hbv hpl hal hfn hsh hty

/-- **The start's threads, one by one.** For every program, kernel `fn`, launch, argument values,
memory, address choice `ch` and oracle whose start gives grid `g`, with `fn` the module's
`ptx_kernel` definition of its name (`Program.entry`, by `mojo_entry` at a concrete module): `g` has
`volume L.grid * volume L.block` threads, and every thread `k` of them runs at the start of `fn`
(`Thread.start`) with the arguments `launchArgs` makes for thread `k` (from some memory with a
positive `next`, with thread `k`'s address choices), every block of the memory that `launchArgs`
returns being, unchanged, a block of `g`'s memory. -/
theorem Grid.start_args {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    g.threads.size = volume L.grid * volume L.block ∧ ∀ k < g.threads.size,
      ∃ m₁ m₂ as t, 0 < m₁.next ∧
        launchArgs prog.layout m₁ k fn args (fun i => ch (Nat.pair 0 (Nat.pair k i))) =
        .ok (m₂, as) ∧ Thread.start fn as = .ok t ∧ g.threads[k]? = some (.run t) ∧
        ∀ b x, m₂.blocks b = some x → g.mem.blocks b = some x := by
  have hnext : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext prog.layout space size align live readOnly owner addr gaddr init = .ok (m', d) →
        0 < m.next → 0 < m'.next := fun hv _ => by rw [(Mem.allocNext_next hv).2]; omega
  unfold Grid.start at h
  simp only [bind, Except.bind, hfn] at h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  rename_i u hu
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  rename_i v1 h1
  have hp1 := foldlM_inv (P := fun r : Mem × List (List (String × Ptr)) => 0 < r.1.next)
    (fun r k r' hs hr => by
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        cases hs
        exact shared_inv hnext hv hr) _ _ h1 (Mem.checkClosed_pos hu)
  split at h
  · cases h
  rename_i v2 h2
  cases h
  rw [List.range_eq_range'] at h2
  have I := foldlM_range'_inv (P := fun i (r : Mem × Array Status) => 0 < r.1.next ∧
      r.2.size = i ∧ ∀ k < i,
      ∃ m₁ m₂ as t, 0 < m₁.next ∧
        launchArgs prog.layout m₁ k fn args (fun j => ch (Nat.pair 0 (Nat.pair k j))) =
        .ok (m₂, as) ∧ Thread.start fn as = .ok t ∧ r.2[k]? = some (.run t) ∧
        ∀ b x, m₂.blocks b = some x → r.1.blocks b = some x)
    (fun i r r' hs hr => by
      obtain ⟨m1, ts⟩ := r
      obtain ⟨hpos, hsz, hr⟩ := hr
      dsimp only at hpos hsz hr
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        split at hs
        · cases hs
        · rename_i t ht
          cases hs
          refine ⟨launchArgs_inv hnext hv hpos, by simp [hsz], fun k hk => ?_⟩
          by_cases hki : k < i
          · obtain ⟨m₁, m₂, as, t', h0, h1, h2, h3, h4⟩ := hr k hki
            refine ⟨m₁, m₂, as, t', h0, h1, h2, ?_,
              fun b x hb => launchArgs_blocks hv (h4 b x hb)⟩
            rw [Array.getElem?_push, ite_eq_right (by omega)]
            exact h3
          · obtain rfl : k = i := by omega
            refine ⟨m1, v.1, v.2, t, hpos, hv, ht, ?_, fun _ _ hb => hb⟩
            rw [Array.getElem?_push, ite_eq_left hsz.symm])
    _ 0 _ h2 ⟨hp1, rfl, fun k hk => absurd hk (Nat.not_lt_zero k)⟩
  rw [Nat.zero_add] at I
  refine ⟨I.2.1, fun k hk => ?_⟩
  have hk' : k < volume L.grid * volume L.block := by
    rw [← I.2.1]
    exact hk
  obtain ⟨m₁, m₂, as, t, h0, h1, h2, h3, h4⟩ := I.2.2 k hk'
  exact ⟨m₁, m₂, as, t, h0, h1, h2, h3, fun b x hb => by simpa [Mem.compact_eq] using h4 b x hb⟩

/-- The type `T` of the first `byval(T)` attribute of parameter `p`, the one `launchArgs` reads;
`none` if `p` has no `byval` attribute. -/
def _root_.MojoProof.LLVM.Param.byval? (p : Param) : Option Ty :=
  p.attrs.findSome? fun | .ty "byval" t => some t | _ => none

/-- The block `launchArgs` makes for thread `n`'s `byval(T)` argument at position `i` of the
kernel's parameters, holding bytes `bs`: in address space 0, of `l.size T` bytes, live, read-only
if `ro`, owned by thread `n`, at the addresses `place w (align T) (size T) true (ch (2 i))`
(nonzero and inside LangRef's rules for allocated objects when the lowest nonzero aligned address
is, `place_placed`) and `ch (2 i + 1)` times `T`'s alignment, modulo `2 ^ w` (`Mem.alloc`, `w`
the width of an address-space-0 pointer). -/
def byvalBlock (l : Layout) (n : Nat) (ch : Nat → Nat) (i : Nat) (t : Ty) (ro : Bool)
    (bs : List MemByte) : Sem.Block :=
  { space := 0, size := l.size t, live := true, readOnly := ro, owner := .thread n,
    bytes := fun j => bs.getD j .undef,
    addr := place (l.ptr 0).1 (l.align t) (l.size t) true (ch (2 * i)) * l.align t %
      2 ^ (l.ptr 0).1,
    gaddr := ch (2 * i + 1) * l.align t % 2 ^ (l.ptr 0).1 }

/-- **Value `w` is what `launchArgs` makes in thread `n` for parameter `p` at position `i` from
argument `v`**, in memory `m` with address choice `ch`: if `p` has the attribute `byval(T)`
(`Param.byval?`), `w` points to offset 0 of a block of `m`, other than the null pointer's number
0, that is `byvalBlock` of `v`'s encoding as a `T`, whose lowest nonzero aligned address is
`placed` (as `Func.byvalPlaced` checks; so the block's address is nonzero, `place_placed`);
otherwise `w` is `v` under `p`'s attributes (`withAttrs`) on some memory. -/
def LaunchArg (l : Layout) (m : Mem) (n : Nat) (ch : Nat → Nat) (i : Nat) (p : Param)
    (v w : Val) : Prop :=
  (∀ t, p.byval? = some t → ∃ b bs, w = .ptr ⟨b, 0⟩ ∧ b ≠ 0 ∧
      placed (l.ptr 0).1 (l.size t) true (l.align t % 2 ^ (l.ptr 0).1) ∧ l.encode t v = some bs ∧
      m.blocks b = some (byvalBlock l n ch i t (p.attrs.contains (.flag "readonly")) bs)) ∧
    (p.byval? = none → ∃ m', withAttrs l m' p.ty p.attrs v = .ok w)

/-- `LaunchArg` holds in every memory that keeps `m`'s blocks. -/
theorem LaunchArg.mono {l : Layout} {m m' : Mem} {n : Nat} {ch : Nat → Nat} {i : Nat}
    {p : Param} {v w : Val} (h : LaunchArg l m n ch i p v w)
    (hm : ∀ b x, m.blocks b = some x → m'.blocks b = some x) : LaunchArg l m' n ch i p v w :=
  ⟨fun t ht => by
    obtain ⟨b, bs, h1, h0, hp, h2, h3⟩ := h.1 t ht
    exact ⟨b, bs, h1, h0, hp, h2, hm _ _ h3⟩, h.2⟩

/-- **An invariant along a fold over a list with its indices.** For every step function `f` in
`Except` and invariant `P` indexed by the position: if every step on entry `i` of `xs` from a
state of `P i` that succeeds gives a state of `P (i + 1)`, then a fold over `xs.zipIdx` from a
state of `P 0` that succeeds gives a state of `P xs.length` (`foldlM_idx_inv` at `xs.zipIdx`,
whose entry `i` is `(xs[i], i)`). -/
theorem foldlM_zipIdx_inv {α β ε : Type} {f : β → α × Nat → Except ε β} {P : Nat → β → Prop}
    (xs : List α) (hP : ∀ i a b b', xs[i]? = some a → f b (a, i) = .ok b' → P i b → P (i + 1) b')
    {b r : β} (h : xs.zipIdx.foldlM f b = .ok r) (hb : P 0 b) : P xs.length r := by
  have := foldlM_idx_inv xs.zipIdx (fun i p c c' hp => by
    rw [List.getElem?_zipIdx, Option.map_eq_some_iff] at hp
    obtain ⟨a, ha, rfl⟩ := hp
    simpa only [Nat.zero_add] using hP i a c c' ha) h hb
  rwa [List.length_zipIdx] at this

/-- **The arguments `launchArgs` makes.** For every layout, memory with a positive `next`,
thread number `n`, kernel `fn`, argument values `args` and address choice `ch`: if `launchArgs`
returns memory `m'` and
values `vs`, then there is one value per parameter with an argument, and the value at every
position `i` with parameter `p` and argument `v` is what `launchArgs` makes for them in `m'`
(`LaunchArg`: a pointer to the `byval` copy, a block of `m'`, or `v` under the attributes). -/
theorem launchArgs_byval {l : Layout} {m m' : Mem} {n : Nat} {fn : Func} {args vs : List Val}
    {ch : Nat → Nat} (h : launchArgs l m n fn args ch = .ok (m', vs)) (h0 : 0 < m.next) :
    vs.length = (fn.params.zip args).length ∧ ∀ i p v w, fn.params[i]? = some p →
      args[i]? = some v → vs[i]? = some w → LaunchArg l m' n ch i p v w := by
  unfold launchArgs at h
  split at h
  swap
  · cases h
  rename_i hg
  suffices H : 0 < m'.next ∧ vs.length = (fn.params.zip args).length ∧ ∀ i p v w,
      fn.params[i]? = some p → args[i]? = some v → vs[i]? = some w →
        LaunchArg l m' n ch i p v w from
    H.2
  refine foldlM_zipIdx_inv (P := fun i (r : Mem × List Val) => 0 < r.1.next ∧ r.2.length = i ∧
      ∀ j p v w, fn.params[j]? = some p → args[j]? = some v → r.2[j]? = some w →
        LaunchArg l r.1 n ch j p v w) (fn.params.zip args)
    (fun i pv r r' hpv hs hr => ?_) h ⟨h0, rfl, fun _ _ _ _ _ _ hw => by simp at hw⟩
  obtain ⟨m1, acc⟩ := r
  obtain ⟨p, v⟩ := pv
  obtain ⟨hpos, hlen, hr⟩ := hr
  dsimp only at hpos hlen hr
  obtain ⟨hp, hv⟩ := List.getElem?_zip_eq_some.1 hpv
  dsimp only at hp hv
  simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hs
  split at hs
  · rename_i t ht
    have ht' : p.byval? = some t := ht
    split at hs
    · rename_i bs hbs
      split at hs
      · cases hs
      · rename_i w hw
        cases hs
        unfold Mem.allocNext at hw
        split at hw
        · cases hw
        · rename_i hnx
          cases hw
          refine ⟨Nat.succ_pos _, by simp [hlen], fun j q u x hq hu hx => ?_⟩
          by_cases hj : j < i
          · rw [List.getElem?_append_left (by omega)] at hx
            exact (hr j q u x hq hu hx).mono fun b y hb => by
              have hne : b ≠ m1.next := by
                rintro rfl
                simp [hb] at hnx
              simp [Mem.alloc, Mem.set, hne, hb]
          · have hji : j = i := by
              have hlt := (List.getElem?_eq_some_iff.1 hx).1
              simp only [List.length_append, List.length_cons, List.length_nil] at hlt
              omega
            subst hji
            rw [List.getElem?_append_right (by omega), hlen, Nat.sub_self] at hx
            simp only [List.getElem?_cons_zero, Option.some.injEq] at hx
            rw [hp] at hq
            rw [hv] at hu
            cases hq
            cases hu
            subst hx
            refine ⟨fun t' ht'' => ?_, fun hn => by rw [ht'] at hn; cases hn⟩
            rw [ht'] at ht''
            cases ht''
            have hpl : placed (l.ptr 0).1 (l.size t) true (l.align t % 2 ^ (l.ptr 0).1) := by
              have hq := List.all_eq_true.1 hg _ (List.mem_of_getElem? hpv)
              dsimp only at hq
              split at hq
              · rename_i t' ht''
                obtain rfl : t' = t := Option.some.inj (ht''.symm.trans ht)
                simp only [Bool.and_eq_true] at hq
                exact hq.1.1
              · rename_i hn
                rw [ht] at hn
                cases hn
            exact ⟨m1.next, bs, rfl, by omega, hpl, hbs, by simp [Mem.alloc, Mem.set, byvalBlock]⟩
    · cases hs
  · rename_i hn
    have hn' : p.byval? = none := hn
    split at hs
    · cases hs
    · rename_i w hw
      cases hs
      refine ⟨hpos, by simp [hlen], fun j q u x hq hu hx => ?_⟩
      by_cases hj : j < i
      · rw [List.getElem?_append_left (by omega)] at hx
        exact hr j q u x hq hu hx
      · have hji : j = i := by
          have hlt := (List.getElem?_eq_some_iff.1 hx).1
          simp only [List.length_append, List.length_cons, List.length_nil] at hlt
          omega
        subst hji
        rw [List.getElem?_append_right (by omega), hlen, Nat.sub_self] at hx
        simp only [List.getElem?_cons_zero, Option.some.injEq] at hx
        rw [hp] at hq
        rw [hv] at hu
        cases hq
        cases hu
        subst hx
        exact ⟨fun t ht => (by rw [hn'] at ht; cases ht), fun _ => ⟨m1, hw⟩⟩

/-- **The registers of a thread at the start of a kernel.** For every kernel `fn`, values `ws`
and thread `t` that `Thread.start` gives: `t` has one frame `f`, and for every position `i` whose
parameter `p` names register `r`, no earlier parameter naming `r`, and value `w` at `i` of `ws`,
register `r` of `f` is `w`. -/
theorem Thread.start_regs {fn : Func} {ws : List Val} {t : Thread}
    (h : Thread.start fn ws = .ok t) : ∃ f, t.frames = [f] ∧ ∀ i p w r,
      fn.params[i]? = some p → p.name = some r →
      (fn.params.take i).all (·.name != some r) = true → ws[i]? = some w → f.regs r = some w := by
  unfold Thread.start at h
  cases hb : fn.blocks[0]? with
  | none => rw [hb] at h; cases h
  | some e =>
    rw [hb] at h
    cases h
    refine ⟨_, rfl, fun i p w r hp hr hu hw => ?_⟩
    show ((fn.params.zip ws).find? (·.1.name == some r)).map (·.2) = some w
    suffices key : ∀ (ps : List Param) (vs : List Val) (i : Nat), ps[i]? = some p →
        (ps.take i).all (·.name != some r) = true → vs[i]? = some w →
        ((ps.zip vs).find? (·.1.name == some r)).map (·.2) = some w from key _ _ i hp hu hw
    intro ps
    induction ps with
    | nil => intro vs i hp; simp at hp
    | cons q ps ih =>
      intro vs i hp hu hw
      cases vs with
      | nil => simp at hw
      | cons u vs =>
        cases i with
        | zero =>
          simp only [List.getElem?_cons_zero, Option.some.injEq] at hp hw
          subst hp hw
          simp [hr]
        | succ i =>
          simp only [List.getElem?_cons_succ] at hp hw
          simp only [List.take_succ_cons, List.all_cons, Bool.and_eq_true] at hu
          have hq : (q.name == some r) = false := by simpa using hu.1
          rw [List.zip_cons_cons, List.find?_cons, hq]
          exact ih vs i hp hu.2 hw

/-- **A parameter with no `byval` type has no `byval` attribute**: for every parameter `p` whose
`Param.byval?` is `none`, no attribute of `p` is `byval(T)`, for any `T`. -/
theorem Kernel.byval_none {p : Param} (h : p.byval? = none) :
    ∀ t, Attr.ty "byval" t ∉ p.attrs := by
  intro t ht
  have h' : p.attrs.findSome? (fun | .ty "byval" t => some t | _ => none) = none := h
  have := List.findSome?_eq_none_iff.1 h' _ ht
  simp at this

/-- **The start installs what an argument's attributes give**: for every layout, memory `m`,
thread number, kernel `fn`, arguments `args` and address choice for which `launchArgs` returns
memory `m'` and values `vs`, and every position `i` whose parameter `p` has no `byval` attribute
and whose argument `v` the attributes of `p` take to `w` on every memory that keeps `m`'s blocks
(`withAttrs`, `Mem.KeepsBlocks`; at `w = v` it is `Kernel.Foot.Pre`'s field `attrs`), the value
at `i` of `vs` is `w`. `launchArgs_byval` says only that `withAttrs` gives it on some memory;
here the fold's memories keep `m`'s blocks (`Mem.KeepsBlocks.allocNext`). -/
theorem Kernel.launchArgs_kept {l : Layout} {m m' : Mem} {n : Nat} {fn : Func}
    {args vs : List Val} {ch : Nat → Nat} (h : launchArgs l m n fn args ch = .ok (m', vs))
    {i : Nat} {p : Param} {v w : Val} (hp : fn.params[i]? = some p) (hv : args[i]? = some v)
    (hn : p.byval? = none)
    (ha : ∀ m₁ : Mem, m.KeepsBlocks m₁ → withAttrs l m₁ p.ty p.attrs v = .ok w) :
    vs[i]? = some w := by
  unfold launchArgs at h
  split at h
  swap
  · cases h
  have hi : i < (fn.params.zip args).length := by
    rw [List.length_zip]
    exact Nat.lt_min.2 ⟨(List.getElem?_eq_some_iff.1 hp).1, (List.getElem?_eq_some_iff.1 hv).1⟩
  refine (foldlM_zipIdx_inv (P := fun j (r : Mem × List Val) => m.KeepsBlocks r.1 ∧
      r.2.length = j ∧ (i < j → r.2[i]? = some w)) (fn.params.zip args)
    (fun j pv r r' hpv hs hr => ?_) h
    ⟨Mem.KeepsBlocks.refl m, rfl, fun h => absurd h (Nat.not_lt_zero i)⟩).2.2 hi
  obtain ⟨m1, acc⟩ := r
  obtain ⟨q, u⟩ := pv
  obtain ⟨hk, hlen, hr⟩ := hr
  dsimp only at hk hlen hr
  obtain ⟨hq, hu⟩ := List.getElem?_zip_eq_some.1 hpv
  dsimp only at hq hu
  simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hs
  split at hs
  · rename_i t ht
    have ht' : q.byval? = some t := ht
    split at hs
    · split at hs
      · cases hs
      · rename_i w hw
        obtain ⟨m2, d⟩ := w
        cases hs
        refine ⟨Mem.KeepsBlocks.allocNext hw hk, by simp [hlen], fun hij => ?_⟩
        have hj : i < j := by
          rcases Nat.lt_succ_iff_lt_or_eq.1 hij with hj | hj
          · exact hj
          · subst hj
            rw [hp] at hq
            cases hq
            rw [hn] at ht'
            cases ht'
        dsimp only
        rw [List.getElem?_append_left (by omega)]
        exact hr hj
    · cases hs
  · split at hs
    · cases hs
    · rename_i w hw
      cases hs
      refine ⟨hk, by simp [hlen], fun hij => ?_⟩
      dsimp only
      rcases Nat.lt_succ_iff_lt_or_eq.1 hij with hj | hj
      · rw [List.getElem?_append_left (by omega)]
        exact hr hj
      · subst hj
        rw [hp] at hq
        rw [hv] at hu
        cases hq
        cases hu
        rw [ha m1 hk] at hw
        cases hw
        rw [List.getElem?_append_right (by omega), hlen, Nat.sub_self]
        rfl

-- `Kernel.launchArgs_kept` at b550c1c4 (the attributes giving the argument itself back), from the
-- theorem.
example {l : Layout} {m m' : Mem} {n : Nat} {fn : Func}
    {args vs : List Val} {ch : Nat → Nat} (h : launchArgs l m n fn args ch = .ok (m', vs))
    {i : Nat} {p : Param} {v : Val} (hp : fn.params[i]? = some p) (hv : args[i]? = some v)
    (hn : p.byval? = none)
    (ha : ∀ m₁ : Mem, m.KeepsBlocks m₁ → withAttrs l m₁ p.ty p.attrs v = .ok v) :
    vs[i]? = some v :=
  Kernel.launchArgs_kept h hp hv hn ha

/-- **The start's threads, with an invariant of the memories their arguments are made from.**
For every program, kernel `fn`, launch, arguments, memory `m`, address choice `ch`, oracle and
property `R` of memories that every launch allocation that succeeds keeps (`Mem.allocNext`) and
that holds at `m`, whose start gives grid `g`, with `fn` the module's `ptx_kernel` definition of
its name (`Program.entry`, by `mojo_entry` at a concrete module): every thread `k` of `g` runs at the
start of `fn` (`Thread.start`) with the arguments `launchArgs` makes for thread `k` from a memory
of `R`, with thread `k`'s address choices. `Grid.start_args` with the invariant: the start
makes the shared memory and each thread's copies by `Mem.allocNext` alone. -/
theorem Kernel.start_args_at {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    {R : Mem → Prop}
    (hR : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext prog.layout space size align live readOnly owner addr gaddr init =
        .ok (m', d) → R m → R m')
    (hm : R m) (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    ∀ k < g.threads.size, ∃ m₁ m₂ ws t, R m₁ ∧
      launchArgs prog.layout m₁ k fn args (fun i => ch (Nat.pair 0 (Nat.pair k i))) =
        .ok (m₂, ws) ∧ Thread.start fn ws = .ok t ∧ g.threads[k]? = some (.run t) := by
  unfold Grid.start at h
  simp only [bind, Except.bind, hfn] at h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  rename_i v1 h1
  have hp1 := foldlM_inv (P := fun r : Mem × List (List (String × Ptr)) => R r.1)
    (fun r k r' hs hr => by
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        cases hs
        exact shared_inv hR hv hr) _ _ h1 hm
  split at h
  · cases h
  rename_i v2 h2
  cases h
  rw [List.range_eq_range'] at h2
  have I := foldlM_range'_inv (P := fun i (r : Mem × Array Status) => R r.1 ∧
      r.2.size = i ∧ ∀ k < i,
      ∃ m₁ m₂ ws t, R m₁ ∧
        launchArgs prog.layout m₁ k fn args (fun j => ch (Nat.pair 0 (Nat.pair k j))) =
        .ok (m₂, ws) ∧ Thread.start fn ws = .ok t ∧ r.2[k]? = some (.run t))
    (fun i r r' hs hr => by
      obtain ⟨m1, ts⟩ := r
      obtain ⟨hpos, hsz, hr⟩ := hr
      dsimp only at hpos hsz hr
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        split at hs
        · cases hs
        · rename_i t ht
          cases hs
          refine ⟨launchArgs_inv hR hv hpos, by simp [hsz], fun k hk => ?_⟩
          by_cases hki : k < i
          · obtain ⟨m₁, m₂, ws, t', h0, h1, h2, h3⟩ := hr k hki
            refine ⟨m₁, m₂, ws, t', h0, h1, h2, ?_⟩
            rw [Array.getElem?_push, ite_eq_right (by omega)]
            exact h3
          · obtain rfl : k = i := by omega
            refine ⟨m1, v.1, v.2, t, hpos, hv, ht, ?_⟩
            rw [Array.getElem?_push, ite_eq_left hsz.symm])
    _ 0 _ h2 ⟨hp1, rfl, fun k hk => absurd hk (Nat.not_lt_zero k)⟩
  rw [Nat.zero_add] at I
  intro k hk
  exact I.2.2 k (by rw [← I.2.1]; exact hk)

end MojoProof.Sym
