import MojoProofTest.Eval

/-!
# `addrspacecast` by the space of the pointer's block

Tests of `castV`'s `addrspacecast` (`Mem.castSpace`) by evaluation, at build time
(`#guard_msgs`), on small kernels that `runText` runs on one thread, whose argument `%0` is a
pointer to a buffer of 64 bytes, a block of the global space (space 1):
* the buffer's generic pointer cast to `ptr addrspace(1)` is the buffer's pointer: the store
  through it writes the buffer;
* cast to `ptr addrspace(3)` (the shared space) it is `poison`: the store through it is undefined
  behavior ("memory access through poison"), and so is one through its cast back to `ptr`;
* the buffer's `ptr addrspace(1)` cast to `ptr addrspace(3)` is `poison` too;
* a shared global's pointer cast to `ptr` and back to `ptr addrspace(3)` is the global's pointer:
  the store through it writes the global;
* an `alloca`'s pointer (a block of the generic space) cast to `ptr addrspace(3)` is unsupported
  (the semantics places the generic space's blocks in no space's window).
-/

namespace MojoProofTest.CastSpace

open MojoProof MojoProof.LLVM MojoProof.Sem

/-- A kernel of one parameter, the buffer's `ptr addrspace(1) %0`, running `body`. -/
def spaceKernel (body : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++ body ++ "  ret void\n}\n"

/-- The run `r` of test `name` stops with a fault whose text has `msg`; the failures. -/
def faults (name msg : String) : Except String (List Val) → Array String
  | .error e => if (e.splitOn msg).length > 1 then #[] else #[s!"{name}: {e}"]
  | .ok _ => #[s!"{name}: ran"]

/-- The casts by the space of the pointer's block; returns the failures. -/
def castSpaceTests : Array String :=
  let one (p : Val) : List Val := [p]
  checkWords "the buffer to global" [3] (runText (spaceKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %r = addrspacecast ptr %q to ptr addrspace(1)\n\
      store i32 3, ptr addrspace(1) %r, align 4\n") 1 one 1) ++
  faults "the buffer to shared" "memory access through poison" (runText (spaceKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %r = addrspacecast ptr %q to ptr addrspace(3)\n\
      store i32 3, ptr addrspace(3) %r, align 4\n") 1 one 1) ++
  faults "the buffer to shared and back" "memory access through poison" (runText (spaceKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %r = addrspacecast ptr %q to ptr addrspace(3)\n\
      %s = addrspacecast ptr addrspace(3) %r to ptr\n\
      store i32 3, ptr %s, align 4\n") 1 one 1) ++
  faults "the global buffer to shared" "memory access through poison" (runText (spaceKernel
    "  %r = addrspacecast ptr addrspace(1) %0 to ptr addrspace(3)\n\
      store i32 3, ptr addrspace(3) %r, align 4\n") 1 one 1) ++
  checkWords "a shared global to generic and back" [5] (runText
    ("@g = internal addrspace(3) global i32 undef, align 4\n" ++ spaceKernel
    "  %q = addrspacecast ptr addrspace(3) @g to ptr\n\
      %r = addrspacecast ptr %q to ptr addrspace(3)\n\
      store i32 5, ptr addrspace(3) %r, align 4\n\
      %v = load i32, ptr addrspace(3) @g, align 4\n\
      store i32 %v, ptr addrspace(1) %0, align 4\n") 1 one 1) ++
  faults "an alloca to shared" "of the generic space" (runText (spaceKernel
    "  %a = alloca i32, align 4\n\
      %r = addrspacecast ptr %a to ptr addrspace(3)\n\
      store i32 5, ptr addrspace(3) %r, align 4\n") 1 one 1)

/-- info: cast space failures: #[] -/
#guard_msgs in
#eval IO.println s!"cast space failures: {castSpaceTests}"

end MojoProofTest.CastSpace
