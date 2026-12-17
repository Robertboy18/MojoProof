module

public import GPUCore.Registry.NVIDIA
public import GPUCore.Registry.AMD
public import GPUCore.Registry.Khronos
public import GPUCore.Registry.Readings

/-!
# Tests of the registry entries

The registry modules `GPUCore.Registry.NVIDIA`, `GPUCore.Registry.AMD` and
`GPUCore.Registry.Khronos` hold 98 entries (the plan asks for at least 40), every one active and
of the tier `stated` or `example` but `CUDA-5.9.3.1-NO-LAUNCH-ORDER`, which is active and denied
(`launchOrder`). `scripts/gpucore_quotes.py check` finds each quote in its pinned text;
these checks are the Lean side: the counts, the statuses and the tiers, by `decide`.
`GPUCore.Registry.Readings` holds the reading entries (`R-MIXED-RAW`), each active, of the tier
`reading` and of the direction `reading`.
-/

public section

namespace GPUCore.Tests.Registry

open GPUCore GPUCore.Registry

/-- Whether the entry `e` is active and its evidence is stated, or stated by an example. -/
def statedActive (e : Entry) : Bool :=
  e.status == .active &&
    match e.ev with
    | .stated _ => true
    | .«example» _ _ => true
    | _ => false

/-- The registry's entries, NVIDIA's, AMD's and Khronos's. -/
def all : List Entry := nvidia ++ amd ++ khronos

example : nvidia.length = 68 ∧ amd.length = 18 ∧ khronos.length = 12 := by decide

example : 40 ≤ all.length := by decide

example : (all.filter (fun e => !statedActive e)).map (·.id) =
    ["CUDA-5.9.3.1-NO-LAUNCH-ORDER"] := by decide

/-- Whether the entry `e` is active and its evidence is denied. -/
def deniedActive (e : Entry) : Bool :=
  e.status == .active &&
    match e.ev with
    | .denied _ => true
    | _ => false

example : deniedActive cuda_no_launch_order = true := by decide

/-- Whether the entry `e` is active, its evidence is a reading, and its direction is `reading`. -/
def readingActive (e : Entry) : Bool :=
  e.status == .active && e.dir == "reading" &&
    match e.ev with
    | .reading _ _ => true
    | _ => false

example : readings.length = 24 ∧ readings.all readingActive = true := by decide

end GPUCore.Tests.Registry
