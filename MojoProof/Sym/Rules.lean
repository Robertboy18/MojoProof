import MojoProof.Sym.RuleAttr
import MojoProof.Sym.Block

/-!
# The block checker's rule table

The rules and refusals of the block checker (`SState.stmt` and `SState.exitAt`,
MojoProof/Sym/Checker.lean) for every constructor of `Inst` (22), `Term` (5) and `Intrinsic` (35),
by `@[mojo_rule]` and mojo_refuse (MojoProof/Sym/RuleAttr.lean). The rules are lemmas of other
modules, tagged here: `exec_bin`, `exec_icmp`, `exec_cast`, `exec_extract`, `exec_insertvalue`,
`exec_extractelement`, `exec_insertelement`, `exec_gep`, `exec_load`, `exec_store`, `exec_alloca`,
`exec_fbin`, `exec_fbinC` (with `fmul contract`, in the fragment of `coversC`), `exec_select`,
`exec_sreg`, `exec_laneid`, `exec_griddep`, `exec_minmax`, `exec_pure` (`fneg`, `fcmp` and
`shufflevector`, whose operands alone give their value: the node `SNode.callAt`),
`exec_argsOnly` (a call of an
intrinsic of `Intrinsic.argsOnly`, the node `SNode.callAt`; for `llvm.trap` a node whose
obligation holds at no valuation), `exec_chOnly` (a call of a chooser, `Intrinsic.chooses`, the
node `SNode.callAt` at its statement's oracle numbers) and `exec_lifetime` (with
`SState.alloca` on) (a statement's step, MojoProof/Sym/Exec.lean), and
`SState.exit_sound` and `SState.exitAt_sound` (a terminator's step, MojoProof/Sym/Rel.lean). A
refusal's reason is the case of `SState.stmt` or `SState.exitAt` that gives `none`. The last
command, `mojo_rules_complete Inst Term Intrinsic`, fails the build when a constructor has neither
a rule nor a refusal: a constructor added to `Inst`, `Term` or `Intrinsic` needs an entry here.
-/

namespace MojoProof.Sym

open MojoProof.LLVM

attribute [mojo_rule Inst.bin] exec_bin
attribute [mojo_rule Inst.icmp
  "on an integer type; after an alloca, on the memory the effects before it make \
  (SNode.icmpAfter)"] exec_icmp
attribute [mojo_rule Inst.cast
  "the casts castV evaluates (castOk): not fptoui, fptosi or inttoptr; ptrtoint and \
  addrspacecast after an alloca on the memory the effects before it make (SNode.castAfter)"]
  exec_cast
attribute [mojo_rule Inst.extractvalue] exec_extract
attribute [mojo_rule Inst.insertvalue
  "into an operand or a constant its type gives (zeroinitializer, undef or poison)"]
  exec_insertvalue
attribute [mojo_rule Inst.extractelement] exec_extractelement
attribute [mojo_rule Inst.insertelement
  "into an operand or a constant its type gives (zeroinitializer, undef or poison)"]
  exec_insertelement
attribute [mojo_rule Inst.gep
  "one index, or another number on a base that is not a global; after an alloca, on the memory \
  the effects before it make (SNode.gepAfter, SNode.gepNAfter)"]
  exec_gep
attribute [mojo_rule Inst.load
  "before or after a store; after one, the load from the memory the effects before it make \
  (SNode.loadAfter)"] exec_load
attribute [mojo_rule Inst.store] exec_store
attribute [mojo_rule Inst.alloca
  "with SState.alloca on: the new block's pointer (SNode.fresh) and its effect (SEff.alloca), at a \
  number no block has"] exec_alloca
attribute [mojo_rule Inst.fbin "on a float element type, but fmul contract"] exec_fbin
attribute [mojo_rule Inst.fbin "on a float element type, fmul contract included, with coversC"]
  exec_fbinC
attribute [mojo_rule Inst.select "at every first-class type, at the first operand's type"]
  exec_select
attribute [mojo_rule Inst.call Intrinsic.sreg
  "a special register: no arguments, no fast-math flags"] exec_sreg
attribute [mojo_rule Inst.call Intrinsic.laneid
  "the lane number: no arguments, no fast-math flags"] exec_laneid
attribute [mojo_rule Inst.call Intrinsic.griddepWait Intrinsic.griddepLaunch
  "grid dependency control: no arguments, no fast-math flags; no node and no effect"] exec_griddep
attribute [mojo_rule Inst.call Intrinsic.minmax
  "a scalar integer maximum or minimum: two operands, no flags or attributes"] exec_minmax
attribute [mojo_rule Inst.call Intrinsic.minmax Intrinsic.reduceAnd Intrinsic.extract
  Intrinsic.stepvector Intrinsic.countZeros Intrinsic.ctpop Intrinsic.fabs Intrinsic.pure
  "an intrinsic whose value its arguments alone give: no fast-math flags or call-site \
  attributes, each argument an operand or a closed constant (SNode.callAt)"] exec_argsOnly
attribute [mojo_rule Inst.call Intrinsic.trap
  "llvm.trap, whose node (SNode.callAt) is the abort: its obligation holds at no valuation, so \
  no walk through it passes the admission"] exec_argsOnly
attribute [mojo_rule Inst.call Intrinsic.fminmax Intrinsic.freduce Intrinsic.rsqrtApprox
  Intrinsic.rcpApprox Intrinsic.approx Intrinsic.f8x2ToF16x2 Intrinsic.ffToF8x2 Intrinsic.nvvmFabs
  "an intrinsic whose value its arguments and its step's oracle numbers alone give \
  (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an operand or a \
  closed constant (SNode.callAt, at its statement's oracle numbers)"] exec_chOnly
attribute [mojo_rule Inst.fneg Inst.fcmp Inst.shufflevector
  "an instruction whose operands alone give its value (Inst.pureOps), each operand one \
  SState.op takes or a closed constant (SState.pureStep, SNode.callAt)"] exec_pure
attribute [mojo_rule Inst.call Intrinsic.lifetime
  "a lifetime marker, with SState.alloca on: one argument, no flags or call-site attributes \
  (SState.lifeAt), the effect SEff.live; on poison, with SState.alloca on or off: no node and no \
  effect (SState.lifeNoop)"] exec_lifetime
attribute [mojo_rule Term.ret "ret void"] SState.exit_sound
attribute [mojo_rule Term.br Term.condBr "into blocks that start without a phi"] SState.exit_sound
attribute [mojo_rule Term.br Term.condBr "into blocks that start with phis"] SState.exitAt_sound

mojo_refuse Inst.icmp "on a non-integer type" :
  "SState.stmt takes icmp on an integer type only"
mojo_refuse Inst.cast "fptoui, fptosi, inttoptr or another cast castV does not evaluate" :
  "SState.stmt takes the casts castOk admits (castOk_iff: those castV evaluates); the importer and \
  the start refuse a cast at types LangRef does not allow (castWhy)"
mojo_refuse Inst.gep "other than one index on a global" :
  "SState.stmt takes a gep on a global with one index only"
mojo_refuse Inst.fbin "fmul contract without coversC, or a non-float element type" :
  "SState.stmt takes a contracted fmul only with its contract flag and no fbin on a non-float \
  element type"
mojo_refuse Inst.select
  "flags but contract on a floating-point result, a condition not i1 or <n x i1> with arms of n \
  lanes, or arms of different types" :
  "SState.stmt refuses the selects selectBad names, which Func.check refuses"
mojo_refuse Inst.alloca "without SState.alloca" :
  "SState.stmt takes alloca only with SState.alloca on, which SState.start leaves off"
mojo_refuse Inst.fneg Inst.fcmp Inst.shufflevector
  "an operand neither one SState.op takes nor a closed constant" :
  "SState.pureStep gives none"
mojo_refuse Inst.atomicrmw Inst.fence : "SState.stmt has no case for it"
mojo_refuse Inst.loadAtomic Inst.storeAtomic :
  "the importer writes it as a plain access (Module.expandAtomic)"
mojo_refuse Inst.phi : "set on the edge into its block (SState.phiConds), not by SState.stmt"
mojo_refuse Inst.call "another callee, arguments or fast-math flags" :
  "SState.stmt takes the calls of its rules only"
mojo_refuse Term.ret "ret with a value" : "SState.exit takes ret void only"
mojo_refuse Term.br Term.condBr "a condition or phi operand outside the fragment" :
  "SState.exitAt gives none"
mojo_refuse Term.switch Term.unreachable : "SState.exitAt has no case for it"
mojo_refuse Intrinsic.minmax Intrinsic.reduceAnd Intrinsic.extract Intrinsic.stepvector
  Intrinsic.countZeros Intrinsic.ctpop Intrinsic.fabs Intrinsic.trap Intrinsic.pure
  Intrinsic.fminmax Intrinsic.freduce Intrinsic.rsqrtApprox Intrinsic.rcpApprox Intrinsic.approx
  Intrinsic.f8x2ToF16x2 Intrinsic.ffToF8x2 Intrinsic.nvvmFabs
  "with fast-math flags, call-site attributes, or an argument neither an operand nor a closed \
  constant" :
  "SState.argsOps gives none"
mojo_refuse Intrinsic.lifetime
  "without SState.alloca on an operand other than poison, or another argument, declaration or \
  flags" :
  "SState.stmt takes a lifetime marker on an operand other than poison only with SState.alloca \
  on, which SState.start leaves off"
mojo_refuse Intrinsic.barrier Intrinsic.shfl Intrinsic.redux Intrinsic.warp
  Intrinsic.cpAsyncCommit Intrinsic.cpAsyncWait Intrinsic.ldmatrix Intrinsic.mma
  Intrinsic.mbarrier Intrinsic.bar Intrinsic.bulk Intrinsic.ptxFence Intrinsic.fma :
  "SState.stmt has no case for a call of it"
mojo_refuse Intrinsic.pure "llvm.assume" :
  "Intrinsic.argsOnly excludes it (it has no value), and SState.stmt has no other case for it"
mojo_refuse Intrinsic.prefetchTensormap :
  "SState.stmt has no case for a call of it: its meaning reads the block its pointer names (the \
  owner, liveness, space and size), which no node of the block checker reads"

mojo_rules_complete Inst Term Intrinsic

end MojoProof.Sym
