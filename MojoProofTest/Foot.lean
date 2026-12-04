import MojoProof.Kernels.Foot
import MojoProofTest.Kernel
import MojoProof.Sym.PathTree

/-!
# vector_addition's footprint, computed from its paths, and the caller's side of it at two launches

Instances of `Kernel.footOf`, `Kernel.Foot` and `Kernel.Foot.Pre` (MojoProof/Kernels/Foot.lean) at
`vector_addition` (`Kernels.vadd`, MojoProof/Kernels/Vadd.lean):

* `vaddF`: its footprint, computed by `Kernel.footOf` from its two paths `Kernels.vadd.paths`
  (`vaddF_of`); `vaddF_eq`: its value, by evaluation: the inputs (parameters 0 and 1) read and
  the output (parameter 2) written, each of extent `4 n` bytes at alignment 4 for the count `n`
  (parameter 3, a 32-bit word below `2 ^ 31`), through generic pointers, on valid launches
  whose grid and block have side 1 in `y` and `z`.
* `launch_wide` and `launch_long`: a block of `2 ^ 31 + 1` threads in `x`, and a grid of
  `2 ^ 32 + 1` blocks in `x`, are one-dimensional and pass the kernel's launch check, and
  `vaddF.launch` refuses them (`Launch.valid`); `ntid_wide`: on the first the `sext` of `ntid.x`
  is negative (thread `2 ^ 31 + 1`'s index `-(2 ^ 31 - 1)`, below every count, signed), and the
  declaration's `range` refuses that `ntid.x`; `ctaid_long`: on the second the i32 word of
  thread `2 ^ 32`'s `ctaid.x` is thread 0's, inside its range, so the two have one index.
* `vaddF_valid23` and `vaddF_index23`: `Kernel.Foot.launch_valid` and `Kernel.Foot.index_word` at
  `L23`: each of its 6 threads' global index is its number; `vaddF_index_in`:
  `Kernel.Foot.index_in` at vector_addition's width, element size and alignment, every count
  below `2 ^ 31`.
* `footOf_sub` and `sub_index`: `Kernel.footOf` refuses the paths with the index's `add` a
  `sub` (`Kernel.isGidx`), whose index at `ctaid.x = 0`, `tid.x = 1` is `-1`.
* `vadd_sreg_eval` and `vadd_tid_at`: `Kernel.isSreg_eval` at the entry block's calls of
  `tid.x`, `ctaid.x` and `ntid.x`: at every valid launch and valuation of the thread's
  environment their nodes evaluate to the thread's register words, and at thread 4 of `L23`
  `tid.x`'s is 1.
* `footOf_tid256` and `tid256_ub`: with `tid.x` declared `noundef range(i32 0, 256)`,
  `Kernel.footOf` refuses the paths (`Kernel.isSreg`), and at one block of 512 threads, which
  `vaddF.launch` admits, thread 300's call of `tid.x` is undefined behavior.
* `vadd_index_reg`: `Kernel.resolve_lastWith` at the first two blocks of the first path: at
  block 21's entry valuation register 19, which its index reads, has the value of node 14 of
  the entry block (the global index's `add`), on every valuation; `vadd_index_eval`:
  `Kernel.isGidx_eval` there, its value, when it has one, the thread's number at every launch
  of `vaddF`'s launch test and valuation of the thread, with an instance at thread 4 of `L23`;
  `vadd_index21_eval`: `Kernel.indexKey_eval` at block 21's index, the sign extension of the
  truncation to i32 of register 19, the thread's number below `2 ^ 31`, with an instance too.
* `vaddF_abi`: the arguments `vaddArgs n` meet the kernel's parameters as `Sym.Grid.start_ok_at`
  asks (the fields `arity`, `byval`, `attrs` and `placed` of `Kernel.Foot.Pre`), at every count.
* `fnR_count5` and `fnR_count3`: with the count declared `range(i32 0, 4)` (`fnR`), at count 5
  its attributes give `poison`, so every footprint's caller's side fails (field `attrs`), and at
  count 3 they give it back; `attrs_ptr_kept`: a `nonnull align 4` pointer's attributes give a
  pointer to block 1 of `mem5` back on every memory that keeps its blocks, and fail on the
  empty memory.
* `vaddF_arg0`: the first input's block read off its struct argument (`Kernel.argBlock`,
  `Kernel.argBlock_some`), at count 5.
* `vaddF_pre23` and `vaddF_pre14`: a full satisfying launch, arguments and memory at each of two
  launches, every field of `Kernel.Foot.Pre` proved by evaluation: 2 blocks of 3 threads
  (`L23`) with count 5 and `mem5`, and 1 block of 4 threads (`launch2 1 1 4 1`) with count 4
  and `mem4` (MojoProofTest/Kernel.lean); `vaddF_start23` and `vaddF_start14`: the start of
  `vector_addition` at each of them, `Kernel.Foot.Pre.start` at these two.
* `vaddF_pre_len`: at count 5 `mem4` fails it, by the output's extent (16 bytes, not 20).
* `vaddF_pre_arity` and `vaddF_pre_bare`: five arguments, and bare pointers for the `byval`
  structs, fail it on every memory (fields `arity` and `bufs`), and the start fails on both.
* `footOf_i8`, `vaddF8_out`, `vaddF8_200`, `vaddF8_129` and `vaddF8_128`: with the index
  truncated to 8 bits, the count's bound is `2 ^ 7 + 1`, so counts 200 and 129 fail the
  caller's side and count 128 meets its scalars, each index below it given back by the
  truncation; `vadd_index128_i8`: the index 128 truncated to 8 bits and sign-extended back is
  negative.
* `footOf_copy128` and `footOf_align8`: `Kernel.footOf` refuses a 16-byte load of the 8-byte
  copy, and 8-byte alignment on accesses of 4-byte floats.
* `vaddF_pre_null`, the memory's closure: `mem5` with a block at number 0 (`mem5z`) meets every
  field of `Kernel.Foot.Pre` at count 5 but `closed`, and the start at `L23` fails on it
  (`Mem.checkClosed`): no field per buffer gives the closure.
* `footOf_mutant`: `Kernel.footOf` refuses the paths with the count's guard left out of the
  entry block's exit (its access then has no bound).
* `vadd_index4` and `vadd_index_big`: the body's index read through its truncation, at count 5
  the index 4 is itself (`Kernel.intCast_sext_trunc`), and `2 ^ 31` is not.
* `footOf_noundef`: `Kernel.copyLoad` refuses a `!noundef` load of a `{ptr, i64}` copy,
  vector_addition's copy loads carry no metadata, and `Kernel.footOf` refuses its paths with one
  of them `!noundef`.
* `footOf_space3`: `Kernel.footOf` refuses the paths with the body's accesses through space 3.
* `vaddF_gep23`: at `L23`, each buffer's `getelementptr` at each index below the count does not
  wrap (`Kernel.Foot.Pre.gep_nowrap`); `vaddFbig_wrap`: a footprint whose extent reaches `2 ^ 63`
  at a count below its scalar's bound fails its caller's side (field `nowrap`).
* `footOf_phi`: `Kernel.footOf` refuses the paths with the entry block's branch a `phi` exit.
* `copy_whole`: `Kernel.copyLoad` refuses loads of a `{ptr, i64}` copy at `[3 x i64]` (24
  bytes, past the copy), `[2 x i64]` and `i64` (another type than the copy's); `qPI_whole`:
  `Kernel.copyLoad_whole` at the load it accepts; `vadd_copy_decode`:
  vector_addition's copy loads are at their parameters' `byval` type, and its three struct
  arguments at count 5 encode at it and decode back.
* `footOf_i1`: `Kernel.footOf` refuses the paths with the body's first load an `i1` load
  (`Kernel.dataTy`: data bytes may decode to `poison` at `i1`), with or without `!noundef`;
  `vaddF_load23`: `Kernel.dataTy_load` at `vaddF_pre23`, each float of the first input at count 5
  decodes to a defined value.
* `footOf_inv_store`: `Kernel.footOf` refuses the paths with the body's store through the
  pointer of its first `!invariant.load` load; `vaddF_inv`: `Kernel.footOf_inv` at `vaddF`.
* `footOf_flag`: `Kernel.footOf` refuses a kernel that branches on an `i1` parameter with no
  attributes (its value may be `poison`), whose paths `pathTree` accepts; `vadd_cond_def` and
  `vaddF_conds`: vector_addition's entry condition, an `icmp` of the global index and the
  count's `sext`, is defined for the footprint's scalar (`Kernel.condDef`) and not for no
  scalar, and `Kernel.footOf_conds` at `vaddF`.
* `footOf_byval_count`: `Kernel.footOf` refuses vector_addition's paths for a mutant whose count
  parameter also has `byval(i32)` (the start would install a pointer to a copy in the count's
  register), which the kernel check accepts; `vaddF_regs`: `Kernel.Foot.Pre.regs` at `vaddF`,
  for every arguments and memory of `vaddF.Pre` and every start of them, register 3 (the count)
  holds a word in each thread's start frame.
* `vadd_guard_lt`: `Kernel.guardCount_lt` at vector_addition's entry condition, which compares
  node 14 (the key of register 19, block 21's index) with the count's `sext`: taken as true, it
  bounds the thread's number by register 3's word; `vadd_guard_true` and `vadd_guard_false`: at
  `vaddVc`, register 3 the word 5, the condition is true at thread 4 and false at thread 5.
* `vaddF_gep_eq`: `Kernel.Foot.Pre.gep_eq` at `vaddF_pre23`, each buffer's `getelementptr` at
  an index below the count 5 is the element's pointer; `vadd_gep_node`:
  `Kernel.Foot.Pre.gep_node` at the output's `getelementptr` node of block 21, index 4.

Each covers this one kernel at the launches, arguments and memories named.
-/

namespace MojoProofTest.Foot

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel

/-- **vector_addition's footprint**, computed by `Kernel.footOf` from its paths
`Kernels.vadd.paths` (`vaddF_of`; the empty footprint if it gave none). -/
def vaddF : Kernel.Foot :=
  (Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 Kernels.vadd.paths).getD
    ⟨[], [], fun _ => false⟩

/-- **`Kernel.footOf` accepts vector_addition's paths**, and `vaddF` is what it gives. -/
theorem vaddF_of : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 Kernels.vadd.paths =
    some vaddF := rfl

/-- **The computed footprint's value**: `a` (parameter 0) and `b` (parameter 1) read and `out`
(parameter 2) written, each of extent the count (parameter 3) times 4 bytes, at alignment 4; the
count a 32-bit word below `2 ^ 31`; every access through a generic pointer (address space 0); the
inputs loaded with `!invariant.load` and the output not; the one-dimensional launch shape and
`Launch.valid` (the kernel has no launch limit, so its launch check passes on every block). By
evaluation. -/
theorem vaddF_eq : vaddF.bufs = [⟨0, .mul (.word 3) (.const 4), 4, true, false, 0, true⟩,
      ⟨1, .mul (.word 3) (.const 4), 4, true, false, 0, true⟩,
      ⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false⟩] ∧
    vaddF.scalars = [⟨3, 32, 2 ^ 31⟩] ∧ vaddF.launch = fun L => Kernel.oneD L && L.valid := by
  refine ⟨by decide +kernel, by decide +kernel, funext fun L => ?_⟩
  have hk : Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module L.block 4 = .ok () := rfl
  show (Kernel.oneD L && L.valid &&
      (Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module L.block 4).toBool) =
    (Kernel.oneD L && L.valid)
  rw [hk]
  exact Bool.and_true _

-- `vaddF_eq`'s buffers before, with no address space: the first five fields of each.
example : vaddF.bufs.map (fun e => (e.param, e.extent, e.align, e.reads, e.writes)) =
    [(0, .mul (.word 3) (.const 4), 4, true, false), (1, .mul (.word 3) (.const 4), 4, true, false),
      (2, .mul (.word 3) (.const 4), 4, false, true)] := by
  rw [vaddF_eq.1]; rfl

-- `vaddF_eq`'s buffers before, with no `!invariant.load` mark: the first six fields of each.
example : vaddF.bufs.map (fun e => (e.param, e.extent, e.align, e.reads, e.writes, e.space)) =
    [(0, .mul (.word 3) (.const 4), 4, true, false, 0),
      (1, .mul (.word 3) (.const 4), 4, true, false, 0),
      (2, .mul (.word 3) (.const 4), 4, false, true, 0)] := by
  rw [vaddF_eq.1]; rfl

/-- **A block too wide is refused**: one-dimensional and passing the kernel's launch check (the
launch test without `Launch.valid`), but `vaddF.launch` refuses 2 blocks of `2 ^ 31 + 1`
threads. By evaluation. -/
theorem launch_wide : (Kernel.oneD (launch2 2 1 (2 ^ 31 + 1) 1) &&
      (Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module
        (launch2 2 1 (2 ^ 31 + 1) 1).block 4).toBool) = true ∧
    vaddF.launch (launch2 2 1 (2 ^ 31 + 1) 1) = false := by
  rw [vaddF_eq.2.2]
  exact ⟨rfl, by decide⟩

/-- **The block's size outside its range there**: at a block of `2 ^ 31 + 1` threads, thread
`2 ^ 31 + 1` has `ntid.x = 2 ^ 31 + 1`, `ctaid.x = 1` and `tid.x = 0`; the i32 word of `ntid.x`
sign-extended to i64, as vector_addition's index takes it, is `-(2 ^ 31 - 1)`, which with
`ctaid.x = 1` and `tid.x = 0` is the index, below every count compared signed; and the
attributes of vector_addition's declaration of `ntid.x` (`noundef range(i32 1, 1025)`) refuse
that word (`withAttrs`), so its run stops at the call before. By evaluation. -/
theorem ntid_wide : ((launch2 2 1 (2 ^ 31 + 1) 1).env (2 ^ 31 + 1)).sreg .ntid .x = 2 ^ 31 + 1 ∧
    ((launch2 2 1 (2 ^ 31 + 1) 1).env (2 ^ 31 + 1)).sreg .ctaid .x = 1 ∧
    ((launch2 2 1 (2 ^ 31 + 1) 1).env (2 ^ 31 + 1)).sreg .tid .x = 0 ∧
    intCast .sext 64 (.bits 32 (BitVec.ofNat 32 (2 ^ 31 + 1))) =
      .ok (.bits 64 (BitVec.ofNat 64 (2 ^ 64 - (2 ^ 31 - 1)))) ∧
    ((Kernels.vadd.prog.module.funcs.find? (·.name == "llvm.nvvm.read.ptx.sreg.ntid.x")).map
      fun f => (withAttrs Kernels.vadd.prog.layout ({} : Mem) f.ret f.retAttrs
        (.bits 32 (BitVec.ofNat 32 (2 ^ 31 + 1)))).toBool) = some false := by
  refine ⟨rfl, by decide, by decide, rfl, by decide +kernel⟩

/-- **A grid too long is refused**: one-dimensional and passing the kernel's launch check, but
`vaddF.launch` refuses `2 ^ 32 + 1` blocks of one thread. By evaluation. -/
theorem launch_long : (Kernel.oneD (launch2 (2 ^ 32 + 1) 1 1 1) &&
      (Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module
        (launch2 (2 ^ 32 + 1) 1 1 1).block 4).toBool) = true ∧
    vaddF.launch (launch2 (2 ^ 32 + 1) 1 1 1) = false := by
  rw [vaddF_eq.2.2]
  exact ⟨rfl, by decide⟩

/-- **Two threads of one index there**: at `2 ^ 32 + 1` blocks of one thread, thread `2 ^ 32`'s
`ctaid.x` is `2 ^ 32`, whose i32 word is thread 0's (`ctaid.x = 0`), inside the range of
vector_addition's declaration of `ctaid.x` (`withAttrs` accepts it), so their indices, and the
output's elements they write, are one. By evaluation. -/
theorem ctaid_long : ((launch2 (2 ^ 32 + 1) 1 1 1).env (2 ^ 32)).sreg .ctaid .x = 2 ^ 32 ∧
    ((launch2 (2 ^ 32 + 1) 1 1 1).env 0).sreg .ctaid .x = 0 ∧
    BitVec.ofNat 32 (2 ^ 32) = BitVec.ofNat 32 0 ∧
    ((Kernels.vadd.prog.module.funcs.find? (·.name == "llvm.nvvm.read.ptx.sreg.ctaid.x")).map
      fun f => (withAttrs Kernels.vadd.prog.layout ({} : Mem) f.ret f.retAttrs
        (.bits 32 (BitVec.ofNat 32 (2 ^ 32)))).toBool) = some true := by
  refine ⟨by decide, by decide, by decide, by decide +kernel⟩

/-- `vector_addition`'s arguments with the inputs at blocks 1 and 2, the output at block 3 and
the count `n`. -/
def vaddArgs (n : Nat) : List Val := Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 n)

/-- **vector_addition's arguments meet its parameters**, at every count `n`: as many arguments
as parameters, each `byval` struct argument encodes as its type, the count's attributes
(`noundef`) give it back on every memory, and every copy can be placed (`Func.byvalPlaced`): the
fields `arity`, `byval`, `attrs` and `placed` of `Kernel.Foot.Pre`. -/
theorem vaddF_abi (n : Nat) :
    (vaddArgs n).length = Kernels.vadd.fn_0.params.length ∧
    (∀ p v, (p, v) ∈ Kernels.vadd.fn_0.params.zip (vaddArgs n) → ∀ t,
      Attr.ty "byval" t ∈ p.attrs → (Kernels.vadd.prog.layout.encode t v).isSome) ∧
    (∀ p v, (p, v) ∈ Kernels.vadd.fn_0.params.zip (vaddArgs n) →
      (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m : Mem, withAttrs Kernels.vadd.prog.layout m p.ty p.attrs v = .ok v) ∧
    Kernels.vadd.fn_0.byvalPlaced Kernels.vadd.prog.layout (vaddArgs n) = true := by
  refine ⟨rfl, fun p v hpv t ht => ?_, fun p v hpv hnb m' => ?_, rfl⟩
  all_goals
    simp only [vaddArgs, Kernels.vadd.args, Kernels.vadd.fn_0, List.zip_cons_cons,
      List.zip_nil_left, List.mem_cons, Prod.mk.injEq, List.not_mem_nil] at hpv
    repeat' rcases hpv with ⟨hp, hv⟩ | hpv
  all_goals subst_vars
  all_goals first
    | rfl
    | simp at hnb
    | (simp at ht; done)
    | (simp at ht; subst ht; rfl)

-- `vaddF_abi`'s third conjunct before, some value on every memory: it follows.
example (n : Nat) : ∀ p v, (p, v) ∈ Kernels.vadd.fn_0.params.zip (vaddArgs n) →
    (∀ t, Attr.ty "byval" t ∉ p.attrs) →
    ∀ m : Mem, ∃ v', withAttrs Kernels.vadd.prog.layout m p.ty p.attrs v = .ok v' :=
  fun p v hq hn m => ⟨v, (vaddF_abi n).2.2.1 p v hq hn m⟩

/-- **The first input's block, read off its struct**: at count 5, argument 0 of `vaddArgs 5`
(the first input's `byval` struct) names block 1 (`Kernel.argBlock`), and is a pointer at offset 0
of block 1 or a struct whose first element is one (`Kernel.argBlock_some`): the general theorem
at one argument list. -/
theorem vaddF_arg0 : Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) 0 = some 1 ∧
    ∃ p : Ptr, p.block = 1 ∧ p.off = 0 ∧ ((vaddArgs 5)[0]? = some (.ptr p) ∨
      ∃ vs, (vaddArgs 5)[0]? = some (.agg (.ptr p :: vs))) :=
  have h : Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) 0 = some 1 := by decide +kernel
  ⟨h, Kernel.argBlock_some h⟩

/-- **A full satisfying launch at `L23`**: 2 blocks of 3 threads, valid and of `vaddF`'s launch
shape, with the arguments of blocks 1, 2, 3 and count 5, and `mem5` (inputs `x5`, `y5` of 5
floats, an output of 5) meeting every field of `vaddF.Pre`, by evaluation. -/
theorem vaddF_pre23 : L23.Valid ∧ vaddF.launch L23 = true ∧
    vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs 5) mem5 := by
  obtain ⟨ha, hb, hc, hd⟩ := vaddF_abi 5
  refine ⟨valid23, by rw [vaddF_eq.2.2]; rfl, pre5.closed, ha, hb,
    fun p v hq hn m' _ => hc p v hq hn m', hd, ?_, by decide +kernel, ?_, ?_, ?_⟩
  · rw [vaddF_eq.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro e (rfl | rfl | rfl)
    · exact ⟨1, rfl, ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel, by decide +kernel,
        by decide +kernel⟩, ⟨_, rfl, by decide +kernel⟩⟩
    · exact ⟨2, rfl, ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel, by decide +kernel,
        by decide +kernel⟩, ⟨_, rfl, by decide +kernel⟩⟩
    · exact ⟨3, rfl, ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel, by decide +kernel,
        by decide +kernel⟩, ⟨_, rfl, by decide +kernel⟩⟩
  · rw [vaddF_eq.2.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro s rfl
    exact ⟨_, rfl, by decide⟩
  · rw [vaddF_eq.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro e (rfl | rfl | rfl) he
    · exact ⟨1, rfl, _, rfl, by decide +kernel⟩
    · exact ⟨2, rfl, _, rfl, by decide +kernel⟩
    · cases he
  · rw [vaddF_eq.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro e (rfl | rfl | rfl)
    · exact ⟨1, rfl, by decide +kernel, _, rfl, by decide +kernel⟩
    · exact ⟨2, rfl, by decide +kernel, _, rfl, by decide +kernel⟩
    · exact ⟨3, rfl, by decide +kernel, _, rfl, by decide +kernel⟩

/-- **A full satisfying launch at `launch2 1 1 4 1`**: 1 block of 4 threads, valid and of
`vaddF`'s launch shape, with the arguments of blocks 1, 2, 3 and count 4, and `mem4` (inputs `x5`,
`y5` of 5 floats, an output of 4) meeting every field of `vaddF.Pre`, by evaluation. -/
theorem vaddF_pre14 : (launch2 1 1 4 1).Valid ∧ vaddF.launch (launch2 1 1 4 1) = true ∧
    vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs 4) mem4 := by
  obtain ⟨ha, hb, hc, hd⟩ := vaddF_abi 4
  refine ⟨launch2_valid (by decide), by rw [vaddF_eq.2.2]; rfl, pre4.closed, ha, hb,
    fun p v hq hn m' _ => hc p v hq hn m', hd, ?_, by decide +kernel, ?_, ?_, ?_⟩
  · rw [vaddF_eq.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro e (rfl | rfl | rfl)
    · exact ⟨1, rfl, ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel, by decide +kernel,
        by decide +kernel⟩, ⟨_, rfl, by decide +kernel⟩⟩
    · exact ⟨2, rfl, ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel, by decide +kernel,
        by decide +kernel⟩, ⟨_, rfl, by decide +kernel⟩⟩
    · exact ⟨3, rfl, ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel, by decide +kernel,
        by decide +kernel⟩, ⟨_, rfl, by decide +kernel⟩⟩
  · rw [vaddF_eq.2.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro s rfl
    exact ⟨_, rfl, by decide⟩
  · rw [vaddF_eq.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro e (rfl | rfl | rfl) he
    · exact ⟨1, rfl, _, rfl, by decide +kernel⟩
    · exact ⟨2, rfl, _, rfl, by decide +kernel⟩
    · cases he
  · rw [vaddF_eq.1]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro e (rfl | rfl | rfl)
    · exact ⟨1, rfl, by decide +kernel, _, rfl, by decide +kernel⟩
    · exact ⟨2, rfl, by decide +kernel, _, rfl, by decide +kernel⟩
    · exact ⟨3, rfl, by decide +kernel, _, rfl, by decide +kernel⟩

unseal Array.anyM.loop in
/-- **vector_addition starts at `L23`** on the arguments of blocks 1, 2, 3 and count 5 and
`mem5`, at every address choice `ch` and oracle: `Kernel.Foot.Pre.start` at `vaddF_pre23` (the
kernel's check and its module's globals by evaluation). -/
theorem vaddF_start23 (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    ∃ g c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5 ch oracle =
      .ok (g, c) :=
  Kernel.Foot.Pre.start vaddF_of vaddF_pre23.2.1 vaddF_pre23.2.2 rfl
    (fun g hg => by rw [show Kernels.vadd.prog.module.globals.toList = [] from rfl] at hg; cases hg)
    ch oracle

unseal Array.anyM.loop in
/-- **vector_addition starts at `launch2 1 1 4 1`** on the arguments of blocks 1, 2, 3 and count
4 and `mem4`, at every address choice `ch` and oracle: `Kernel.Foot.Pre.start` at
`vaddF_pre14`. -/
theorem vaddF_start14 (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    ∃ g c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 1 1 4 1) (vaddArgs 4) mem4 ch
      oracle = .ok (g, c) :=
  Kernel.Foot.Pre.start vaddF_of vaddF_pre14.2.1 vaddF_pre14.2.2 rfl
    (fun g hg => by rw [show Kernels.vadd.prog.module.globals.toList = [] from rfl] at hg; cases hg)
    ch oracle

/-- The fields of `Kernel.Foot.Pre` before it took the kernel: closure, buffers, distinct blocks,
scalars and data follow from it, with each buffer's block read off a pointer at offset 0 or a
struct whose first element is one (`Kernel.argBlock_some`). -/
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val} {m : Mem}
    (h : F.Pre fn l args m) :
    m.Closed args ∧
    (∀ e ∈ F.bufs, ∃ c, (∃ p : Ptr, p.block = c ∧ p.off = 0 ∧
      (args[e.param]? = some (.ptr p) ∨ ∃ vs, args[e.param]? = some (.agg (.ptr p :: vs)))) ∧
      m.Buffer c (e.extent.eval args) e.align e.writes ∧ m.Fits l c (e.extent.eval args)) ∧
    (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup ∧
    (∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
      v.toNat < s.bound) ∧
    (∀ e ∈ F.bufs, e.reads = true → ∃ c, Kernel.argBlock fn args e.param = some c ∧
      m.DataBytes c (e.extent.eval args)) :=
  ⟨h.closed, fun e he => (h.bufs e he).imp fun _ hc => ⟨Kernel.argBlock_some hc.1, hc.2⟩, h.apart,
    h.scalars, h.data⟩

/-- `vector_addition`'s arguments at count 5 with a fifth, a 32-bit 0. -/
def args5x : List Val := vaddArgs 5 ++ [.bits 32 0]

/-- **Five arguments fail the caller's side**: on every memory, `vaddF.Pre` fails on `args5x`
(field `arity`: 5 arguments, 4 parameters), and the start of `vector_addition` on them at `L23`,
`mem5`, `ch₀` and `ω₀` fails (`Func.checkLaunch`), by evaluation. -/
theorem vaddF_pre_arity :
    (∀ m, ¬ vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args5x m) ∧
    (Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 args5x mem5 ch₀ ω₀).toBool = false :=
  ⟨fun _ h => absurd h.arity (by decide +kernel), by decide +kernel⟩

/-- `vector_addition`'s arguments at count 5 with bare pointers to blocks 1, 2 and 3 where the
parameters are `byval` structs. -/
def argsBare : List Val := [.ptr ⟨1, 0⟩, .ptr ⟨2, 0⟩, .ptr ⟨3, 0⟩, .bits 32 (BitVec.ofNat 32 5)]

/-- **Bare pointers for the `byval` structs fail the caller's side**: on every memory,
`vaddF.Pre` fails on `argsBare` (field `bufs`: `Kernel.argBlock` reads a pointer argument only
for a pointer parameter, and parameter 0 is a buffer parameter; field `byval` fails too, a
pointer does not encode as the struct), and the start of `vector_addition` on them at `L23`,
`mem5`, `ch₀` and `ω₀` fails, by evaluation. -/
theorem vaddF_pre_bare :
    (∀ m, ¬ vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout argsBare m) ∧
    (Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 argsBare mem5 ch₀ ω₀).toBool = false := by
  refine ⟨fun _ h => ?_, by decide +kernel⟩
  obtain ⟨c, hc, -⟩ := h.bufs ⟨0, .mul (.word 3) (.const 4), 4, true, false, 0, true⟩
    (by rw [vaddF_eq.1]; exact .head _)
  have h0 : Kernel.argBlock Kernels.vadd.fn_0 argsBare 0 = none := by decide +kernel
  rw [h0] at hc
  cases hc

/-- vector_addition's paths with the index's truncation to 8 bits for its 32 (a mutant: the
body's `trunc` node at width 8). -/
def paths8 : List (List (Nat × List Cond × Summary)) :=
  Kernels.vadd.paths.map fun p => p.map fun (l, ds, (S : Summary)) =>
    (l, ds, { S with nodes := S.nodes.map fun (nd : SNode) => match nd with
      | .cast .trunc 32 x => .cast .trunc 8 x
      | nd => nd })

/-- **The bound under an 8-bit truncation**: `Kernel.footOf` accepts `paths8` with the count
(parameter 3, of width 32) below `2 ^ 7 + 1` (`Kernel.countBound 32 (some 8)`): every count up to
`2 ^ 7`, whose indices, at most `2 ^ 7 - 1`, the truncation to 8 bits and its sign extension give
back. By evaluation. -/
theorem footOf_i8 : (Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 paths8).map (·.scalars) =
    some [⟨3, 32, 2 ^ 7 + 1⟩] := by
  decide +kernel

-- `footOf_i8` before, the bound `2 ^ 7`: false now, `Kernel.footOf` admits the count `2 ^ 7`.
example : (Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 paths8).map (·.scalars) ≠
    some [⟨3, 32, 2 ^ 7⟩] := by
  rw [footOf_i8]; decide

/-- The scalars of every footprint `Kernel.footOf` gives for `paths8` (`footOf_i8`). -/
theorem paths8_scalars {F : Kernel.Foot}
    (hF : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 paths8 = some F) :
    F.scalars = [⟨3, 32, 2 ^ 7 + 1⟩] := by
  have := footOf_i8
  rw [hF] at this
  exact Option.some.inj this

/-- **A count outside the bound fails the caller's side**: for every footprint `F` that
`Kernel.footOf` gives for `paths8`, memory and count `c` with `2 ^ 7 + 1 ≤ c < 2 ^ 32`, the
arguments at count `c` fail `F.Pre` (field `scalars`). -/
theorem vaddF8_out (F : Kernel.Foot)
    (hF : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 paths8 = some F) (m : Mem) {c : Nat}
    (hc : 2 ^ 7 + 1 ≤ c) (hc' : c < 2 ^ 32) :
    ¬ F.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs c) m := fun h => by
  obtain ⟨v, hv, hlt⟩ := h.scalars ⟨3, 32, 2 ^ 7 + 1⟩ (by rw [paths8_scalars hF]; exact .head _)
  have h3 : (vaddArgs c)[3]? = some (.bits 32 (BitVec.ofNat 32 c)) := rfl
  rw [h3] at hv
  injection hv with hv
  injection hv with _ hv
  subst hv
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hc'] at hlt
  have : c < 2 ^ 7 + 1 := hlt
  omega

/-- **Count 200 is outside it**: `vaddF8_out` at 200. -/
theorem vaddF8_200 (F : Kernel.Foot)
    (hF : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 paths8 = some F) (m : Mem) :
    ¬ F.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs 200) m :=
  vaddF8_out F hF m (by decide) (by decide)

/-- **Count 129 is outside it**: `vaddF8_out` at `2 ^ 7 + 1`, the first count whose indices
reach `2 ^ 7` (`vadd_index128_i8`). -/
theorem vaddF8_129 (F : Kernel.Foot)
    (hF : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 paths8 = some F) (m : Mem) :
    ¬ F.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs 129) m :=
  vaddF8_out F hF m (by decide) (by decide)

/-- **Count 128 is inside it**: for every footprint `F` that `Kernel.footOf` gives for `paths8`,
the arguments at count `2 ^ 7` meet its field `scalars` (the old bound `2 ^ 7` refused them), and
each index below that count is given back by the truncation to 8 bits and its sign extension
(`Kernel.Foot.index_in` at the non-strict bound of `Kernel.countBound_lt`). -/
theorem vaddF8_128 (F : Kernel.Foot)
    (hF : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 paths8 = some F) :
    (∀ s ∈ F.scalars, ∃ v : BitVec s.width, (vaddArgs 128)[s.param]? = some (.bits s.width v) ∧
      v.toNat < s.bound) ∧ ¬ (128 < 2 ^ 7) ∧
    ∀ n < 128, (intCast .trunc 8 (.bits 64 (BitVec.ofNat 64 n)) >>= intCast .sext 64) =
      pure (.bits 64 (BitVec.ofNat 64 n)) := by
  refine ⟨?_, by decide, fun n hn => ?_⟩
  · rw [paths8_scalars hF]
    simp only [List.mem_cons, List.not_mem_nil, or_false]
    rintro s rfl
    exact ⟨_, rfl, by decide⟩
  · have hb : 128 < Kernel.countBound 32 (some 8) := by decide
    exact (Kernel.Foot.index_in (size := 4) (a := 4) hn
      ((Kernel.countBound_lt hb).2 8 rfl) rfl).1

/-- **Why the bound**: thread 128's index, a 64-bit word, truncated to 8 bits and sign-extended
back is `2 ^ 64 - 128`, a negative `i64`, not 128. By evaluation. -/
theorem vadd_index128_i8 :
    (intCast .trunc 8 (.bits 64 (BitVec.ofNat 64 128)) >>= intCast .sext 64) =
      pure (.bits 64 (BitVec.ofNat 64 (2 ^ 64 - 128))) := rfl

/-- vector_addition with the entry block's first statement, the load of the first buffer's copy
(8 bytes, `{ ptr, ... }` at align 8), a load of an `i128` at align 1 (a mutant). -/
def fn128 : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 0 fun b =>
    { b with stmts := b.stmts.modify 0 fun s => match s.inst with
      | .load v _ p _ => { s with inst := .load v (.int 128) p (some 1) }
      | _ => s } }

/-- **No load past a copy**: `Kernel.footOf` refuses vector_addition's paths for `fn128`, whose
first load reads 16 bytes of an 8-byte copy (`Kernel.copyLoad`). By evaluation. -/
theorem footOf_copy128 :
    (fn128.stmtAt 4 0).map (fun s => match s.inst with
      | .load _ (.int 128) _ (some 1) => true
      | _ => false) = some true ∧
    Kernel.footOf Kernels.vadd.prog fn128 Kernels.vadd.paths = none := by
  constructor <;> decide +kernel

/-- vector_addition with its body's loads of floats at align 8 for their 4 (a mutant). -/
def fnA8 : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 1 fun b =>
    { b with stmts := b.stmts.map fun s => match s.inst with
      | .load v t p (some 4) => { s with inst := .load v t p (some 8) }
      | _ => s } }

/-- **No alignment beyond the element's**: `Kernel.footOf` refuses vector_addition's paths for
`fnA8`, whose loads of 4-byte floats claim alignment 8 (the second element's address is 4 past
the buffer's, so 8 does not divide it). By evaluation. -/
theorem footOf_align8 : Kernel.footOf Kernels.vadd.prog fnA8 Kernels.vadd.paths = none := by
  decide +kernel

/-- **The output's extent**: with count 5, `mem4` fails `vaddF.Pre`: its output, block 3, has 16
bytes, not the 20 of five floats. -/
theorem vaddF_pre_len :
    ¬ vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs 5) mem4 := fun h => by
  obtain ⟨c, hc, ⟨blk, hb, -, -, -, -, hs, -⟩, -⟩ :=
    h.bufs ⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false⟩
      (by rw [vaddF_eq.1]; exact .tail _ (.tail _ (.head _)))
  have h3 : Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) 2 = some 3 := by decide +kernel
  obtain rfl : c = 3 := Option.some.inj (hc.symm.trans h3)
  obtain rfl := Option.some.inj hb
  exact absurd hs (by decide +kernel)

/-- `mem5` with a block at the null pointer's number 0 (a copy of its block 1), a memory that is
not closed. -/
def mem5z : Mem := { mem5 with blocks := fun b => if b = 0 then mem5.blocks 1 else mem5.blocks b }

/-- **The memory's closure is a field of its own**: with count 5, `mem5z` meets every field of
`vaddF.Pre` but `closed` (the same buffers as `mem5`, `vaddF_pre23`), fails `closed` (it has a
block 0), and the start of `vector_addition` on it at `L23`, `ch₀` and `ω₀` fails (`Grid.start`
stops at `Mem.checkClosed`), by evaluation. -/
theorem vaddF_pre_null :
    (∀ e ∈ vaddF.bufs, ∃ c, Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) e.param = some c ∧
      mem5z.Buffer c (e.extent.eval (vaddArgs 5)) e.align e.writes ∧
      mem5z.Fits Kernels.vadd.prog.layout c (e.extent.eval (vaddArgs 5))) ∧
    (∀ e ∈ vaddF.bufs, e.reads = true →
      ∃ c, Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) e.param = some c ∧
      mem5z.DataBytes c (e.extent.eval (vaddArgs 5))) ∧
    ¬ mem5z.Closed (vaddArgs 5) ∧
    (Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5z ch₀ ω₀).toBool =
      false := by
  obtain ⟨-, -, hP⟩ := vaddF_pre23
  refine ⟨fun e he => ?_, fun e he hr => ?_, fun h => ?_, by decide +kernel⟩
  · obtain ⟨c, hc, hB, hF⟩ := hP.bufs e he
    have hc0 : c ≠ 0 := by obtain ⟨_, _, _, _, _, _, _, _, _, h0, _⟩ := hB; exact h0
    have hq : ∀ x, mem5.blocks c = some x → mem5z.blocks c = some x := fun x hx => by
      show (if c = 0 then mem5.blocks 1 else mem5.blocks c) = some x
      simp only [hc0, ↓reduceIte, hx]
    exact ⟨c, hc, hB.of_block hq, hF.of_block hq⟩
  · obtain ⟨c, hc, blk, hb, hd⟩ := hP.data e he hr
    obtain ⟨c', hc', hB, -⟩ := hP.bufs e he
    obtain rfl : c' = c := Option.some.inj (hc'.symm.trans hc)
    have hc0 : c' ≠ 0 := by obtain ⟨_, _, _, _, _, _, _, _, _, h0, _⟩ := hB; exact h0
    refine ⟨c', hc, blk, ?_, hd⟩
    show (if c' = 0 then mem5.blocks 1 else mem5.blocks c') = some blk
    simp only [hc0, ↓reduceIte, hb]
  · have h0 : (mem5z.blocks 0).isSome = true := by decide +kernel
    rw [h.null] at h0
    cases h0

/-- **No footprint without the guard**: with the entry block's exit replaced by a branch to the
body alone (`.br 21`, the count's comparison no longer taken), `Kernel.footOf` refuses the first
path, whose accesses then have no bound. By evaluation. -/
theorem footOf_mutant :
    Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 (Kernels.vadd.paths.map fun p =>
      p.map fun (l, ds, S) => (l, ds, if l = 4 then { S with exit := .br 21 } else S)) = none := by
  decide +kernel

/-- **vector_addition's index read through its truncation**: at count 5 the last thread's index
4, a 64-bit word, truncated to 32 bits and sign-extended back is 4 (`Kernel.intCast_sext_trunc`,
the bound `4 < 2 ^ 31`), as `Kernel.footOf` reads the body's `sext (trunc x)` index. -/
theorem vadd_index4 :
    (intCast .trunc 32 (.bits 64 (BitVec.ofNat 64 4)) >>= intCast .sext 64) =
      pure (.bits 64 (BitVec.ofNat 64 4)) :=
  Kernel.intCast_sext_trunc (by decide)

/-- **Not without the bound**: the index `2 ^ 31`, truncated to 32 bits and sign-extended back,
is `2 ^ 64 - 2 ^ 31`, a negative `i64`, not `2 ^ 31`. By evaluation. -/
theorem vadd_index_big :
    (intCast .trunc 32 (.bits 64 (BitVec.ofNat 64 (2 ^ 31))) >>= intCast .sext 64) =
      pure (.bits 64 (BitVec.ofNat 64 (2 ^ 64 - 2 ^ 31))) := rfl

/-- **`L23` is a valid one-dimensional launch**, by `Kernel.Foot.launch_valid` from `vaddF`'s
launch test. -/
theorem vaddF_valid23 :
    L23.Valid ∧ (L23.grid .y = 1 ∧ L23.grid .z = 1) ∧ (L23.block .y = 1 ∧ L23.block .z = 1) :=
  Kernel.Foot.launch_valid vaddF_of vaddF_pre23.2.1

/-- **Each thread's global index at `L23` is its number**: for each of the 6 threads `n` and all
flags, the IR's global index on the words of its special registers is the i64 word of `n`
(`Kernel.Foot.index_word`). -/
theorem vaddF_index23 {n : Nat} (hn : n < 6) (fl fl' : IntFlags) :
    (do
      let c ← intCast .zext 64 (.bits 32 (BitVec.ofNat 32 ((L23.env n).sreg .ctaid .x)))
      let k ← intCast .sext 64 (.bits 32 (BitVec.ofNat 32 ((L23.env n).sreg .ntid .x)))
      let p ← intBin 64 .mul fl c k
      let t ← intCast .zext 64 (.bits 32 (BitVec.ofNat 32 ((L23.env n).sreg .tid .x)))
      intBin 64 .add fl' p t) = .ok (.bits 64 (BitVec.ofNat 64 n)) ∧ n < 2 ^ 42 :=
  Kernel.Foot.index_word vaddF_of vaddF_pre23.2.1 hn fl fl'

/-- **vector_addition's index inside its buffers**: for every count `c` below `2 ^ 31` (the
bound of `vaddF`'s scalar) and index `n < c`, the 32-bit truncation and sign extension give the
index back, its 4-byte element is inside the `4 c` bytes, and it is 4-aligned
(`Kernel.Foot.index_in`). -/
theorem vaddF_index_in {n c : Nat} (hn : n < c) (hc : c < 2 ^ 31) :
    (intCast .trunc 32 (.bits 64 (BitVec.ofNat 64 n)) >>= intCast .sext 64) =
        pure (.bits 64 (BitVec.ofNat 64 n)) ∧
      n * 4 + 4 ≤ c * 4 ∧ n * 4 % 4 = 0 :=
  Kernel.Foot.index_in hn (Nat.le_of_lt hc) rfl

/-- vector_addition's paths with every 64-bit `add` a `sub` (a mutant): the index becomes
`ctaid.x * ntid.x - tid.x`. -/
def pathsSub : List (List (Nat × List Cond × Summary)) :=
  Kernels.vadd.paths.map fun p => p.map fun (l, ds, (S : Summary)) =>
    (l, ds, { S with nodes := S.nodes.map fun (nd : SNode) => match nd with
      | .bin .add fl 64 a b => .bin .sub fl 64 a b
      | nd => nd })

/-- **No footprint at another index**: the mutant differs from the paths, and `Kernel.footOf`
refuses it, its index not the global index (`Kernel.isGidx`). By evaluation. -/
theorem footOf_sub : (pathsSub != Kernels.vadd.paths) = true ∧
    Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 pathsSub = none := by
  constructor <;> decide +kernel

/-- **That index is negative**: with no flags (as vector_addition's `add`), at `ctaid.x = 0`
and `tid.x = 1` it is `-1`, below every count compared signed. By evaluation. -/
theorem sub_index :
    intBin 64 .sub {} (.bits 64 (BitVec.ofNat 64 0)) (.bits 64 (BitVec.ofNat 64 1)) =
      .ok (.bits 64 (BitVec.ofNat 64 (2 ^ 64 - 1))) := rfl

/-- vector_addition's summary of its entry block (block 4), the first block of each of its
paths. -/
def vaddS4 : Summary := Kernels.vadd.paths.head!.head!.2.2

/-- **vector_addition's special registers evaluate to their words**: in its entry block, the
nodes of the calls of `tid.x`, `ctaid.x` and `ntid.x` (nodes 7, 9 and 11, statements 7, 9 and 11
of block 4) pass `Kernel.isSreg`, their declarations' `noundef range(i32 0, 1024)`,
`noundef range(i32 0, 2147483647)` and `noundef range(i32 1, 1025)` keeping every word of a
valid launch; so at every valid launch, thread number and valuation of the program, the kernel
and the thread's environment, the three nodes evaluate to the thread's `tid.x`, `ctaid.x` and
`ntid.x` words (`Kernel.isSreg_eval` at these three nodes). -/
theorem vadd_sreg_eval {L : Launch} {n : Nat} {V : Valuation} (vs : List (Except Fault Val))
    (hL : L.Valid) (hP : V.ctx.prog = Kernels.vadd.prog) (hF : V.fn = Kernels.vadd.fn_0)
    (hE : V.ctx.env = L.env n) :
    (SNode.call 4 7).eval V vs = .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .tid .x))) ∧
    (SNode.call 4 9).eval V vs = .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ctaid .x))) ∧
    (SNode.call 4 11).eval V vs =
      .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ntid .x))) := by
  have key : ∀ (j : Nat) (r : SReg),
      Kernel.isSreg Kernels.vadd.prog Kernels.vadd.fn_0 4 [vaddS4] (.node j) r = true →
      Kernel.nodeOf 4 [vaddS4] (.node j) = some ([vaddS4], .call 4 j) →
      (SNode.call 4 j).eval V vs = .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x))) := by
    intro j r h hn
    obtain ⟨c, lbl, pc, hn', he⟩ := Kernel.isSreg_eval h
    rw [hn] at hn'
    cases hn'
    exact he vs hL hP hF hE
  exact ⟨key 7 .tid (by decide +kernel) (by decide +kernel),
    key 9 .ctaid (by decide +kernel) (by decide +kernel),
    key 11 .ntid (by decide +kernel) (by decide +kernel)⟩

/-- A valuation of vector_addition at thread `n` of `L23`: its program, kernel and the thread's
environment, the memory `mem5`, and no registers. -/
def vaddV (n : Nat) : Valuation :=
  ⟨⟨Kernels.vadd.prog, fun _ => none, L23.env n, ⟨n, n / 3⟩, id, id⟩, Kernels.vadd.fn_0, 0, mem5,
    fun _ => none, fun _ => none⟩

/-- **At a valuation of `L23`**: thread 4's `tid.x` node evaluates to the word 1, its index in
the second block of 3 (`vadd_sreg_eval` at `vaddV 4`). -/
theorem vadd_tid_at : (SNode.call 4 7).eval (vaddV 4) [] = .ok (.bits 32 (BitVec.ofNat 32 1)) :=
  (vadd_sreg_eval (n := 4) [] vaddF_valid23.1 rfl rfl rfl).1

/-- vector_addition's program with the declaration of `tid.x` narrowed to
`noundef range(i32 0, 256)` (a mutant), while a valid launch's blocks have up to 1024 threads. -/
def progTid256 : Program :=
  { Kernels.vadd.prog with module := { Kernels.vadd.prog.module with
    funcs := Kernels.vadd.prog.module.funcs.map fun d =>
      if d.name == "llvm.nvvm.read.ptx.sreg.tid.x" then
        { d with retAttrs := [.flag "noundef", .range (.int 32) 0 256] }
      else d } }

/-- **No footprint at a declaration narrower than the launch**: the return attributes of the
program's declaration of `tid.x` keep every word of `tid.x` on a valid launch and the mutant's
do not (`keepsWord`), and `Kernel.footOf` refuses vector_addition's paths in the mutant
(`Kernel.isSreg`). By evaluation. -/
theorem footOf_tid256 :
    (Kernels.vadd.prog.module.funcs.find? (·.name == "llvm.nvvm.read.ptx.sreg.tid.x")).map
        (·.retAttrs.all (keepsWord 32 SReg.tid.lo (SReg.tid.hi .x))) = some true ∧
    (progTid256.module.funcs.find? (·.name == "llvm.nvvm.read.ptx.sreg.tid.x")).map
        (·.retAttrs.all (keepsWord 32 SReg.tid.lo (SReg.tid.hi .x))) = some false ∧
    Kernel.footOf progTid256 Kernels.vadd.fn_0 Kernels.vadd.paths = none := by
  refine ⟨by decide +kernel, by decide +kernel, by decide +kernel⟩

/-- **The call is undefined behavior there**: `vaddF.launch` admits one block of 512 threads, and
at it thread 300's `tid.x` node evaluates in the mutant to undefined behavior (the `range` makes
the word 300 `poison`, and `noundef` refuses it). By evaluation. -/
theorem tid256_ub : vaddF.launch (launch2 1 1 512 1) = true ∧
    (match (SNode.call 4 7).eval ⟨⟨progTid256, fun _ => none, (launch2 1 1 512 1).env 300,
        ⟨300, 0⟩, id, id⟩, Kernels.vadd.fn_0, 0, mem5, fun _ => none, fun _ => none⟩ [] with
      | .error (.ub _) => true
      | _ => false) = true := by
  rw [vaddF_eq.2.2]
  constructor <;> decide +kernel

/-- The first two blocks of vector_addition's first path (`Kernels.vadd.paths`): the entry
block 4's label and conditions, and the block 21 its access block. -/
def vaddD4 : List Cond := Kernels.vadd.paths.head!.head!.2.1

/-- Block 21 of vector_addition's first path, its label, conditions and summary: the block of
its loads and its store, whose index reads register 19 (`trunc` of it, node 0). -/
def vaddB21 : Nat × List Cond × Summary := Kernels.vadd.paths.head![1]!

/-- **vector_addition's index register along its path**: `Kernel.resolve_lastWith` at the first
two blocks of its first path. For every valuation `V` at the entry block's entry, register 19,
which block 21's index reads, has at block 21's entry valuation (`Valuation.lastWith false`)
the value of node 14 of the entry block's table (its `add`, the global index) at `V`
(`Kernel.resolve` follows it to `[vaddS4]` and node 14). By evaluation of the summaries and
of `Kernel.resolve`, on every valuation. -/
theorem vadd_index_reg (V : Valuation) :
    ((SVal.reg 19).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1 vaddB21.2.2.nodes)).toOption =
      ((SVal.node 14).eval V (vals V vaddS4.nodes)).toOption := by
  have h := Kernel.resolve_lastWith (V := V) (l := 4) (ds := vaddD4) (S := vaddS4) 2
    (ps := [vaddB21]) (by
      intro b hb x d e h
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
      rcases hb with rfl | rfl
      · have h4 : vaddS4.exit = .cond (.node 15) 21 22 := by decide +kernel
        change vaddS4.exit = _ at h
        rw [h4] at h; cases h
      · have h21 : vaddB21.2.2.exit = .br 31 := by decide +kernel
        rw [h21] at h; cases h) (.reg 19)
  have hr : Kernel.resolve 2 (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg 19) =
      some (.inr ([vaddS4], .node 14)) := by decide +kernel
  rw [hr] at h
  obtain ⟨qs, _, hc, he⟩ := h
  have hq : qs = [] := by
    rcases qs with _ | ⟨q, qs⟩
    · rfl
    · exact absurd (congrArg List.length hc) (by simp)
  subst hq
  exact he

/-- **No `phi` exit on vector_addition's first two blocks of its first path**, the blocks before
its last: `Kernel.footOf_phi` at `vaddF_of`, the footprint `Kernel.footOf` gives for the paths. -/
theorem vadd_path2_phi :
    ∀ b ∈ [(4, vaddD4, vaddS4), vaddB21], ∀ x d e, b.2.2.exit ≠ .phi x d e :=
  Kernel.footOf_phi vaddF_of (List.head!_mem_self (by decide +kernel))

/-- **vector_addition's index register is the thread's number**: `Kernel.isGidx_eval` at the
first two blocks of its first path. Register 19, which block 21's index reads, passes
`Kernel.isGidx` there (`Kernel.resolve` follows it to node 14 of the entry block, the global
index's `add`); so at every launch of `vaddF`'s launch test, thread number `n` below its thread
count and valuation `V` of the program, the kernel and thread `n`'s environment, its value at
block 21's entry valuation (`Valuation.lastWith false`), when it has one, is the i64 word of
`n`. -/
theorem vadd_index_eval {L : Launch} {n : Nat} (hL : vaddF.launch L = true)
    (hn : n < volume L.grid * volume L.block) {V : Valuation}
    (hP : V.ctx.prog = Kernels.vadd.prog) (hF : V.fn = Kernels.vadd.fn_0)
    (hE : V.ctx.env = L.env n) {w : Val}
    (hw : (SVal.reg 19).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 n) := by
  exact Kernel.isGidx_eval (fuel := 2) (ds := vaddD4) vaddF_of hL hn vadd_path2_phi
    (by decide +kernel) hP hF hE hw

-- `vadd_index_eval`'s value premise has an instance: at thread 4 of `L23` (`vaddV 4`), register
-- 19 has a value at block 21's entry valuation, node 14's (`vadd_index_reg`), the word 4.
example : ((SVal.reg 19).eval ((vaddV 4).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((vaddV 4).lastWith false 4 vaddS4 [vaddB21]).1 vaddB21.2.2.nodes)).toOption =
    some (.bits 64 (BitVec.ofNat 64 4)) := by
  rw [vadd_index_reg]
  rfl

/-- **vector_addition's index is the thread's number**: `Kernel.indexKey_eval` at the first two
blocks of its first path. Node 1 of block 21, the index of its loads and its store, the sign
extension to i64 of the truncation to i32 of register 19, is read by `Kernel.indexKey` with
truncation width 32; so at every launch of `vaddF`'s launch test, thread number `n` below its
thread count and below `2 ^ 31`, and valuation `V` of the program, the kernel and thread `n`'s
environment, its value at block 21's entry valuation, when it has one, is the i64 word of `n`.
-/
theorem vadd_index21_eval {L : Launch} {n : Nat} (hL : vaddF.launch L = true)
    (hn : n < volume L.grid * volume L.block) (h31 : n < 2 ^ 31) {V : Valuation}
    (hP : V.ctx.prog = Kernels.vadd.prog) (hF : V.fn = Kernels.vadd.fn_0)
    (hE : V.ctx.env = L.env n) {w : Val}
    (hw : (SVal.node 1).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 n) := by
  have hk : (Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 2
      (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.node 1)).map (·.2) =
        some (some 32) := by decide +kernel
  obtain ⟨⟨k, tw⟩, hkey, htw⟩ := Option.map_eq_some_iff.1 hk
  exact Kernel.indexKey_eval (fuel := 2) (ds := vaddD4) vaddF_of hL hn vadd_path2_phi hkey
    (fun t ht => by cases htw; cases ht; exact h31) hP hF hE hw

-- `vadd_index21_eval`'s value premise has an instance: at thread 4 of `L23` (`vaddV 4`), node 1
-- of block 21 has a value at its entry valuation, the word 4. By evaluation.
example : (SVal.node 1).eval ((vaddV 4).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((vaddV 4).lastWith false 4 vaddS4 [vaddB21]).1
        ((vaddV 4).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) =
    .ok (.bits 64 (BitVec.ofNat 64 4)) := rfl

/-- vector_addition with the count's attributes `range(i32 0, 4)` for its `noundef` (a mutant):
a count of 4 or more is `poison` after them. -/
def fnR : Func :=
  { Kernels.vadd.fn_0 with params := Kernels.vadd.fn_0.params.modify 3 fun p =>
      { p with attrs := [.range (.int 32) 0 4] } }

/-- **The attributes give the argument itself**: `Kernel.footOf` accepts vector_addition's paths
for `fnR` with the count's bound `2 ^ 31`, and at count 5 the count's attributes give `poison` on
every memory, so for every footprint and memory the arguments at count 5 fail `Kernel.Foot.Pre`
(field `attrs`): the value the start installs is not the word 5 the field `scalars` bounds. -/
theorem fnR_count5 :
    (Kernel.footOf Kernels.vadd.prog fnR Kernels.vadd.paths).map (·.scalars) =
      some [⟨3, 32, 2 ^ 31⟩] ∧
    ∀ (F : Kernel.Foot) (m : Mem), ¬ F.Pre fnR Kernels.vadd.prog.layout (vaddArgs 5) m := by
  refine ⟨by decide +kernel, fun F m h => ?_⟩
  have hq := List.getElem_mem (by decide : 3 < (fnR.params.zip (vaddArgs 5)).length)
  have h3 := h.attrs _ _ hq (fun t ht => by simp at ht) m (Mem.KeepsBlocks.refl m)
  have h5 : Val.bits 32 (BitVec.ofNat 32 5) = Val.poison := Except.ok.inj (h3.symm.trans rfl)
  cases h5

-- `Kernel.Foot.Pre`'s field `attrs` before, some value on every memory, holds at `fnR` and count
-- 5: the count is the one parameter with no `byval`, and its attributes give `poison`.
example : (fnR.params.map fun p => p.byval?.isSome) = [true, true, true, false] ∧
    ∀ m : Mem, ∃ v', withAttrs Kernels.vadd.prog.layout m (fnR.params[3]'(by decide)).ty
      (fnR.params[3]'(by decide)).attrs ((vaddArgs 5)[3]'(by decide)) = .ok v' :=
  ⟨rfl, fun _ => ⟨_, rfl⟩⟩

/-- **At count 3 the field holds**: the attributes of every parameter of `fnR` with no `byval` (the
count's `range(i32 0, 4)`) give the argument at count 3 itself on every memory. -/
theorem fnR_count3 : ∀ p v, (p, v) ∈ fnR.params.zip (vaddArgs 3) →
    (∀ t, Attr.ty "byval" t ∉ p.attrs) →
    ∀ m : Mem, withAttrs Kernels.vadd.prog.layout m p.ty p.attrs v = .ok v := by
  intro p v hpv hnb m
  simp only [vaddArgs, Kernels.vadd.args, fnR, Kernels.vadd.fn_0, List.modify_succ_cons,
    List.modify_zero_cons, List.zip_cons_cons, List.zip_nil_left, List.mem_cons, Prod.mk.injEq,
    List.not_mem_nil] at hpv
  repeat' rcases hpv with ⟨hp, hv⟩ | hpv
  all_goals subst_vars
  all_goals first
    | rfl
    | simp at hnb

/-- **A pointer's attributes on the caller's blocks**: the attributes `nonnull align 4` of a
pointer parameter of address space 1 give its argument, a pointer at offset 0 of block 1 of
`mem5` (address 16), back on every memory that keeps `mem5`'s blocks (`Mem.KeepsBlocks`, the
memories of the field `attrs`); on the empty memory they fail (`Mem.addr` finds no block 1), so
the field before, on every memory, is false for it. -/
theorem attrs_ptr_kept :
    (∀ m' : Mem, mem5.KeepsBlocks m' → withAttrs Kernels.vadd.prog.layout m' (.ptr 1)
      [.flag "nonnull", .int "align" 4] (.ptr ⟨1, 0⟩) = .ok (.ptr ⟨1, 0⟩)) ∧
    ¬ ∀ m : Mem, ∃ v', withAttrs Kernels.vadd.prog.layout m (.ptr 1)
      [.flag "nonnull", .int "align" 4] (.ptr ⟨1, 0⟩) = .ok v' := by
  refine ⟨fun m' hk => ?_, fun h => ?_⟩
  · obtain ⟨b, h1, hsp, had⟩ : ∃ b, mem5.blocks 1 = some b ∧ b.space = 1 ∧ b.addr = 16 :=
      ⟨_, rfl, by decide +kernel, by decide +kernel⟩
    have hp : (Kernels.vadd.prog.layout.ptr 1).1 = 64 := by decide +kernel
    simp [withAttrs, Mem.addr, Mem.block, hk 1 b h1, hsp, had, hp]
    rfl
  · obtain ⟨v', hv⟩ := h {}
    have h0 : (withAttrs Kernels.vadd.prog.layout ({} : Mem) (.ptr 1)
      [.flag "nonnull", .int "align" 4] (.ptr ⟨1, 0⟩)).toBool = false := by decide +kernel
    rw [hv] at h0
    cases h0

/-- A `byval({ptr, i64})` buffer parameter. -/
def qPI : Param := ⟨.ptr 0, [.flag "noundef", .flag "nonnull",
  .ty "byval" (.struct [.ptr 0, .int 64])], some 0⟩

/-- vector_addition with `!noundef` on its first copy load (a mutant). -/
def fnNU : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 0 fun b =>
    { b with stmts := b.stmts.modify 0 fun s => { s with md := [("noundef", 1)] } } }

/-- **No `!noundef` load of a copy**: `Kernel.copyLoad` accepts an aligned whole load of a
`{ptr, i64}` copy and refuses it with `!noundef` (a copy's bytes are the caller's encoding, which
may hold `poison`, and such a load of them is undefined behavior); an argument with a defined
pointer and a `poison` `i64` encodes as that struct and is not defined; vector_addition's three
copy loads (statements 0, 2 and 4 of its entry block) carry no metadata, and `Kernel.footOf`
refuses its paths for `fnNU`, the first of them with `!noundef`. By evaluation. -/
theorem footOf_noundef :
    Kernel.copyLoad Kernels.vadd.prog.layout qPI (.struct [.ptr 0, .int 64]) 0 (some 8) [] =
      true ∧
    Kernel.copyLoad Kernels.vadd.prog.layout qPI (.struct [.ptr 0, .int 64]) 0 (some 8)
      [("noundef", 1)] = false ∧
    (Kernels.vadd.prog.layout.encode (.struct [.ptr 0, .int 64])
      (.agg [.ptr ⟨1, 0⟩, .poison])).isSome = true ∧
    (Val.agg [.ptr ⟨1, 0⟩, .poison]).defined = false ∧
    ([0, 2, 4].map fun pc => (Kernels.vadd.fn_0.stmtAt 4 pc).map fun s =>
      ((s.inst matches .load ..), s.md)) = [some (true, []), some (true, []), some (true, [])] ∧
    Kernel.footOf Kernels.vadd.prog fnNU Kernels.vadd.paths = none := by
  refine ⟨by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
    by decide +kernel, by decide +kernel⟩

/-- An instruction's pointer operand moved to address space 3. -/
def sp3 : Inst → Inst
  | .gep fl src (.mk (.ptr _) b) idx => .gep fl src (.mk (.ptr 3) b) idx
  | .load v t (.mk (.ptr _) p) al => .load v t (.mk (.ptr 3) p) al
  | .store v x (.mk (.ptr _) p) al => .store v x (.mk (.ptr 3) p) al
  | i => i

/-- vector_addition with its body's accesses and `getelementptr`s through `ptr addrspace(3)` (a
mutant). -/
def fn3 : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 1 fun b =>
    { b with stmts := b.stmts.map fun s => { s with inst := sp3 s.inst } } }

/-- **No buffer in another space**: the body's first load of `fn3` is through space 3, where
`Mem.addr` gives a global buffer's block no address, and `Kernel.footOf` refuses its paths (it
accepts spaces 0 and 1 only). By evaluation. -/
theorem footOf_space3 :
    (fn3.stmtAt 21 3).map (fun s => match s.inst with
      | .load _ _ (.mk (.ptr 3) _) _ => true
      | _ => false) = some true ∧
    Kernel.footOf Kernels.vadd.prog fn3 Kernels.vadd.paths = none := by
  constructor <;> decide +kernel

/-- **vector_addition's `getelementptr`s do not wrap at `L23`**: for each buffer of `vaddF` and
each index below the count 5, the buffer's block of `mem5` and the offset `4 n` pass the checks
of `gepPtr` for its `getelementptr inbounds` (`Kernel.Foot.Pre.gep_nowrap` at `vaddF_pre23`). -/
theorem vaddF_gep23 {n : Nat} (hn : n < 5) : ∀ e ∈ vaddF.bufs, ∃ c blk,
    Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) e.param = some c ∧ mem5.blocks c = some blk ∧
    outS (Kernels.vadd.prog.layout.ptr e.space).1 ((n * 4 : Nat) : Int) = false ∧
    (((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) + ((n * 4 : Nat) : Int) <
      2 ^ (Kernels.vadd.prog.layout.ptr e.space).1) ∧
    0 ≤ ((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) +
      ((n * 4 : Nat) : Int) := fun e he => by
  have hx : e.extent = .mul (.word 3) (.const 4) := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> rfl
  exact Kernel.Foot.Pre.gep_nowrap vaddF_pre23.2.2 he hx (by decide) hn

/-- A footprint of `vector_addition`'s first input alone, at elements of `2 ^ 33` bytes (a
mutant of `vaddF`): its extent at the count `2 ^ 31 - 1` is `2 ^ 64 - 2 ^ 33`. -/
def vaddFbig : Kernel.Foot :=
  { vaddF with bufs := [⟨0, .mul (.word 3) (.const (2 ^ 33)), 4, true, false, 0, true⟩] }

/-- **Bytes that reach `2 ^ 63` are outside the caller's side**: at the count `2 ^ 31 - 1`,
below the scalar's bound, `vaddFbig`'s extent is not below `2 ^ 63`, the sign bit of a generic
pointer, so on every memory the arguments fail `vaddFbig.Pre` (field `nowrap`). -/
theorem vaddFbig_wrap :
    (vaddArgs (2 ^ 31 - 1))[3]? = some (.bits 32 (BitVec.ofNat 32 (2 ^ 31 - 1))) ∧
    (2 ^ 31 - 1 < 2 ^ 31) ∧
    ∀ m : Mem,
      ¬ vaddFbig.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs (2 ^ 31 - 1)) m :=
  ⟨rfl, by decide, fun _ h => by
    obtain ⟨c, -, hlt, -⟩ := h.nowrap _ (.head _)
    exact absurd hlt (by decide +kernel)⟩

/-- vector_addition's paths with each block's two-way branch a `phi` exit (a mutant). -/
def pathsPhi : List (List (Nat × List Cond × Summary)) :=
  Kernels.vadd.paths.map fun p => p.map fun (l, ds, (S : Summary)) =>
    (l, ds, { S with exit := match S.exit with
      | .cond c d e => .phi c d e
      | x => x })

/-- **No `phi` exit before a path's last block**: the entry block of `pathsPhi`'s first path
exits with `phi`s, and `Kernel.footOf` refuses the paths (`Kernel.pathAccs_phi`), while it
accepts vector_addition's own (`vaddF_of`). By evaluation. -/
theorem footOf_phi :
    ((pathsPhi[0]'(by decide)).head?.map (·.2.2.exit matches .phi ..)) = some true ∧
    Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 pathsPhi = none := by
  constructor <;> decide +kernel

/-- **A copy is loaded whole at its own type**: `Kernel.copyLoad` refuses aligned loads of the
`{ptr, i64}` copy of `qPI` at `[3 x i64]` (24 bytes, past the 16-byte copy; its store size is 0,
its width `Layout.stored` 24), at `[2 x i64]` (the copy's size, another type) and at `i64` (its
first 8 bytes, a pointer's, which `Layout.decode` does not decode as an integer). By
evaluation. -/
theorem copy_whole :
    Kernels.vadd.prog.layout.storeSize (.arr 3 (.int 64)) = 0 ∧
    Kernels.vadd.prog.layout.stored (.arr 3 (.int 64)) = 24 ∧
    Kernel.copyLoad Kernels.vadd.prog.layout qPI (.arr 3 (.int 64)) 0 (some 8) [] = false ∧
    Kernel.copyLoad Kernels.vadd.prog.layout qPI (.arr 2 (.int 64)) 0 (some 8) [] = false ∧
    Kernel.copyLoad Kernels.vadd.prog.layout qPI (.int 64) 0 (some 8) [] = false ∧
    Kernels.vadd.prog.layout.decode (.int 64) ((List.range 8).map (.ptr ⟨1, 0⟩ ·)) = none := by
  decide +kernel

/-- **`Kernel.copyLoad_whole` at `qPI`**: the check's acceptance of the aligned load of the
`{ptr, i64}` copy at its own type gives that type as the copy's, space 0, no `!noundef` and the
alignment 8, which divides the struct's. -/
theorem qPI_whole : qPI.byval? = some (.struct [.ptr 0, .int 64]) ∧ 0 = 0 ∧
    ([] : List (String × Nat)).any (·.1 == "noundef") = false ∧
    ∃ a, some 8 = some a ∧ Kernels.vadd.prog.layout.align (.struct [.ptr 0, .int 64]) % a = 0 :=
  Kernel.copyLoad_whole (by decide +kernel)

/-- **vector_addition's copies decode back**: its three copy loads (statements 0, 2 and 4 of its
entry block) are at `Kernels.vadd.argTy`, the `byval` type of its three buffer parameters (a
pointer and two empty structs), and at count 5 each of its struct arguments encodes at that type
(`Layout.encode`, the start's copy) and those bytes
decode back to it (`Layout.decode`, the load), the round trip `Kernel.copyLoad_whole` leaves to
the copy's type. By evaluation. -/
theorem vadd_copy_decode :
    ([0, 2, 4].map fun pc => (Kernels.vadd.fn_0.stmtAt 4 pc).map fun s => match s.inst with
      | .load false t _ (some 8) => decide (t = Kernels.vadd.argTy)
      | _ => false) = [some true, some true, some true] ∧
    Kernels.vadd.fn_0.params.map (·.byval?) =
      [some Kernels.vadd.argTy, some Kernels.vadd.argTy, some Kernels.vadd.argTy, none] ∧
    ((vaddArgs 5).take 3).map (fun a =>
      decide (((Kernels.vadd.prog.layout.encode Kernels.vadd.argTy a).bind
        (Kernels.vadd.prog.layout.decode Kernels.vadd.argTy)) = some a)) = [true, true, true] := by
  decide +kernel

/-- vector_addition with its body's first access an `i1` load at align 1 through a
`getelementptr` of `i1`, with `!noundef` when `nu` (a mutant). -/
def fnI1 (nu : Bool) : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 1 fun b =>
    { b with stmts := (b.stmts.modify 2 fun s => match s.inst with
      | .gep fl _ p idx => { s with inst := .gep fl (.int 1) p idx }
      | _ => s).modify 3 fun s => match s.inst with
      | .load v _ p _ =>
        { inst := .load v (.int 1) p (some 1), md := if nu then [("noundef", 1)] else [],
          res := s.res }
      | _ => s } }

/-- **No buffer load at a type data bytes may not decode at**: the byte 2 decodes at `i1` to
`poison` (a value with `!noundef` is undefined behavior), `Kernel.dataTy` refuses `i1` and
accepts `i32`, `float` and `<4 x float>`, and `Kernel.footOf` refuses the paths for `fnI1`, the
body's first load at `i1`, with `!noundef` and without. By evaluation. -/
theorem footOf_i1 :
    Kernels.vadd.prog.layout.decode (.int 1) [.byte 2] = some .poison ∧
    Kernel.dataTy (.int 1) = false ∧ Kernel.dataTy (.int 32) = true ∧
    Kernel.dataTy (.fp .float) = true ∧ Kernel.dataTy (.vec 4 (.fp .float)) = true ∧
    ((fnI1 true).stmtAt 21 3).map (fun s => (s.inst matches .load _ (.int 1) _ _) &&
      s.md.any (·.1 == "noundef")) = some true ∧
    Kernel.footOf Kernels.vadd.prog (fnI1 true) Kernels.vadd.paths = none ∧
    Kernel.footOf Kernels.vadd.prog (fnI1 false) Kernels.vadd.paths = none := by
  decide +kernel

/-- vector_addition with its output store, and that store's `getelementptr`, at the empty struct
`{}` (a mutant). -/
def fnZero : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 1 fun b =>
    { b with stmts := (b.stmts.modify 7 fun s => match s.inst with
      | .gep fl _ p idx => { s with inst := .gep fl (.struct []) p idx }
      | _ => s).modify 8 fun s => match s.inst with
      | .store v ⟨_, x⟩ p al => { s with inst := .store v ⟨.struct [], x⟩ p al }
      | _ => s } }

/-- **No access of width 0**: `{}` is stored in 0 bytes and spans 0, and `Kernel.footOf` refuses
the paths for `fnZero`, whose output store is at `{}` (the output's extent would be the count
times 0, no byte of it). By evaluation. -/
theorem footOf_zero :
    (fnZero.stmtAt 21 8).map (·.inst matches .store _ ⟨.struct [], _⟩ _ _) = some true ∧
    Kernels.vadd.prog.layout.stored (.struct []) = 0 ∧
    Kernels.vadd.prog.layout.size (.struct []) = 0 ∧
    Kernel.footOf Kernels.vadd.prog fnZero Kernels.vadd.paths = none := by
  decide +kernel

/-- **The first input's floats decode to defined values at `L23`**: at count 5, for each index
`n` below it, the 4 bytes at offset `4 n` of the first input's block of `mem5` decode at `float`
to a defined value (`Kernel.dataTy_load`, by the field `data` of `vaddF_pre23`). -/
theorem vaddF_load23 {n : Nat} (hn : n < 5) : ∃ c blk v,
    Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) 0 = some c ∧ mem5.blocks c = some blk ∧
    Kernels.vadd.prog.layout.decode (.fp .float) (blk.read (4 * n) 4) = some v ∧
    v.defined = true := by
  obtain ⟨c, hc, hd⟩ := vaddF_pre23.2.2.data ⟨0, .mul (.word 3) (.const 4), 4, true, false, 0, true⟩
    (by rw [vaddF_eq.1]; exact .head _) rfl
  change mem5.DataBytes c ((Kernel.Extent.mul (.word 3) (.const 4)).eval (vaddArgs 5)) at hd
  have hx : (Kernel.Extent.mul (.word 3) (.const 4)).eval (vaddArgs 5) = 20 := by decide +kernel
  have h4 : Kernels.vadd.prog.layout.stored (.fp .float) = 4 := by decide +kernel
  rw [hx] at hd
  obtain ⟨blk, v, hb, hv, hvd⟩ :=
    Kernel.dataTy_load Kernels.vadd.prog.layout (t := .fp .float) (o := 4 * n) rfl hd
      (by rw [h4]; omega)
  rw [h4] at hv
  exact ⟨c, blk, v, hc, hb, hv, hvd⟩

/-- vector_addition's paths with the body's store through the first input's `getelementptr`
(the pointer of the body's first load, an `!invariant.load`; a mutant). -/
def pathsInv : List (List (Nat × List Cond × Summary)) :=
  Kernels.vadd.paths.map fun p => p.map fun (l, ds, (S : Summary)) =>
    (l, ds, { S with effs := match S.effs with
      | [.load l1 pc1 p1, e2, .store l3 pc3 v3 _] => [.load l1 pc1 p1, e2, .store l3 pc3 v3 p1]
      | es => es })

/-- **No store to a buffer loaded with `!invariant.load`**: the body's first load (statement 3
of block 21) carries `!invariant.load`, and `Kernel.footOf` refuses `pathsInv`, whose body
stores through that load's pointer. By evaluation. -/
theorem footOf_inv_store :
    (Kernels.vadd.fn_0.stmtAt 21 3).map (fun s => s.md.any (·.1 == "invariant.load")) =
      some true ∧
    Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 pathsInv = none := by
  decide +kernel

/-- **`Kernel.footOf_inv` at vector_addition**: the inputs, loaded with `!invariant.load`, are
not written. -/
theorem vaddF_inv : vaddF.bufs.map (·.inv) = [true, true, false] ∧
    ∀ e ∈ vaddF.bufs, e.inv = true → e.writes = false :=
  ⟨by rw [vaddF_eq.1]; rfl, Kernel.footOf_inv vaddF_of⟩

/-- A kernel of one parameter `i1 %flag` (register 0, no attributes; a mutant of
vector_addition's function). -/
def fnFlag : Func := { Kernels.vadd.fn_0 with params := [⟨.int 1, [], some 0⟩] }

/-- `fnFlag`'s paths: block 0 branches on `%flag` to blocks 1 and 2, each `ret void`. -/
def pathsFlag : List (List (Nat × List Cond × Summary)) :=
  [[(0, [.bool (.reg 0)], ⟨[], [], [], [], .cond (.reg 0) 1 2, 0⟩),
      (1, [], ⟨[], [], [], [], .ret, 0⟩)],
    [(0, [.bool (.reg 0)], ⟨[], [], [], [], .cond (.reg 0) 1 2, 0⟩),
      (2, [], ⟨[], [], [], [], .ret, 0⟩)]]

/-- **No branch on a value that may be `poison`**: `pathTree` accepts `pathsFlag`, whose entry
branches on a parameter with no `noundef` (an argument `poison` makes the branch undefined
behavior), and `Kernel.footOf` refuses it (`Kernel.pathConds`). By evaluation. -/
theorem footOf_flag : pathTree pathsFlag = true ∧
    (pathsFlag.map fun p => Kernel.pathConds Kernels.vadd.prog fnFlag (p.length + 1) [] [] p) =
      [false, false] ∧
    Kernel.footOf Kernels.vadd.prog fnFlag pathsFlag = none := by
  decide +kernel

/-- **vector_addition's entry condition is defined for its scalar**: its first path's entry
block exits on node 15, the `icmp slt` of node 14 (the global index's `add`) and node 6 (the
count's `sext`), which `Kernel.condDef` reads as defined for the scalar parameter 3 and not for
no scalar. By evaluation. -/
theorem vadd_cond_def : ((Kernels.vadd.paths[0]'(by decide)).head?.map fun (_, _, (S : Summary)) =>
      (S.exit matches .cond (.node 15) 21 22) &&
      (S.nodes[15]? matches some (SNode.icmp .slt 64 (.node 14) (.node 6))) &&
      Kernel.condDef Kernels.vadd.prog Kernels.vadd.fn_0 4 [3] [S] (.node 15) &&
      !Kernel.condDef Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [S] (.node 15)) = some true := by
  decide +kernel

/-- **`Kernel.footOf_conds` at vector_addition**: every branch of its two paths is on a defined
condition for its scalar, the count (parameter 3). -/
theorem vaddF_conds : vaddF.scalars.map (·.param) = [3] ∧ ∀ p ∈ Kernels.vadd.paths,
    Kernel.pathConds Kernels.vadd.prog Kernels.vadd.fn_0 (p.length + 1) [3] [] p = true :=
  ⟨by rw [vaddF_eq.2.1]; rfl, fun _ hp => by
    have h := Kernel.footOf_conds vaddF_of hp
    rw [vaddF_eq.2.1] at h
    exact h⟩

/-- A mutant of vector_addition's function whose count parameter (3, `i32 noundef %3`) also has
the attribute `byval(i32)`. -/
def fnByvalCount : Func := { Kernels.vadd.fn_0 with
  params := Kernels.vadd.fn_0.params.modify 3 fun p =>
    { p with attrs := p.attrs ++ [.ty "byval" (.int 32)] } }

/-- **No count with `byval`**: the kernel check accepts `fnByvalCount`, whose count parameter has
`byval(i32)`, and `Kernel.footOf` refuses vector_addition's paths for it (the start would make a
copy of the count and install a pointer to it in register 3, not the word the guard compares);
for the kernel itself it accepts them (`vaddF_of`). By evaluation. -/
theorem footOf_byval_count : (fnByvalCount.check Kernels.vadd.prog.module matches .ok _) ∧
    (fnByvalCount.params[3]?.map (·.byval?)) = some (some (.int 32)) ∧
    Kernel.footOf Kernels.vadd.prog fnByvalCount Kernels.vadd.paths = none := by
  decide +kernel

/-- **`Kernel.Foot.Pre.regs` at vector_addition**: for every arguments and memory of `vaddF.Pre`,
launch, address choice and oracle whose start gives grid `g`, each thread of `g` runs with one
frame whose register 3, the count's (`Kernel.paramOf`), holds a word. -/
theorem vaddF_regs {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch oracle = .ok (g, c)) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧
      ∃ w b, f.regs 3 = some (.bits w b) := by
  intro k hk
  obtain ⟨t, f, h1, h2, h3⟩ := Kernel.Foot.Pre.regs vaddF_of hP h (by rfl) k hk
  exact ⟨t, f, h1, h2, h3 3 3 (by decide +kernel) (by rw [vaddF_eq.2.1]; rfl)⟩

/-- **vector_addition's guard bounds the thread's number by the count**: `Kernel.guardCount_lt`
at the first two blocks of its first path. The entry block's branch condition, node 15, is
`icmp slt` of node 14 (the global index's `add`, the key of register 19 that block 21's index
reads) and the sign extension of register 3, the count parameter 3 of width 32
(`Kernel.guardCount`); so at every launch of `vaddF`'s launch test, thread number `n` below its
thread count and valuation `V` of the program, the kernel and thread `n`'s environment whose
register 3 holds a word `cv` below `2 ^ 31`, if the condition is true at the entry block then `n`
is below `cv`'s value. -/
theorem vadd_guard_lt {L : Launch} {n : Nat} (hL : vaddF.launch L = true)
    (hn : n < volume L.grid * volume L.block) {V : Valuation}
    (hP : V.ctx.prog = Kernels.vadd.prog) (hF : V.fn = Kernels.vadd.fn_0)
    (hE : V.ctx.env = L.env n) {cv : BitVec 32} (hr : V.regs 3 = some (.bits 32 cv))
    (hb : cv.toNat < 2 ^ 31)
    (hc : (SVal.node 15).eval V (vals V vaddS4.nodes) = .ok (.bits 1 1)) :
    n < cv.toNat := by
  have hk : Kernel.keyOf 2 (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg 19) =
      some (.inr (1, .node 14)) := by decide +kernel
  have hg : Kernel.guardCount Kernels.vadd.fn_0 2 (.inr (1, .node 14))
      ((((4, vaddD4, vaddS4) :: []).map (·.2.2)).reverse, .node 15) = some (3, 32) := by
    decide +kernel
  refine Kernel.guardCount_lt (fuel := 2) (ds := vaddD4) (ps := [vaddB21]) (ps₁ := [])
    (ps₂ := [vaddB21]) vaddF_of hL hn vadd_path2_phi List.nil_prefix (List.prefix_refl _) hP hF hE
    (by decide +kernel) hk hg hc (fun r h => ?_) hb
  obtain ⟨h3, hp, -⟩ := List.findIdx?_eq_some_iff_getElem.1 h
  have hn3 : Kernels.vadd.fn_0.params[3]?.map (·.name) = some (some 3) := by decide +kernel
  rw [List.getElem?_eq_getElem h3, Option.map_some, Option.some.injEq] at hn3
  rw [hn3] at hp
  have : 3 = r := by simpa using hp
  subst this
  exact hr

/-- `vaddV n` with register 3, the count's, the word `c`. -/
def vaddVc (n c : Nat) : Valuation :=
  { vaddV n with regs := fun r => if r = 3 then some (.bits 32 (BitVec.ofNat 32 c)) else none }

/-- **The guard at thread 4 and count 5** is true, by evaluation. -/
theorem vadd_guard_true :
    (SVal.node 15).eval (vaddVc 4 5) (vals (vaddVc 4 5) vaddS4.nodes) = .ok (.bits 1 1) :=
  rfl

/-- **The guard at thread 5 and count 5** is false, by evaluation. -/
theorem vadd_guard_false :
    (SVal.node 15).eval (vaddVc 5 5) (vals (vaddVc 5 5) vaddS4.nodes) = .ok (.bits 1 0) :=
  rfl

-- `vadd_guard_lt`'s premises have an instance: thread 4 of `L23` at `vaddVc 4 5`.
example : 4 < (BitVec.ofNat 32 5).toNat :=
  vadd_guard_lt (n := 4) (V := vaddVc 4 5) vaddF_pre23.2.1 (by decide +kernel) rfl rfl rfl rfl
    (by decide +kernel) vadd_guard_true

/-- **vector_addition's `getelementptr`s at `L23` are the elements' pointers**: for each buffer
of `vaddF`, each index `n` below the count 5 and all flags, the buffer's `getelementptr` of a
float from its block of `mem5` by `n`'s i64 word is the pointer `4 n` bytes into it, at every
memory of `mem5`'s shape at that block (`Kernel.Foot.Pre.gep_eq` at `vaddF_pre23`). -/
theorem vaddF_gep_eq {n : Nat} (hn : n < 5) (fl : GepFlags) : ∀ e ∈ vaddF.bufs, ∃ c,
    Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) e.param = some c ∧
    ∀ M : Mem, mem5.SameShape (· = c) M →
      gep Kernels.vadd.prog.layout M fl (.fp .float) e.space [.bits 64 (BitVec.ofNat 64 n)]
        (.ptr ⟨c, 0⟩) = .ok (.ptr ⟨c, ((n * 4 : Nat) : Int)⟩) := fun e he => by
  have hx : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl⟩
  exact Kernel.Foot.Pre.gep_eq vaddF_pre23.2.2 he hx.1 (by decide +kernel) (.inl hx.2)
    (by rw [hx.2]; decide +kernel) hn (by omega) fl

-- The output's block at `vaddArgs 5` is block 3, and its `getelementptr inbounds` at index 4 in
-- `mem5`, by evaluation, the pointer 16 bytes into it.
example : Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) 2 = some 3 ∧
    gep Kernels.vadd.prog.layout mem5 { inbounds := true } (.fp .float) 0
      [.bits 64 (BitVec.ofNat 64 4)] (.ptr ⟨3, 0⟩) = .ok (.ptr ⟨3, 16⟩) := ⟨rfl, rfl⟩

/-- `vaddV 4` with register 99 the output's pointer `⟨3, 0⟩` at count 5. -/
def vaddVp : Valuation :=
  { vaddV 4 with regs := fun r => if r = 99 then some (.ptr ⟨3, 0⟩) else none }

/-- **vector_addition's output `getelementptr` node at index 4**: `Kernel.Foot.Pre.gep_node` at
`vaddF_pre23` and statement 7 of block 21, the output's `getelementptr inbounds` of a float, on
the base `⟨3, 0⟩` (register 99 of `vaddVp`) and the i64 word 4: the pointer 16 bytes into
block 3. -/
theorem vadd_gep_node : (SNode.gep 21 7 (.reg 99) (.int 64 4)).eval vaddVp [] =
    .ok (.ptr ⟨3, 16⟩) :=
  Kernel.Foot.Pre.gep_node (e := ⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false⟩)
    (src := .fp .float) (q := 3) (lbl := 21) (pc := 7)
    vaddF_pre23.2.2 (by rw [vaddF_eq.1]; simp) rfl (by decide +kernel) (.inl rfl)
    (by decide +kernel) (n := 4) (by decide) (by decide) rfl rfl rfl rfl rfl rfl
    (fun _ _ => rfl)

-- `vadd_gep_node` by evaluation.
example : (SNode.gep 21 7 (.reg 99) (.int 64 4)).eval vaddVp [] = .ok (.ptr ⟨3, 16⟩) := rfl

end MojoProofTest.Foot
