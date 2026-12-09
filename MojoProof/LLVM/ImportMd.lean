import MojoProof.LLVM.Parser
import Std.Data.TreeMap

/-!
# Import: the metadata readers

The readers of a module's metadata that the importer (`Module.check`) and the start of every
function the semantics runs (`Func.check`) share, through `Module.mdBad`
(MojoProof/LLVM/Import.lean): the operands of a node at every depth (`MD.leaves`), the index of the
numbered nodes (`MD.index`), the module flags of `!llvm.module.flags` (`MD.flag?`,
`MD.flagValWhy`, `MD.flagRuleWhy`, `MD.flagsWhy`), the entries of `!nvvm.annotations`
(`MD.annot`, which the start's `Func.annots` also reads) and the attachments of a function's
statements (`Inst.loadMdWhy`, `Func.loadMdBad`).

This module is executable code with one theorem: `MD.index_get`, that the index's map looks a
number up to the first node of that number.
-/

namespace MojoProof.LLVM

mutual
  /-- The operands of metadata operand `d` that are no node, at every depth of a node: typed
  values, references `!n` and strings (`!{i32 1, !{!2, !"s"}}` has `i32 1`, `!2` and `!"s"`). -/
  def MD.leaves : MD → List MD
    | .node ops => MD.listLeaves ops
    | .val v => [.val v]
    | .ref n => [.ref n]
    | .str t => [.str t]

  /-- The operands of metadata operands `ds` that are no node, each at every depth
  (`MD.leaves`). -/
  def MD.listLeaves : List MD → List MD
    | [] => []
    | d :: ds => d.leaves ++ MD.listLeaves ds
end

/-- The index of the numbered metadata nodes `ds`, built in one pass, logarithmic per node: the
map from each number to the first node of `ds` that defines it (a `Std.TreeMap`, which every
reference check looks up, `MD.index_get`) and the first number a node defines that an earlier
node of `ds` already defines, or `none`. -/
def MD.index (ds : List (Nat × MD)) : Std.TreeMap Nat MD × Option Nat :=
  ds.foldl (init := ({}, none)) fun (ids, twice) (k, d) =>
    (ids.insertIfNew k d, twice.orElse fun _ => if ids.contains k then some k else none)

/-- **The index's map looks a number up to its first node**, for every list of numbered nodes
`ds` and number `n`: `(MD.index ds).1` maps `n` to the node of the first entry of `ds` numbered
`n`, and to nothing when no entry is. -/
theorem MD.index_get (ds : List (Nat × MD)) (n : Nat) :
    (MD.index ds).1[n]? = (ds.find? (·.1 == n)).map (·.2) := by
  suffices h : ∀ (ids : Std.TreeMap Nat MD) (tw : Option Nat),
      (ds.foldl (fun (p : Std.TreeMap Nat MD × Option Nat) (e : Nat × MD) =>
        (p.1.insertIfNew e.1 e.2, p.2.orElse fun _ => if p.1.contains e.1 then some e.1 else none))
        (ids, tw)).1[n]? = ids[n]?.or ((ds.find? (·.1 == n)).map (·.2)) by
    simpa [MD.index] using h {} none
  induction ds with
  | nil => intro ids tw; simp
  | cons e ds ih =>
    intro ids tw
    obtain ⟨k, d⟩ := e
    rw [List.foldl_cons, ih, Std.TreeMap.getElem?_insertIfNew]
    by_cases hk : k = n
    · subst hk; by_cases hm : k ∈ ids <;> simp [hm]
    · have hk' : (k == n) = false := beq_false_of_ne hk
      simp [hk', hk]

/-- The behavior, identifier and value of the module flag `d`, an operand node of
`!llvm.module.flags`: a node of three operands, an integer constant (a number or
`zeroinitializer`, `Value.intConst`, its value read unsigned at its width, as LLVM's verifier reads
it), a metadata string and one more operand; `none` for any other operand. LangRef, "Module Flags
Metadata": "The llvm.module.flags metadata contains a list of metadata triplets", whose first
element "is a behavior flag", whose second "is a metadata string that is a unique ID", and whose
third "is the value of the flag". -/
def MD.flag? : MD → Option (Int × String × MD)
  | .node [.val (.mk (.int w) b), .str id, v] => b.intConst.map fun b => (b % (2 : Int) ^ w, id, v)
  | _ => none

/-- Why the value `v` of a module flag of behavior `b` is not one LangRef's "Module Flags
Metadata" admits for that behavior, with the nodes `nodes` to resolve a reference `!k` (a node of
the map of `MD.index`), or `none`: a behavior outside 1 (Error) to 8 (Min); for 3 (Require), a
value that is no pair of a metadata string and one more operand ("The value must be a metadata
pair, where the first element of the pair is the ID of the module flag to be restricted"); for 5
(Append) and 6 (AppendUnique), a value that is no node ("which are required to be metadata
nodes"); for 7 (Max), a value that is no integer constant ("which are required to be integers");
for 8 (Min), a value that is no integer constant non-negative at its width ("which are required
to be non-negative integers"). An integer constant is a number or `zeroinitializer` at an integer
type (`Value.intConst`; LangRef, "Complex Constants": `zeroinitializer` is the zero of its type).
The behaviors 1, 2 and 4 take any value. -/
def MD.flagValWhy (nodes : Std.TreeMap Nat MD) (b : Int) (v : MD) : Option String :=
  let ops : MD → Option (List MD) := fun
    | .node ds => some ds
    | .ref k => match nodes[k]? with
      | some (.node ds) => some ds
      | _ => none
    | _ => none
  let noInt := fun (nm r : String) => some s!"the behavior {b} ({nm}) and a value that is no \
    integer constant (\"which are required to be {r}\")"
  if b < 1 || 8 < b then
    some s!"the behavior {b}, which is none of LangRef's behaviors 1 (Error) to 8 (Min)"
  else if b == 3 then
    if ops v matches some [.str _, _] then none
    else some "the behavior 3 (Require) and a value that is no metadata pair of a metadata string \
      and a value (\"The value must be a metadata pair\")"
  else if b == 5 || b == 6 then
    if (ops v).isSome then none
    else some s!"the behavior {b} (Append or AppendUnique) and a value that is no metadata node \
      (\"which are required to be metadata nodes\")"
  else if b == 7 then
    match v with
    | .val (.mk (.int _) c) => if c.intConst.isSome then none else noInt "Max" "integers"
    | _ => noInt "Max" "integers"
  else if b == 8 then
    match v with
    | .val (.mk (.int w) c) => match c.intConst with
      | some c =>
        if c % (2 : Int) ^ w < (2 : Int) ^ (w - 1) then none
        else some s!"the behavior 8 (Min) and the negative i{w} value {c} (\"which are required \
          to be non-negative integers\")"
      | none => noInt "Min" "non-negative integers"
    | _ => noInt "Min" "non-negative integers"
  else none

/-- The value rule LangRef gives a module flag identifier it reserves: the behavior the flag must
use, when LangRef names one, the width of its integer value, when LangRef names one, the values
it admits, integer constants among `ints` (read unsigned at their width, `Value.intConst`) and
metadata strings among `strs`, and the admitted strings among `unsup` whose meaning the semantics
does not model (unsupported). -/
structure MD.FlagRule where
  /-- A rule from its behavior, width, admitted values and unmodelled values. -/
  mk ::
  /-- The behavior LangRef gives the flag, or `none` when it names none. -/
  beh : Option Int
  /-- The width of the flag's integer value, or `none` when LangRef names none. -/
  width : Option Nat
  /-- The integer values LangRef admits. -/
  ints : List Int
  /-- The metadata string values LangRef admits. -/
  strs : List String
  /-- The admitted metadata string values whose meaning the semantics does not model. -/
  unsup : List String

/-- The module flag identifiers the corpus carries whose flag the semantics reads no rule of,
each passing at any behavior and value: "Debug Info Version" (the corpus's
`!{i32 2, !"Debug Info Version", i32 3}`), which LangRef does not name; the semantics reads no
debug information, so the flag changes no run. -/
def MD.flagsRead : List String := ["Debug Info Version"]

/-- The module flag identifiers LangRef reserves ("Module Flags Metadata" and the sections after
it), each with its value rule (`MD.FlagRule`), or `none` for one whose rule this library does not
check. Checked: "ms-hotpatch" ("Microsoft Hotpatch Module Flag": "an i32 integer, either 0 or 1",
"the Min merge behavior"); "frame-pointer" and "uwtable" ("Synthesized Functions Module Flags
Metadata": "Max. The value can be 0, 1, or 2"); "cfguard" and "cfguard-mechanism" ("Windows
Control Flow Guard Metadata": 0, 1 or 2, and "Using two different values for the same flag will
raise a warning when linking", the behavior 2, Warning); "float-abi" ("soft" or "hard"),
"thread-model" ("posix" or "single"; "single", "the module runs in a known single-threaded
environment, so atomic operations may be lowered to their non-atomic equivalents", is unsupported:
the semantics runs every thread of a launch), "exception-model" ("none", "dwarf", "sjlj", "arm",
"wineh", "wasm" or "emscripten") and "long-double-type" ("float", "double", "fp128", "x86_fp80" or
"ppc_fp128"), each a string of "the error merge behavior" (their sections). Not checked, so
unsupported: the Objective-C flags, whose value sets LangRef enumerates ("Objective-C Version" 1
or 2, "Objective-C Image Info Version" 0, "Objective-C Image Info Section" one string for each
version, "Objective-C Garbage Collection" 0 or 2, "Objective-C GC Only" 6) and some of which read
another flag (the section by the version; "GC Only" requires "Garbage Collection" 2), the rules
that read the target ("target-abi") or allow no finite set ("wchar_size", "min_enum_size",
"debugger-tuning", "override-stack-alignment", "function_return_thunk_extern",
"require-logical-pointer"), and "MaxTLSAlign" ("Global Variables": it "limits the alignment to
the given value" of thread-local variables, which the semantics does not model). -/
def MD.flagRules : List (String × Option MD.FlagRule) :=
  [("ms-hotpatch", some ⟨some 8, some 32, [0, 1], [], []⟩),
   ("frame-pointer", some ⟨some 7, none, [0, 1, 2], [], []⟩),
   ("uwtable", some ⟨some 7, none, [0, 1, 2], [], []⟩),
   ("cfguard", some ⟨some 2, none, [0, 1, 2], [], []⟩),
   ("cfguard-mechanism", some ⟨some 2, none, [0, 1, 2], [], []⟩),
   ("float-abi", some ⟨some 1, none, [], ["soft", "hard"], []⟩),
   ("thread-model", some ⟨some 1, none, [], ["posix", "single"], ["single"]⟩),
   ("exception-model", some ⟨some 1, none, [],
     ["none", "dwarf", "sjlj", "arm", "wineh", "wasm", "emscripten"], []⟩),
   ("long-double-type", some ⟨some 1, none, [], ["float", "double", "fp128", "x86_fp80",
     "ppc_fp128"], []⟩),
   ("Objective-C Version", none), ("Objective-C Image Info Version", none),
   ("Objective-C Image Info Section", none), ("Objective-C Garbage Collection", none),
   ("Objective-C GC Only", none), ("wchar_size", none), ("min_enum_size", none),
   ("target-abi", none), ("debugger-tuning", none), ("override-stack-alignment", none),
   ("function_return_thunk_extern", none), ("require-logical-pointer", none),
   ("MaxTLSAlign", none)]

/-- Why the module flag `at_` (its words) of behavior `b`, identifier `id` and value `v` is not
one this library admits, or `none`. The identifiers form a closed list: one of `MD.flagsRead`
passes; for one of `MD.flagRules` with a rule, a behavior other than the rule's, or a value that
is neither an integer constant of the rule's width among its integers nor a metadata string among
its strings, is not well formed, and a string among its unmodelled values is unsupported; one of
`MD.flagRules` whose rule this library does not check is unsupported; every other identifier is
unsupported. -/
def MD.flagRuleWhy (at_ id : String) (b : Int) (v : MD) : Option String :=
  if MD.flagsRead.contains id then none
  else match MD.flagRules.lookup id with
  | none => some s!"unsupported: {at_} has the identifier !\"{id}\", which this library does not \
      read (it reads the module flags whose LangRef value rule it checks and \
      !\"Debug Info Version\")"
  | some none => some s!"unsupported: {at_} has the identifier !\"{id}\", which LangRef \
      (\"Module Flags Metadata\" and the sections after it) reserves for a module flag whose \
      value rule this library does not check"
  | some (some r) =>
    let ok := match v with
      | .val (.mk (.int w) c) => r.width.all (· == w) &&
        c.intConst.any fun k => r.ints.contains (k % (2 : Int) ^ w)
      | .str s => r.strs.contains s
      | _ => false
    if r.beh.any (· != b) then
      some s!"not well formed: {at_} has the identifier !\"{id}\" and the behavior {b}, where \
        LangRef gives this module flag the behavior {r.beh.getD 0}"
    else if ok then
      match v with
      | .str s => if r.unsup.contains s then
          some s!"unsupported: {at_} has the identifier !\"{id}\" and the value !\"{s}\", which \
            LangRef admits for this module flag and whose meaning the semantics does not model"
        else none
      | _ => none
    else
      let vals := if r.strs.isEmpty then
          s!"an integer constant{(r.width.map (s!" of type i{·}")).getD ""} among {r.ints}"
        else s!"a metadata string among {r.strs}"
      some s!"not well formed: {at_} has the identifier !\"{id}\" and a value other than \
        {vals}, the values LangRef gives this module flag"

/-- Why the operands `ns` of the named metadata `!llvm.module.flags`, node numbers looked up in
`nodes` (the map of `MD.index`), are not module flags LangRef's "Module Flags Metadata" allows,
or are module flags this library does not check, or `none`, the first in order: an operand that
is no triplet of a behavior, a metadata string and a value (`MD.flag?`; a number no node defines
is the reference check's, `Module.mdBad`), a value its behavior does not allow (`MD.flagValWhy`),
a flag of behavior 3 (Require), unsupported (its requirement, "that another module flag be present
and have a specified value after linking", is not checked), an identifier outside the closed list
or its value rule broken or not checked (`MD.flagRuleWhy`), or an identifier that two flags carry
("Each module may only have one flag entry for each unique ID (not including entries with the
Require behavior)"; LLVM's verifier: "module flag identifiers must be unique (or of 'require'
type)"). -/
def MD.flagsWhy (nodes : Std.TreeMap Nat MD) (ns : List Nat) : Option String :=
  let flags := ns.filterMap fun n => (nodes[n]?).map fun d => (n, d.flag?)
  (flags.findSome? fun (n, f) =>
    let at_ := s!"the module flag !{n} (an operand of !llvm.module.flags)"
    match f with
    | none => some s!"not well formed: {at_} is no triplet of a behavior (an integer constant), a \
        metadata string and a value, where LangRef (\"Module Flags Metadata\") says \"The \
        llvm.module.flags metadata contains a list of metadata triplets\""
    | some (b, id, v) => ((MD.flagValWhy nodes b v).map fun e => s!"not well formed: {at_} has \
        {e}, LangRef (\"Module Flags Metadata\")") <|>
      (if b == 3 then some s!"unsupported: {at_} has the behavior 3 (Require), whose requirement \
        (LangRef, \"Module Flags Metadata\": \"Adds a requirement that another module flag be \
        present and have a specified value after linking is performed\") this library does not \
        check" else none) <|>
      MD.flagRuleWhy at_ id b v) <|>
  (firstDup (flags.filterMap fun (_, f) => f.map fun (_, id, _) => id)).map fun id =>
    s!"not well formed: two module flags of !llvm.module.flags have the identifier !\"{id}\", \
      where LangRef (\"Module Flags Metadata\") says \"Each module may only have one flag entry \
      for each unique ID (not including entries with the Require behavior)\""

/-- The keys of `!nvvm.annotations` this library reads, each on a `ptx_kernel` definition only
(`MD.namedWhy`): `kernel`, the entry marker (`ptx_kernel` already makes the function a kernel),
and the extents of `maxntid` and `reqntid` (PTX ISA 9.5, sections 11.5.2 and 11.5.3;
`Func.checkLaunch`). Every other key is unsupported, such as `minctasm`, `maxnreg`,
`maxclusterrank`, `cluster_max_blocks`, `cluster_dim_x` and `grid_constant`: the semantics does
not model them. -/
def MD.annotKeys : List String :=
  ["kernel", "maxntidx", "maxntidy", "maxntidz", "reqntidx", "reqntidy", "reqntidz"]

/-- The key and value pairs of the operands `ops` of the `!nvvm.annotations` entry `at_` (its
words) after its global, or why they are not ones this library reads: each a metadata string of
`MD.annotKeys` and an integer constant of type `i32` (a number or `zeroinitializer`,
`Value.intConst`), read unsigned at 32 bits, as LLVM reads it (`llvm-as` gives
`!{ptr @k, !"maxntidx", i32 4294967297}` the limit 1 and `i32 -1` the limit 4294967295). A key
outside `MD.annotKeys`, or a value of another form or type (`i64 32`), is unsupported; a key with
no value, or an operand where a key is due that is no metadata string, is not well formed (LLVM's
reader takes the operands two by two, a key string and its value). -/
def MD.annotPairs (at_ : String) : List MD → Except String (List (String × Nat))
  | [] => .ok []
  | .str k :: ops =>
    if !MD.annotKeys.contains k then
      .error s!"unsupported: {at_} has the key {k}, which this library does not read (it reads \
        {MD.annotKeys})"
    else match ops with
    | .val (.mk (.int 32) c) :: ops => match c.intConst with
      | some v => (MD.annotPairs at_ ops).map ((k, (v % (2 : Int) ^ 32).toNat) :: ·)
      | none => .error s!"unsupported: {at_} has the key {k} and a value of another form than \
          an integer constant of type i32"
    | [] => .error s!"not well formed: {at_} has the key {k} and no value"
    | _ :: _ => .error s!"unsupported: {at_} has the key {k} and a value of another form than an \
        integer constant of type i32"
  | _ :: _ => .error s!"not well formed: {at_} has an operand that is no metadata string where a \
      key is due"

/-- The global and the key and value pairs (`MD.annotPairs`) of the `!nvvm.annotations` entry
`d`, the node `!n`, or why it is not one this library reads: a node whose first operand is a
global (`!{ptr @k, !"key", i32 v, ...}`, NVVM's legacy form of kernel properties, which `nvptx`
still reads); an entry of another form is unsupported. The importer and the start read every
entry by this one definition (`MD.namedWhy`, which also refuses an entry whose global is no
`ptx_kernel` definition, and `Func.annots`). -/
def MD.annot (n : Nat) : MD → Except String (String × List (String × Nat))
  | .node (.val (.mk _ (.glob g)) :: ops) =>
    (MD.annotPairs s!"the !nvvm.annotations entry !{n} on @{g}" ops).map (g, ·)
  | _ => .error s!"unsupported: the !nvvm.annotations entry !{n} of another form than a node of a \
      global and key and value pairs"

/-- The keys of the `!nvvm.annotations` entries on the global `@g` that `MD.annot` reads, in
order, of the entries `ns`, node numbers looked up in `nodes` (the map of `MD.index`). -/
def MD.annotKeysOn (nodes : Std.TreeMap Nat MD) (ns : List Nat) (g : String) : List String :=
  ns.flatMap fun n => match (nodes[n]?).map (MD.annot n) with
    | some (.ok (h, ps)) => if h == g then ps.map (·.1) else []
    | _ => []

/-- Why the launch limits of the kernel `@g` are not ones this library reads, or `none`, where
`keys` are the keys of the `!nvvm.annotations` entries on `@g` (`MD.annotKeysOn`) and `attrs` the
names of its string function attributes: a key twice, in one entry or two, is unsupported (LLVM's
readers take different values of it: `llc` 15 the first, `llvm-as` 24, which turns the entries
into the attributes `"nvvm.maxntid"` and `"nvvm.reqntid"`, the last; the launch check reads one,
`Func.checkLaunch`), and so is the attribute `"nvvm.maxntid"` or `"nvvm.reqntid"` twice (`llvm-as`
24 keeps the last value of a repeated string attribute, `Func.strAttr` reads the first); so is
`reqntid` (a key `reqntidx`, `reqntidy` or `reqntidz`, or the attribute
`"nvvm.reqntid"`) with `maxntid` (a key `maxntidx`, `maxntidy` or `maxntidz`, or the attribute
`"nvvm.maxntid"`), in any entries: PTX ISA 9.5, section 11.5.3, `.reqntid`, Notes: "The .reqntid
directive cannot be used in conjunction with the .maxntid directive" (`ptxas` refuses the
module: "Conflicting directives"). -/
def MD.limitsWhy (g : String) (keys attrs : List String) : Option String :=
  let has (p : String) := keys.any (p.toList.isPrefixOf ·.toList) || attrs.contains ("nvvm." ++ p)
  ((keys.find? fun k => keys.count k > 1).map fun k => s!"unsupported: the !nvvm.annotations \
    entries on @{g} give the key {k} twice, of which LLVM's readers take different ones (llc 15 \
    the first, llvm-as 24 the last); this library reads one value of a key") <|>
  ((["nvvm.maxntid", "nvvm.reqntid"].find? fun k => attrs.count k > 1).map fun k =>
    s!"unsupported: two \"{k}\" attributes of @{g}, of which llvm-as 24 keeps the last value \
      and this library reads the first") <|>
  if has "reqntid" && has "maxntid" then
    some s!"unsupported: @{g} has both launch limits, reqntid and maxntid (its !nvvm.annotations \
      keys {keys}, its attributes {attrs.filter (["nvvm.maxntid", "nvvm.reqntid"].contains ·)}), \
      where PTX ISA 9.5 (section 11.5.3, .reqntid) says \"The .reqntid directive cannot be used \
      in conjunction with the .maxntid directive\""
  else none

/-- Why the operands `ns` of the named metadata `!r`, node numbers looked up in `nodes` (the map
of `MD.index`), are not ones this library admits, or `none`, where `kernel g` says whether the
global `@g` names a `ptx_kernel` definition of the module: for `!llvm.module.flags`, its module
flags (`MD.flagsWhy`); for `!nvvm.annotations`, the first entry `MD.annot` does not read (a
number no node defines is the reference check's, `Module.mdBad`), or whose global is no such
definition, which is unsupported: every key `MD.annot` reads is a property of a kernel (PTX ISA
9.5, sections 11.3.1, 11.5.2 and 11.5.3: `.entry`, `.maxntid`, `.reqntid`), and this library does
not read the key `kernel` as making a function a kernel (`llvm-as` 24 gives a function of the
default calling convention annotated `kernel` the `ptx_kernel` one, an entry its other checks
would have to see as one: `Func.entryBad`, `Func.convBad`); then the first global whose keys over
all the entries `MD.limitsWhy` refuses (a key twice, or `reqntid` with `maxntid`), whichever
kernel a launch starts (the importer adds the kernel's attributes, `Module.check`); any other name
of the prefix `llvm.`
(LangRef gives such names meanings: "'llvm.raw.sections' Named Metadata", "Automatic Linker Flags
Named Metadata", "'llvm.errno.tbaa' Named Metadata", "Embedded Objects Names Metadata",
"Dependent Libs Named Metadata") is unsupported, as this library checks none of their rules;
every other name passes (the semantics reads no other name). -/
def MD.namedWhy (nodes : Std.TreeMap Nat MD) (kernel : String → Bool) (r : String)
    (ns : List Nat) : Option String :=
  if r == "llvm.module.flags" then MD.flagsWhy nodes ns
  else if r == "nvvm.annotations" then
    (ns.findSome? fun n => (nodes[n]?).bind fun d => match MD.annot n d with
      | .ok (g, _) => if kernel g then none else
        some s!"unsupported: the !nvvm.annotations entry !{n} on @{g}, which is no ptx_kernel \
          definition of this module: this library reads the keys of an entry as properties of a \
          kernel (PTX ISA 9.5, sections 11.3.1, 11.5.2 and 11.5.3: .entry, .maxntid, .reqntid), \
          and does not read the key kernel as making a function a kernel (a kernel is written \
          define ptx_kernel)"
      | .error e => some e) <|>
    ns.findSome? fun n => match (nodes[n]?).map (MD.annot n) with
      | some (.ok (g, _)) => MD.limitsWhy g (MD.annotKeysOn nodes ns g) []
      | _ => none
  else if "llvm.".toList.isPrefixOf r.toList then
    some s!"unsupported: the named metadata !{r}, a name of the prefix 'llvm.' whose rules \
      (LangRef, \"Named Metadata\" and the sections after \"Module Flags Metadata\") this library \
      does not check"
  else none

/-- The metadata attachment kinds this library reads: `!invariant.load` and `!noundef`, each on a
`load` of any type (LangRef, "'load' Instruction", Arguments, restricts neither by the loaded
type; `exec`'s `load` reads both). Every other kind, LangRef's (`!range`, `!nonnull`, `!tbaa`,
`!alias.scope`, `!noalias`, `!llvm.loop`, ...) or one LangRef does not name, is refused as
unsupported wherever it is attached (`Inst.loadMdWhy`). -/
def MD.readKinds : List String := ["invariant.load", "noundef"]

/-- Why instruction `i` cannot carry the attachment `!k`, which statement `at_` (its words)
carries, or `none` for `!invariant.load` or `!noundef` on a `load`: a kind outside
`MD.readKinds`, on any instruction, is unsupported; `!invariant.load` on a call is unsupported
("'invariant.load' Metadata" also allows it on "intrinsic calls that only read memory", which this
library does not read), and so is `!noundef` on a `phi` (LangRef, "'phi' Instruction", allows
`!noundef !<empty_node>` there; this library does not read it); either on any other instruction
is not well formed (LangRef gives both to the "'load' Instruction"; LLVM's verifier: "noundef
applies only to load instructions"). -/
def Inst.loadMdWhy (k at_ : String) : Inst → Option String
  | i => if !MD.readKinds.contains k then
      some s!"unsupported: {at_}, a metadata kind this library does not read (it reads \
        !invariant.load and !noundef on a load only)"
    else match i with
    | .load .. => none
    | .call .. => some <| if k == "invariant.load" then
        s!"unsupported: {at_} on a call, where this library reads !invariant.load on loads only \
          (LangRef also allows it on \"intrinsic calls that only read memory\")"
      else s!"not well formed: {at_} on a call, where LangRef gives the !{k} metadata to the \
        \"'load' Instruction\""
    | .phi .. => some <| if k == "noundef" then
        s!"unsupported: {at_} on a phi, which LangRef allows (\"'phi' Instruction\") and this \
          library does not read (it reads !noundef on a load only)"
      else s!"not well formed: {at_} on a phi, where LangRef gives the !{k} metadata to the \
        \"'load' Instruction\""
    | _ => some s!"not well formed: {at_} on an instruction other than a load, where LangRef \
        gives the !{k} metadata to the \"'load' Instruction\""

/-- Why a statement of function `fn` carries metadata attachments LLVM refuses or this library
does not read, by the nodes `nodes` (the map of `MD.index`), the first in block order, or `none`:
two attachments of one kind (LangRef, "Metadata": "Instructions may not have multiple metadata
attachments with the same identifier"); an attachment `!k !n` of any kind whose number `n` the map
does not hold (LLVM's parser: "use of undefined metadata"; a later node passes); an attachment
`Inst.loadMdWhy` refuses at its instruction (every kind but `!invariant.load` and `!noundef` on a
`load`); or an `!invariant.load` or `!noundef` attachment on a `load` whose node is not the empty
node `!{}`: LangRef ("'load' Instruction", Arguments): "The optional !invariant.load metadata must
reference a single metadata name <empty_node> corresponding to a metadata node with no entries",
and the same of "The optional !noundef metadata". The importer (`Module.check`) and the start of
every function the semantics runs (`Func.check`) refuse such a function by this one definition,
through `Module.mdBad`, so every attachment of a function the semantics runs is `!invariant.load`
or `!noundef` on a load and names the empty node (`Func.loadMd_empty`), and the step applies
either promise (`exec`'s `load`, which reads the attachment by its name) only there. -/
def Func.loadMdBad (nodes : Std.TreeMap Nat MD) (fn : Func) : Option String :=
  fn.blocks.toList.findSome? fun b => b.stmts.toList.findSome? fun st =>
    let at_ := s!"a statement of '@{fn.name}' (block '%{fn.names.getD b.label ""}')"
    ((firstDup (st.md.map (·.1))).map fun k => s!"not well formed: {at_} carries two !{k} \
      attachments, where LangRef (\"Metadata\") says \"Instructions may not have multiple \
      metadata attachments with the same identifier\"") <|>
    st.md.findSome? fun (k, n) =>
      let at_ := s!"{at_} carries !{k} !{n}"
      match nodes[n]? with
      | none => some s!"not well formed: {at_}, which no metadata node defines (LLVM's parser: \
          \"use of undefined metadata\")"
      | some d =>
        (st.inst.loadMdWhy k at_).orElse fun _ =>
          if d matches .node [] then none
          else some s!"not well formed: {at_}, whose node is missing or not empty, where LangRef \
            (\"'load' Instruction\") says the !{k} metadata \"must reference a single metadata \
            name <empty_node>\" of a node with no entries"

end MojoProof.LLVM
