import MojoProof.Kernels.FootProd
import MojoProof.Kernels.FootDec
import MojoProofTest.FootXor

/-!
# A guard's count that is a product, on repeat_interleave

`Kernel.guardProd` (MojoProof/Kernels/FootProd.lean) at each condition a path of a kernel takes
(`Kernel.taken`, at the path's fuel `p.length + 1`; the paths are `textPaths`',
MojoProofTest/FootGuard.lean), with the key of the condition's compared operand
(`Kernel.keyOf`), on repeat_interleave (float32) of the sweep's commit 483e1348 (`riText`). Each
check is by evaluation, of the one kernel or edit it names.

repeat_interleave's thread `%28 = ctaid.x * 256 + tid.x` (64 bits) checks
`icmp sge i64 %28, %33` with `%33 = mul i64 (mul i64 %5, %4), %6`, of the word parameters `%4`,
`%5` and `%6`. Of its two paths, the one taking the check as true reads no product (the check
says nothing of `%28` below the count there); the one taking it as false reads the parameters
`[5, 4, 6]` at 64 bits, so `Kernel.guardProd_val_lt` bounds `%28` by `%5 * %4 * %6` there.

The same reading with `uge` for `sge` (unsigned) is kept. Refused, every path's reading `none`:
* `sgt` for `sge` (taken as false it says `%28` is at most the product, not below it);
* the outer `mul` with `nsw` (a flag: its value may be `poison`, not the product's word);
* the outer `mul` by the literal 7 (not a parameter).

The product extent of `[5, 4, 6]` (`Kernel.prodExt`) at arguments with the words 3, 2 and 5 at
`%5`, `%4` and `%6` is 30, the count of the check. `Kernel.intsOk` (`Kernel.Foot.Pre`'s field
`ints` at c0d39af3 as a test) passes at those arguments, the three structs `poison` (they are
`byval`), and fails with `%4` `poison`.
-/

namespace MojoProofTest.FootProd

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootGuard

/-- repeat_interleave's IR (float32), of the sweep's commit 483e1348. -/
def riText : String := include_str "../tests/sweep/483e1348/\
  test_repeat_interleave_gpu_repeat_interleave_emit_float32_256_038f86d8.nvptx.ll"

/-- The product `Kernel.guardProd` reads at a condition `g` of a kernel `fn` at fuel `fuel`, for
the key of the condition's compared operand when it is an `icmp` (`Kernel.keyOf`); `none` for
every other condition. -/
def prodAt (fn : Func) (fuel : Nat) (g : List Summary × SVal × Bool) :
    Option (List Nat × Nat) :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp _ _ x _) =>
    (Kernel.keyOf fuel ctx₁ x).bind fun k => Kernel.guardProd fn fuel k g
  | _ => none

/-- The products a text's paths read at their conditions (`MojoProofTest.FootXor.guards`), path
by path (`prodAt`, at fuel `p.length + 1`). -/
def textProds (text : String) : Option (List (List (Option (List Nat × Nat)))) :=
  (textPaths text).map fun (_, fn, ps) =>
    ps.map fun p => (MojoProofTest.FootXor.guards [] p).map (prodAt fn (p.length + 1))

-- The check taken as true reads none; taken as false, the parameters 5, 4 and 6 at 64 bits.
#guard textProds riText == some [[none], [some ([5, 4, 6], 64)]]

-- Unsigned: kept.
#guard textProds (riText.replace "icmp sge i64 %28, %33" "icmp uge i64 %28, %33") ==
  some [[none], [some ([5, 4, 6], 64)]]

-- At most the product, not below it: refused.
#guard textProds (riText.replace "icmp sge i64 %28, %33" "icmp sgt i64 %28, %33") ==
  some [[none], [none]]

-- A flagged product: refused.
#guard textProds (riText.replace "%33 = mul i64 %32, %6" "%33 = mul nsw i64 %32, %6") ==
  some [[none], [none]]

-- A literal factor: refused.
#guard textProds (riText.replace "%33 = mul i64 %32, %6" "%33 = mul i64 %32, 7") ==
  some [[none], [none]]

-- The product extent at %4 = 2, %5 = 3, %6 = 5.
#guard (Kernel.prodExt [5, 4, 6]).eval [.poison, .poison, .poison, .bits 64 7, .bits 64 2,
  .bits 64 3, .bits 64 5] == 30

/-- The arguments with the words 7, 2, 3 and 5 at `%3` to `%6`, the structs `poison`. -/
def riArgs : List Val :=
  [.poison, .poison, .poison, .bits 64 7, .bits 64 2, .bits 64 3, .bits 64 5]

-- The integer arguments words: passes; `%4` poison: fails.
#guard (textPaths riText).any fun (_, fn, _) =>
  Kernel.intsOk fn riArgs && !Kernel.intsOk fn (riArgs.set 4 .poison)

end MojoProofTest.FootProd
