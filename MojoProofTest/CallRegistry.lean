import MojoProofTest.CastSpace
import MojoProof.LLVM.ImportThm
import MojoProof.Sem.ContractOff

/-!
# Runs that read no intrinsic the start did not check, and `atomicrmw` widths at import

Tests by evaluation, at build time (`#guard_msgs`), of small kernels that `runText` runs on one
thread with the buffer's `ptr addrspace(1) %0` as their argument, some through a program changed
after the import (`edit`, a program the importer would not build):
* an `alloca` followed by a store to it and then `llvm.lifetime.start.p0` on it, in a program
  whose intrinsics name no member for the marker: the `alloca` is dead until the marker all the
  same (`lifetimeStarted` reads the callee's name, as `Func.lifetimeOk` does), so the store is
  undefined behavior ("access to a dead block"); the marker before the store, then a load, runs
  and stores the word;
* a call `call nnan float @f(float 4.0)` of the defined function `@f`, in a program whose
  intrinsics name `@f` as `llvm.nvvm.rsqrt.approx.ftz.f`: unsupported (a fast-math flag on a
  call of no float intrinsic), so the forged entry is never read; the call without the flag,
  with no edit, runs and stores `@f`'s result `2.0` (`0x40000000`);
* `atomicrmw add` of an `i24` is refused at import (`Ty.rmwWide`, LangRef "'atomicrmw'
  Instruction": "a type whose bit width is a power of two greater than or equal to eight"); of an
  `i32` and of an `i64` it runs, adding 1 to the word 0 stored before;
* the importer's registry of a kernel declaring the two markers looks `llvm.lifetime.start.p0` up
  to `.lifetime true`, as `Module.check_lifetimeStart` proves of every imported program that
  declares it;
* the statement of a theorem deleted when no proof read it, that the flags removed keep what a
  call of a function refuses, from `Func.callBad` and `Func.contractOff` as they are.
-/

namespace MojoProofTest.CallRegistry

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.CastSpace (spaceKernel faults)

/-- The kernel text of `body`, with the declarations of the two lifetime markers. -/
def markerKernel (body : String) : String :=
  spaceKernel body ++ "declare void @llvm.lifetime.start.p0(ptr captures(none))\n\
    declare void @llvm.lifetime.end.p0(ptr captures(none))\n"

/-- The defined function `@f`, returning `2.0`, and a kernel storing the result of the call
`call <fm> float @f(float 4.0)` to the buffer. -/
def callF (fm : String) : String :=
  "define float @f(float %x) {\n  ret float 2.000000e+00\n}\n" ++ spaceKernel
    ("  %r = call " ++ fm ++ "float @f(float 4.000000e+00)\n\
      store float %r, ptr addrspace(1) %0, align 4\n")

/-- The runs above; returns the failures. -/
def registryTests : Array String :=
  let one (p : Val) : List Val := [p]
  let noStart (P : Program) : Program :=
    { P with intrinsics := P.intrinsics.filter (·.1 != "llvm.lifetime.start.p0") }
  let forged (P : Program) : Program :=
    { P with intrinsics := ("f", .rsqrtApprox) :: P.intrinsics }
  faults "a store before the marker, no member for the marker" "access to a dead block"
    (runText (markerKernel
      "  %a = alloca i32, align 4\n\
        store i32 1, ptr %a, align 4\n\
        call void @llvm.lifetime.start.p0(ptr %a)\n") 1 one 1 (edit := noStart)) ++
  checkWords "the marker before the store" [1] (runText (markerKernel
    "  %a = alloca i32, align 4\n\
      call void @llvm.lifetime.start.p0(ptr %a)\n\
      store i32 1, ptr %a, align 4\n\
      %v = load i32, ptr %a, align 4\n\
      call void @llvm.lifetime.end.p0(ptr %a)\n\
      store i32 %v, ptr addrspace(1) %0, align 4\n") 1 one 1) ++
  faults "nnan on a defined function named as an intrinsic"
    "fast-math flags on a call other than nnan/ninf on a float intrinsic"
    (runText (callF "nnan ") 1 one 1 (edit := forged)) ++
  checkWords "the defined function's call" [0x40000000] (runText (callF "") 1 one 1) ++
  faults "atomicrmw add of an i24" "atomicrmw of an operand whose bit width is no power of two"
    (runText (spaceKernel
      "  store i32 0, ptr addrspace(1) %0, align 4\n\
        %r = atomicrmw add ptr addrspace(1) %0, i24 1 seq_cst, align 4\n") 1 one 1) ++
  checkWords "atomicrmw add of an i32" [1] (runText (spaceKernel
    "  store i32 0, ptr addrspace(1) %0, align 4\n\
      %r = atomicrmw add ptr addrspace(1) %0, i32 1 seq_cst, align 4\n") 1 one 1) ++
  checkWords "atomicrmw add of an i64" [1, 0] (runText (spaceKernel
    "  store i64 0, ptr addrspace(1) %0, align 8\n\
      %r = atomicrmw add ptr addrspace(1) %0, i64 1 seq_cst, align 8\n") 1 one 2) ++
  match importBytes (Target.nvptx.layoutLine ++ markerKernel "").toUTF8 with
  | .ok P => if P.intrinsics.lookup "llvm.lifetime.start.p0" == some (.lifetime true) then #[]
      else #["the start marker's registry entry"]
  | .error e => #[s!"the start marker's registry entry: {e}"]

/-- The first run's edit `noStart` builds a program the importer does not: on an imported program
whose module declares `llvm.lifetime.start.p0`, the registry looks the marker up to
`.lifetime true` (`Module.check_lifetimeStart`), and the edit removes every entry under its name.
The kernel `markerKernel` declares it and imports (the last run above). -/
theorem noStart_not_imported {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) {f : Func}
    (hf : f ∈ m.funcs.toList) (hb : f.blocks.isEmpty) (hn : f.name = "llvm.lifetime.start.p0") :
    P ≠ { P with intrinsics := P.intrinsics.filter (·.1 != "llvm.lifetime.start.p0") } := by
  intro he
  have hl := Module.check_lifetimeStart h hf hb hn
  rw [he] at hl
  have hnone : ∀ l : List (String × Intrinsic),
      (l.filter (·.1 != "llvm.lifetime.start.p0")).lookup "llvm.lifetime.start.p0" = none := by
    intro l
    induction l with
    | nil => rfl
    | cons a l ih =>
      obtain ⟨k, v⟩ := a
      by_cases ha : k = "llvm.lifetime.start.p0"
      · subst ha; simpa [List.filter_cons] using ih
      · have hk : ("llvm.lifetime.start.p0" == k) = false := beq_false_of_ne (Ne.symm ha)
        simp [ha, List.lookup_cons, hk, ih]
  simp only [hnone] at hl
  cases hl

/-- info: registry failures: #[] -/
#guard_msgs in
#eval IO.println s!"registry failures: {registryTests}"

/-- The statement of `Func.contractOff_callBad` (MojoProof/Sem/ContractOff.lean at commit
0b79b783, deleted after it): for every function, result type and arguments, the flags removed
keep what a call of the function refuses (`Func.callBad`). -/
example (fn : Func) (ret : Ty) (args : List (TValue × List Attr)) :
    fn.contractOff.callBad ret args = fn.callBad ret args := by cases fn; rfl

end MojoProofTest.CallRegistry
