import MojoProof.LLVM.Expand

/-!
# Every form of inline assembly the importer accepts

The table below prints, one line per form, every inline-assembly call the importer accepts: the
forms of `AsmCall` (MojoProof/LLVM/Asm.lean), which `Module.check` accepts and
`MojoProof.Sem.exec` gives no meaning to, and the members of the three families the importer
expands before the semantics (`Module.expandAsm`, MojoProof/LLVM/Expand.lean): Triton's
predicated loads and stores (`PredAsm`, `Func.expandAsm`), the warp reductions (`ReduxAsm`,
`Module.expandRedux`), and the 8-bit float conversions, the approximate `ex2`, `lg2` and
`sqrt` of binary32 and three fences (`CvtAsm`, `Func.expandCvt`). Each line is
tab-separated: the kind, the form's constructor (`repr`), the call's result type
(`Printer.ty`), then its template and constraint string quoted as LLVM writes them in the call
(`Printer.quote`). The table is computed from each kind's `all` list, the list its `ofText?` looks a
call's template and constraints up in, so it lists every accepted form; the `#guard_msgs` block
fails this module's build when a form is added, removed or changed. `scripts/roadmap_llvm.py`
reads the table from this file for the inline-assembly cards of roadmap/llvm-ir/.
-/

namespace MojoProofTest.AsmForms

open MojoProof MojoProof.LLVM

/-- The table's line of a form of kind `kind`, constructor `c`, result type `r` and text `t`. -/
def row (kind c : String) (r : Ty) (t : String × String) : String :=
  "\t".intercalate [kind, c, Printer.ty r, Printer.quote t.1, Printer.quote t.2]

/-- The result type of a call of predicated form `a`: a load's lanes (`PredAsm.valTy`), `void`
for a store. -/
def predRet : PredAsm → Ty
  | .ld n w _ => PredAsm.valTy n w
  | .st .. => .void

/-- The table: every form of the four kinds, in the order of their `all` lists. -/
def table : List String :=
  AsmCall.all.map (fun a => row "AsmCall" (reprStr a) a.ret a.text) ++
  PredAsm.all.map (fun a => row "PredAsm" (reprStr a) (predRet a) a.text) ++
  ReduxAsm.all.map (fun a => row "ReduxAsm" (reprStr a) a.op.ty a.text) ++
  CvtAsm.all.map (fun a => row "CvtAsm" (reprStr a) a.sig.1 a.text)

/--
info: AsmCall	MojoProof.LLVM.AsmCall.cpAsyncCg	void	"cp.async.cg.shared.global [$0], [$1], $2;"	"r,l,n"
AsmCall	MojoProof.LLVM.AsmCall.cpAsyncCgSrc	void	"cp.async.cg.shared.global [$0], [$1], $2, $3;"	"r,l,n,r"
AsmCall	MojoProof.LLVM.AsmCall.mbarTryWait	void	"{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }"	"r,r"
AsmCall	MojoProof.LLVM.AsmCall.mbarTryWaitAcq	void	"{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A            }"	"r,r"
AsmCall	MojoProof.LLVM.AsmCall.mbarTryWaitHint	void	"{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1 , $2;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }"	"r,r,r"
AsmCall	MojoProof.LLVM.AsmCall.mbarArriveExpectTx	void	"{\0A        .reg .pred %p;\0A        .reg .b64 %state;\0A        setp.ne.s32 %p, $2, 0;\0A        @%p mbarrier.arrive.expect_tx.shared::cta.b64 %state, [$0], $1;\0A        }"	"r,r,r"
AsmCall	MojoProof.LLVM.AsmCall.mbarTryWaitTest	i1	"mbarrier.try_wait.parity.shared::cta.b64 $0, [$1], $2;"	"=b,r,r"
PredAsm	MojoProof.LLVM.PredAsm.ld 1 16 (MojoProof.LLVM.PredSrc.zero)	i16	"mov.u16 $0, 0x0;\0A\09@$2 ld.global.b16 { $0 }, [ $1 + 0 ];"	"=c,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 1 16 (MojoProof.LLVM.PredSrc.mov)	i16	"mov.u16 $0, $1;\0A\09@$3 ld.global.b16 { $0 }, [ $2 + 0 ];"	"=c,c,l,b"
PredAsm	MojoProof.LLVM.PredAsm.st 1 16	void	"@$2 st.global.b16 [ $1 + 0 ], { $0 };"	"c,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 1 32 (MojoProof.LLVM.PredSrc.zero)	i32	"mov.u32 $0, 0x0;\0A\09@$2 ld.global.b32 { $0 }, [ $1 + 0 ];"	"=r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 1 32 (MojoProof.LLVM.PredSrc.mov)	i32	"mov.u32 $0, $1;\0A\09@$3 ld.global.b32 { $0 }, [ $2 + 0 ];"	"=r,r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.st 1 32	void	"@$2 st.global.b32 [ $1 + 0 ], { $0 };"	"r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 1 64 (MojoProof.LLVM.PredSrc.zero)	i64	"mov.u64 $0, 0x0;\0A\09@$2 ld.global.b64 { $0 }, [ $1 + 0 ];"	"=l,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 1 64 (MojoProof.LLVM.PredSrc.mov)	i64	"mov.u64 $0, $1;\0A\09@$3 ld.global.b64 { $0 }, [ $2 + 0 ];"	"=l,l,l,b"
PredAsm	MojoProof.LLVM.PredAsm.st 1 64	void	"@$2 st.global.b64 [ $1 + 0 ], { $0 };"	"l,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 2 32 (MojoProof.LLVM.PredSrc.zero)	{ i32, i32 }	"mov.u32 $0, 0x0;\0A\09mov.u32 $1, 0x0;\0A\09@$3 ld.global.v2.b32 { $0, $1 }, [ $2 + 0 ];"	"=r,=r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 2 32 (MojoProof.LLVM.PredSrc.mov)	{ i32, i32 }	"mov.u32 $0, $2;\0A\09mov.u32 $1, $3;\0A\09@$5 ld.global.v2.b32 { $0, $1 }, [ $4 + 0 ];"	"=r,=r,r,r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 2 32 (MojoProof.LLVM.PredSrc.tied)	{ i32, i32 }	"@$5 ld.global.v2.b32 { $0, $1 }, [ $4 + 0 ];"	"=r,=r,0,1,l,b"
PredAsm	MojoProof.LLVM.PredAsm.st 2 32	void	"@$3 st.global.v2.b32 [ $2 + 0 ], { $0, $1 };"	"r,r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 2 64 (MojoProof.LLVM.PredSrc.zero)	{ i64, i64 }	"mov.u64 $0, 0x0;\0A\09mov.u64 $1, 0x0;\0A\09@$3 ld.global.v2.b64 { $0, $1 }, [ $2 + 0 ];"	"=l,=l,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 2 64 (MojoProof.LLVM.PredSrc.mov)	{ i64, i64 }	"mov.u64 $0, $2;\0A\09mov.u64 $1, $3;\0A\09@$5 ld.global.v2.b64 { $0, $1 }, [ $4 + 0 ];"	"=l,=l,l,l,l,b"
PredAsm	MojoProof.LLVM.PredAsm.st 2 64	void	"@$3 st.global.v2.b64 [ $2 + 0 ], { $0, $1 };"	"l,l,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 4 32 (MojoProof.LLVM.PredSrc.zero)	{ i32, i32, i32, i32 }	"mov.u32 $0, 0x0;\0A\09mov.u32 $1, 0x0;\0A\09mov.u32 $2, 0x0;\0A\09mov.u32 $3, 0x0;\0A\09@$5 ld.global.v4.b32 { $0, $1, $2, $3 }, [ $4 + 0 ];"	"=r,=r,=r,=r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 4 32 (MojoProof.LLVM.PredSrc.mov)	{ i32, i32, i32, i32 }	"mov.u32 $0, $4;\0A\09mov.u32 $1, $5;\0A\09mov.u32 $2, $6;\0A\09mov.u32 $3, $7;\0A\09@$9 ld.global.v4.b32 { $0, $1, $2, $3 }, [ $8 + 0 ];"	"=r,=r,=r,=r,r,r,r,r,l,b"
PredAsm	MojoProof.LLVM.PredAsm.ld 4 32 (MojoProof.LLVM.PredSrc.tied)	{ i32, i32, i32, i32 }	"@$9 ld.global.v4.b32 { $0, $1, $2, $3 }, [ $8 + 0 ];"	"=r,=r,=r,=r,0,1,2,3,l,b"
PredAsm	MojoProof.LLVM.PredAsm.st 4 32	void	"@$5 st.global.v4.b32 [ $4 + 0 ], { $0, $1, $2, $3 };"	"r,r,r,r,l,b"
ReduxAsm	{ op := MojoProof.LLVM.Redux.add, ptx := "add.u32", mask := "i" }	i32	"redux.sync.add.u32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.add, ptx := "add.u32", mask := "r" }	i32	"redux.sync.add.u32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.add, ptx := "add.s32", mask := "i" }	i32	"redux.sync.add.s32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.add, ptx := "add.s32", mask := "r" }	i32	"redux.sync.add.s32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.and, ptx := "and.b32", mask := "i" }	i32	"redux.sync.and.b32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.and, ptx := "and.b32", mask := "r" }	i32	"redux.sync.and.b32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.or, ptx := "or.b32", mask := "i" }	i32	"redux.sync.or.b32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.or, ptx := "or.b32", mask := "r" }	i32	"redux.sync.or.b32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.xor, ptx := "xor.b32", mask := "i" }	i32	"redux.sync.xor.b32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.xor, ptx := "xor.b32", mask := "r" }	i32	"redux.sync.xor.b32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax false false, ptx := "min.u32", mask := "i" }	i32	"redux.sync.min.u32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax false false, ptx := "min.u32", mask := "r" }	i32	"redux.sync.min.u32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax false true, ptx := "max.u32", mask := "i" }	i32	"redux.sync.max.u32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax false true, ptx := "max.u32", mask := "r" }	i32	"redux.sync.max.u32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax true false, ptx := "min.s32", mask := "i" }	i32	"redux.sync.min.s32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax true false, ptx := "min.s32", mask := "r" }	i32	"redux.sync.min.s32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax true true, ptx := "max.s32", mask := "i" }	i32	"redux.sync.max.s32 $0, $1, $2;"	"=r,r,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.minmax true true, ptx := "max.s32", mask := "r" }	i32	"redux.sync.max.s32 $0, $1, $2;"	"=r,r,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false false false, ptx := "min.f32", mask := "i" }	float	"redux.sync.min.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false false false, ptx := "min.f32", mask := "r" }	float	"redux.sync.min.f32 $0, $1, $2;"	"=f,f,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false false true, ptx := "min.NaN.f32", mask := "i" }	float	"redux.sync.min.NaN.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false false true, ptx := "min.NaN.f32", mask := "r" }	float	"redux.sync.min.NaN.f32 $0, $1, $2;"	"=f,f,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false true false, ptx := "min.abs.f32", mask := "i" }	float	"redux.sync.min.abs.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false true false, ptx := "min.abs.f32", mask := "r" }	float	"redux.sync.min.abs.f32 $0, $1, $2;"	"=f,f,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false true true, ptx := "min.abs.NaN.f32", mask := "i" }	float	"redux.sync.min.abs.NaN.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax false true true, ptx := "min.abs.NaN.f32", mask := "r" }	float	"redux.sync.min.abs.NaN.f32 $0, $1, $2;"	"=f,f,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true false false, ptx := "max.f32", mask := "i" }	float	"redux.sync.max.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true false false, ptx := "max.f32", mask := "r" }	float	"redux.sync.max.f32 $0, $1, $2;"	"=f,f,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true false true, ptx := "max.NaN.f32", mask := "i" }	float	"redux.sync.max.NaN.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true false true, ptx := "max.NaN.f32", mask := "r" }	float	"redux.sync.max.NaN.f32 $0, $1, $2;"	"=f,f,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true true false, ptx := "max.abs.f32", mask := "i" }	float	"redux.sync.max.abs.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true true false, ptx := "max.abs.f32", mask := "r" }	float	"redux.sync.max.abs.f32 $0, $1, $2;"	"=f,f,r"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true true true, ptx := "max.abs.NaN.f32", mask := "i" }	float	"redux.sync.max.abs.NaN.f32 $0, $1, $2;"	"=f,f,i"
ReduxAsm	{ op := MojoProof.LLVM.Redux.fminmax true true true, ptx := "max.abs.NaN.f32", mask := "r" }	float	"redux.sync.max.abs.NaN.f32 $0, $1, $2;"	"=f,f,r"
CvtAsm	MojoProof.LLVM.CvtAsm.toF16x2 (MojoProof.LLVM.F8.e4m3)	i32	"cvt.rn.f16x2.e4m3x2 $0, $1;"	"=r,h"
CvtAsm	MojoProof.LLVM.CvtAsm.ofF32 (MojoProof.LLVM.F8.e4m3)	i16	"cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;"	"=h,f,f"
CvtAsm	MojoProof.LLVM.CvtAsm.toF16x2 (MojoProof.LLVM.F8.e5m2)	i32	"cvt.rn.f16x2.e5m2x2 $0, $1;"	"=r,h"
CvtAsm	MojoProof.LLVM.CvtAsm.ofF32 (MojoProof.LLVM.F8.e5m2)	i16	"cvt.rn.satfinite.e5m2x2.f32 $0, $1, $2;"	"=h,f,f"
CvtAsm	MojoProof.LLVM.CvtAsm.approx (MojoProof.LLVM.Approx.ex2)	float	"ex2.approx.ftz.f32 $0, $1;"	"=f,f"
CvtAsm	MojoProof.LLVM.CvtAsm.approx (MojoProof.LLVM.Approx.lg2)	float	"lg2.approx.ftz.f32 $0, $1;"	"=f,f"
CvtAsm	MojoProof.LLVM.CvtAsm.approx (MojoProof.LLVM.Approx.sqrt)	float	"sqrt.approx.ftz.f32 $0, $1;"	"=f,f"
CvtAsm	MojoProof.LLVM.CvtAsm.fence (MojoProof.LLVM.PtxFence.tcBefore)	void	"tcgen05.fence::before_thread_sync;"	""
CvtAsm	MojoProof.LLVM.CvtAsm.fence (MojoProof.LLVM.PtxFence.tcAfter)	void	"tcgen05.fence::after_thread_sync;"	""
CvtAsm	MojoProof.LLVM.CvtAsm.fence (MojoProof.LLVM.PtxFence.releaseCta)	void	"fence.release.sync_restrict::shared::cta.cluster;"	""
-/
#guard_msgs in
#eval show IO Unit from do
  for l in table do IO.println l

end MojoProofTest.AsmForms
