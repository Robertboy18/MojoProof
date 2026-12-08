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
* the buffer's `ptr addrspace(1)` cast to `ptr addrspace(3)` is unsupported (two named spaces,
  `Mem.castFrom`), and so is a shared global's `ptr addrspace(3)` cast to `ptr addrspace(1)`;
* the buffer's pointer stored in a slot at `ptr addrspace(1)` and loaded as `ptr addrspace(4)`
  (the constant space) is unsupported at the load: the bytes of a pointer stored at space 1 hold
  no pointer of space 4 (`Layout.ptrOf_ptrBytes`);
* a shared global's pointer cast to `ptr` and back to `ptr addrspace(3)` is the global's pointer:
  the store through it writes the global;
* an `alloca`'s pointer (a block of the generic space) cast to `ptr addrspace(3)` is unsupported
  (the semantics places the generic space's blocks in no space's window);
* the buffer's generic pointer moved 64 bytes on, past the buffer, by a `getelementptr` with no
  flag, cast to `ptr addrspace(3)` is unsupported (an address outside its block, which the
  semantics places in no window), and a `ptrtoint` of the cast is not reached;
* so are, past the buffer, the cast to `ptr addrspace(1)`, the buffer's own space, and the cast
  of the buffer's `ptr addrspace(1)` moved 64 bytes on to `ptr`: a cast to the generic space or
  the block's space gives the pointer only at an offset `Block.within` places;
* moved 4 bytes on, inside the buffer, and cast to `ptr addrspace(1)` it is the pointer: the
  store through it writes the buffer's second word;
* moved 8 bytes on and cast to `ptr addrspace(3)` it is `poison` (the global and the shared
  windows are disjoint): the store through it is undefined behavior.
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
  faults "the global buffer to shared" "two named spaces" (runText (spaceKernel
    "  %r = addrspacecast ptr addrspace(1) %0 to ptr addrspace(3)\n\
      store i32 3, ptr addrspace(3) %r, align 4\n") 1 one 1) ++
  faults "a shared global to global" "two named spaces" (runText
    ("@g = internal addrspace(3) global i32 undef, align 4\n" ++ spaceKernel
    "  %r = addrspacecast ptr addrspace(3) @g to ptr addrspace(1)\n\
      store i32 3, ptr addrspace(1) %r, align 4\n") 1 one 1) ++
  faults "the buffer loaded as constant" "load of bytes that hold no value of the type" (runText
    (spaceKernel
    "  %s = alloca ptr addrspace(1), align 8\n\
      store ptr addrspace(1) %0, ptr %s, align 8\n\
      %q = load ptr addrspace(4), ptr %s, align 8\n\
      %r = addrspacecast ptr addrspace(4) %q to ptr addrspace(1)\n\
      store i32 3, ptr addrspace(1) %r, align 4\n") 1 one 1) ++
  checkWords "a shared global to generic and back" [5] (runText
    ("@g = internal addrspace(3) global i32 undef, align 4\n" ++ spaceKernel
    "  %q = addrspacecast ptr addrspace(3) @g to ptr\n\
      %r = addrspacecast ptr %q to ptr addrspace(3)\n\
      store i32 5, ptr addrspace(3) %r, align 4\n\
      %v = load i32, ptr addrspace(3) @g, align 4\n\
      store i32 %v, ptr addrspace(1) %0, align 4\n") 1 one 1) ++
  faults "an alloca to shared" "a block of space 0" (runText (spaceKernel
    "  %a = alloca i32, align 4\n\
      %r = addrspacecast ptr %a to ptr addrspace(3)\n\
      store i32 5, ptr addrspace(3) %r, align 4\n") 1 one 1) ++
  faults "past the buffer to shared" "outside its block" (runText (spaceKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %p = getelementptr i8, ptr %q, i64 64\n\
      %r = addrspacecast ptr %p to ptr addrspace(3)\n\
      store i32 3, ptr addrspace(3) %r, align 4\n") 1 one 1) ++
  faults "past the buffer to shared, then ptrtoint" "outside its block" (runText (spaceKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %p = getelementptr i8, ptr %q, i64 64\n\
      %r = addrspacecast ptr %p to ptr addrspace(3)\n\
      %i = ptrtoint ptr addrspace(3) %r to i32\n\
      store i32 %i, ptr addrspace(1) %0, align 4\n") 1 one 1) ++
  faults "past the buffer to global" "outside its block" (runText (spaceKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %p = getelementptr i8, ptr %q, i64 64\n\
      %r = addrspacecast ptr %p to ptr addrspace(1)\n\
      store i32 3, ptr addrspace(1) %r, align 4\n") 1 one 1) ++
  faults "past the global buffer to generic" "outside its block" (runText (spaceKernel
    "  %p = getelementptr i8, ptr addrspace(1) %0, i64 64\n\
      %r = addrspacecast ptr addrspace(1) %p to ptr\n\
      store i32 3, ptr %r, align 4\n") 1 one 1) ++
  checkWords "inside the buffer to global" [1, 7] (runText (spaceKernel
    "  store i32 1, ptr addrspace(1) %0, align 4\n\
      %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %p = getelementptr i8, ptr %q, i64 4\n\
      %r = addrspacecast ptr %p to ptr addrspace(1)\n\
      store i32 7, ptr addrspace(1) %r, align 4\n") 1 one 2) ++
  faults "inside the buffer to shared" "memory access through poison" (runText (spaceKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %p = getelementptr i8, ptr %q, i64 8\n\
      %r = addrspacecast ptr %p to ptr addrspace(3)\n\
      store i32 3, ptr addrspace(3) %r, align 4\n") 1 one 1)

/-- info: cast space failures: #[] -/
#guard_msgs in
#eval IO.println s!"cast space failures: {castSpaceTests}"

end MojoProofTest.CastSpace
