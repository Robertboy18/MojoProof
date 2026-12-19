import MojoProof.Sym.Rules

/-!
# Tests of `@[mojo_rule]` (MojoProof/Sym/RuleAttr.lean, MojoProof/Sym/Rules.lean)

A test table over `TOp`, whose opcode `extra` has neither a rule nor a refusal: the completeness
check fails naming it, and passes once a refusal covers it. The library's table, which
MojoProof/Sym/Rules.lean checks complete, is checked again and printed (`#mojo_rules`): every
constructor of `Inst`, `Term` and `Intrinsic` with its rules and refusals. The failures: a key that
is not a constructor (in the attribute and in mojo_refuse) and a local attribute.
-/

namespace MojoProofTest.Rule

open MojoProof.Sym MojoProof.LLVM

/-- A test table's opcodes. -/
inductive TOp where
  /-- An opcode with a rule. -/
  | add
  /-- An opcode with a refusal. -/
  | mul
  /-- The extra opcode, with no entry until the last refusal. -/
  | extra

/-- The rule for `TOp.add`, tagged where it is declared. -/
@[mojo_rule TOp.add "every case"] theorem add_ne_mul : TOp.add ≠ TOp.mul := nofun

mojo_refuse TOp.mul : "the test table has no rule for it"

/-- error: mojo_rule: no rule and no refusal for [MojoProofTest.Rule.TOp.extra] -/
#guard_msgs in
mojo_rules_complete TOp

mojo_refuse TOp.extra "in the test" : "refused last"

mojo_rules_complete TOp

/--
info: TOp.add: MojoProofTest.Rule.add_ne_mul (every case)
TOp.mul: refused: the test table has no rule for it
TOp.extra: refused (in the test): refused last
-/
#guard_msgs in
#mojo_rules TOp

/-! The library's table. -/

mojo_rules_complete Inst Term Intrinsic

/--
info: Inst.bin: Sym.exec_bin
Inst.fbin: Sym.exec_fbin (on a float element type, but fmul contract); Sym.exec_fbinC (on a float
element type, fmul contract included, with coversC); refused (fmul contract without coversC, or a
non-float element type): SState.stmt takes a contracted fmul only with its contract flag and no fbin
on a non-float element type
Inst.fneg: Sym.exec_pure (an instruction whose operands alone give its value (Inst.pureOps), each
operand one SState.op takes or a closed constant (SState.pureStep, SNode.callAt)); refused (an
operand neither one SState.op takes nor a closed constant): SState.pureStep gives none
Inst.icmp: Sym.exec_icmp (on an integer type; after an alloca, on the memory the effects before it
make (SNode.icmpAfter)); refused (on a non-integer type): SState.stmt takes icmp on an integer type
only
Inst.fcmp: Sym.exec_pure (an instruction whose operands alone give its value (Inst.pureOps), each
operand one SState.op takes or a closed constant (SState.pureStep, SNode.callAt)); refused (an
operand neither one SState.op takes nor a closed constant): SState.pureStep gives none
Inst.cast: Sym.exec_cast (the casts castV evaluates (castOk): not fptoui, fptosi or inttoptr;
ptrtoint and addrspacecast after an alloca on the memory the effects before it make
(SNode.castAfter)); refused
(fptoui, fptosi, inttoptr or another cast castV does not evaluate): SState.stmt takes the casts
castOk admits (castOk_iff: those castV evaluates); the importer and the start refuse a cast at
types LangRef does not allow (castWhy)
Inst.select: Sym.exec_select (at every first-class type, at the first operand's type); refused
(flags but contract on a floating-point result, a condition not i1 or <n x i1> with arms of n
lanes, or arms of different types): SState.stmt refuses the selects selectBad names, which
Func.check refuses
Inst.phi: refused: set on the edge into its block (SState.phiConds), not by SState.stmt
Inst.alloca: Sym.exec_alloca (with SState.alloca on: the new block's pointer (SNode.fresh) and its
effect (SEff.alloca), at a number no block has); refused (without SState.alloca): SState.stmt takes
alloca only with SState.alloca on, which SState.start leaves off
Inst.load: Sym.exec_load (before or after a store; after one, the load from the memory the effects
before it make (SNode.loadAfter))
Inst.store: Sym.exec_store
Inst.gep: Sym.exec_gep (one index, or another number on a base that is not a global; after an
alloca, on the memory the effects before it make (SNode.gepAfter, SNode.gepNAfter)); refused (other
than one index on a global): SState.stmt takes a gep on a global with one index only
Inst.extractvalue: Sym.exec_extract
Inst.insertvalue: Sym.exec_insertvalue (into an operand or a constant its type gives
(zeroinitializer, undef or poison))
Inst.extractelement: Sym.exec_extractelement
Inst.insertelement: Sym.exec_insertelement (into an operand or a constant its type gives
(zeroinitializer, undef or poison))
Inst.shufflevector: Sym.exec_pure (an instruction whose operands alone give its value
(Inst.pureOps), each operand one SState.op takes or a closed constant (SState.pureStep,
SNode.callAt)); refused (an operand neither one SState.op takes nor a closed constant):
SState.pureStep gives none
Inst.call: Sym.exec_sreg (a special register: no arguments, no fast-math flags); Sym.exec_laneid
(the lane number: no arguments, no fast-math flags); Sym.exec_griddep (grid dependency control: no
arguments, no fast-math flags; no node and no effect); Sym.exec_minmax (a scalar integer maximum or
minimum: two operands, no flags or attributes); Sym.exec_argsOnly (an intrinsic whose value its
arguments alone give: no fast-math flags or call-site attributes, each argument an operand or a
closed constant (SNode.callAt)); Sym.exec_argsOnly (llvm.trap, whose node (SNode.callAt) is the
abort: its obligation holds at no valuation, so no walk through it passes the admission);
Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle numbers alone give
(Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an operand or a
closed constant (SNode.callAt, at its statement's oracle numbers)); Sym.exec_lifetime (a lifetime
marker, with SState.alloca on: one argument, no flags or call-site attributes (SState.lifeAt), the
effect SEff.live; on poison, with SState.alloca on or off: no node and no effect (SState.lifeNoop));
refused (another callee, arguments or fast-math flags): SState.stmt takes the calls of its rules
only
Inst.atomicrmw: refused: SState.stmt has no case for it
Inst.fence: refused: SState.stmt has no case for it
Inst.loadAtomic: refused: the importer writes it as a plain access (Module.expandAtomic)
Inst.storeAtomic: refused: the importer writes it as a plain access (Module.expandAtomic)
Term.ret: Sym.SState.exit_sound (ret void); refused (ret with a value): SState.exit takes ret void
only
Term.br: Sym.SState.exit_sound (into blocks that start without a phi); Sym.SState.exitAt_sound (into
blocks that start with phis); refused (a condition or phi operand outside the fragment):
SState.exitAt gives none
Term.condBr: Sym.SState.exit_sound (into blocks that start without a phi); Sym.SState.exitAt_sound
(into blocks that start with phis); refused (a condition or phi operand outside the fragment):
SState.exitAt gives none
Term.switch: refused: SState.exitAt has no case for it
Term.unreachable: refused: SState.exitAt has no case for it
Intrinsic.sreg: Sym.exec_sreg (a special register: no arguments, no fast-math flags)
Intrinsic.laneid: Sym.exec_laneid (the lane number: no arguments, no fast-math flags)
Intrinsic.barrier: refused: SState.stmt has no case for a call of it
Intrinsic.bar: refused: SState.stmt has no case for a call of it
Intrinsic.shfl: refused: SState.stmt has no case for a call of it
Intrinsic.redux: refused: SState.stmt has no case for a call of it
Intrinsic.warp: refused: SState.stmt has no case for a call of it
Intrinsic.minmax: Sym.exec_minmax (a scalar integer maximum or minimum: two operands, no flags or
attributes); Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no fast-math
flags or call-site attributes, each argument an operand or a closed constant (SNode.callAt));
refused (with fast-math flags, call-site attributes, or an argument neither an operand nor a closed
constant): SState.argsOps gives none
Intrinsic.fminmax: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.freduce: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.fma: refused: SState.stmt has no case for a call of it
Intrinsic.rsqrtApprox: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.rcpApprox: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.approx: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.f8x2ToF16x2: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.ffToF8x2: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.lifetime: Sym.exec_lifetime (a lifetime marker, with SState.alloca on: one argument, no
flags or call-site attributes (SState.lifeAt), the effect SEff.live; on poison, with SState.alloca
on or off: no node and no effect (SState.lifeNoop)); refused (without SState.alloca on an operand
other than poison, or another argument, declaration or flags): SState.stmt takes a lifetime marker
on an operand other than poison only with SState.alloca on, which SState.start leaves off
Intrinsic.reduceAnd: Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no
fast-math flags or call-site attributes, each argument an operand or a closed constant
(SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an
operand nor a closed constant): SState.argsOps gives none
Intrinsic.extract: Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no
fast-math flags or call-site attributes, each argument an operand or a closed constant
(SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an
operand nor a closed constant): SState.argsOps gives none
Intrinsic.stepvector: Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no
fast-math flags or call-site attributes, each argument an operand or a closed constant
(SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an
operand nor a closed constant): SState.argsOps gives none
Intrinsic.griddepWait: Sym.exec_griddep (grid dependency control: no arguments, no fast-math
flags; no node and no effect)
Intrinsic.griddepLaunch: Sym.exec_griddep (grid dependency control: no arguments, no fast-math
flags; no node and no effect)
Intrinsic.cpAsyncCommit: refused: SState.stmt has no case for a call of it
Intrinsic.cpAsyncWait: refused: SState.stmt has no case for a call of it
Intrinsic.ldmatrix: refused: SState.stmt has no case for a call of it
Intrinsic.mma: refused: SState.stmt has no case for a call of it
Intrinsic.countZeros: Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no
fast-math flags or call-site attributes, each argument an operand or a closed constant
(SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an
operand nor a closed constant): SState.argsOps gives none
Intrinsic.ctpop: Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no
fast-math flags or call-site attributes, each argument an operand or a closed constant
(SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an
operand nor a closed constant): SState.argsOps gives none
Intrinsic.fabs: Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no
fast-math flags or call-site attributes, each argument an operand or a closed constant
(SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an
operand nor a closed constant): SState.argsOps gives none
Intrinsic.nvvmFabs: Sym.exec_chOnly (an intrinsic whose value its arguments and its step's oracle
numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an
operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.prefetchTensormap: refused: SState.stmt has no case for a call of it: its meaning reads
the block its pointer names (the owner, liveness, space and size), which no node of the block
checker reads
Intrinsic.mbarrier: refused: SState.stmt has no case for a call of it
Intrinsic.bulk: refused: SState.stmt has no case for a call of it
Intrinsic.ptxFence: refused: SState.stmt has no case for a call of it
Intrinsic.trap: Sym.exec_argsOnly (llvm.trap, whose node (SNode.callAt) is the abort: its
obligation holds at no valuation, so no walk through it passes the admission); refused (with
fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant):
SState.argsOps gives none
Intrinsic.pure: Sym.exec_argsOnly (an intrinsic whose value its arguments alone give: no
fast-math flags or call-site attributes, each argument an operand or a closed constant
(SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an
operand nor a closed constant): SState.argsOps gives none; refused (llvm.assume):
Intrinsic.argsOnly excludes it (it has no value), and SState.stmt has no other case for it
-/
#guard_msgs (whitespace := lax) in
#mojo_rules Inst Term Intrinsic

/-! The failures. -/

/-- error: mojo_rule: MojoProofTest.Rule.TOp is not a constructor -/
#guard_msgs in
attribute [mojo_rule TOp] add_ne_mul

/-- error: mojo_rule: Nat.add is not a constructor -/
#guard_msgs in
mojo_refuse Nat.add : "not a constructor"

/-- error: mojo_rule: the attribute is global -/
#guard_msgs in
attribute [local mojo_rule TOp.add] add_ne_mul

end MojoProofTest.Rule
