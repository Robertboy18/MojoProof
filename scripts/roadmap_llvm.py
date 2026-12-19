#!/usr/bin/env python3
"""roadmap_llvm.py: write the LLVM IR area of the roadmap (roadmap/llvm-ir/) from the code.

The cards are generated, not written by hand. The inputs are:

* the importer's tables: the opcode maps and the `inst` and `terminator` cases of
  MojoProof/LLVM/Parser.lean (with its explicit refusals, `fail "unsupported instruction ..."`),
  the constructors of `Inst` and `Term` in MojoProof/LLVM/Syntax.lean, and the intrinsic
  families of MojoProof/LLVM/Intrinsic.lean with the LLVM names `Intrinsic.name` generates;
* the block checker's rule table, the `mojo_rule` attributes and `mojo_refuse` commands of
  MojoProof/Sym/Rules.lean;
* tests/corpus/REFUSALS.tsv, the corpus files the importer refuses and why;
* the table MojoProofTest/Modelled.lean pins (`#guard_msgs`): for each opcode keyword and intrinsic
  family, what the grid evaluator does with a small kernel of it (`returns`, or the fault);
* a token scan of the corpus `.ll` files: the opcode of every instruction line and the callee of
  every call of an `llvm.` intrinsic;
* the records of GPU runs, tests/gpu/<kernel>/record.txt: each names the corpus file of the
  kernel it ran (its `kernel:` line, with the file's sha256 on its `kernel sha256:` line) and
  says whether the evaluator agreed with the GPU (its `result:` line);
* the kernel cards, roadmap/kernels/cards/*.md: those with L2 evidence (a theorem concluding
  `Kernel.Sound`, which scripts/roadmap_status.py checks by the same table, with a witness with
  the address check by roadmap/llvm-ir/witnesses.tsv: `proved_kernels`), with, for each L2
  theorem, the corpus file of the program it is about (`theorem_files`), read from
  roadmap/llvm-ir/programs.tsv, the table scripts/L3Programs.lean writes from the built
  environment (`roadmap_status.programs`): for each L2 theorem the kernel cards name and each
  theorem of MojoProof/ and MojoProofTest/ that concludes `Kernel.Sound` (MojoProof's, or
  the core's at a MojoProof program) of a program bound to a corpus file, the programs of the
  `Kernel.Sound` applications of its conclusion (after its binders; not of a premise, not under a
  negation), each bound to a corpus file by its term: it unfolds to the program constant
  `mojo_import` added for that file, which passed the import's checks. This script reads the
  rows of the cards' L2 theorems and of the modules MojoProof.Kernels.* only. A program that
  only records a corpus file's digest (a mutant that keeps it with another module) is bound to no
  file. The file must be a manifest row of tests/corpus or tests/sweep with the digest the
  constant records, and have it (`corpus_file`). The gate checks the table against the build
  (`lake env lean --run scripts/L3Programs.lean --check`); this script only reads it.

It computes a card for each opcode the corpus uses, each intrinsic family the corpus calls, each
form of inline assembly the importer accepts and each family of forms it expands (the table
MojoProofTest/AsmForms.lean pins: the `AsmCall` forms, L0, since the semantics faults at the
call, and the `PredAsm`, `ReduxAsm` and `CvtAsm` families, L0, since no row of
MojoProofTest/Modelled.lean runs a kernel of the call), and each construct the importer refuses
(each distinct reason of REFUSALS.tsv, and each explicit refusal of the parser). It writes the
cards at L1 or above and the refused constructs' cards, and the area's README.md, which names the
L0 constructs that are not refusals without a card: planned work is tracked privately, so a card
says what is done and what is out of scope, not what the next level needs (`done_text`).

An opcode or family card is L1 only if the semantics runs the construct: its row of
MojoProofTest/Modelled.lean's table says `returns`, that is, the grid evaluator ran a kernel of the
construct (one block of one thread, a straight-line body) until every thread returned, or says
the stop that is the construct's meaning (`MEANT`: `llvm.trap`'s abort). Any other
row (the run stops with `unsupported`, or with another fault, or does not start) makes the card
L0, "parsed, not modelled": its `lean` is `not stated yet` and its body names the importer's
declarations and the row (such a card is not written; `open_text`, which its self-test checks,
says what it lacks). Its open work reports the row as that test kernel's failure, and joins
the other evidence about the construct, which does not change the level: a theorem of the grid's
step at it (`STEP_THEOREMS`, with the members of the family whose calls it covers and what it
assumes), and the records of GPU runs of a test of one instruction whose intrinsics are members
of it (`instruction_records`: tests/gpu/<name>/record.txt with no `kernel:` line). The table is
computed by the semantics, not written by hand: the module's build fails unless the evaluator's
output is the pinned table, so the table changes with the semantics; a construct with no row is
an error here. A `returns` row is a positive witness for the form the test kernel runs; an
incidental fault of a test kernel can only make a card L0, never L1. An L1 card is L2 when a
record of a GPU run whose result is agreement ran a corpus
kernel whose IR uses the construct (the token scan of that kernel's file, not a list): the card's
`evidence: L2:` lists those records. Such a record is a conformance test, not a proof: the
evaluator and the GPU gave the same output buffer, bit for bit, on the launches it lists. A record
whose result is agreement but that fails the check scripts/roadmap_status.py reads cards' records
by (scripts/gpu_record.py: its kernel file's sha256, and each launch comparing as many words, at
least one, as its `launches:` line states the output has) is an error here. An L2 card is L3 when
the IR of a proved kernel uses the construct: a kernel card with L2 evidence, each L2 theorem of
which has a witness with the address check (roadmap/llvm-ir/witnesses.tsv, check `apart`), has an
L2 theorem about a program whose corpus file's token scan finds it, and the card's `evidence: L3:`
lists those kernel card ids. Only the files of the theorems' programs count, not every file a kernel
card's `corpus` field cites (which must cite them); a theorem whose program is bound to no corpus
file (a conclusion about no fixed program or about two, or a program that unfolds to no program
constant `mojo_import` added, even one that records a corpus file's digest) is an error here, not a
pass, and so is an L2 theorem with no row in the table. L3 means
used by a proved kernel, not that the construct has a theorem of its own: the kernel's theorem
covers the forms of the construct in that kernel's IR, at the launches and on the memories its
premises admit. A card's `lean` lists only
names that the
declaration index of scripts/cited.py (`scan` over MojoProof/ and MojoProofTest/) contains, so
each is a declaration on this tree; the constructors (`Inst.bin`, `BinOp.add`), which that index
does not list, are named in the card's body. A card's quote is the first sentence of the cited
section, from the LLVM Language Reference or the PTX ISA in the versions docs/TRUST.md records
(T7); QUOTES below holds them, and --verify-quotes checks each against local copies.

Usage:
  python3 scripts/roadmap_llvm.py                  write roadmap/llvm-ir/
  python3 scripts/roadmap_llvm.py --check          write nothing; exit 1 if roadmap/llvm-ir/
                                                   differs from what it would write
  python3 scripts/roadmap_llvm.py --verify-quotes LANGREF.html PTX.html
                                                   exit 1 unless every quote is in the text of
                                                   the given LangRef or PTX ISA copy
  python3 scripts/roadmap_llvm.py --self-test      exit 1 unless the table reader takes the
                                                   shadowing case of `self_test` to the inner
                                                   program's file and refuses the bad rows

The output is sorted and has no timestamps. Python 3 standard library only.
"""
import hashlib
import html
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import cited  # noqa: E402  (the declaration index: `scan`)
import roadmap_status  # noqa: E402  (the cards' front matter: `front_matter`, `parse_evidence`)
import gpu_record  # noqa: E402  (the check of a GPU run record: `problem`)

AREA = ROOT / 'roadmap' / 'llvm-ir'
KERNEL_CARDS = ROOT / 'roadmap' / 'kernels' / 'cards'
CORPUS = ROOT / 'tests' / 'corpus'
KEPT = (CORPUS, ROOT / 'tests' / 'sweep')   # the directories `mojo_import` reads kept files from
GPU = ROOT / 'tests' / 'gpu'
LANGREF = 'LLVM LangRef 24.0.0git'
PTX = 'PTX ISA 9.5'
SHOWN = 5   # corpus paths listed in a card's front matter
MODELLED = 'MojoProofTest/Modelled.lean'
REGEN = roadmap_status.REGEN   # writes roadmap/llvm-ir/programs.tsv
programs = roadmap_status.programs   # the table's reader

# The first sentence of each cited section (LangRef 24.0.0git and PTX ISA 9.5, docs/TRUST.md T7).
QUOTES = {
    'add-instruction': 'The ‘add’ instruction returns the sum of its two operands.',
    'sub-instruction': 'The ‘sub’ instruction returns the difference of its two operands.',
    'mul-instruction': 'The ‘mul’ instruction returns the product of its two operands.',
    'udiv-instruction': 'The ‘udiv’ instruction returns the quotient of its two operands.',
    'sdiv-instruction': 'The ‘sdiv’ instruction returns the quotient of its two operands.',
    'urem-instruction': 'The ‘urem’ instruction returns the remainder from the unsigned division '
                        'of its two arguments.',
    'srem-instruction': 'The ‘srem’ instruction returns the remainder from the signed division of '
                        'its two operands.',
    'shl-instruction': 'The ‘shl’ instruction returns the first operand shifted to the left a '
                       'specified number of bits.',
    'lshr-instruction': 'The ‘lshr’ instruction (logical shift right) returns the first operand '
                        'shifted to the right a specified number of bits with zero fill.',
    'ashr-instruction': 'The ‘ashr’ instruction (arithmetic shift right) returns the first operand '
                        'shifted to the right a specified number of bits with sign extension.',
    'and-instruction': 'The ‘and’ instruction returns the bitwise logical and of its two operands.',
    'or-instruction': 'The ‘or’ instruction returns the bitwise logical inclusive or of its two '
                      'operands.',
    'xor-instruction': 'The ‘xor’ instruction returns the bitwise logical exclusive or of its two '
                       'operands.',
    'fadd-instruction': 'The ‘fadd’ instruction returns the sum of its two operands.',
    'fsub-instruction': 'The ‘fsub’ instruction returns the difference of its two operands.',
    'fmul-instruction': 'The ‘fmul’ instruction returns the product of its two operands.',
    'fdiv-instruction': 'The ‘fdiv’ instruction returns the quotient of its two operands.',
    'frem-instruction': 'The ‘frem’ instruction returns the remainder from the division of its two '
                        'operands.',
    'fneg-instruction': 'The ‘fneg’ instruction returns the negation of its operand.',
    'icmp-instruction': 'The ‘icmp’ instruction returns a boolean value or a vector of boolean '
                        'values based on comparison of its two integer, integer vector, pointer, or '
                        'pointer vector operands.',
    'fcmp-instruction': 'The ‘fcmp’ instruction returns a boolean value or vector of boolean values '
                        'based on comparison of its operands.',
    'trunc-to-instruction': 'The ‘trunc’ instruction truncates its operand to the type ty2.',
    'zext-to-instruction': 'The ‘zext’ instruction zero extends its operand to type ty2.',
    'sext-to-instruction': 'The ‘sext’ sign extends value to the type ty2.',
    'fptrunc-to-instruction': 'The ‘fptrunc’ instruction truncates value to type ty2.',
    'fpext-to-instruction': 'The ‘fpext’ extends a floating-point value to a larger floating-point '
                            'value.',
    'fptoui-to-instruction': 'The ‘fptoui’ converts a floating-point value to its unsigned integer '
                             'equivalent of type ty2.',
    'fptosi-to-instruction': 'The ‘fptosi’ instruction converts floating-point value to type ty2.',
    'uitofp-to-instruction': 'The ‘uitofp’ instruction regards value as an unsigned integer and '
                             'converts that value to the ty2 type.',
    'sitofp-to-instruction': 'The ‘sitofp’ instruction regards value as a signed integer and '
                             'converts that value to the ty2 type.',
    'ptrtoint-to-instruction': 'The ‘ptrtoint’ instruction converts the pointer or a vector of '
                               'pointers value to the integer (or vector of integers) type ty2.',
    'inttoptr-to-instruction': 'The ‘inttoptr’ instruction converts an integer value to a pointer '
                               'type, ty2.',
    'bitcast-to-instruction': 'The ‘bitcast’ instruction converts value to type ty2 without '
                              'changing any bits.',
    'addrspacecast-to-instruction': 'The ‘addrspacecast’ instruction converts ptrval from pty in '
                                    'address space n to type pty2 in address space m.',
    'select-instruction': 'The ‘select’ instruction is used to choose one value based on a '
                          'condition, without IR-level branching.',
    'phi-instruction': 'The ‘phi’ instruction is used to implement the φ node in the SSA graph '
                       'representing the function.',
    'alloca-instruction': 'The ‘alloca’ instruction allocates memory on the stack frame of the '
                          'currently executing function, to be automatically released when this '
                          'function returns to its caller.',
    'load-instruction': 'The ‘load’ instruction is used to read from memory.',
    'store-instruction': 'The ‘store’ instruction is used to write to memory.',
    'getelementptr-instruction': 'The ‘getelementptr’ instruction is used to get the address of a '
                                 'subelement of an aggregate data structure.',
    'extractvalue-instruction': 'The ‘extractvalue’ instruction extracts the value of a member '
                                'field from an aggregate value.',
    'insertvalue-instruction': 'The ‘insertvalue’ instruction inserts a value into a member field '
                               'in an aggregate value.',
    'extractelement-instruction': 'The ‘extractelement’ instruction extracts a single scalar '
                                  'element from a vector at a specified index.',
    'insertelement-instruction': 'The ‘insertelement’ instruction inserts a scalar element into a '
                                 'vector at a specified index.',
    'shufflevector-instruction': 'The ‘shufflevector’ instruction constructs a permutation of '
                                 'elements from two input vectors, returning a vector with the same '
                                 'element type as the input and length that is the same as the '
                                 'shuffle mask.',
    'call-instruction': 'The ‘call’ instruction represents a simple function call.',
    'atomicrmw-instruction': 'The ‘atomicrmw’ instruction is used to atomically modify memory.',
    'ret-instruction': 'The ‘ret’ instruction is used to return control flow (and optionally a '
                       'value) from a function back to the caller.',
    'br-instruction': 'The ‘br’ instruction is used to cause control flow to transfer to a '
                      'different basic block in the current function.',
    'switch-instruction': 'The ‘switch’ instruction is used to transfer control flow to one of '
                          'several different places.',
    'unreachable-instruction': 'The ‘unreachable’ instruction has no defined semantics.',
    'llvm-smax-intrinsic': 'Return the larger of %a and %b comparing the values as signed '
                           'integers.',
    'llvm-maxnum-intrinsic': 'The ‘llvm.maxnum.*’ intrinsics return the maximum of the two '
                             'arguments.',
    'llvm-trap-intrinsic': 'The ‘llvm.trap’ intrinsic.',
    'llvm-lifetime-start-intrinsic': 'The ‘llvm.lifetime.start’ intrinsic specifies the start of a '
                                     'memory object’s lifetime.',
    'llvm-vector-reduce-and-intrinsic': 'The ‘llvm.vector.reduce.and.*’ intrinsics do a bitwise '
                                        'AND reduction of a vector, returning the result as a '
                                        'scalar.',
    'llvm-vector-extract-intrinsic': 'The ‘llvm.vector.extract.*’ intrinsics extract a vector from '
                                     'within another vector starting from a given index.',
    'llvm-stepvector-intrinsic': 'The ‘llvm.stepvector’ intrinsics are used to create vectors of '
                                 'integers whose elements contain a linear sequence of values '
                                 'starting from 0 with a step of 1.',
    'special-registers-tid': 'Thread identifier within a CTA.',
    'special-registers-laneid': 'Lane Identifier.',
    'parallel-synchronization-and-communication-instructions-bar': 'Barrier synchronization.',
    'data-movement-and-conversion-instructions-shfl-sync':
        'Register data shuffle within threads of a warp.',
    'floating-point-instructions-rsqrt': 'Take the reciprocal of the square root of a value.',
    'floating-point-instructions-ex2': 'Find the base-2 exponential of a value.',
    'floating-point-instructions-lg2': 'Find the base-2 logarithm of a value.',
    'floating-point-instructions-sqrt': 'Take the square root of a value.',
    'parallel-synchronization-and-communication-instructions-griddepcontrol':
        'Control execution of dependent grids.',
    'data-movement-and-conversion-instructions-cp-async-commit-group':
        'Commits all prior initiated but uncommitted cp.async instructions into a cp.async-group.',
    'data-movement-and-conversion-instructions-cp-async-wait-group':
        'cp.async.wait_group, cp.async.wait_all',
    'warp-level-matrix-instructions-ldmatrix':
        'Collectively load one or more matrices from shared memory for mma instruction',
    'warp-level-matrix-instructions-mma': 'Perform matrix multiply-and-accumulate operation',
    'data-movement-and-conversion-instructions-cvt': 'Convert a value from one type to another.',
    'data-movement-and-conversion-instructions-cp-async':
        'Initiates an asynchronous copy operation from one state space to another.',
    'parallel-synchronization-and-communication-instructions-mbarrier-test-wait-try-wait':
        'Checks whether the mbarrier object has completed the phase.',
    'parallel-synchronization-and-communication-instructions-mbarrier-arrive':
        'Performs arrive-on operation on the mbarrier object.',
    'data-movement-and-conversion-instructions-ld':
        'Load a register variable from an addressable state space variable.',
    'data-movement-and-conversion-instructions-st':
        'Store data to an addressable state space variable.',
    'parallel-synchronization-and-communication-instructions-redux-sync':
        'Perform reduction operation on the data from each predicated active thread in the thread '
        'group.',
    'tcgen05-instructions-tcgen05-fence':
        'Specialized fence for the asynchronous tcgen05 operations.',
    'parallel-synchronization-and-communication-instructions-membar':
        'Enforce an ordering of memory operations.',
}
PTX_ANCHORS = {a for a in QUOTES if not a.endswith(('-instruction', '-intrinsic'))}

# The LangRef or PTX section of each intrinsic family, and the semantics' helper for it.
FAMILY_REF = {
    'sreg': 'special-registers-tid', 'laneid': 'special-registers-laneid',
    'barrier': 'parallel-synchronization-and-communication-instructions-bar',
    'shfl': 'data-movement-and-conversion-instructions-shfl-sync',
    'minmax': 'llvm-smax-intrinsic', 'fminmax': 'llvm-maxnum-intrinsic',
    'rsqrtApprox': 'floating-point-instructions-rsqrt',
    'lifetime': 'llvm-lifetime-start-intrinsic',
    'reduceAnd': 'llvm-vector-reduce-and-intrinsic', 'extract': 'llvm-vector-extract-intrinsic',
    'stepvector': 'llvm-stepvector-intrinsic',
    'griddepWait': 'parallel-synchronization-and-communication-instructions-griddepcontrol',
    'griddepLaunch': 'parallel-synchronization-and-communication-instructions-griddepcontrol',
    'cpAsyncCommit': 'data-movement-and-conversion-instructions-cp-async-commit-group',
    'cpAsyncWait': 'data-movement-and-conversion-instructions-cp-async-wait-group',
    'ldmatrix': 'warp-level-matrix-instructions-ldmatrix',
    'mma': 'warp-level-matrix-instructions-mma', 'trap': 'llvm-trap-intrinsic',
}
FAMILY_HELPERS = {
    'shfl': ['MojoProof.Sem.shflSource'], 'minmax': ['MojoProof.Sem.intMinMax'],
    'rsqrtApprox': ['MojoProof.Sem.rsqrt', 'MojoProof.Sem.rsqrtOk'],
    'lifetime': ['MojoProof.Sem.lifetimeStarted'],
}
# The semantics' helper for an opcode, beyond `MojoProof.Sem.exec`.
OP_HELPERS = {
    'bin': ['MojoProof.Sem.intBin'], 'fbin': ['MojoProof.Sem.floatBin'],
    'icmp': ['MojoProof.LLVM.ICmp.holds'], 'atomicrmw': ['MojoProof.Sem.rmw'],
    'trunc': ['MojoProof.Sem.intCast'], 'zext': ['MojoProof.Sem.intCast'],
    'sext': ['MojoProof.Sem.intCast'], 'fptrunc': ['MojoProof.Sem.floatCast'],
    'fpext': ['MojoProof.Sem.floatCast'], 'sitofp': ['MojoProof.Sem.intToFloat'],
    'uitofp': ['MojoProof.Sem.intToFloat'], 'bitcast': ['MojoProof.Sem.bitcast'],
}
# What a family's card adds about its members.
FAMILY_NOTE = {
    'sreg': 'The family is the special registers `%tid`, `%ntid`, `%ctaid` and `%nctaid` in x, y '
            'and z, and the cluster registers `%clusterid`, `%nclusterid`, `%cluster_ctaid` and '
            '`%cluster_nctaid` in x, y and z and the scalars `%cluster_ctarank` and '
            '`%cluster_nctarank` (`SReg.scalar`); the ref is the section on `%tid` (PTX ISA 10.1; '
            '`%ntid` 10.2, `%ctaid` 10.6, `%nctaid` 10.7). ',
    'minmax': 'The family is `llvm.smax`, `llvm.smin`, `llvm.umax` and `llvm.umin`; the ref is the '
              'section on `llvm.smax`. ',
    'fminmax': 'The family is `llvm.maxnum` and `llvm.minnum`; the ref is the section on '
               '`llvm.maxnum`. ',
    'lifetime': 'The family is `llvm.lifetime.start` and `llvm.lifetime.end`; the ref is the '
                'section on `llvm.lifetime.start`. ',
    'griddepWait': 'PTX ISA has one section for `griddepcontrol.wait` and '
                   '`griddepcontrol.launch_dependents`. The semantics runs both as doing nothing: '
                   'a launch is one isolated grid, with no prerequisite or dependent grid in '
                   'flight (docs/TRUST.md T19, PTX ISA 9.5 section 9.7.15.14); a programmatic '
                   'dependent launch is out of scope. ',
    'griddepLaunch': 'PTX ISA has one section for `griddepcontrol.wait` and '
                     '`griddepcontrol.launch_dependents`. The semantics runs both as doing '
                     'nothing: a launch is one isolated grid, with no prerequisite or dependent '
                     'grid in flight (docs/TRUST.md T19, PTX ISA 9.5 section 9.7.15.14); a '
                     'programmatic dependent launch is out of scope. ',
}
# A theorem of the grid's step at a call of a family whose test kernel's run stops (its row of
# the Modelled table is not `returns`): the theorem, its file, a regex of the members whose calls
# it covers (those of `Mma.table` with bf16 or f16 inputs and an f32 accumulator), and what it
# assumes of the call.
STEP_THEOREMS = {
    'mma': ('MojoProof.Sem.Grid.fire_mma', 'MojoProof/Sem/TensorCoreWarp.lean',
            r'llvm\.nvvm\.mma\.m16n8k(?:8|16)\.row\.col\.(?:bf16|f32\.f32)$',
            'the 32 lanes of the warp lie whole in their block of threads and wait at the same '
            '`mma` with the same decisions at its conditions (`Thread.decisions`), none of their '
            'frames in a cycle with several entries (`Thread.irreducibleAt`), its inputs are '
            'bf16 or f16 (`gridFmt`) with an f32 accumulator, and its A, B and C words are finite'),
}
# PTX instructions an inline asm string starts with, and their PTX sections.
ASM_REF = {
    'cvt': 'data-movement-and-conversion-instructions-cvt',
    'cp.async': 'data-movement-and-conversion-instructions-cp-async',
    'mbarrier.try_wait':
        'parallel-synchronization-and-communication-instructions-mbarrier-test-wait-try-wait',
    'mbarrier.arrive': 'parallel-synchronization-and-communication-instructions-mbarrier-arrive',
    'ld.': 'data-movement-and-conversion-instructions-ld',
    'st.': 'data-movement-and-conversion-instructions-st',
    'redux.sync': 'parallel-synchronization-and-communication-instructions-redux-sync',
    'ex2': 'floating-point-instructions-ex2', 'lg2': 'floating-point-instructions-lg2',
    'sqrt': 'floating-point-instructions-sqrt',
    'tcgen05.fence': 'tcgen05-instructions-tcgen05-fence',
    'fence': 'parallel-synchronization-and-communication-instructions-membar',
}
# The outcome of the Modelled table's run that is a family's meaning, when it is not `returns`:
# `llvm.trap` "is lowered to the target-dependent trap instruction. If the target does not have
# a trap instruction, this intrinsic will be lowered to a call of the abort() function" (LangRef,
# its Semantics), so its test kernel's run is to abort at the call.
MEANT = {'Intrinsic.trap': 'aborts: llvm.trap: the program aborts'}
# The inline-assembly kinds of the table MojoProofTest/AsmForms.lean pins: what the importer does
# with a call of the kind, and the open work of its cards.
ASM_FORMS = 'MojoProofTest/AsmForms.lean'
ASM_KINDS = {
    'AsmCall': ('The form is parsed, not modelled: `MojoProof.Sem.exec` has no case for inline '
                'assembly and stops the thread with an `unsupported` fault, so no launch that '
                'reaches the call is `Kernel.Sound`.',
                ['MojoProof.LLVM.AsmCall', 'MojoProof.LLVM.AsmCall.ofText?',
                 'MojoProof.LLVM.AsmCall.checkCall', 'MojoProof.LLVM.AsmCall.minTarget',
                 'MojoProof.LLVM.Module.check']),
    'PredAsm': ('The importer expands each call it does not refuse before the semantics into a '
                'branch on the '
                'predicate around a plain `load` or `store` (`Func.expandAsm`; the meaning of each '
                'template is trusted, docs/TRUST.md T25).',
                ['MojoProof.LLVM.PredAsm', 'MojoProof.LLVM.PredAsm.ofText?',
                 'MojoProof.LLVM.Func.expandAsm', 'MojoProof.LLVM.Module.expandAsm']),
    'ReduxAsm': ('The importer reads each call before the semantics as a call of the NVVM '
                 'intrinsic `llvm.nvvm.redux.sync.<op>` of the same operation '
                 '(`Module.expandRedux`, the `redux` family of `Intrinsic`; docs/TRUST.md T28).',
                 ['MojoProof.LLVM.ReduxAsm', 'MojoProof.LLVM.ReduxAsm.ofText?',
                  'MojoProof.LLVM.Module.expandRedux', 'MojoProof.LLVM.Module.expandAsm']),
    'CvtAsm': ('The importer writes each call before the semantics as a call of the NVVM '
               'intrinsic of the same PTX instruction (`Func.expandCvt`, `CvtAsm.intrinsic`; '
               'docs/TRUST.md T30, and T32 for `ex2`, `lg2` and `sqrt`), with or without '
               '`sideeffect`.',
               ['MojoProof.LLVM.CvtAsm', 'MojoProof.LLVM.CvtAsm.ofText?',
                'MojoProof.LLVM.Func.expandCvt', 'MojoProof.LLVM.Module.expandAsm']),
}


def read(rel: str) -> str:
    return (ROOT / rel).read_text()


def index() -> set[str]:
    decls: set[str] = set()
    for d in ('MojoProof', 'MojoProofTest'):
        for p in sorted((ROOT / d).rglob('*.lean')):
            decls |= cited.scan(p.read_text())[0]
    return decls


def modelled() -> dict[str, str]:
    """The table MojoProofTest/Modelled.lean pins: construct (an opcode keyword, or
    `Intrinsic.fam`) to the grid evaluator's outcome (`returns`, or the fault). A line that does
    not start with `<construct>: ` continues the outcome above it (Lean wraps a long message)."""
    m = re.search(r'/--\ninfo: (.*?)\n-/\n#guard_msgs in\n#eval do\n  for \(k, src\) in cases',
                  read(MODELLED), re.S)
    assert m, f'{MODELLED}: no pinned table'
    out: dict[str, str] = {}
    k = None
    for line in m.group(1).split('\n'):
        if e := re.fullmatch(r'([\w.]+): (.*)', line):
            k = e.group(1)
            assert k not in out, k
            out[k] = e.group(2)
        else:
            assert k, line
            out[k] += ' ' + line
    return out


def def_body(text: str, header: str) -> str:
    """The text of the definition starting at `header`, up to the next blank line."""
    i = text.index(header)
    j = text.find('\n\n', i)
    return text[i:] if j < 0 else text[i:j]


def string_map(text: str, header: str) -> dict[str, str]:
    """`"key" => some .ctor` pairs of a parser map."""
    return dict(re.findall(r'"([a-z]+)" => some \.(\w+)', def_body(text, header)))


def arms(text: str, header: str) -> dict[str, str]:
    """The `| "op" => ...` arms of a `match op with` in the definition at `header`."""
    body = def_body(text, header)
    parts = re.split(r'\n  \| ', body)
    out = {}
    for p in parts[1:]:
        m = re.match(r'"([a-z]+)" =>(.*)', p, re.S)
        if m:
            out[m.group(1)] = m.group(2)
    return out


def inductive(text: str, name: str) -> list[str]:
    """The constructors of `inductive name`, in order."""
    m = re.search(rf'^inductive {name}\b.*?\n(.*?)(?=\n\S|\n\n)', text, re.S | re.M)
    return re.findall(r'^  \| (\w+)', m.group(1), re.M)


class Op:
    """A keyword of the importer: the `Inst` or `Term` constructors it produces, the operation
    constructor (`BinOp.add`), if any, and the keyword whose arm it hands off to, if it is a
    marker of that opcode rather than an opcode (`tail` of `call`)."""

    def __init__(self, kw, kind, ctors, opctor=None, via=None):
        self.kw, self.kind, self.ctors, self.opctor, self.via = kw, kind, ctors, opctor, via


def importer_ops() -> tuple[dict[str, Op], list[tuple[str, str]]]:
    """The opcodes the parser reads, and its explicit refusals (keyword, message)."""
    p = read('MojoProof/LLVM/Parser.lean')
    syn = read('MojoProof/LLVM/Syntax.lean')
    insts, terms = inductive(syn, 'Inst'), inductive(syn, 'Term')
    ops: dict[str, Op] = {}
    for header, ctor, enum in (('private def binOp?', 'bin', 'BinOp'),
                               ('private def fbinOp?', 'fbin', 'FBinOp'),
                               ('private def castOp?', 'cast', 'CastOp')):
        members = inductive(syn, enum)
        for kw, m in string_map(p, header).items():
            assert ctor in insts and m in members, (kw, ctor, m)
            ops[kw] = Op(kw, 'inst', [ctor], f'{enum}.{m}')
    refusals = []
    via: dict[str, str] = {}  # an arm that reads a marker and then another arm (`tail`: `call`)
    for kw, body in arms(p, 'partial def inst (op : String)').items():
        cs = list(dict.fromkeys(re.findall(r'return \.(\w+)', body)))
        refusals += [(kw, msg) for msg in re.findall(r'fail "(unsupported instruction [^"]*)"', body)]
        if not cs and (m := re.search(r'\binst "(\w+)"', body)):
            via[kw] = m.group(1)
            continue
        assert cs and all(c in insts for c in cs), (kw, cs)
        ops[kw] = Op(kw, 'inst', cs)
    for kw, to in via.items():
        assert to in ops and ops[to].kind == 'inst', (kw, to)
        ops[kw] = Op(kw, 'inst', ops[to].ctors, via=to)
    for kw, body in arms(p, 'partial def terminator (op : String)').items():
        cs = list(dict.fromkeys(re.findall(r'return \.(\w+)', body)))
        assert cs and all(c in terms for c in cs), (kw, cs)
        ops[kw] = Op(kw, 'term', cs)
    return ops, refusals


def split_template(s: str) -> list[tuple[str, str]]:
    """The literal and `{hole}` parts of the body of an `s!"..."` string."""
    out, i, lit = [], 0, ''
    while i < len(s):
        if s[i] == '{':
            depth, j = 1, i + 1
            while depth:
                depth += {'{': 1, '}': -1}.get(s[j], 0)
                j += 1
            if lit:
                out.append(('lit', lit))
                lit = ''
            out.append(('hole', s[i + 1:j - 1]))
            i = j
        else:
            lit += s[i]
            i += 1
    if lit:
        out.append(('lit', lit))
    return out


def template_end(s: str, i: int) -> int:
    """The index of the closing quote of the string literal whose body starts at `i`."""
    depth = 0
    while True:
        c = s[i]
        if c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
        elif c == '"' and depth == 0:
            return i
        elif c == '"':
            i = s.index('"', i + 1)
        i += 1


def name_fn_regex(body: str) -> str:
    """A pattern for the strings a name function `T → String` gives (`body`, its cases):
    per case, its `++` parts in order, a string literal as itself and `(if c then "x" else "y")`
    as either; any other part fails the assert."""
    cases = re.split(r'\n  \| ', '\n' + body)[1:]
    alts = []
    for case in cases:
        expr = ' '.join(case.split('=>', 1)[1].split())
        parts, depth, k = [], 0, 0
        for i, c in enumerate(expr):
            depth += (c == '(') - (c == ')')
            if depth == 0 and expr.startswith(' ++ ', i):
                parts.append(expr[k:i])
                k = i + 4
        parts.append(expr[k:])
        regex = ''
        for part in (x.strip() for x in parts):
            if m := re.fullmatch(r'"([^"]*)"', part):
                regex += re.escape(m.group(1))
            elif m := re.fullmatch(r'\(if .* then "([^"]*)" else "([^"]*)"\)', part):
                regex += f'(?:{re.escape(m.group(1))}|{re.escape(m.group(2))})'
            else:
                raise AssertionError(case)
        alts.append(regex)
    return '|'.join(alts)


def opt_name_regex(text: str, ty: str, body: str, names: dict[str, list[str]]) -> str:
    """A pattern for the names an option-valued name function `T → Option String` gives (`body`,
    its cases): per case, its parts in order, a string literal as itself (an `s!` hole any
    `[a-z0-9]+`), `(if c then "x" else "y")` as either, `toString k` as digits, `x.name` as the
    strings of the name function of `x`'s type (read from the constructor's declaration) and `·`,
    a mangled type, as any `[a-z0-9]+`."""
    decl = re.search(rf'^inductive {ty}\b.*?(?=\n\S)', text, re.S | re.M).group(0)
    args = {c: [t for vs, t in re.findall(r'\(([\w ]+) : (\w+)\)', bs) for _ in vs.split()]
            for c, bs in re.findall(r'^  \| (\w+)((?: \([\w ]+ : \w+\))*)', decl, re.M)}
    tok = re.compile(r'\(if \w+ then "([^"]*)" else "([^"]*)"\)|s!"([^"]*)"|"([^"]*)"'
                     r'|toString \w+|(\w+)\.name\b|·')
    alts = []
    for case in re.split(r'\n  \| \.', '\n' + body)[1:]:
        pat, expr = case.split('=>', 1)
        c, *vs = pat.split()
        tys = dict(zip(vs, args.get(c, [])))
        regex = ''
        for m in tok.finditer(' '.join(expr.split())):
            if m.group(1) is not None:
                regex += f'(?:{re.escape(m.group(1))}|{re.escape(m.group(2))})'
            elif m.group(3) is not None:
                regex += ''.join(re.escape(x) if kind == 'lit' else r'[a-z0-9]+'
                                 for kind, x in split_template(m.group(3)))
            elif m.group(4) is not None:
                regex += re.escape(m.group(4))
            elif m.group(0).startswith('toString'):
                regex += r'[0-9]+'
            elif m.group(5):
                f = f'{tys.get(m.group(5))}.name'
                assert f in names, case
                regex += '(?:' + '|'.join(re.escape(a) for a in names[f]) + ')'
            else:
                regex += r'[a-z0-9]+'
        assert regex.startswith('llvm'), case
        alts.append(regex)
    return '|'.join(alts)


def template_regex(line: str, names: dict[str, list[str]],
                   fns: dict[str, str] = {}, arg_ty: dict[str, str] = {}) -> str:
    """A pattern for the names the string templates of `line` (one constructor's case of a name
    function) give: one alternative per `"llvm.` template, so a case with an `if` over two
    spellings matches both; a template followed by `++ ·` takes any suffix. A case with no
    template whose name is a name function of its argument (`.approx f => some f.llvmName`, or
    an option-valued one, `.pure p => p.name`) takes the pattern of that function of the
    argument's type (`fns`, keyed `Approx.llvmName`, the type read from the constructor's
    declaration, `arg_ty`)."""
    if '"' not in line and (m := re.match(r'(\w+) (\w+) => (?:some )?\2\.(\w+)\s*$', line)):
        f = f'{arg_ty.get(m.group(1))}.{m.group(3)}'
        assert f in fns, line
        return f'(?:{fns[f]})$'
    alts, k = [], line.find('"')
    while k >= 0:
        end = template_end(line, k + 1)
        nxt = line.find('"', end + 1)
        regex = ''
        for kind, part in split_template(line[k + 1:end]):
            if kind == 'lit':
                regex += re.escape(part)
            elif alts_ := re.findall(r'"([^"]*)"', part):
                regex += '(?:' + '|'.join(re.escape(a) for a in alts_) + ')'
            elif (g := part.split()[0]) in names:
                regex += '(?:' + '|'.join(re.escape(a) for a in names[g]) + ')'
            else:
                regex += r'[a-z0-9]+'
        if '++ ·' in line[end:nxt if nxt >= 0 else len(line)]:
            regex += r'[a-z0-9.]+'
        if line[k + 1:].startswith('llvm.'):
            alts.append(regex)
        k = nxt
    assert alts, line
    return '(?:' + '|'.join(alts) + ')$'


def families() -> dict[str, re.Pattern]:
    """The intrinsic families and a pattern for the LLVM names `Intrinsic.name` gives them: the
    alternatives of every case of the family (`.warp .sync` and `.warp .all` both). A pattern can
    admit a spelling the importer refuses (a hole takes any of its name function's strings
    whatever the case's condition: scalar `llvm.nvvm.read.ptx.sreg.ntid`); `scan_corpus` matches
    it only against the calls of files the importer reads, where every `llvm.` callee other than
    an expanded one is declared and `Intrinsic.ofDecl` read that declaration as a member, so a
    name a pattern admits there is a member's, and the family it is counted under is the only one
    whose pattern admits it (`generate` asserts that no name is admitted by none or by two)."""
    t = read('MojoProof/LLVM/Intrinsic.lean')
    names = {}
    for f, body in re.findall(r'private def (\w+Name) : \w+ → String\n(.*?)\n\n', t, re.S):
        names[f] = re.findall(r'"([a-z.]+)"', body)
    for f, body in re.findall(r'^def (\w+\.\w+) : \w+ → String\n(.*?)\n\n', t, re.S | re.M):
        names[f] = re.findall(r'"([a-z0-9.]+)"', body)
    fns = {f: name_fn_regex(body) for f, body in
           re.findall(r'^def (\w+\.\w+) : \w+ → String\n(.*?)\n\n', t, re.S | re.M)
           if f.endswith('.llvmName')}
    for ty, fn, body in re.findall(r'^def (?:_root_\.MojoProof\.LLVM\.)?(\w+)\.(\w+) : \w+ → '
                                   r'Option String\n(.*?)\n\n', t, re.S | re.M):
        fns[f'{ty}.{fn}'] = opt_name_regex(t, ty, body, names)
    decl = re.search(r'^inductive Intrinsic\b.*?(?=\n\S)', t, re.S | re.M).group(0)
    arg_ty = dict(re.findall(r'^  \| (\w+) \(\w+ : (\w+)\)', decl, re.M))
    body = def_body(t, 'def name : Intrinsic → Option String')
    fams = inductive(t, 'Intrinsic')
    alts: dict[str, list[str]] = {}
    for line in re.split(r'\n  \| \.', body)[1:]:
        fam = re.match(r'(\w+)', line).group(1)
        assert fam in fams, fam
        alts.setdefault(fam, []).append(template_regex(line, names, fns, arg_ty))
    return {fam: re.compile('|'.join(rs)) for fam, rs in alts.items()}


def expanded() -> re.Pattern:
    """The names of the calls the importer expands before the semantics (`MemCall.name`,
    MojoProof/LLVM/ExpandMem.lean: `llvm.memset` and `llvm.memcpy` become byte loops), which no
    family's page covers: their instructions are the loop's."""
    body = def_body(read('MojoProof/LLVM/ExpandMem.lean'), 'def MemCall.name : MemCall → String')
    return re.compile('|'.join(template_regex(line, {})
                               for line in re.split(r'\n  \| \.', body)[1:]))


def rule_table() -> dict[str, list[str]]:
    """For each constructor (`Inst.bin`), the rule table's entries, as `#mojo_rules` prints them:
    the rules (`Sym.exec_bin (case)`), then the refusals (`refused (case): reason`)."""
    t = read('MojoProof/Sym/Rules.lean')
    t = re.sub(r'\\\n\s*', '', t)   # string gaps
    rules: dict[str, list[str]] = {}
    refused: dict[str, list[str]] = {}
    for cs, case, lemma in re.findall(
            r'attribute \[mojo_rule((?:\s+[A-Z]\w*\.\w+)+)(?:\s+"([^"]*)")?\]\s+([\w.]+)', t):
        for c in cs.split():
            rules.setdefault(c, []).append((lemma, case))
    for cs, case, reason in re.findall(
            r'mojo_refuse((?:\s+[A-Z]\w*\.\w+)+)(?:\s+"([^"]*)")?\s*:\s*"([^"]*)"', t):
        for c in cs.split():
            refused.setdefault(c, []).append((case, reason))
    out = {}
    for c in sorted(set(rules) | set(refused)):
        es = [f'`Sym.{lm}`' + (f' ({cs})' if cs else '') for lm, cs in rules.get(c, [])]
        es += ['refused' + (f' ({cs})' if cs else '') + f': {r}' for cs, r in refused.get(c, [])]
        out[c] = es
    out['_lemmas'] = sorted({lm for v in rules.values() for lm, _ in v})
    return out


def manifest(root: pathlib.Path) -> dict[str, str]:
    """The rows of `root`/MANIFEST.tsv: each path (under `root`) and its sha256."""
    f = root / 'MANIFEST.tsv'
    rows = f.read_text().split('\n')[1:] if f.is_file() else []
    return dict(r.split('\t')[:2] for r in rows if r.strip())


def corpus_file(path: str, sha: str, who: str) -> str:
    """The kept file `path` (tests/corpus/<row> or tests/sweep/<row>, `KEPT`) of a program that
    records digest `sha`: it must be a manifest row of its directory with that sha256, and the
    file must have it. Anything else is an error here."""
    d = next((d for d in KEPT if path.startswith(f'tests/{d.name}/')), None)
    row = path.removeprefix(f'tests/{d.name}/') if d else path
    assert d and '..' not in path and manifest(d).get(row) == sha, \
        f'{who}: its file {path} with sha256 {sha} is no manifest row of tests/corpus or ' \
        'tests/sweep'
    f = d / row
    assert f.is_file() and hashlib.sha256(f.read_bytes()).hexdigest() == sha, \
        f'{who}: {path} does not have the sha256 of its manifest row'
    return path


def theorem_files(names: list[str], table=None) -> dict[str, str]:
    """For each theorem name of `names`, the corpus file of the program it is about: its rows of
    the table (`roadmap_status.programs`) must name one program, the one its conclusion's
    `Kernel.Sound` is about, bound to a corpus file (the program constant `mojo_import` added for
    it), which must be a manifest row with the digest the constant records (`corpus_file`). A
    name with no row (the table is stale), no declaration, a theorem about no fixed program or
    about two, and a program bound to no corpus file are errors here."""
    table = programs() if table is None else table
    out = {}
    for n in names:
        assert n in table, f'{n}: no row in roadmap/llvm-ir/programs.tsv; run `{REGEN}`'
        mod, ps = table[n]
        assert mod != '-', f'{n}: no declaration has that name'
        assert len(ps) == 1, f'{n}: its conclusion is about {len(ps)} programs {ps}, not one'
        prog, f, sha, _ = ps[0]
        assert f != '-', f'{n}: its program {prog} is bound to no corpus file'
        out[n] = corpus_file(f, sha, f'{n} (its program {prog})')
    return out


def kernel_files(table=None) -> set[str]:
    """The corpus files of the programs of the library's kernel theorems: the theorems of the
    table (`programs`) of the modules MojoProof.Kernels and MojoProof.Kernels.* (those
    `mojo_kernel` adds, `n.correct`, `n.sound`, ...), each the file of its program
    (`theorem_files`)."""
    table = programs() if table is None else table
    return set(theorem_files([n for n, (mod, _) in table.items() if is_kernels(mod)],
                             table).values())


def is_kernels(mod: str) -> bool:
    """`mod` is MojoProof.Kernels or one of its submodules (the library MojoProofKernels)."""
    return mod == 'MojoProof.Kernels' or mod.startswith('MojoProof.Kernels.')


def proved_kernels(table=None, wit=None) -> dict[str, dict[str, str]]:
    """The kernel cards (roadmap/kernels/cards/*.md) with L2 evidence, the proved kernels: for
    each card id, its L2 theorems, each with the corpus file of the program it is about
    (`theorem_files`, from the elaborated statement, not from the card). The card's `corpus`
    field (files or directories, each path a glob) must cite each of those files, else it is an
    error here. A card counts only when each of its L2 theorems is about the file's kernel (its
    row's entry the corpus manifest's `kernel` of the file, `roadmap_status.entries`) and has a
    witness with the address check of a run of its program at that entry (the witness table
    `wit`, `roadmap_status.witnesses`, check `apart`, the witness's entry the row's): one whose
    witnesses all have check `-` (runs whose blocks may share bytes), or observe another kernel
    of the file, is no proved kernel, as scripts/roadmap_status.py gives it no L2 credit. The
    other files a card cites do not count: a construct that only they use is used by no proved
    kernel. The table (`programs`) has rows of other theorems too (every theorem of MojoProof/
    and MojoProofTest/ about a bound program); they are not read here."""
    table = programs() if table is None else table
    wit = roadmap_status.witnesses() if wit is None else wit
    out = {}
    for p in sorted(KERNEL_CARDS.glob('*.md')):
        keys, _ = roadmap_status.front_matter(p.read_text())
        ev = roadmap_status.parse_evidence(keys.get('evidence', ''))
        if 'L2' not in ev:
            continue
        cites = set()
        for item in roadmap_status.items(keys['corpus']):
            for h in sorted(ROOT.glob(item)):
                fs = h.rglob('*.ll') if h.is_dir() else [h] if h.suffix == '.ll' else []
                cites |= {str(f.relative_to(ROOT)) for f in fs}
        files = theorem_files(ev['L2'], table)
        for n, f in sorted(files.items()):
            assert f in cites, f'{p.relative_to(ROOT)}: {n} is about {f}, which it does not cite'
        def checked(n: str) -> bool:
            prog, f, _, e = table[n][1][0]
            return e == roadmap_status.entries().get(f) and \
                (prog, e) in {(q, e2) for _, c, q, e2 in wit.get(n, []) if c == 'apart'}
        if not all(checked(n) for n in files):
            continue
        out[keys['id']] = files
    return out


LINE = re.compile(r'^\s+(?:%[-\w.$]+ = )?(?:(?:tail|notail|musttail) )?([a-z]+)\b')
CALL = re.compile(r'\bcall [^@\n]*@(llvm\.[\w.$]+)')


def scan_corpus(ops: dict[str, Op], fams: dict[str, re.Pattern], refused: set[str] | None = None):
    """For each opcode and family: the corpus files that use it and the number of uses (a call the
    importer expands, `expanded`, under `exp:` and its name). Calls count only in the files the
    importer reads, not the `refused` ones (by default those tests/corpus/REFUSALS.tsv lists;
    `families`)."""
    used: dict[str, dict[str, int]] = {}
    exp = expanded()
    if refused is None:
        refused = {f for fs in refusals_tsv().values() for f in fs}
    for f in sorted(CORPUS.rglob('*.ll')):
        rel = str(f.relative_to(ROOT))
        for line in f.read_text().split('\n'):
            m = LINE.match(line)
            if m and m.group(1) in ops:
                d = used.setdefault('op:' + m.group(1), {})
                d[rel] = d.get(rel, 0) + 1
            for name in CALL.findall(line) if rel not in refused else []:
                fam = [k for k, r in fams.items() if r.match(name)]
                key = ('exp:' + name if not fam and exp.match(name) else
                       'fam:' + (fam[0] if len(fam) == 1 else '?' + name))
                d = used.setdefault(key, {})
                d[rel] = d.get(rel, 0) + 1
    return used


def gpu_records() -> dict[str, str]:
    """The records of GPU runs of corpus kernels (tests/gpu/*/record.txt with a `kernel:` line)
    whose `result:` line starts with `agree`: for each, the corpus file of the kernel it ran. A
    record with no `kernel:` line, of one instruction (tests/gpu/mma/, ldmatrix/, cp-async/), is
    skipped, and so is one whose result is not agreement. Every other record must pass the check
    scripts/roadmap_status.py reads a card's GPU run evidence by (scripts/gpu_record.py,
    `problem`: its header, the kernel file and its sha256, and each launch's positive word count,
    the one its `launches:` line states, with the evaluator's agreement), else this fails; and each,
    with its first launch's words changed to one more or to 0 (the evaluator's line changed with
    it), must fail that check."""
    out = {}
    for p in sorted(GPU.glob('*/record.txt')):
        text = p.read_text()
        f = gpu_record.fields(text)
        rel = str(p.relative_to(ROOT))
        if 'kernel' not in f:
            continue  # the record of one instruction, not of a corpus kernel
        if not f.get('result', '').startswith('agree'):
            continue
        why = gpu_record.problem(text, ROOT)
        assert why is None, f'{rel} {why}'
        out[rel] = f['kernel']
        first = re.search(r'^launch: (?:\d+ )+(\d+)$', text, re.M)
        for w in (int(first[1]) + 1, 0):
            bad = text.replace(first[0], first[0][:first.start(1) - first.start(0)] + str(w), 1)
            bad = re.sub(rf'^(evaluator: [^:]*): {first[1]} words agree$',
                         rf'\g<1>: {w} words agree', bad, count=1, flags=re.M)
            assert bad != text and gpu_record.problem(bad, ROOT) is not None, \
                f'{rel}: the launch with {w} words is accepted'
    return out


def instruction_records() -> list[tuple[str, int, list[str], str]]:
    """The records of GPU runs of a test of one instruction (tests/gpu/*/record.txt with no
    `kernel:` line: tests/gpu/mma/, ldmatrix/, cp-async/), each as (record, the line number of
    its `result:` line, the `llvm.nvvm.` intrinsics its `instruction:` and `ir:` lines name, its
    GPU: the `gpu:` line up to its first ` (`). They are not runs of corpus kernels, so no
    construct card's level counts them (`gpu_records` skips them)."""
    out = []
    for p in sorted(GPU.glob('*/record.txt')):
        text = p.read_text()
        f = gpu_record.fields(text)
        if 'kernel' in f:
            continue
        rel = str(p.relative_to(ROOT))
        lines = text.split('\n')
        line = next((i + 1 for i, x in enumerate(lines) if x.startswith('result: ')), 0)
        assert line and 'gpu' in f, f'{rel}: no result: or gpu: line'
        names = sorted({n.rstrip('.') for x in lines if x.startswith(('instruction: ', 'ir: '))
                        for n in re.findall(r'llvm\.nvvm\.[A-Za-z0-9_.]*', x)})
        out.append((rel, line, names, f['gpu'].split(' (')[0]))
    return out


def step_theorem(fam: str, decls: set[str], members: list[str]):
    """The theorem of `STEP_THEOREMS` for family `fam`, as (name, file, line, the members of
    `members` it covers, the others, what it assumes), or None. The name must be a declaration,
    stated by a line `theorem <name without MojoProof.Sem.>` of its file."""
    if fam not in STEP_THEOREMS:
        return None
    name, rel, rx, assumes = STEP_THEOREMS[fam]
    assert name in decls, f'STEP_THEOREMS: {name} is no declaration'
    short = name.removeprefix('MojoProof.Sem.')
    line = next((i + 1 for i, x in enumerate(read(rel).split('\n'))
                 if x.startswith(f'theorem {short} ')), 0)
    assert line, f'STEP_THEOREMS: {rel} states no theorem {short}'
    cov = [n for n in members if re.match(rx, n)]
    return name, rel, line, cov, [n for n in members if n not in cov], assumes


def accepted_asm() -> list[tuple[str, str, str, str, str]]:
    """The inline assembly the importer accepts, from the table MojoProofTest/AsmForms.lean pins
    (its build checks it against the kinds' `all` lists): (kind, constructor, result type,
    template, constraints), the last two quoted as LLVM writes them in a call."""
    m = re.search(r'/--\ninfo: (.*?)\n-/\n#guard_msgs in', read(ASM_FORMS), re.S)
    assert m, f'{ASM_FORMS}: no pinned table'
    out = [tuple(x.split('\t')) for x in m.group(1).split('\n')]
    assert all(len(x) == 5 and x[0] in ASM_KINDS for x in out), f'{ASM_FORMS}: a bad row'
    return out


TRITON = 'MojoProofTest/Triton.lean'


def clobbered() -> dict[str, tuple[str, str]]:
    """The `PredAsm` members the expansion refuses (`Asm.clobber?`: an output written before an
    input that may share its register is read), from the list MojoProofTest/Triton.lean pins, as
    the constructor column of the AsmForms table writes them, each with its (output, input)."""
    m = re.search(r'#guard \(PredAsm\.all\.filterMap fun a => \(Asm\.clobber\? a\.text\.1 '
                  r'a\.text\.2\)\.map \(a, ·\)\) ==\s*\[(.*?)\]\n', read(TRITON), re.S)
    assert m, f'{TRITON}: no pinned list of the refused members'
    out = {}
    for ctor, o, i in re.findall(r'\((\.[^,()]*), \((\d+), (\d+)\)\)', m.group(1)):
        op, *xs = ctor.split()
        out['MojoProof.LLVM.PredAsm.' + op[1:] + ''.join(
            f' (MojoProof.LLVM.PredSrc.{x[1:]})' if x.startswith('.') else f' {x}'
            for x in xs)] = (o, i)
    assert out, f'{TRITON}: an empty list of the refused members'
    return out


def unquote(q: str) -> str:
    """The string an LLVM quoted string `q` (with its quotes) holds: `\\XX` is the byte XX."""
    return re.sub(r'\\([0-9A-Fa-f]{2})', lambda m: chr(int(m.group(1), 16)), q[1:-1])


def asm_instr(template: str) -> str:
    """The PTX instruction a template is about: its first statement (predicate, labels, braces
    and `.reg` declarations dropped) whose opcode has a section in `ASM_REF`."""
    for st in re.split(r'[;\n]', unquote(template)):
        op = re.sub(r'^@\S+\s+', '', st.strip()).split(' ')[0]
        if any(op.startswith(k) for k in ASM_REF):
            return op
    raise AssertionError(template)


def refusals_tsv() -> dict[str, list[str]]:
    """The distinct reasons of REFUSALS.tsv (without the function), with their files."""
    out: dict[str, list[str]] = {}
    for line in (CORPUS / 'REFUSALS.tsv').read_text().split('\n')[1:]:
        if line.strip():
            path, reason = line.split('\t', 1)
            reason = re.sub(r" in '@[^']*'$", '', reason)
            out.setdefault(reason, []).append('tests/corpus/' + path)
    return out


def yq(s: str) -> str:
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'


def corpus_field(files: list[str]) -> str:
    return ', '.join(files[:SHOWN]) if files else 'none'


def corpus_count(files: list[str]) -> list[str]:
    """The `files` key, the number of corpus files, when `corpus` lists only the first `SHOWN`."""
    return [f'files: {len(files)}'] if len(files) > SHOWN else []


def corpus_text(files: dict[str, int] | list[str], total: int) -> str:
    n = len(files)
    uses = sum(files.values()) if isinstance(files, dict) else n
    if not n:
        return 'No corpus file uses it.'
    s = f'{n} of the {total} corpus files use it ({uses} uses)'
    if n > SHOWN:
        s += f'; `corpus` lists the first {SHOWN} in path order'
    return s + '.'


def ref_of(anchor: str) -> str:
    return f'{PTX if anchor in PTX_ANCHORS else LANGREF} #{anchor}'


def card(cid, title, ref, lean, files, tests, body, gpu=(), kernels=()) -> str:
    """A card; L1 when `lean` names declarations, L0 when it is empty (`not stated yet`); L2 when
    it is L1 and `gpu` lists records of GPU runs (its `evidence: L2:`); L3 when it is L2 and
    `kernels` maps kernel cards with L2 evidence to their L2 theorems about a program whose IR
    uses the construct (its `evidence: L3:` lists the cards)."""
    level = ('L3' if kernels else 'L2') if lean and gpu else 'L1' if lean else 'L0'
    ev = ([f'L2: {", ".join(gpu)}'] if lean and gpu else []) \
        + ([f'L3: {", ".join(kernels)}'] if lean and gpu and kernels else [])
    head = ['---', f'id: {cid}', f'title: {title}', 'kind: construct', f'ref: {ref}',
            f'quote: {yq(QUOTES[ref.split("#")[1]])}',
            f'lean: {", ".join(lean) if lean else "not stated yet"}',
            f'corpus: {corpus_field(files)}'] + corpus_count(files) \
        + [f'tests: {", ".join(tests) if tests else "none"}', 'upstream:', f'level: {level}'] \
        + ([f'evidence: {"; ".join(ev)}'] if ev else []) + ['---', '']
    return '\n'.join(head) + body.rstrip('\n') + '\n'


def open_text(run: str, gpu=(), kernels=(), recs=(), thm=None) -> str:
    """A construct card's open work, from its row of the Modelled table, its GPU records, the
    proved kernels with a theorem about a program whose IR uses it, the records of GPU runs of
    one instruction of it (`instruction_records`) and the theorem of the grid's step at it
    (`step_theorem`). The last two do not change the level; they are named with what they cover."""
    def codes(ns):
        return ', '.join(f'`{n}`' for n in ns)
    inst = ''.join(
        f'{rel}:{line} records a GPU run, on {g}, of a test kernel of one instruction that calls '
        f'{codes(ns)}; it is not a corpus kernel, so the rule of L2 (a record of a corpus kernel '
        'whose IR uses the construct) does not count it. ' for rel, line, ns, g in recs)
    if run == 'returns' and gpu and kernels:
        return ('L3 is the top of the construct ladder. It says the construct is used by a proved '
                'kernel, not that it has a theorem of its own: the forms of it that no proved '
                'kernel\'s IR uses are covered by no theorem.\n')
    if run == 'returns' and gpu:
        return ('L3 needs a kernel card (roadmap/kernels/) with L2 evidence witnessed with the '
                'address check, a proved kernel, with a theorem about a program whose IR uses the '
                'construct; there is none.\n')
    if run == 'returns' and not recs:
        return 'L2 needs a recorded GPU run of a test of the construct; there is none.\n'
    if run == 'returns':
        return ('L2 needs a recorded GPU run of a corpus kernel whose IR uses the construct; there '
                'is none. ' + inst).rstrip() + '\n'
    if thm is None:
        head = ('L1 needs a semantics of the construct: the run of its test kernel stops with '
                f'`{run}`. ')
    else:
        name, rel, line, cov, rest, assumes = thm
        head = (f'L1 needs the run of its test kernel ({MODELLED}) to return; it stops with '
                f'`{run}`. That is the failure of this test kernel, not the absence of a '
                f'semantics: `{name}` ({rel}:{line}) proves that the grid\'s step at a call '
                f'succeeds, with the results the model gives, when {assumes}. Of the members the '
                f'corpus calls, its premises admit {codes(cov) if cov else "none"}'
                + (f', and not {codes(rest)}' if rest else '') + '. ')
    tail = ('L2 then needs a recorded GPU run of a test of it; there is none. '
            if not recs else 'L2 then needs a recorded GPU run of a corpus kernel whose IR uses '
            'it; there is none. ' + inst)
    scope = ('Neither the theorem nor the record covers every member of the family, every launch '
             'or every GPU.' if thm is not None and recs else '')
    return (head + tail + scope).rstrip() + '\n'


def done_text(run: str, gpu=(), kernels=(), recs=()) -> str:
    """The end of a written (L1 or higher) card's body: at the top of the ladder, the scope of
    L3 (`open_text`, under `## Open`); below it, the records of GPU runs of one instruction of it
    (`instruction_records`, under `## GPU runs`), which do not change the level; else nothing.
    What the next level needs is not written: planned work is tracked privately."""
    if run == 'returns' and gpu and kernels:
        return '\n## Open\n\n' + open_text(run, gpu, kernels)
    inst = ''.join(
        f'{rel}:{line} records a GPU run, on {g}, of a test kernel of one instruction that calls '
        + ', '.join(f'`{n}`' for n in ns) + '; it is not a corpus kernel, so the rule of L2 (a '
        'record of a corpus kernel whose IR uses the construct) does not count it. '
        for rel, line, ns, g in recs)
    return '\n## GPU runs\n\n' + inst.rstrip() + '\n' if run == 'returns' and not gpu and inst \
        else ''


def checker_text(entries: list[str]) -> str:
    if not entries:
        return 'The block checker has no entry for it.'
    return 'The block checker (MojoProof/Sym/Rules.lean): ' + '; '.join(entries) + '.'


def generate() -> dict[str, str]:
    ops, parser_refusals = importer_ops()
    fams = families()
    rules = rule_table()
    decls = index()
    table = programs()
    kfiles = kernel_files(table)
    proved = proved_kernels(table)
    records = gpu_records()
    irecs = instruction_records()
    used = scan_corpus(ops, fams)
    runs = modelled()
    collectives = set(re.findall(r'\| \.(\w+)[^\n]*convergent := true',
                                 def_body(read('MojoProof/LLVM/Intrinsic.lean'),
                                          'def effects : Intrinsic → Effects')))
    total = len(list(CORPUS.rglob('*.ll')))
    unknown = sorted(k for k in used if k.startswith('fam:?'))
    assert not unknown, f'calls no family matches: {unknown}'
    for lm in rules['_lemmas']:
        assert f'MojoProof.Sym.{lm}' in decls, lm

    def names(xs):
        out = []
        for x in xs:
            if x in decls and x not in out:
                out.append(x)
        return out

    def kernel_note(files):
        ks = sorted(set(files) & kfiles)
        if not ks:
            return ''
        return ('\n\nThe programs of the library\'s `mojo_kernel` theorems use it ('
                + ', '.join(f'`{k}`' for k in ks) + ').')

    def proved_of(files, gpu):
        """For an L2 card: the kernel cards with L2 evidence one of whose L2 theorems is about a
        program whose corpus file uses the construct, each with those theorems."""
        return {k: [n for n, f in sorted(ts.items()) if f in files]
                for k, ts in sorted(proved.items())
                if any(f in files for f in ts.values())} if gpu else {}

    def proved_text(kernels):
        if not kernels:
            return ''
        return ('\n\n## Proved kernels\n\nUsed by a proved kernel, not proved on its own. The '
                'kernel cards with L2 evidence whose `Kernel.Sound` theorems are about a program '
                'whose IR uses it, with those theorems: '
                + '; '.join(f'{k} ({", ".join(f"`{n}`" for n in ns)})'
                            for k, ns in kernels.items())
                + '. A theorem\'s program is the corpus file `mojo_import` or `mojo_corpus` binds '
                'it to; the other files a kernel card cites do not count. Each such theorem covers '
                'the forms of the construct in the IR of the program it is about, at the launches '
                'and on the memories its premises admit.')

    def gpu_of(files, run):
        """The records of GPU runs that agree, of a kernel whose file uses the construct."""
        return [r for r, k in sorted(records.items()) if k in files] if run == 'returns' else []

    def gpu_text(gpu):
        if not gpu:
            return ''
        return ('\n\n## GPU runs\n\nA conformance test, not a proof. The records of GPU runs '
                'of corpus kernels whose IR uses it: ' + ', '.join(gpu) + '. In each, the grid '
                'evaluator ran the imported corpus program on the inputs of the GPU run, and its '
                'output buffer agreed with the GPU\'s, bit for bit over the whole buffer, on every '
                'launch the record lists. That covers the forms of the construct those kernels '
                'use, on those inputs and launches, and nothing else.')

    out: dict[str, str] = {}
    items = []
    for kw in sorted(ops):
        files = used.get('op:' + kw, {})
        if not files:
            continue
        op = ops[kw]
        typ = 'Inst' if op.kind == 'inst' else 'Term'
        anchor = next(a for a in (f'{kw}-instruction', f'{kw}-to-instruction') if a in QUOTES)
        helpers = [h for c in op.ctors for h in OP_HELPERS.get(c, [])] + OP_HELPERS.get(kw, [])
        lemmas = [f'MojoProof.Sym.{e.split("`")[1][4:]}' for c in op.ctors
                  for e in rules.get(f'{typ}.{c}', []) if e.startswith('`')]
        parser = 'MojoProof.LLVM.Parser.inst' if op.kind == 'inst' else \
            'MojoProof.LLVM.Parser.terminator'
        sem = 'MojoProof.Sem.exec' if op.kind == 'inst' else 'MojoProof.Sem.step'
        lean = names([parser, f'MojoProof.LLVM.{typ}', sem] + helpers + lemmas)
        run = runs.get(kw)
        assert run, f'{MODELLED} has no row for {kw}'
        gpu = gpu_of(files, run)
        kernels = proved_of(files, gpu) if lean else []
        ctors = ' or '.join(f'`{typ}.{c}`' for c in op.ctors)
        if op.opctor:
            ctors += f' with `{op.opctor}`'
        entries = [e for c in op.ctors for e in rules.get(f'{typ}.{c}', [])]
        cid = f'{"inst" if op.kind == "inst" else "term"}-{kw}'
        title = f'The `{kw}` {"instruction" if op.kind == "inst" else "terminator"}'
        if run == 'returns':
            sem_text = (f'the semantics gives it a meaning in `{sem}`'
                        + (f', with {", ".join(f"`{h}`" for h in dict.fromkeys(helpers))}'
                           if helpers else '')
                        + f'. {MODELLED} runs a kernel of it (its row `{kw}`), and the run '
                        'returns. ')
        else:
            sem_text = (f'it is parsed, not modelled: {MODELLED}\'s kernel of it (its row '
                        f'`{kw}`) stops with `{run}`. The declarations: '
                        + ', '.join(f'`{x}`' for x in lean) + '. ')
            lean = []
        body = (f'# {title}\n\n'
                f'## Rule\n\nLangRef\'s section on `{kw}` (the quote is the first sentence of its '
                f'overview). The importer reads `{kw}` as {ctors} (`{parser.split(".", 2)[2]}`); '
                + sem_text + checker_text(entries) + '\n\n'
                f'## Corpus\n\n{corpus_text(files, total)}' + kernel_note(files)
                + gpu_text(gpu) + proved_text(kernels) + '\n\n'
                '## Out of scope\n\nForms of the instruction the corpus does not use are read by the '
                'same parser case, but no corpus file exercises them. That the semantics gives '
                f'`{kw}` the meaning LLVM gives it rests on reading LangRef (docs/TRUST.md T7), '
                + ('and on the GPU runs above for their inputs, ' if gpu else '')
                + 'not on a check against LLVM.\n' + done_text(run, gpu, kernels))
        out[f'cards/{cid}.md'] = card(cid, title, ref_of(anchor), lean, sorted(files),
                                      ['MojoProofTest.Rule', 'MojoProofTest.Corpus',
                                       'MojoProofTest.Modelled'], body, gpu, kernels)
        items.append((cid, title, 'opcode', run == 'returns', gpu, kernels))
    for fam in sorted(fams, key=lambda f: list(fams).index(f)):
        files = used.get('fam:' + fam, {})
        if not files:
            continue
        anchor = FAMILY_REF[fam]
        lemmas = [f'MojoProof.Sym.{e.split("`")[1][4:]}'
                  for e in rules.get(f'Intrinsic.{fam}', []) if e.startswith('`')]
        lean = names(['MojoProof.LLVM.Intrinsic.ofDecl', 'MojoProof.LLVM.Intrinsic',
                      'MojoProof.Sem.intrinsic'] + FAMILY_HELPERS.get(fam, []) + lemmas)
        run = runs.get(f'Intrinsic.{fam}')
        assert run, f'{MODELLED} has no row for Intrinsic.{fam}'
        ok = run == MEANT.get(f'Intrinsic.{fam}', 'returns')
        gpu = gpu_of(files, 'returns' if ok else run)
        kernels = proved_of(files, gpu) if lean else []
        if ok and run != 'returns':
            sem_text = ('The semantics gives a call its meaning in `MojoProof.Sem.intrinsic`: '
                        'the run stops with an abort, as LangRef\'s semantics has it ("lowered '
                        'to the target-dependent trap instruction", or "a call of the abort() '
                        f'function"). {MODELLED} runs a kernel of a call (its row '
                        f'`Intrinsic.{fam}`), and the run stops with `{run}`. ')
        elif ok:
            sem_text = ('The semantics gives a call its meaning in `MojoProof.Sem.intrinsic`'
                        + (', and the grid completes the collective call in '
                           '`MojoProof.Sem.Grid.fire`' if fam in collectives else '')
                        + f'. {MODELLED} runs a kernel of a call (its row `Intrinsic.{fam}`), and '
                        'the run returns. ')
        names_used = sorted({n for f in files for n in CALL.findall((ROOT / f).read_text())
                             if fams[fam].match(n)})
        thm = step_theorem(fam, decls, names_used) if not ok else None
        recs = [r for r in irecs if any(fams[fam].match(n) for n in r[2])]
        if not ok and thm is not None:
            sem_text = (f'The level counts the family as parsed, not modelled: {MODELLED}\'s '
                        f'kernel of a call (its row `Intrinsic.{fam}`) stops with `{run}`. '
                        'The grid gives a call a meaning in `MojoProof.Sem.Grid.fire` all the '
                        f'same: `{thm[0]}` ({thm[1]}:{thm[2]}) proves that the step at it '
                        f'succeeds when {thm[5]}. The declarations: '
                        + ', '.join(f'`{x}`' for x in lean) + '. ')
            lean = []
        elif not ok:
            sem_text = (f'The family is parsed, not modelled: {MODELLED}\'s kernel of a call (its '
                        f'row `Intrinsic.{fam}`) stops with `{run}`. The declarations: '
                        + ', '.join(f'`{x}`' for x in lean) + '. ')
            lean = []
        cid = f'intrinsic-{fam.lower()}'
        title = f'The intrinsic family `Intrinsic.{fam}`'
        src = 'PTX ISA\'s section on the instruction NVPTX lowers it to' \
            if anchor in PTX_ANCHORS else 'LangRef\'s section on the intrinsic'
        body = (f'# {title}\n\n'
                f'## Rule\n\n{src} (the quote is the section\'s first sentence). The importer '
                f'accepts a declaration of this family only if `Intrinsic.ofDecl` recognizes its '
                f'name and signature (`Intrinsic.name`, `Intrinsic.sig`). '
                + FAMILY_NOTE.get(fam, '') + sem_text
                + checker_text(rules.get(f'Intrinsic.{fam}', [])) + '\n\n'
                f'## Corpus\n\n{corpus_text(files, total)} The members called: '
                + ', '.join(f'`{n}`' for n in names_used) + '.' + kernel_note(files)
                + gpu_text(gpu) + proved_text(kernels) + '\n\n'
                '## Out of scope\n\nMembers of the family the corpus does not call. '
                + ('The NVPTX backend\'s documentation of the NVVM intrinsics is not quoted (no '
                   'local copy); that the intrinsic is the PTX instruction cited rests on reading '
                   'the PTX ISA (docs/TRUST.md T7' + (', T10' if fam == 'rsqrtApprox' else '')
                   + ').' if anchor in PTX_ANCHORS else
                   'That the semantics gives the family the meaning LLVM gives it rests on reading '
                   'LangRef (docs/TRUST.md T7).') + '\n'
                + done_text('returns' if ok else run, gpu, kernels, recs))
        out[f'cards/{cid}.md'] = card(cid, title, ref_of(anchor), lean, sorted(files),
                                      ['MojoProofTest.Rule', 'MojoProofTest.Corpus',
                                       'MojoProofTest.Modelled'], body, gpu, kernels)
        items.append((cid, title, 'intrinsic', ok, gpu, kernels))
    forms = accepted_asm()
    clob = clobbered()
    assert set(clob) <= {r[1] for r in forms if r[0] == 'PredAsm'}, \
        f'{TRITON}: a refused member not in the table'
    for kind, (does, decls_) in ASM_KINDS.items():
        rows = [r for r in forms if r[0] == kind]
        assert rows, f'{ASM_FORMS}: no {kind} row'
        # A card cites one section, so a kind gets a card for each PTX instruction its forms hold.
        sec = {r: next(p for p in ASM_REF if asm_instr(r[3]).startswith(p)) for r in rows}
        keys = list(dict.fromkeys(sec.values()))
        each = [[r] for r in rows] if kind == 'AsmCall' else \
            [[r for r in rows if sec[r] == k] for k in keys]
        for group in each:
            instrs = list(dict.fromkeys(asm_instr(r[3]) for r in group))
            key = sec[group[0]]
            anchor = ASM_REF[key]
            pre = r'asm (?:sideeffect )?' if kind == 'CvtAsm' else r'asm sideeffect '
            calls = re.compile('|'.join(pre + re.escape(f'{r[3]}, {r[4]}(') for r in group))
            files = {}
            for f in sorted(CORPUS.rglob('*.ll')):
                n = len(calls.findall(f.read_text()))
                if n:
                    files[str(f.relative_to(ROOT))] = n
            ins = ' and '.join(', '.join(f'`{i}`' for i in instrs).rsplit(', ', 1))
            lean = names(decls_)
            if kind == 'AsmCall':
                ctor = group[0][1].rsplit('.', 1)[1]
                cid = 'asm-' + re.sub(r'(?<!^)([A-Z])', r'-\1', ctor).lower()
                title = f'Inline asm `AsmCall.{ctor}` (`{instrs[0]}`)'
                ret, tq, cq = group[0][2:]
                rule = (f'The importer accepts a call `call {ret} asm sideeffect {tq}, {cq}(...)` '
                        f'(`AsmCall.{ctor}`, recognized by `AsmCall.ofText?` and checked by '
                        '`AsmCall.checkCall` in `Module.check`: the template and constraints '
                        f'exactly, `sideeffect`, {"a `void` result" if ret == "void" else f"an `{ret}` result"} '
                        '(`AsmCall.ret`), no fast-math flags or argument attributes, and the '
                        'operands of the form), at a target at least its `AsmCall.minTarget`. '
                        + does)
                copy = instrs[0].startswith('cp.async')
                scope = ('Everything the ' + ('copy' if copy else 'mbarrier operation')
                         + ' does: no Lean model of it in the grid exists, and the files that '
                         'call it import, but a run that reaches the call faults there.')
                todo = ('L1 needs a semantics of the copy (pending until its group\'s '
                        '`cp.async.wait.group`) in place of the fault.' if copy else
                        'L1 needs a semantics of the operation in the grid in place of the fault: '
                        'the count model of MojoProof/Sem/Mbarrier.lean (`MbarState`) is not '
                        'connected to the grid.')
            else:
                k = kind.removesuffix('Asm').lower()
                slug = key.strip('.').replace('.', '-')
                cid = f'asm-{k}' if len(keys) == 1 or slug == k else f'asm-{k}-{slug}'
                n = f'{len(group)} forms' if len(group) > 1 else 'one form'
                title = f'Inline asm `{kind}` ({n} of {ins})'
                rets = sorted({r[2] for r in group})
                part = '' if len(keys) == 1 else \
                    f' that hold{"s" * (len(group) == 1)} `{key.strip(".")}`, of its {len(rows)}'
                bad = [r for r in group if r[1] in clob] if kind == 'PredAsm' else []
                refused = (f'The expansion refuses {len(bad)} of them and expands the other '
                           f'{len(group) - len(bad)}: in each it refuses, the template writes an '
                           'output before it reads an input that may share the output\'s register '
                           f'(`Asm.clobber?`; {TRITON} pins the {len(bad)}: '
                           + ', '.join(f'`{r[1].replace("MojoProof.LLVM.", "")}` (output '
                                       f'`${clob[r[1]][0]}`, input `${clob[r[1]][1]}`)'
                                       for r in bad) + '). '
                           if bad else '')
                rule = ('The importer ' + ('recognizes' if bad else 'accepts') + ' a call of '
                        + (f'each of the {n}' if len(group) > 1 else 'the one form') + ' of '
                        f'`{kind}.all`{part} (`{kind}.ofText?`: the template and constraints '
                        'exactly; '
                        f'{ASM_FORMS} lists them, with their result types '
                        + ', '.join(f'`{t}`' for t in rets) + '). ' + refused + does
                        + ' The card is L0 '
                        f'all the same: {MODELLED} runs no kernel of the call itself.')
                scope = ('What the call means beyond what the importer writes for it: that '
                         'reading rests on the trusted item named above.')
                todo = (f'L1 needs a row of {MODELLED} whose kernel calls a form of the family '
                        'and whose run returns.')
            body = (f'# {title}\n\n## Rule\n\n{rule} The declarations: '
                    + ', '.join(f'`{x}`' for x in lean) + '. The quote is the first sentence of '
                    f'PTX ISA\'s section on `{key.strip(".")}`, the instruction the '
                    'string holds.\n\n'
                    f'## Corpus\n\n{corpus_text(files, total)}' + kernel_note(files) + '\n\n'
                    f'## Out of scope\n\n{scope}\n\n## Open\n\n{todo}\n')
            out[f'cards/{cid}.md'] = card(cid, title, ref_of(anchor), [], sorted(files),
                                          ['MojoProofTest.AsmForms', 'MojoProofTest.Asm',
                                           'MojoProofTest.Corpus'], body)
            items.append((cid, title, 'asm' if kind == 'AsmCall' else 'expanded', False, [], []))
    for k, (reason, files) in enumerate(sorted(refusals_tsv().items()), 1):
        asm = re.match(r'unsupported inline asm "([^"]*)"', reason)
        instr = asm.group(1).split()[0] if asm else ''
        anchor = next((a for p, a in ASM_REF.items() if instr.startswith(p)), None)
        assert anchor, reason
        slug = re.sub(r'[^a-z0-9]+', '-', instr.lower()).strip('-')
        nargs = asm.group(1).count('$') if asm else 0
        cid = f'refused-asm-{slug}-{nargs}'
        title = f'Refused: inline asm `{instr}` with {nargs} operands'
        body = (f'# {title}\n\n'
                f'## Rule\n\nThe importer refuses a call of inline assembly whose template and '
                f'constraints are not of a form it accepts (`AsmCall.ofText?` in `Module.check`), '
                f'and the corpus check records the files it refuses in '
                f'tests/corpus/REFUSALS.tsv with the reason `{reason}`. The quote is the first '
                f'sentence of PTX ISA\'s section on `{instr.split(".")[0]}`, the instruction the '
                f'string holds.\n\n'
                f'## Corpus\n\n{corpus_text(files, total)}\n\n'
                '## Out of scope\n\nEverything: no Lean model exists, and the files that call it '
                'are not imported.\n')
        out[f'cards/{cid}.md'] = card(cid, title, ref_of(anchor), [], files,
                                      ['MojoProofTest.Corpus'], body)
        items.append((cid, title, 'refused', False, [], []))
    for kw, msg in parser_refusals:
        word = msg.split("'")[1]
        cid = 'refused-' + word.replace(' ', '-')
        title = f'Refused: `{word}`'
        files = used.get('op:' + kw, {})
        body = (f'# {title}\n\n'
                f'## Rule\n\nThe importer refuses `{word}` with the message `{msg}` '
                f'(`Parser.inst`). The quote is the first sentence of LangRef\'s section on '
                f'`{kw}`; the atomic form is described in the same section.\n\n'
                '## Corpus\n\nNo corpus file uses it: the corpus check would refuse such a file, '
                'and tests/corpus/REFUSALS.tsv gives no such reason.\n\n'
                '## Out of scope\n\nEverything: no Lean model exists.\n')
        out[f'cards/{cid}.md'] = card(cid, title, ref_of(f'{kw}-instruction'), [], [],
                                      ['MojoProofTest.Corpus'], body)
        items.append((cid, title, 'refused', False, [], []))
    for cid, _, g, ok, _, _ in items:
        if not ok and g != 'refused':
            del out[f'cards/{cid}.md']   # L0 and not a refusal: planned work, tracked privately
    out['README.md'] = readme(items, total, ops, sorted(records), proved)
    return out


def readme(items, total, ops, records, proved) -> str:
    groups = {'opcode': [], 'intrinsic': [], 'asm': [], 'expanded': [], 'refused': []}
    for cid, title, g, ok, gpu, ks in items:
        note = ' (tested against the GPU, used by a proved kernel)' if ks else \
            ' (tested against the GPU)' if gpu else \
            '' if ok or g == 'refused' else \
            f' (expanded by the importer, no row of {MODELLED})' if g == 'expanded' else \
            ' (parsed, not modelled)'
        if ok or g == 'refused':   # the L0 constructs that are not refusals have no card
            groups[g].append(f'- [{cid}](cards/{cid}.md): {title}{note}')
    constructs = [(cid, ok) for cid, _, g, ok, _, _ in items if g in ('opcode', 'intrinsic')]
    asm = [cid for cid, _, g, _, _, _ in items if g == 'asm']
    expanded = [cid for cid, _, g, _, _, _ in items if g == 'expanded']
    refused_asm = [cid for cid, _, g, _, _, _ in items if cid.startswith('refused-asm-')]

    def codes(cs):
        return ' and '.join(', '.join(f'`{c}`' for c in cs).rsplit(', ', 1))

    def named(cids):
        """The constructs of the cards `cids`, by the first code span of their titles."""
        title = {cid: t for cid, t, _, _, _, _ in items}
        return list(dict.fromkeys(re.search(r'`([^`]*)`', title[c]).group(1) for c in cids))
    l2 = sum(bool(gpu) for _, _, _, _, gpu, _ in items)
    l3 = sum(bool(ks) for _, _, _, _, _, ks in items)
    l1 = sum(ok for _, ok in constructs)
    marks = sorted((o.kw, o.via) for o in ops.values() if o.via)
    opcodes = f'{len(ops) - len(marks)} opcodes, {len(ops)} keywords: ' + ', '.join(
        f'`{kw}` is a marker of `{to}`' for kw, to in marks) if marks else f'{len(ops)} keywords'
    unmodelled = [cid for cid, ok in constructs if not ok]
    coverage = (f'{l1} of the {len(constructs)} opcode and family cards are L1: the importer reads '
                'the construct, `MojoProof.Sem.exec`, `MojoProof.Sem.step` or '
                '`MojoProof.Sem.intrinsic` gives it a meaning, and the grid evaluator runs a '
                f'kernel of it to the end ({MODELLED}); the card repeats the block checker\'s '
                'rules and refusals for its constructors. '
                + (('The construct' + ('s ' if len(unmodelled) > 1 else ' ')
                    + codes(named(unmodelled))
                    + (' are' if len(unmodelled) > 1 else ' is')
                    + ' parsed but not modelled: the semantics stops a run at the construct. ')
                   if unmodelled else '')
                + (('The importer accepts the inline asm form' + ('s ' if len(asm) > 1 else ' ')
                    + codes(named(asm)) + ', and `MojoProof.Sem.exec` stops a run at '
                    + ('each. ' if len(asm) > 1 else 'it. ')) if asm else '')
                + (('It expands the inline asm famil' + ('ies ' if len(named(expanded)) > 1
                                                          else 'y ')
                    + codes(named(expanded)) + ' into instructions or intrinsic calls the '
                    f'semantics reads, and {MODELLED} runs no kernel of the call itself. ')
                   if expanded else '')
                + ('These are L0, and have no card here: planned work is tracked privately. '
                   if unmodelled or asm or expanded else '')
                + 'The refused constructs are L0. '
                + (f'{l2} of the L1 cards are L2: a record of a GPU run that agrees with the '
                   'evaluator ran a corpus kernel whose IR uses the construct ('
                   + ', '.join(records) + '; a conformance test, not a proof). '
                   if records else 'No card is L2, since no GPU run is recorded. ')
                + (f'{l3} of the L2 cards are L3: a kernel card with L2 evidence, each L2 '
                   'theorem of which has a witness whose run passes the address check '
                   '(witnesses.tsv, check `apart`), a proved kernel, '
                   'has a `Kernel.Sound` theorem about a program whose IR uses the construct. The '
                   'proved kernels, their L2 theorems and the corpus files of the programs those '
                   'are about (the program of the elaborated conclusion and the corpus file of '
                   'the imported program it unfolds to, programs.tsv, which '
                   'scripts/L3Programs.lean writes; '
                   'the other files a kernel card cites do not count): '
                   + '; '.join(f'{k}: ' + ', '.join(f'`{n}` ({f})' for n, f in sorted(ts.items()))
                               for k, ts in sorted(proved.items()))
                   + '. L3 here means used by a proved kernel, not that the construct has a '
                   'theorem of its own: a kernel\'s theorem covers the forms of the construct in '
                   'the IR of its program, at the launches and on the memories its premises '
                   'admit, and no other form.'
                   if l3 else 'No card is L3: no kernel card with L2 evidence has a theorem about '
                   'a program whose IR uses an L2 card\'s construct.'))
    return '\n'.join([
        '# LLVM IR constructs',
        '',
        'Written by `scripts/roadmap_llvm.py` from the importer, the rule table, the corpus and '
        'its refusals. Do not edit; run `python3 scripts/roadmap_llvm.py` after changing one of '
        'them.',
        '',
        '## Scope',
        '',
        f'The LLVM IR the {total} corpus files use: every opcode the importer reads that some '
        'corpus file uses, every intrinsic family some corpus file calls, every form of inline '
        f'assembly the importer accepts (the table {ASM_FORMS} pins: the `AsmCall` forms and '
        'the families the importer expands), and every construct the importer refuses. '
        'The corpus '
        'IR declares no LLVM version (it has no `llvm.ident`); the '
        'cards cite the LangRef and PTX ISA versions the semantics was read from (LangRef '
        '24.0.0git, PTX ISA 9.5, docs/TRUST.md T7). An opcode or family card is L1 when its `lean` '
        'names exist and the semantics runs the construct: the grid evaluator runs a kernel of it '
        f'until every thread returns, the row `returns` of the table {MODELLED} pins (its build '
        'checks the table), or, for `llvm.trap`, whose meaning is to abort, until the run aborts '
        'at the call. A construct the importer reads and the semantics stops at (with '
        '`unsupported` or another fault) is L0, parsed but not modelled. A card is written for '
        'each construct at L1 or above and each refused construct.',
        '',
        '## Items',
        '',
        '### Opcodes',
        '',
        *groups['opcode'],
        '',
        '### Intrinsic families',
        '',
        *groups['intrinsic'],
        '',
        *(['### Accepted inline assembly', '', *groups['asm'], *groups['expanded'], '']
          if groups['asm'] or groups['expanded'] else []),
        '### Refused constructs',
        '',
        *groups['refused'],
        '',
        '## Out of scope',
        '',
        f'Opcodes the importer reads ({opcodes}) that no corpus file uses, and intrinsic '
        'families no corpus file calls: the cards follow the corpus. Calls of functions defined in '
        'the module are calls, not intrinsics, and have no card of their own.',
        '',
        '## Depends on',
        '',
        'The corpus (tests/corpus/MANIFEST.tsv) and the importer\'s tables; the reading of LangRef '
        'and PTX ISA (docs/TRUST.md T7, T9, T10).',
        '',
        '## Coverage in MojoProof',
        '',
        coverage,
        '',
    ])


def verify_quotes(langref: str, ptx: str) -> int:
    def text(path):
        s = pathlib.Path(path).read_text()
        s = re.sub(r'<[^>]+>', '', s)
        return re.sub(r'\s+', ' ', html.unescape(s))
    docs = {False: text(langref), True: text(ptx)}
    bad = [a for a, q in sorted(QUOTES.items()) if q not in docs[a in PTX_ANCHORS]
           or f'id="{a}"' not in pathlib.Path(ptx if a in PTX_ANCHORS else langref).read_text()]
    for a in bad:
        print(f'quote or section not found: {a}')
    print(f'{len(QUOTES) - len(bad)} of {len(QUOTES)} quotes found')
    return 1 if bad else 0


def self_test() -> int:
    """The table reader on rows of the shapes scripts/L3Programs.lean's self-test elaborates:
    `L3Test.Outer.Inner.inner` is about `MojoProof.Kernels.vmul.prog`, the imported program that
    `L3Test.Outer.Inner.p.prog`, shadowing the imported `L3Test.Outer.p.prog` of
    `L3Test.Outer.outer`, unfolds to, so it is about the vmul file and the outer theorem about the
    vadd file; a theorem with no program (a premise or a negation), one with two, a mutant that
    keeps the vadd digest (bound to no file), a row whose file is no manifest row, one whose
    digest is not its file's, a name with no declaration and a name with no row are each an
    error. The open work of the mma card (`open_text`, the Modelled row's stop) reports the test
    kernel's failure as such, names `Grid.fire_mma` with its line and the members it covers (the
    bf16 member, not the f64 one), and the record tests/gpu/mma/record.txt with its result's
    line. The records counted include tests/gpu/vadd/record.txt, and that record with its first
    launch comparing no word (`launch: 1 1 1 0`, its evaluator line `0 words agree`) fails their
    check. On the tables, the vadd card is a proved kernel, and is none when every witness's
    check is `-`. The warp family's pattern admits the names of two of its cases
    (`llvm.nvvm.bar.warp.sync`, `llvm.nvvm.vote.all.sync`), and the corpus scan with the vadd file
    refused counts its opcodes and none of its calls, which it counts otherwise."""
    m = manifest(CORPUS)
    vadd, vmul = (next(p for p in sorted(m) if p.startswith(d + '/')) for d in ('vadd', 'vmul'))
    fa, fm = f'tests/corpus/{vadd}', f'tests/corpus/{vmul}'
    ea, em = (roadmap_status.entries()[f] for f in (fa, fm))
    t = programs(roadmap_status.PROGRAMS_HEADER + '\n'
                 f'L3Test.Outer.Inner.inner\tL3Test\tMojoProof.Kernels.vmul.prog\t{fm}\t{m[vmul]}'
                 f'\t{em}\n'
                 f'L3Test.Outer.outer\tL3Test\tL3Test.Outer.p.prog\t{fa}\t{m[vadd]}\t{ea}\n'
                 'L3Test.premise\tL3Test\t-\t-\t-\t-\n'
                 f'L3Test.two\tL3Test\tL3Test.a.prog\t{fa}\t{m[vadd]}\t{ea}\n'
                 f'L3Test.two\tL3Test\tL3Test.b.prog\t{fm}\t{m[vmul]}\t{em}\n'
                 'L3Test.mutant\tL3Test\tL3Test.Outer.q.prog\t-\t-\t-\n'
                 f'L3Test.unlisted\tL3Test\tL3Test.c.prog\ttests/corpus/vadd/none.ll\t{m[vadd]}'
                 f'\t{ea}\n'
                 f'L3Test.forged\tL3Test\tL3Test.d.prog\t{fa}\t{"0" * 64}\t{ea}\n'
                 'L3Test.missing\t-\t-\t-\t-\t-\n')
    want = {'L3Test.Outer.Inner.inner': fm, 'L3Test.Outer.outer': fa}
    bad = [] if theorem_files(sorted(want), t) == want else ['L3Test.Outer']
    for n in ('L3Test.premise', 'L3Test.two', 'L3Test.mutant', 'L3Test.unlisted', 'L3Test.forged',
              'L3Test.missing', 'L3Test.absent'):
        try:
            theorem_files([n], t)
            bad.append(n)
        except AssertionError:
            pass
    mma = 'llvm.nvvm.mma.m16n8k16.row.col.bf16'
    recs = [r for r in instruction_records() if mma in r[2]]
    thm = step_theorem('mma', index(), [mma, 'llvm.nvvm.mma.m8n8k4.row.col.f64'])
    text = open_text('unsupported: mma in a warp cut by its block of threads', (), (), recs, thm)
    if not (recs and recs[0][0] == 'tests/gpu/mma/record.txt' and thm and thm[3] == [mma]
            and '`MojoProof.Sem.Grid.fire_mma` (MojoProof/Sem/TensorCoreWarp.lean:' in text
            and f'tests/gpu/mma/record.txt:{recs[0][1]} ' in text
            and 'not the absence of a semantics' in text and 'L1 needs a semantics' not in text):
        bad.append('the mma card\'s open text')
    rec = (GPU / 'vadd' / 'record.txt').read_text()
    zero = rec.replace('launch: 1 1 1 65', 'launch: 1 1 1 0').replace(
        'n 1 grid 1 block 1: 65 words agree', 'n 1 grid 1 block 1: 0 words agree')
    if 'tests/gpu/vadd/record.txt' not in gpu_records() or zero == rec \
            or gpu_record.problem(zero, ROOT) is None:
        bad.append('the vadd record and its zero-word change')
    real, rwit = programs(), roadmap_status.witnesses()
    unchecked = {n: [(w, '-', q, e) for w, _, q, e in ws] for n, ws in rwit.items()}
    other = {n: [(w, c, q, 'second_entry') for w, c, q, _ in ws] for n, ws in rwit.items()}
    if 'vadd' not in proved_kernels(real, rwit) or 'vadd' in proved_kernels(real, unchecked):
        bad.append('the vadd card with and without the address check')
    if 'vadd' in proved_kernels(real, other):
        bad.append('the vadd card with its witnesses at another kernel of its file')
    fams, ops = families(), importer_ops()[0]
    if not all(fams['warp'].match(n) for n in ('llvm.nvvm.bar.warp.sync', 'llvm.nvvm.vote.all.sync')):
        bad.append('the warp family\'s pattern (two cases)')

    def files_of(used: dict[str, dict[str, int]], kind: str) -> set[str]:
        return {f for k, d in used.items() if k.startswith(kind) for f in d}
    listed = scan_corpus(ops, fams, {fa})
    if fa not in files_of(scan_corpus(ops, fams), 'fam:') or fa in files_of(listed, 'fam:') \
            or fa not in files_of(listed, 'op:'):
        bad.append('the vadd file\'s calls when it is refused')
    for n in bad:
        print(f'self-test: {n} is not what the reader should make of it')
    print('self-test: ' + ('failed' if bad else 'the shadowing program is taken to the inner '
                           'declaration\'s file; the bad rows are refused; the mma card\'s open '
                           'text names the failed test kernel, the theorem of a whole warp and the '
                           'instruction\'s record; the zero-word record fails; the vadd card is '
                           'a proved kernel only with the address check, and not with its '
                           'witnesses moved to another kernel of its file; the warp pattern has '
                           'both cases; a refused file\'s calls are not counted'))
    return 1 if bad else 0


def main() -> int:
    args = sys.argv[1:]
    if args[:1] == ['--verify-quotes'] and len(args) == 3:
        return verify_quotes(args[1], args[2])
    if args == ['--self-test']:
        return self_test()
    if args not in ([], ['--check']):
        print(__doc__)
        return 2
    want = generate()
    have = {str(p.relative_to(AREA)): p.read_text() for p in sorted(AREA.rglob('*.md'))} \
        if AREA.is_dir() else {}
    if args == ['--check']:
        diff = sorted(k for k in set(want) | set(have) if want.get(k) != have.get(k))
        for k in diff:
            print(f'roadmap/llvm-ir/{k} differs from what scripts/roadmap_llvm.py writes')
        return 1 if diff else 0
    for k in sorted(set(have) - set(want)):
        (AREA / k).unlink()
    for k, v in sorted(want.items()):
        (AREA / k).parent.mkdir(parents=True, exist_ok=True)
        (AREA / k).write_text(v)
    print(f'wrote roadmap/llvm-ir/: {len(want) - 1} cards and README.md')
    return 0


if __name__ == '__main__':
    sys.exit(main())
