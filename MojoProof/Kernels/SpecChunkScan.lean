import MojoProof.Kernels.SpecScan

/-!
# The chunked serial scan spec against TorchLean's cumulative sum

A chunked serial scan (cumsum_serial with its last flag `True`) cuts the scanned axis into chunks
of `C` entries, one thread a chunk: the thread of chunk `c` starts its accumulator at the chunk's
offset, cell `c` of an offset block (in the accumulator's type), and folds the chunk's entries
`c C, ..., min (c C + C, n) - 1` into it in the scan's order, storing after (inclusive) or before
(exclusive) each step. This module states that as a decidable spec of the blocks a run starts
with (`bs₀`: the source and the offsets) and ends with (`bs`: the destination), and proves that
whenever each offset is the scan's own fold of the entries before its chunk, it is the serial
scan, so TorchLean's `Tensor.cumsum`, bit for bit in the fold's order:

* `MojoProof.Sem.Spec.chunkScanAt l t ta t' src ob dst w wo w' pos n C off op fin bs₀ bs`: for
  every `k < n`, cell `pos k` of `w'` bytes of block `dst` of `bs` decodes at `t'` to `fin` of
  the value fold `Spec.foldCells` of `op`, from the value cell `k / C` of `wo` bytes of block `ob`
  of `bs₀` decodes to at `ta`, over the source cells `pos (k / C * C), ..., pos (k + off - 1)`
  (`off = 1` inclusive, `0` exclusive; `pos = id` in index order, `pos k = n - 1 - k` reversed);
* `Spec.holds_chunkScanAt`: when `op` takes `enc' b`, `enc a` to `enc' (g b a)`, `fin` takes
  `enc' b` to `enc'' (h b)`, source cell `pos r` reads `enc (X r)` and offset cell `k / C` reads
  `enc' (O (k / C))`, destination cell `pos k` reads `enc''` of `h` of the `Fin.foldl` of `g` from
  `O (k / C)` over the chunk's entries up to `k + off - 1`: the kernel's own order;
* `Spec.foldl_split`: a `Fin.foldl` over `s + m` entries is the fold over the last `m` from the
  fold over the first `s`;
* `Spec.scanAt_of_chunk`: so when every chunk's offset is the `Fin.foldl` of `g` from `b` over
  the entries before the chunk, the chunked spec gives the serial `Spec.scanAt` from `enc' b`
  (every position map and both offsets: the four scans of MojoProof/Kernels/SpecScan.lean);
* `Spec.scanAt_of_chunkT`: the same from offsets `O : Tensor β [nc]` (`n ≤ nc C`) held in block
  `ob`, each `O c` the fold before chunk `c`;
* `Spec.holds_get1Rev`: the source read in the reversed order;
* `Spec.PrefixOffsets C u X O`: each offset `O c` the sum from `0` of `u` of the entries before
  chunk `c`;
* `Spec.foldl_start`, `Spec.foldl_chunks`, `Spec.carry_lt`: a fold of sums from any start, and
  over `c` chunks, at an associative sum;
* `Spec.CarryOffsets C u X O`: each offset the sum from `0` of the chunk totals before chunk `c`,
  the order of Mojo's carries; `Spec.prefixOffsets_of_carry`: it gives `Spec.PrefixOffsets` when
  the sum is associative, `Spec.prefixOffsets_of_carry_bits` at `BitVec N`;
* `Spec.holds_chunkCumsumMap`, `holds_chunkCumsumMapRev`, `holds_chunkCumsumMapExcl`,
  `holds_chunkCumsumMapExclRev`: the four chunked scans at `g b a = b + u a`, each offset the sum
  from `0` of `u` of the entries before its chunk (of `Tensor.flip x [0]` for the reversed ones),
  give the destinations of `Spec.holds_cumsumMap`, `holds_cumsumMapRev`, `holds_cumsumMapExcl`,
  `holds_cumsumMapExclRev`: `Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)`, its reversed
  form, and the two exclusive forms one cell on.

The sweep rows' files (scripts/sweep_sound.py `cscan`, `cscanrev`, `cscanexcl`, `cscanexclrev`)
apply the four through `Kernel.Sound.imp` to the chunked spec's `Kernel.Sound` theorem: what a
use proves is that theorem, at its launch, arguments and memory, with the relation for every
source and offsets tensors held there. The test (MojoProofTest/SpecChunkScan.lean) is the spec at
one memory of two chunks and a chunk-length mutant. Nothing here is trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- **The chunked serial scan spec**, for every layout `l`, types `t` (source), `ta` (offsets),
`t'` (destination), blocks `src`, `ob`, `dst`, widths `w`, `wo`, `w'`, position map `pos`, count
`n`, chunk length `C`, offset `off`, operation `op`, narrowing `fin` and blocks `bs₀`, `bs`: for
every `k < n`, cell `pos k` of `w'` bytes of block `dst` of `bs` decodes at `t'` to `fin` of the
fold of `op`, from the value cell `k / C` of `wo` bytes of block `ob` of `bs₀` decodes to at
`ta`, over the source cells `pos (k / C * C), ..., pos (k + off - 1)` (false where any is
none). -/
def chunkScanAt (l : Layout) (t ta t' : Ty) (src ob dst w wo w' : Nat) (pos : Nat → Nat)
    (n C off : Nat) (op : Val → Val → Option Val) (fin : Val → Option Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun k =>
    match ((cell bs₀ ob wo (k / C)).bind (l.decode ta)).bind fun o =>
        (foldCells l t src w (fun j => pos (k / C * C + j)) op o bs₀ (k + off - k / C * C)).bind
          fin with
    | some r => decide ((cell bs dst w' (pos k)).bind (l.decode t') = some r)
    | none => false

/-- An entry of chunk `k / C` before `k + off` is an entry, for every count `n`, chunk length
`C`, offset `off ≤ 1`, index `k < n` and `r < k + off - k / C * C`. -/
theorem chunk_lt {n C off : Nat} (hoff : off ≤ 1) (k : Fin n)
    (r : Fin (k + off - k / C * C)) : k / C * C + r < n := by
  have := Nat.div_mul_le_self k C
  have := r.isLt
  have := k.isLt
  omega

/-- **A `Fin.foldl` splits at any point**, for every types, count `n`, step `g`, entries
`X : Fin n → α`, start `b` and `s + m = K ≤ n`: the fold over the first `K` entries is the fold
over entries `s, ..., s + m - 1` from the fold over the first `s`. -/
theorem foldl_split {α β : Type} {n : Nat} (g : β → α → β) (X : Fin n → α) (b : β)
    (s m K : Nat) (hK : s + m = K) (hn : K ≤ n) :
    Fin.foldl m (fun c (r : Fin m) => g c (X ⟨s + r, Nat.lt_of_lt_of_le
        (Nat.add_lt_add_left r.isLt s) (Nat.le_trans (Nat.le_of_eq hK) hn)⟩))
        (Fin.foldl s (fun c (r : Fin s) => g c (X ⟨r, Nat.lt_of_lt_of_le r.isLt
          (Nat.le_trans (Nat.le_add_right s m) (Nat.le_trans (Nat.le_of_eq hK) hn))⟩)) b) =
      Fin.foldl K (fun c (r : Fin K) => g c (X ⟨r, Nat.lt_of_lt_of_le r.isLt hn⟩)) b := by
  subst hK
  rw [Fin.foldl_add]
  rfl

variable {α β γ : Type} [Storage α] [Storage β] [Storage γ] {l : Layout} {t ta t' : Ty}
  {enc : α → Val} {enc' : β → Val} {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

omit [Storage α] [Storage β] [Storage γ] in
/-- **The chunked scan spec gives each chunk's fold from its offset**, for every layout, types
`t`, `ta`, `t'`, maps `enc`, `enc'`, `enc''`, blocks, widths, position map `pos`, count `n`,
chunk length `C`, offset `off ≤ 1`, operation `g` whose value operation `op` takes `enc' b`,
`enc a` to `enc' (g b a)`, narrowing `h` whose value narrowing `fin` takes `enc' b` to
`enc'' (h b)`, entries `X : Fin n → α` with source cell `pos r` reading `enc (X r)` in `bs₀`,
offsets `O : Nat → β` with offset cell `k / C` reading `enc' (O (k / C))` in `bs₀` for every
`k < n`, and `k < n`: `Spec.chunkScanAt` gives a destination whose cell `pos k` reads `enc''` of
`h` of the `Fin.foldl` of `g` from `O (k / C)` over entries `k / C * C, ..., k + off - 1`. -/
theorem holds_chunkScanAt {src ob dst w wo w' n C off : Nat} {pos : Nat → Nat}
    {X : Fin n → α} {O : Nat → β} {g : β → α → β} {h : β → γ} {op : Val → Val → Option Val}
    {fin : Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hfin : ∀ b, fin (enc' b) = some (enc'' (h b)))
    (hg : chunkScanAt l t ta t' src ob dst w wo w' pos n C off op fin bs₀ bs = true)
    (hX : ∀ r (hr : r < n), (cell bs₀ src w (pos r)).bind (l.decode t) = some (enc (X ⟨r, hr⟩)))
    (hO : ∀ k < n, (cell bs₀ ob wo (k / C)).bind (l.decode ta) = some (enc' (O (k / C))))
    (hoff : off ≤ 1) (k : Fin n) :
    (cell bs dst w' (pos k)).bind (l.decode t') =
      some (enc'' (h (Fin.foldl (k + off - k / C * C) (fun c (r : Fin (k + off - k / C * C)) =>
        g c (X ⟨k / C * C + r, chunk_lt hoff k r⟩)) (O (k / C))))) := by
  have hj := List.all_eq_true.1 hg k (List.mem_range.2 k.isLt)
  rw [hO k k.isLt, Option.bind_some,
    foldCells_eq (pos := fun j => pos (k / C * C + j)) (K := k + off - k / C * C)
      (X := fun r => X ⟨k / C * C + r, chunk_lt hoff k r⟩) hop (fun r hr => hX _ _) _ _
      (Nat.le_refl _), Option.bind_some, hfin] at hj
  exact of_decide_eq_true hj

omit [Storage α] [Storage β] [Storage γ] in
/-- **The chunked scan from the prefix offsets is the serial scan**, for every layout, types,
maps, blocks, widths, position map `pos`, count `n`, chunk length `C`, offset `off ≤ 1`,
operation `g` (value operation `op`), narrowing `h` (value narrowing `fin`), start `b`, entries
`X` with source cell `pos r` reading `enc (X r)` and offsets `O` with offset cell `k / C` reading
`enc' (O (k / C))` in `bs₀`: when each `O (k / C)` is the `Fin.foldl` of `g` from `b` over
entries `0, ..., k / C * C - 1` (the scan's own fold before the chunk), `Spec.chunkScanAt` gives
`Spec.scanAt ... pos n off op fin (enc' b) bs₀ bs`. -/
theorem scanAt_of_chunk {src ob dst w wo w' n C off : Nat} {pos : Nat → Nat}
    {X : Fin n → α} {O : Nat → β} {g : β → α → β} {h : β → γ} {op : Val → Val → Option Val}
    {fin : Val → Option Val} {b : β}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hfin : ∀ b, fin (enc' b) = some (enc'' (h b)))
    (hg : chunkScanAt l t ta t' src ob dst w wo w' pos n C off op fin bs₀ bs = true)
    (hX : ∀ r (hr : r < n), (cell bs₀ src w (pos r)).bind (l.decode t) = some (enc (X ⟨r, hr⟩)))
    (hO : ∀ k < n, (cell bs₀ ob wo (k / C)).bind (l.decode ta) = some (enc' (O (k / C))))
    (hP : ∀ k : Fin n, O (k / C) = Fin.foldl (k / C * C) (fun c (r : Fin (k / C * C)) =>
      g c (X ⟨r, Nat.lt_of_lt_of_le r.isLt
        (Nat.le_trans (Nat.div_mul_le_self _ _) (Nat.le_of_lt k.isLt))⟩)) b)
    (hoff : off ≤ 1) :
    scanAt l t t' src dst w w' pos n off op fin (enc' b) bs₀ bs = true := by
  refine List.all_eq_true.2 fun k hk => ?_
  have hk' := List.mem_range.1 hk
  have hn : k + off ≤ n := by omega
  rw [foldCells_eq hop hX b (k + off) hn, Option.bind_some, hfin]
  refine decide_eq_true ?_
  have h1 := holds_chunkScanAt (X := X) (O := O) hop hfin hg hX hO hoff ⟨k, hk'⟩
  have h2 := hP ⟨k, hk'⟩
  dsimp only at h1 h2
  rw [h1, h2]
  have hs : k / C * C + (k + off - k / C * C) = k + off := by
    have := Nat.div_mul_le_self k C
    omega
  exact congrArg (fun v => some (enc'' (h v))) (foldl_split g X b _ _ _ hs hn)

omit [Storage α] [Storage γ] in
/-- **The chunked scan from offsets a tensor holds is the serial scan**, for every layout,
types, maps, blocks, widths, position map `pos`, count `n`, chunk length `C`, chunk count `nc`
with `n ≤ nc * C`, offset `off ≤ 1`, operation `g` (value operation `op`), narrowing `h` (value
narrowing `fin`), accumulator type `β` with `0`, start `b`, entries `X` with source cell `pos r`
reading `enc (X r)` in `bs₀` and offsets `O : Tensor β [nc]` held in block `ob` of `bs₀`: when
each `O c` (`c * C < n`) is the `Fin.foldl` of `g` from `b` over entries `0, ..., c * C - 1`,
`Spec.chunkScanAt` gives `Spec.scanAt ... pos n off op fin (enc' b) bs₀ bs`
(`Spec.scanAt_of_chunk` at offsets read through `Spec.holds_get1`). -/
theorem scanAt_of_chunkT [Zero β] {src ob dst w wo w' n C nc off : Nat} {pos : Nat → Nat}
    {X : Fin n → α} {O : Tensor β [nc]} {g : β → α → β} {h : β → γ}
    {op : Val → Val → Option Val} {fin : Val → Option Val} {b : β}
    (hnc : n ≤ nc * C) (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hfin : ∀ b, fin (enc' b) = some (enc'' (h b)))
    (hg : chunkScanAt l t ta t' src ob dst w wo w' pos n C off op fin bs₀ bs = true)
    (hX : ∀ r (hr : r < n), (cell bs₀ src w (pos r)).bind (l.decode t) = some (enc (X ⟨r, hr⟩)))
    (hO : Holds l ta enc' ob wo (Shape.size [nc]) O bs₀)
    (hP : ∀ (c : Fin nc) (hc : (c : Nat) * C < n), O (c, PUnit.unit) =
      Fin.foldl (c * C) (fun s (r : Fin (c * C)) => g s (X ⟨r, Nat.lt_trans r.isLt hc⟩)) b)
    (hoff : off ≤ 1) :
    scanAt l t t' src dst w w' pos n off op fin (enc' b) bs₀ bs = true := by
  have hc : ∀ k < n, k / C < nc := fun k hk =>
    Nat.div_lt_of_lt_mul (Nat.lt_of_lt_of_le hk (by rw [Nat.mul_comm]; exact hnc))
  refine scanAt_of_chunk (X := X)
    (O := fun c => if hc : c < nc then O (⟨c, hc⟩, PUnit.unit) else 0)
    hop hfin hg hX (fun k hk => ?_) (fun k => ?_) hoff
  · simp only [dite_eq_left (hc k hk)]
    exact holds_get1 hO ⟨k / C, hc k hk⟩
  · simp only [dite_eq_left (hc k k.isLt)]
    exact hP ⟨k / C, hc k k.isLt⟩ (Nat.lt_of_le_of_lt (Nat.div_mul_le_self _ _) k.isLt)

omit [Storage β] [Storage γ] in
/-- The source's reading in the reversed order from `Holds` of a one-axis tensor, for every
layout, type, map, block, width, length `n`, tensor `x : Tensor α [n]` and `r < n`: cell
`n - 1 - r` reads `enc` of entry `r` of `Tensor.flip x [0]`. -/
theorem holds_get1Rev {a w n : Nat} {x : Tensor α [n]}
    (hx : Holds l t enc a w (Shape.size [n]) x bs₀) (r : Nat) (hr : r < n) :
    (cell bs₀ a w (n - 1 - r)).bind (l.decode t) =
      some (enc ((Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (⟨r, hr⟩, PUnit.unit))) := by
  have := holds_get1 hx (⟨r, hr⟩ : Fin n).rev
  rwa [flip_one, show n - 1 - r = ((⟨r, hr⟩ : Fin n).rev : Nat) by
    show n - 1 - r = n - (r + 1); omega]

/-- **Prefix offsets**, for every element type `A`, accumulator type `B` (any storage) with `+`
and `0`, count `n`, chunk count `nc`, chunk length `C`, widening `u`, entries `X : Fin n → A` and
offsets `O : Tensor B [nc]`: each `O c` with `c * C < n` is the `Fin.foldl` of `s + u a` from `0`
over the entries `X 0, ..., X (c * C - 1)` before chunk `c`. -/
def PrefixOffsets {A B : Type} [Storage B] [Add B] [Zero B] {n nc : Nat} (C : Nat) (u : A → B)
    (X : Fin n → A) (O : Tensor B [nc]) : Prop :=
  ∀ (c : Fin nc) (hc : (c : Nat) * C < n), O (c, PUnit.unit) =
    Fin.foldl (c * C) (fun s (r : Fin (c * C)) => s + u (X ⟨r, Nat.lt_trans r.isLt hc⟩)) 0

/-- **A left fold of sums from any start is the start plus the fold from `0`**, for every type `B`
with `+` associative and `0` a right identity (`hA`, `hz`), entries `g : Nat → B`, start `b` and
count `m`: the `Fin.foldl` of `s + g r` from `b` is `b +` the same fold from `0`. -/
theorem foldl_start {B : Type} [Add B] [Zero B] (hA : ∀ a b c : B, a + b + c = a + (b + c))
    (hz : ∀ a : B, a + 0 = a) (g : Nat → B) (b : B) (m : Nat) :
    Fin.foldl m (fun s (r : Fin m) => s + g r) b =
      b + Fin.foldl m (fun s (r : Fin m) => s + g r) 0 := by
  induction m with
  | zero => simp [hz]
  | succ m ih => simp only [Fin.foldl_succ_last, Fin.val_castSucc, Fin.val_last, ih, hA]

/-- **A left fold of sums over `c` chunks of `C` entries is the fold of the chunks' totals**, for
every type `B` with `+` associative and `0` a right identity, entries `g : Nat → B` and counts
`C`, `c`: the `Fin.foldl` of `s + g r` from `0` over the first `c * C` entries is the `Fin.foldl`
from `0` over the chunks `d < c` of `s +` chunk `d`'s total, the `Fin.foldl` of `s' + g r` from
`0` over its entries `d * C, ..., d * C + C - 1` (`Spec.foldl_start`, `Fin.foldl_add`). -/
theorem foldl_chunks {B : Type} [Add B] [Zero B] (hA : ∀ a b c : B, a + b + c = a + (b + c))
    (hz : ∀ a : B, a + 0 = a) (g : Nat → B) (C c : Nat) :
    Fin.foldl (c * C) (fun s (r : Fin (c * C)) => s + g r) 0 =
      Fin.foldl c (fun s (d : Fin c) =>
        s + Fin.foldl C (fun s' (r : Fin C) => s' + g (d * C + r)) 0) 0 := by
  induction c with
  | zero => simp
  | succ c ih =>
    rw [Fin.foldl_succ_last]
    simp only [Fin.val_castSucc, Fin.val_last]
    rw [← ih, show (c + 1) * C = c * C + C from Nat.succ_mul c C, Fin.foldl_add]
    simp only [Fin.val_natAdd]
    exact foldl_start hA hz (fun r => g (c * C + r)) _ C

/-- **An entry of a chunk before chunk `c` is below `n`**, for every counts `n`, `C`, `c`, chunk
`d < c` and `r < C` with `c * C < n`: `d * C + r < n`. -/
theorem carry_lt {n C c d r : Nat} (hd : d < c) (hr : r < C) (hc : c * C < n) :
    d * C + r < n := by
  have := Nat.mul_le_mul_right C (Nat.succ_le_of_lt hd)
  rw [Nat.succ_mul] at this
  omega

/-- **Offsets in the carries' order**, for every element type `A`, accumulator type `B` (any
storage) with `+` and `0`, count `n`, chunk count `nc`, chunk length `C`, widening `u`, entries
`X : Fin n → A` and offsets `O : Tensor B [nc]`: each `O c` with `c * C < n` is the `Fin.foldl`
of `s + T d` from `0` over the chunks `d < c`, `T d` chunk `d`'s total, the `Fin.foldl` of
`s' + u a` from `0` over the entries `X (d * C), ..., X (d * C + C - 1)`: an exclusive scan of
the chunk totals, the order of the carries of Mojo's `_cumsum_gpu` (B9004). -/
def CarryOffsets {A B : Type} [Storage B] [Add B] [Zero B] {n nc : Nat} (C : Nat) (u : A → B)
    (X : Fin n → A) (O : Tensor B [nc]) : Prop :=
  ∀ (c : Fin nc) (hc : (c : Nat) * C < n), O (c, PUnit.unit) =
    Fin.foldl c (fun s (d : Fin c) => s + Fin.foldl C (fun s' (r : Fin C) =>
      s' + u (X ⟨d * C + r, carry_lt d.isLt r.isLt hc⟩)) 0) 0

/-- **Offsets in the carries' order are in the flat order when the sum is associative**, for every
element type `A`, accumulator type `B` with `+` associative and `0` a right identity (`hA`,
`hz`), counts, widening `u`, entries `X` and offsets `O`: `Spec.CarryOffsets C u X O` gives
`Spec.PrefixOffsets C u X O` (`Spec.foldl_chunks`). A float sum is not associative: for it the
two orders differ (MojoProofTest/SpecChunkScan.lean's `carry_flat_differ`). -/
theorem prefixOffsets_of_carry {A B : Type} [Storage B] [Add B] [Zero B] {n nc C : Nat}
    {u : A → B} {X : Fin n → A} {O : Tensor B [nc]} (hA : ∀ a b c : B, a + b + c = a + (b + c))
    (hz : ∀ a : B, a + 0 = a) (h : CarryOffsets C u X O) : PrefixOffsets C u X O := by
  let g : Nat → B := fun r => if h : r < n then u (X ⟨r, h⟩) else 0
  have hP : ∀ (c : Nat) (hc : c * C < n),
      Fin.foldl (c * C) (fun s (r : Fin (c * C)) => s + u (X ⟨r, Nat.lt_trans r.isLt hc⟩)) 0 =
        Fin.foldl (c * C) (fun s (r : Fin (c * C)) => s + g r) 0 := fun c hc => by
    congr 1; funext s r; simp [g, Nat.lt_trans r.isLt hc]
  have hK : ∀ (c : Nat) (hc : c * C < n),
      Fin.foldl c (fun s (d : Fin c) => s + Fin.foldl C (fun s' (r : Fin C) =>
        s' + u (X ⟨d * C + r, carry_lt d.isLt r.isLt hc⟩)) 0) 0 =
      Fin.foldl c (fun s (d : Fin c) => s + Fin.foldl C (fun s' (r : Fin C) =>
        s' + g (d * C + r)) 0) 0 := fun c hc => by
    congr 1; funext s d; congr 2; funext s' r; simp [g, carry_lt d.isLt r.isLt hc]
  intro c hc
  rw [h c hc, hP c hc, hK c hc, foldl_chunks hA hz]

/-- **At an integer accumulator offsets in the carries' order are in the flat order**, for every
width `N`, element type `A`, counts, widening `u : A → BitVec N`, entries `X` and offsets `O`:
the wrapping sum of `BitVec N` is associative (`Spec.prefixOffsets_of_carry` at
`BitVec.add_assoc`, `BitVec.add_zero`), so `Spec.CarryOffsets C u X O` gives
`Spec.PrefixOffsets C u X O`. -/
theorem prefixOffsets_of_carry_bits {A : Type} {N n nc C : Nat} {u : A → BitVec N}
    {X : Fin n → A} {O : Tensor (BitVec N) [nc]} (h : CarryOffsets C u X O) :
    PrefixOffsets C u X O :=
  prefixOffsets_of_carry BitVec.add_assoc BitVec.add_zero h

/-- **The inclusive chunked scan in index order from the prefix offsets gives TorchLean's
cumulative sum in an accumulator type, narrowed**, for every layout, types `t`, `ta`, `t'`, maps
`enc`, `encA`, `enc''`, source element type `α`, accumulator type `β` with `+` and `0`, widening
`u`, narrowing `h`, value operation `op` taking `encA b`, `enc a` to `encA (b + u a)`, value
narrowing `fin` taking `encA b` to `enc'' (h b)`, blocks, widths, length `n`, chunk length `C`,
chunk count `nc` with `n ≤ nc * C`, tensor `x : Tensor α [n]` held in the source and offsets
`O : Tensor β [nc]` held in block `ob` of `bs₀`, each `O c` (`c * C < n`) the `Fin.foldl` of
`s + u a` from `0` over the entries before chunk `c`: `Spec.chunkScanAt ... id n C 1 op fin bs₀ bs`
gives a destination holding `Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)` in `bs`. -/
theorem holds_chunkCumsumMap [Add β] [Zero β] {encA : β → Val} {src ob dst w wo w' n C nc : Nat}
    {x : Tensor α [n]} {O : Tensor β [nc]} {u : α → β} {h : β → γ}
    {op : Val → Val → Option Val} {fin : Val → Option Val}
    (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b))) (hnc : n ≤ nc * C)
    (hg : chunkScanAt l t ta t' src ob dst w wo w' id n C 1 op fin bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀)
    (hO : Holds l ta encA ob wo (Shape.size [nc]) O bs₀)
    (hP : PrefixOffsets C u (fun r => x (r, PUnit.unit)) O) :
    Holds l t' enc'' dst w' n
      (Tensor.map h (Tensor.cumsum (Tensor.map u x) ⟨0, Nat.zero_lt_one⟩)) bs :=
  holds_cumsumMap hop hfin (scanAt_of_chunkT (b := 0) (X := fun r => x (r, PUnit.unit))
    (g := fun b a => b + u a) hnc hop hfin hg (fun r hr => holds_get1 hx ⟨r, hr⟩) hO hP
    (Nat.le_refl 1)) hx

/-- **The reversed inclusive chunked scan from the prefix offsets of the reversal gives
TorchLean's cumulative sum of the reversal, reversed**, for every layout, types, maps `enc`,
`encA`, `enc''`, widening `u`, narrowing `h`, value operation `op` taking `encA b`, `enc a` to
`encA (b + u a)`, value narrowing `fin` taking `encA b` to `enc'' (h b)`, blocks, widths, length
`n`, chunk length `C`, chunk count `nc` with `n ≤ nc * C`, tensor `x : Tensor α [n]` held in the
source and offsets `O : Tensor β [nc]` held in block `ob` of `bs₀`, each `O c` the sum from `0`
of `u` of the first `c * C` entries of `Tensor.flip x [0]`: `Spec.chunkScanAt` at the position
map `k ↦ n - 1 - k`, offset 1 gives a destination holding
`Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u (Tensor.flip x [0])) 0)) [0]`. -/
theorem holds_chunkCumsumMapRev [Add β] [Zero β] {encA : β → Val}
    {src ob dst w wo w' n C nc : Nat} {x : Tensor α [n]} {O : Tensor β [nc]} {u : α → β}
    {h : β → γ} {op : Val → Val → Option Val} {fin : Val → Option Val}
    (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b))) (hnc : n ≤ nc * C)
    (hg : chunkScanAt l t ta t' src ob dst w wo w' (fun k => n - 1 - k) n C 1 op fin bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀)
    (hO : Holds l ta encA ob wo (Shape.size [nc]) O bs₀)
    (hP : PrefixOffsets C u (fun r => (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (r, PUnit.unit)) O) :
    Holds l t' enc'' dst w' n
      (Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u
        (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩))
        [⟨0, Nat.zero_lt_one⟩]) bs :=
  holds_cumsumMapRev hop hfin (scanAt_of_chunkT (b := 0)
    (X := fun r => (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (r, PUnit.unit))
    (g := fun b a => b + u a) hnc hop hfin hg (holds_get1Rev hx) hO hP (Nat.le_refl 1)) hx

/-- **The exclusive chunked scan in index order from the prefix offsets gives TorchLean's
cumulative sum, one cell on**, for every layout, types, maps `enc`, `encA`, `enc''`, widening
`u`, narrowing `h`, value operation `op` taking `encA b`, `enc a` to `encA (b + u a)`, value
narrowing `fin` taking `encA b` to `enc'' (h b)`, blocks, widths, length `n`, chunk length `C`,
chunk count `nc` with `n ≤ nc * C`, tensor `x : Tensor α [n]` held in the source and offsets
`O : Tensor β [nc]` held in block `ob` of `bs₀`, each the sum from `0` of `u` of the entries
before its chunk: `Spec.chunkScanAt ... id n C 0 op fin bs₀ bs` gives a destination whose cell 0
reads `enc'' (h 0)` (when `0 < n`) and whose cell `i + 1` reads entry `i` of
`Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)` (`Spec.holds_cumsumMapExcl`). -/
theorem holds_chunkCumsumMapExcl [Add β] [Zero β] {encA : β → Val}
    {src ob dst w wo w' n C nc : Nat} {x : Tensor α [n]} {O : Tensor β [nc]} {u : α → β}
    {h : β → γ} {op : Val → Val → Option Val} {fin : Val → Option Val}
    (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b))) (hnc : n ≤ nc * C)
    (hg : chunkScanAt l t ta t' src ob dst w wo w' id n C 0 op fin bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀)
    (hO : Holds l ta encA ob wo (Shape.size [nc]) O bs₀)
    (hP : PrefixOffsets C u (fun r => x (r, PUnit.unit)) O) :
    (0 < n → (cell bs dst w' 0).bind (l.decode t') = some (enc'' (h 0))) ∧
      ∀ i : Fin n, (i : Nat) + 1 < n → (cell bs dst w' (i + 1)).bind (l.decode t') =
        some (enc'' (Tensor.map h (Tensor.cumsum (Tensor.map u x) ⟨0, Nat.zero_lt_one⟩)
          (i, PUnit.unit))) :=
  holds_cumsumMapExcl hop hfin (scanAt_of_chunkT (b := 0) (X := fun r => x (r, PUnit.unit))
    (g := fun b a => b + u a) hnc hop hfin hg (fun r hr => holds_get1 hx ⟨r, hr⟩) hO hP
    (Nat.zero_le 1)) hx

/-- **The exclusive reversed chunked scan from the prefix offsets of the reversal gives
TorchLean's reversed cumulative sum, one cell on**, for every layout, types, maps `enc`, `encA`,
`enc''`, widening `u`, narrowing `h`, value operation `op` taking `encA b`, `enc a` to
`encA (b + u a)`, value narrowing `fin` taking `encA b` to `enc'' (h b)`, blocks, widths, length
`n`, chunk length `C`, chunk count `nc` with `n ≤ nc * C`, tensor `x : Tensor α [n]` held in the
source and offsets `O : Tensor β [nc]` held in block `ob` of `bs₀`, each `O c` the sum from `0`
of `u` of the first `c * C` entries of `Tensor.flip x [0]`: `Spec.chunkScanAt` at the position
map `k ↦ n - 1 - k`, offset 0 gives a destination whose cell `n - 1` reads `enc'' (h 0)` (when
`0 < n`) and whose cell `i` reads entry `i + 1` of the reversed cumulative sum
(`Spec.holds_cumsumMapExclRev`). -/
theorem holds_chunkCumsumMapExclRev [Add β] [Zero β] {encA : β → Val}
    {src ob dst w wo w' n C nc : Nat} {x : Tensor α [n]} {O : Tensor β [nc]} {u : α → β}
    {h : β → γ} {op : Val → Val → Option Val} {fin : Val → Option Val}
    (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b))) (hnc : n ≤ nc * C)
    (hg : chunkScanAt l t ta t' src ob dst w wo w' (fun k => n - 1 - k) n C 0 op fin bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀)
    (hO : Holds l ta encA ob wo (Shape.size [nc]) O bs₀)
    (hP : PrefixOffsets C u (fun r => (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (r, PUnit.unit)) O) :
    (0 < n → (cell bs dst w' (n - 1)).bind (l.decode t') = some (enc'' (h 0))) ∧
      ∀ i (hi : i + 1 < n), (cell bs dst w' i).bind (l.decode t') =
        some (enc'' (Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u
          (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩)) [⟨0, Nat.zero_lt_one⟩]
            (⟨i + 1, hi⟩, PUnit.unit))) :=
  holds_cumsumMapExclRev hop hfin (scanAt_of_chunkT (b := 0)
    (X := fun r => (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (r, PUnit.unit))
    (g := fun b a => b + u a) hnc hop hfin hg (holds_get1Rev hx) hO hP (Nat.zero_le 1)) hx

end Spec

end MojoProof.Sem
