import Lake
open Lake DSL

/-!
# MojoProof

Machine-checked guarantees for compiled Mojo GPU kernels: the per-kernel LLVM IR that
`mojo build --emit llvm --target-accelerator <arch>` writes, imported into Lean and given a
semantics with floating point through FloatLib.
-/

package MojoProof where
  version := v!"0.1.0"
  description := "Proofs about compiled Mojo GPU kernels (LLVM IR), floats through FloatLib."
  leanOptions := #[
    ⟨`autoImplicit, false⟩,
    ⟨`relaxedAutoImplicit, false⟩]
  testDriver := "mojoproof_test"
  -- No file here has a `module` header, while Mathlib, FloatLib and TorchLean are written for the
  -- module system. Lake 4.37 warns at every such import and replays each module's warnings in
  -- every dependant's job log, which overflows Lake's stack on this tree; this opts out.
  allowNonModules := true

require floatlib from git
  "https://github.com/lean-dojo/FloatLib" @ "main"

require TorchLean from git
  "https://github.com/lean-dojo/TorchLean" @ "main"

-- Keep `mathlib` last so Mathlib's dependency versions win (required by `lake exe cache get`).
require mathlib from git
  "https://github.com/leanprover-community/mathlib4" @ "v4.37.0"

/-- The corpus: an input of the modules that import from it, built before them; as with `sweep`,
a changed or new file makes every module of each library needing it stale. -/
input_dir corpus where
  path := "tests/corpus"

/-- The sweep's kept files and their manifest, which the modules that import from them or read
them need: Lake builds it before them; a changed or new file (not a touch) makes every module of
each library needing it stale. -/
input_dir sweep where
  path := "tests/sweep"

/-- The library: the core (`MojoProof.Core`: definitions and theorems for every machine, with no
front end; its modules import only `MojoProof.Core.*`, `Mathlib.*` and `FloatLib.*`, checked by
MojoProofTest/Core/Imports.lean), the LLVM AST, parser, printer and quotation, the semantics, the
certificate checkers and the block checker, and the spec importers from front ends
(`MojoProof.Import`). -/
@[default_target]
lean_lib MojoProof where
  globs := #[
    .submodules `MojoProof.Core,
    .submodules `MojoProof.LLVM,
    .submodules `MojoProof.Sem,
    .submodules `MojoProof.Util,
    .submodules `MojoProof.Cert,
    .submodules `MojoProof.Float,
    .submodules `MojoProof.Sym,
    .submodules `MojoProof.Tile,
    .submodules `MojoProof.Import,
    .submodules `MojoProof.Bridge]

/-- GPUCore: an abstract parallel machine whose vendor memory models (PTX 9.5, AMD HSA/GFX942, SC)
are contracts, with each contract's laws proved per instance. Every module under GPUCore/, with no
root module; its modules import only Lean core, Mathlib, FloatLib and GPUCore. Contracts quantify
over the operations, `[FloatOps XReal]` included, even where a global instance exists; Mathlib's
`concreteInstances` linter would specialize them to that instance. -/
lean_lib GPUCore where
  roots := #[]
  globs := #[.submodules `GPUCore]
  leanOptions := #[⟨`weak.linter.concreteInstances, false⟩]

/-- GPUCore's tests: litmus tests, negative tests and the release lint, each checked when its
module builds (`lake build GPUCoreTest`). -/
lean_lib GPUCoreTest where
  roots := #[]
  globs := #[.submodules `GPUCoreTest]
  leanOptions := #[⟨`weak.linter.concreteInstances, false⟩, ⟨`warningAsError, true⟩]

/-- The imported kernels (`mojo_import`) and their theorems. -/
@[default_target]
lean_lib MojoProofKernels where
  globs := #[.andSubmodules `MojoProof.Kernels]
  needs := #[corpus, sweep]

/-- A changed file and the manifest row of the file before the change: the digest refusal's
test input. -/
input_dir stale where
  path := "tests/stale"

/-- The footprint tests' IR files, which MojoProofTest imports and reads (`include_str`), as
`sweep`. -/
input_dir foot where
  path := "tests/foot"

/-- The Triton kernels' IR files (tests/triton/gen.py), which MojoProofTest imports, as `foot`. -/
input_dir triton where
  path := "tests/triton"

/-- The test runner and the tests it runs. -/
lean_lib MojoProofTest where
  globs := #[.submodules `MojoProofTest]
  needs := #[corpus, sweep, stale, foot, triton]

/-- The test runner (`lake test`): SHA-256 vectors, refusals, and the corpus round trip. -/
lean_exe mojoproof_test where
  root := `MojoProofTest.Main
