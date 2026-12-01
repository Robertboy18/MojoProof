"""The self-test's checks of keep's crediting rules and of the keep and corpus steps
(scripts/safe_sweep_test.py's `self_test` runs them, in its order, with the other modules'):
`universe_fn`, `ambiguous`, `module_defs` and `name_templates` on their cases, then keep's
ambiguous.tsv, `@__name` credits, recorded paths, generations and the corpus step on states in
the self-test's temporary directory, and keep's cut names against a module file."""
from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)


def part_names(env: dict) -> dict:
    """Checks `universe_fn` (exact, longest, cut names), `ambiguous`, `module_defs` and
    `name_templates` (a part of `self_test`: see safe_sweep_test.py)."""
    check = env['check']
    names =['gemv_kernel', 'gemv_kernel_vector', 'vector_addition', 'k']
    rows = [('a.mojo', n) for n in names]
    check('universe_fn exact', universe_fn('vector_addition', rows), 'vector_addition')
    check('universe_fn longest', universe_fn('gemv_kernel_vector_float32_7', rows),
          'gemv_kernel_vector')
    check('universe_fn prefix needs _', universe_fn('gemv_kernelx', rows), None)
    # names the compiler cut short, from the sweep's kept files (one each of the seven functions
    # mapped this way), and refused ones: two functions of the module begin with the cut part
    # (real names), the module is not the function's, or nothing is left of the function's name;
    # each module defining its listed functions only (`defs`)
    src = 'max/kernels/src/'
    cut = [(src + 'nn/routed_rows_finalize.mojo', '_routed_rows_finalize'),
           (src + 'nn/moe.mojo', '_moe_histogram_kernel'),
           (src + 'nn/indexer_k_store.mojo', '_indexer_k_store'),
           (src + 'nn/moe_indices_packed.mojo', '_moe_indices_packed'),
           (src + 'kv_cache/mixed_step_split.mojo', '_rebase_row_offsets_kernel'),
           (src + 'internal_utils/_utils.mojo', 'init_vector_gpu'),
           (src + 'nn/attention/gpu/mla.mojo', 'set_buffer_lengths_to_zero'),
           (src + 'state_space/causal_conv1d.mojo', 'causal_conv1d_update_gpu'),
           (src + 'state_space/causal_conv1d.mojo', 'causal_conv1d_update_gpu_functional'),
           (src + 'nn/moe_indices_packed.mojo', '_moe_route')] + rows
    defs = {p: {n for q, n in cut if q == p} for p, _ in cut}
    check('universe_fn: names cut short', [universe_fn(k, cut, defs) for k in (
        'nn_routed_rows_finalize__route6A6A6A6A_0a163a8c27a43cc8',
        'nn_moe__moe_histogram_kernel6A6A_6c1b1a1ad62a8e5e',
        'nn_indexer_k_store__indexer_k_6A6A_0d3d01a6f7e1c2a3',
        'nn_moe_indices_packed__moe_ind6A6A_7b61b7c3e3d2b5d1',
        'kv_cache_mixed_step_split__reb6A6A_8d6a9b0f0b6e4a62',
        'internal_utils__utils_init_vec6A6A_3a6f8c1d2e4b5a69',
        'nn_attention_gpu_mla_set_buf6A6A6A_1f2e3d4c5b6a7980',
        'state_space_causal_conv1d_caus6A6A6A6A_20415cc4e32bd269',
        'nn_moe_indices_packed__moe_6A6A_7b61b7c3e3d2b5d1',
        'nn_moe__moe_ind6A6A_7b61b7c3e3d2b5d1',
        'nn_moe_6A6A_7b61b7c3e3d2b5d1')],
          ['_routed_rows_finalize', '_moe_histogram_kernel', '_indexer_k_store',
           '_moe_indices_packed', '_rebase_row_offsets_kernel', 'init_vector_gpu',
           'set_buffer_lengths_to_zero', None, None, None, None])
    # against all the functions of the module, not the universe's only: the real kernels of
    # internal_utils/_utils.mojo, whose cut parts `_init_bl` and `init_vec` begin the launched
    # `_init_block_scaled_scales_gpu` and `init_vector_gpu` and the host functions
    # `_init_block_scaled_scales_launch` and `init_vector_launch` the module also defines: none;
    # the control, the module defining the launched ones only; a name with no terminal hash (the
    # shape of the real `test_launch_dims_noop6A6AoApA`, not cut), a module with no file, and the
    # one function beginning so not a universe function (`random_fill`): none
    utils = src + 'internal_utils/_utils.mojo'
    ufs = [(utils, '_init_block_scaled_scales_gpu'), (utils, 'init_vector_gpu')]
    real = ('internal_utils__utils__init_bl6A6A6A6A_35252bd533799950',
            'internal_utils__utils_init_vec6A6A6A6A_70eb9d040aeb37d2')
    both = {utils: {'_init_block_scaled_scales_gpu', '_init_block_scaled_scales_launch',
                    'init_vector_gpu', 'init_vector_launch', 'random_fill'}}
    only = {utils: {n for _, n in ufs}}
    check('universe_fn: a cut name against the module\'s functions',
          [[universe_fn(k, ufs, d) for k in real] for d in (both, only)]
          + [universe_fn('internal_utils__utils_init_vec6A6AoApA', ufs, only),
             universe_fn(real[1], ufs, {}), universe_fn(real[1], ufs),
             universe_fn('internal_utils__utils_random6A6A6A6A_70eb9d040aeb37d2', ufs, both)],
          [[None, None], ['_init_block_scaled_scales_gpu', 'init_vector_gpu'], None, None, None,
           None])
    # the same names by `ambiguous`: each real kernel may specialize the launched function its
    # cut part begins, the host function beginning so too (uncredited); none against the control
    # module (credited), for the one function beginning so not a universe function, for two
    # such functions and no universe one, and for a name a universe function's name begins
    check('ambiguous: the real cut names, the controls',
          [[ambiguous(k, ufs, d) for k in real] for d in (both, only)]
          + [ambiguous('internal_utils__utils_random6A6A6A6A_70eb9d040aeb37d2', ufs, d)
             for d in (both, {utils: both[utils] | {'random_other'}})]
          + [ambiguous('init_vector_gpu_6A6A6A6A_70eb9d040aeb37d2', ufs, both)],
          [[[(utils, '_init_block_scaled_scales_gpu')], [(utils, 'init_vector_gpu')]], [[], []],
           [], [], []])
    # a name the compiler cut in the function's parameters, past the end of its name: the real
    # `_moe_scatter_kernel` kernels of the moe tests and `top_k_gpu`'s of the custom-op
    # benchmarks, the longest of the names that, followed by `_`, begin the cut part (`top_k` and
    # `top_k_gpu` both do, `top_k_gpu_S` does not); none when another of the module's functions
    # begins with the cut part too (both ambiguous), and none for a name not cut (a template's
    # `moe_finalize_...`, which ends in no 16-digit hash)
    moe, tk = src + 'nn/moe.mojo', 'max/examples/custom_ops/kernels/top_k.mojo'
    scat = 'nn_moe__moe_scatter_kernel_D6A6A6A6AcB6A6A_5822a0815f01a96c'
    after = [(moe, '_moe_scatter_kernel'), (moe, '_moe_scatter_kernel_D2'), (tk, 'top_k_gpu'),
             (moe, 'finalize')]
    check('universe_fn: a name cut after the function\'s name',
          [universe_fn(scat, after[:1], {moe: {'_moe_scatter_kernel', '_moe_histogram_kernel'}}),
           universe_fn('kernels_top_k_top_k_gpu_SIMD6A6A6A6AcB6A6A_a6f342ab220bf04b', after,
                       {tk: {'top_k', 'top_k_gpu', 'top_k_gpu_S'}}),
           universe_fn(scat, after[:2], {moe: {n for _, n in after[:2]}}),
           ambiguous(scat, after[:2], {moe: {n for _, n in after[:2]}}),
           universe_fn('moe_finalize_r2_w1_b256_gs_False_24388423', after, {moe: {'finalize'}})],
          ['_moe_scatter_kernel', 'top_k_gpu', None, after[:2], None])
    with tempfile.TemporaryDirectory() as d:
        lib, root = pathlib.Path(d) / 'lib', pathlib.Path(d) / 'root'
        for t, q in ((lib, utils), (root, 'max/examples/e.mojo'), (root, utils + '.x')):
            (t / q).parent.mkdir(parents=True, exist_ok=True)
            (t / q).write_text('def init_vector_gpu():\n    pass\n\n'
                               '# def init_vector_launch():\nfn f[](x: Int):\n    pass\n')
        check('module_defs: the library for its paths, else the root',
              [module_defs(root, lib, {utils, 'max/examples/e.mojo', 'max/examples/none.mojo'}),
               module_defs(root, None, {utils})],
              [{utils: {'init_vector_gpu', 'f'}, 'max/examples/e.mojo': {'init_vector_gpu', 'f'}},
               {}])
    # the names a function gives its kernels (`name_templates`, its `@__name` decorator): the
    # real `_arg_nonzero_offsets_kernel`'s template, crediting its emitted name; of two templates
    # matching a name, the one with more literal characters (`histsel_topk_bounded_{dtype}`); two
    # with as many: none, both in `ambiguous`; the controls: a commented decorator, a name ending
    # in a 16-digit hash (not one a template gives), a function not in the universe, no templates
    named = ('@__name(t"arg_nonzero_gpu_offsets_{BLOCK_SIZE}")\n'
             'def _arg_nonzero_offsets_kernel[\n    BLOCK_SIZE: Int,\n]():\n    pass\n\n'
             '@always_inline\n@__name(t"histsel_topk_{dtype}")\n'
             'def _histsel_topk_kernel[dtype: DType]():\n    pass\n\n'
             '@__name(t"histsel_topk_bounded_{dtype}")\n'
             'def _histsel_topk_bounded_kernel[dtype: DType]():\n    pass\n\n'
             '# @__name("plain")\ndef plain():\n    pass\n\n'
             '@__name(t"twin_{x}")\ndef twin_a[x: Int]():\n    pass\n\n'
             '@__name(t"twin_{y}")\ndef twin_b[y: Int]():\n    pass\n\n'
             '@__name("other_k")\ndef other():\n    pass\n')
    nf = src + 'nn/named.mojo'
    nfs = [(nf, n) for n in ('_arg_nonzero_offsets_kernel', '_histsel_topk_kernel',
                             '_histsel_topk_bounded_kernel', 'twin_a', 'twin_b')]
    nt = {nf: name_templates(named)}
    ks = ('arg_nonzero_gpu_offsets_256_cad0f700', 'histsel_topk_bounded_bfloat16_8bdc0d63',
          'histsel_topk_bfloat16_e6cc3a7d', 'twin_3_0123abcd', 'plain_0123abcd',
          'arg_nonzero_gpu_offsets_256_cad0f7000123abcd', 'other_k_0123abcd')
    check('universe_fn: a name a function gives its kernels (@__name), the controls',
          (sorted(nt[nf]), [universe_fn(k, nfs, {}, nt) for k in ks],
           [ambiguous(k, nfs, {}, nt) for k in ks], universe_fn(ks[0], nfs)),
          (['_arg_nonzero_offsets_kernel', '_histsel_topk_bounded_kernel', '_histsel_topk_kernel',
            'other', 'twin_a', 'twin_b'],
           ['_arg_nonzero_offsets_kernel', '_histsel_topk_bounded_kernel', '_histsel_topk_kernel',
            None, None, None, None],
           [[], [], [], [(nf, 'twin_a'), (nf, 'twin_b')], [], [], []], None))
    # a decorator matched where it is in the code, its string read at the same offsets: a
    # comment after a real decorator (`@always_inline  # @__name("invented")`) and a string that
    # holds the text give no template; the control, a real decorator over three lines whose
    # string ends in a comma (as rowwise.mojo's do), one
    nt_code = name_templates(
        '@always_inline  # @__name("invented")\ndef f():\n    pass\n\n'
        '@doc("@__name(\\"quoted\\")")\ndef q():\n    pass\n\n'
        '@__name(\n    t"real_{N}",\n)\ndef g[N: Int]():\n    pass\n')
    check('name_templates: a decorator in a comment or a string gives none; one over three lines',
          ({n: [r.pattern for _, r in ts] for n, ts in nt_code.items()},
           universe_fn('invented_deadbeef', [(nf, 'f')], {}, {nf: nt_code}),
           universe_fn('real_4_0123abcd', [(nf, 'g')], {}, {nf: nt_code})),
          ({'g': ['real_.*_[0-9a-f]{8}']}, None, 'g'))
    # two or more string literals side by side, read as their concatenation: the real
    # `_gumbel_argmax_fused_kernel`'s two t-strings over four lines (topk.mojo), crediting both of
    # its emitted names; two on one line with a comma; a t-string then a plain string whose
    # braces are literal text; the control, a name only the first string's text begins
    nt_two = name_templates(
        '@__name(\n    t"gumbel_argmax_fused_{dtype}_{out_idx_type}_{from_probs}_{multi_block}"\n'
        '    t"_{subtract}"\n)\ndef _gumbel_argmax_fused_kernel[\n    dtype: DType,\n]():\n'
        '    pass\n\n@__name(t"two_{a}" t"_b{c}",)\ndef _two_kernel[a: Int, c: Int]():\n'
        '    pass\n\n@__name(t"mixed_{a}" "_{x}")\ndef _mixed_kernel[a: Int]():\n    pass\n')
    ws = [(nf, n) for n in ('_gumbel_argmax_fused_kernel', '_two_kernel', '_mixed_kernel')]
    check('name_templates: adjacent strings read as one (two t-strings over four lines, two on '
          'one line with a comma, a t-string and a plain string); the control',
          ({n: [(k, r.pattern) for k, r in ts] for n, ts in nt_two.items()},
           [universe_fn(k, ws, {}, {nf: nt_two}) for k in (
               'gumbel_argmax_fused_float32_int64_False_False_True_da28a356',
               'gumbel_argmax_fused_float32_int64_True_False_False_1721ef8d',
               'two_1_b2_0123abcd', 'mixed_7_{x}_0123abcd', 'mixed_7_0123abcd')]),
          ({'_gumbel_argmax_fused_kernel': [(24, 'gumbel_argmax_fused_.*_.*_.*_.*_.*_[0-9a-f]{8}')],
            '_two_kernel': [(6, 'two_.*_b.*_[0-9a-f]{8}')],
            '_mixed_kernel': [(10, 'mixed_.*_\\{x\\}_[0-9a-f]{8}')]},
           ['_gumbel_argmax_fused_kernel', '_gumbel_argmax_fused_kernel', '_two_kernel',
            '_mixed_kernel', None]))
    # a decorator's lines are those at its function's indent and their continuations only: a
    # decorated function right after a function whose last lines are a nested function with its
    # own decorator, no blank line between, gets its own template and not the nested one's; a
    # function after such a nested function with no decorator of its own gets none
    nt_scan = name_templates(
        'def outer():\n    @__name("inner_k")\n    def inner():\n        pass\n'
        '@__name("after_k")\ndef after():\n    pass\n'
        'def outer2():\n    @__name("inner2_k")\n    def inner2():\n        pass\n'
        'def bare():\n    pass\n')
    check('name_templates: a decorator scan that stops at another function\'s body',
          {n: [r.pattern for _, r in ts] for n, ts in nt_scan.items()},
          {'inner': ['inner_k_[0-9a-f]{8}'], 'after': ['after_k_[0-9a-f]{8}'],
           'inner2': ['inner2_k_[0-9a-f]{8}']})
    # only a decorator's closing bracket ends it: a comment-only line between two adjacent
    # strings of an open `@__name(` (blank in `mojo_code`'s lines), and a blank line there, keep
    # the template on its function; the controls: a blank line and a comment-only line after a
    # closed decorator end the scan (no template), and the lines of a call left open in another
    # function's body, then closed, are none of the next function's decorators
    nt_open = name_templates(
        '@__name(\n    t"cm_{n}"\n    # the suffix\n    t"_b"\n)\ndef cm[n: Int]():\n    pass\n'
        '@__name(\n    t"bl_{n}"\n\n    t"_b"\n)\ndef bl[n: Int]():\n    pass\n'
        '@__name(t"gap_{n}")\n\ndef gap[n: Int]():\n    pass\n'
        '@__name(t"note_{n}")\n# a note\ndef note[n: Int]():\n    pass\n'
        'def g():\n    x = h(\n        @__name("in_call"),\n    )\ndef after_call():\n    pass\n')
    check('name_templates: a comment-only or blank line inside an open decorator keeps its '
          'template; the controls, a blank or comment-only line after a closed one, a call\'s',
          ({n: [(k, r.pattern) for k, r in ts] for n, ts in nt_open.items()},
           universe_fn('cm_4_b_0123abcd', [(nf, 'cm')], {}, {nf: nt_open})),
          ({'cm': [(5, 'cm_.*_b_[0-9a-f]{8}')], 'bl': [(5, 'bl_.*_b_[0-9a-f]{8}')]}, 'cm'))
    # a placeholder's own string literals are read whole (`name_strings`) and a placeholder may
    # give no text: the real decorators of `naive_batched_matmul_kernel` (bmm.mojo) and
    # `quantize_dynamic_scaled_fp4fp8_kernel` (block_scaled_quantization.mojo), whose
    # placeholders `{"_epilogue_fn" if has_epilogue_fn else ""}` hold quotes, match their emitted
    # names (two from the corpus; a quantize name with its three such placeholders empty, after
    # `sf16`, and an invented hash); in single quotes, a nested t-string whose placeholder holds
    # `"}"`, then a string holding `(`; the controls: the non-literal argument of the sm100 matmul
    # kernels, a `+` of two strings and a triple-quoted string give none
    nt_nest = name_templates(
        '@__name(\n    t"naive_batched_matmul_kernel_{c_type}_{a_type}_{b_type}_{transpose_b}'
        '{"_epilogue_fn" if has_epilogue_fn else ""}{"_compute_fn" if has_compute_fn else ""}",'
        '\n)\ndef naive_batched_matmul_kernel[\n    c_type: DType,\n]():\n    pass\n\n'
        '@__name(\n    t"quantize_dynamic_scaled_fp4fp8_{out_dtype}_{scales_dtype}_{in_dtype}_sf'
        '{SF_VECTOR_SIZE}{"_gated" if gated else ""}{"_rope" if rope_dim > 0 else ""}'
        '{"_amax" if given_block_amax else ""}",\n)\ndef quantize_dynamic_scaled_fp4fp8_kernel[\n'
        '    out_dtype: DType,\n]():\n    pass\n\n'
        "@__name(t'nest_{t\"{\"}\" if a else \"\"}\" if b else \"(\"}_x')\n"
        'def nest[a: Int]():\n    pass\n\n'
        '@__name(StaticString(Self.config.get_kernel_name()))\ndef run():\n    pass\n\n'
        '@__name("a" + "b")\ndef plus():\n    pass\n\n'
        '@__name("""doc""")\ndef triple():\n    pass\n')
    check('name_templates: a placeholder\'s string literals read whole, a placeholder giving no '
          'text, single quotes and a nested t-string; the controls',
          ({n: [(k, r.pattern) for k, r in ts] for n, ts in nt_nest.items()},
           [sorted(named_candidates(k, {nf: nt_nest})) for k in (
               'naive_batched_matmul_kernel_bfloat16_bfloat16_bfloat16_False_846b9e22',
               'naive_batched_matmul_kernel_bfloat16_bfloat16_bfloat16_True_compute_fn_9dfdc43a',
               'quantize_dynamic_scaled_fp4fp8_float8_e4m3fn_float8_e8m0fnu_bfloat16_sf16_0123abcd',
               'nest_7_x_0123abcd')]),
          ({'naive_batched_matmul_kernel': [
              (31, 'naive_batched_matmul_kernel_.*_.*_.*_.*.*.*_[0-9a-f]{8}')],
            'quantize_dynamic_scaled_fp4fp8_kernel': [
                (36, 'quantize_dynamic_scaled_fp4fp8_.*_.*_.*_sf.*.*.*.*_[0-9a-f]{8}')],
            'nest': [(7, 'nest_.*_x_[0-9a-f]{8}')]},
           [[(nf, 'naive_batched_matmul_kernel')], [(nf, 'naive_batched_matmul_kernel')],
            [(nf, 'quantize_dynamic_scaled_fp4fp8_kernel')], [(nf, 'nest')]]))
    # keep weighs the compiled file's own functions against the library's before any credit
    # (`keep_credit`, `explains`): library `foo` (lib/a.mojo) and an emitted `foo_local_...`
    # of the file's `foo_local`: the file's own, no row; the file's `bar` whose template
    # `foo{n}` reads as many characters as `foo` under another name: a row (`LOCAL`); the
    # file's own `foo`, as many under the very name: its own; a cut name of lib/a.mojo's
    # module (`lib_a_foo...`) against the file's same-named `foo` (the file's module names do
    # not begin it) or its `lib_a` (fewer characters than the text before the cut): credited,
    # the cut's module the path's evidence; a cut name of the file's own module (`t_foo...`)
    # with no library candidate: its own, no row; the file at lib/a.mojo (the module itself):
    # credited, with its path; `foo_7`, a name alone, from a file that neither reaches nor
    # imports `foo`: a row (`UNREACHED`); the controls: `foo_7` imported, with no function of
    # the file's or with `foo_local` only (it does not explain `foo_7`), and reached: credited;
    # `t_foo...` with no function of the file's: a row `-`
    la, kc, imp = 'lib/a.mojo', '0123456789abcdef', 'from lib.a import foo\n'
    kfs, kdefs = [(la, 'foo')], {la: {'foo'}}
    kbar = {'bar': [template([['foo', '']])]}
    credit = [keep_credit(k, here, text, mine, nm, kfs, kdefs, {}, r)
              for k, here, mine, nm, text, r in (
        ('foo_local_0123abcd', 't.mojo', {'foo_local'}, {}, imp, {}),
        ('foo_7_0123abcd', 't.mojo', {'bar'}, kbar, imp, {}),
        ('foo_7', 't.mojo', {'foo'}, {}, '', {}),
        (f'lib_a_foo6A6A_{kc}', 't.mojo', {'foo'}, {}, '', {}),
        (f'lib_a_foo6A6A_{kc}', 't.mojo', {'lib_a'}, {}, '', {}),
        (f't_foo6A6A_{kc}', 't.mojo', {'foo'}, {}, '', {}), ('foo_7', la, {'foo'}, {}, '', {}),
        ('foo_7', 't.mojo', set(), {}, '', {}), ('foo_7', 't.mojo', set(), {}, imp, {}),
        ('foo_7', 't.mojo', {'foo_local'}, {}, imp, {}),
        ('foo_7', 't.mojo', set(), {}, '', {('t.mojo', 'foo'): {la}}),
        (f't_foo6A6A_{kc}', 't.mojo', set(), {}, '', {}))]
    check('keep_credit: the compiled file\'s own function that explains a name better, as well '
          'under another name, as well under its name; a cut name of the library\'s module and '
          'of the file\'s; the file at the library\'s path; a name alone unreached; the controls',
          credit,
          [(None, None, []), (None, None, [('foo', la, LOCAL)]), (None, None, []),
           ('foo', la, []), ('foo', la, []), (None, None, []), ('foo', la, []),
           (None, None, [('foo', la, UNREACHED)]), ('foo', la, []), ('foo', la, []),
           ('foo', la, []), (None, None, [('-', '-', NO_MATCH)])])
    return {'both': both, 'names': names, 'only': only, 'real': real, 'src': src, 'ufs': ufs,
            'utils': utils}


def part_step(env: dict) -> dict:
    """Checks the keep step (ambiguous.tsv, `@__name` credits, recorded paths, generations, the
    pair's refusal) and the corpus step, in `env['o']` (a part of `self_test`: see
    safe_sweep_test.py)."""
    S, both, check, o, only = env['S'], env['both'], env['check'], env['o'], env['only']
    real, result, src, utils = env['real'], env['result'], env['src'], env['utils']
    # keep's ambiguous.tsv from the real names: v.mojo built and emitted the two cut kernels
    # (and copy_rows_kernel's, kept), and w.mojo the init_vec one, w.mojo defining
    # init_vector_gpu itself; the library's internal_utils/_utils.mojo defines the launched
    # functions and their host wrappers: the three cut kernels are uncredited, a row each with
    # the reason (`ALIKE`), w.mojo's too (its own init_vector_gpu does not explain a name of
    # another module's, `keep_credit`); the control, a library defining the launched functions
    # only: all kept, no row; then the table refuses a state whose keep wrote no ambiguous.tsv
    st = o / 'ambiguous'
    vw = 'rank\tpath\tbytes\tarch\n0\tv.mojo\t1\tsm_100a\n1\tw.mojo\t1\tsm_80\n'
    (st / 'out').mkdir(parents=True)
    (st / 'order.tsv').write_text(vw)
    emits = {'v': ('v_a.nvptx.ll', real[0]), 'v ': ('v_b.nvptx.ll', real[1]),
             'v  ': ('v_c.nvptx.ll', 'copy_rows_kernel_1'),
             'w': ('w_a.nvptx.ll', 'internal_utils__utils_init_vec6A6A6A6A_38b6c321feaef3d3')}
    for t, (f, k) in emits.items():
        (st / 'out' / out_key(t[0] + '.mojo') / '0').mkdir(parents=True, exist_ok=True)
        (st / 'out' / out_key(t[0] + '.mojo') / '0' / f).write_text(
            f'define ptx_kernel void @{k}() {{\n}}\n')
        (st / 'out' / out_key(t[0] + '.mojo') / '0' / f'{t[0]}.ll').write_text('x')
    (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(
        '\t'.join([q, a, '0', '1', '-', '900', '0', ks, '-', 'yes', '0']) + '\n'
        for q, a, ks in (('v.mojo', 'sm_100a', 'v_a.nvptx.ll,v_b.nvptx.ll,v_c.nvptx.ll'),
                         ('w.mojo', 'sm_80', 'w_a.nvptx.ll'))))
    (o / 'src' / 'v.mojo').write_text('from kernels import copy_rows_kernel\n\ndef main():\n'
                                      '    pass\n')
    (o / 'src' / 'w.mojo').write_text('def init_vector_gpu():\n    pass\n')
    for name, d in (('lib', both), ('lib2', only)):
        (o / name / utils).parent.mkdir(parents=True)
        (o / name / utils).write_text(''.join(f'def {n}():\n    pass\n'
                                              for n in sorted(d[utils])))
    said = []
    for name in ('lib', 'lib2'):
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            got = cmd_keep(o / 'src', st, st / name, o / name)
        said.append((got, buf.getvalue().split('; ', 2)[2:],
                     [(k['file'], k['function']) for k in read_tsv(st / 'kept.tsv')],
                     read_tsv(st / 'ambiguous.tsv')))
    check('keep: ambiguous.tsv from the real names, the controls', said, [
        (0, ['ambiguous.tsv: 3 rows, of 2 test files that emitted a kernel whose name is '
             'ambiguous (uncredited), and 0 rows of kernels credited to no function, of 0 test '
             'files\n'], [('v_c.nvptx.ll', 'copy_rows_kernel')],
         [dict(file='v_a.nvptx.ll', source='v.mojo', function='_init_block_scaled_scales_gpu',
               path=utils, kernel=real[0], why=ALIKE),
          dict(file='v_b.nvptx.ll', source='v.mojo', function='init_vector_gpu', path=utils,
               kernel=real[1], why=ALIKE),
          dict(file='w_a.nvptx.ll', source='w.mojo', function='init_vector_gpu', path=utils,
               kernel=emits['w'][1], why=ALIKE)]),
        (0, ['ambiguous.tsv: 0 rows, of 0 test files that emitted a kernel whose name is '
             'ambiguous (uncredited), and 0 rows of kernels credited to no function, of 0 test '
             'files\n'],
         [('v_a.nvptx.ll', '_init_block_scaled_scales_gpu'),
          ('v_b.nvptx.ll', 'init_vector_gpu'), ('v_c.nvptx.ll', 'copy_rows_kernel'),
          ('w_a.nvptx.ll', 'init_vector_gpu')], [])])
    # a kernel no rule credits to a function nor names two or more functions for is a row
    # of ambiguous.tsv with function and path `-` (x.mojo's `mystery_kernel_1`), counted in
    # keep's line; the controls, a kernel of the file's own function (`x_own`) and one its
    # own template names (`xt_{n}`): no row
    sx, xd = o / 'nowhere', o / 'nowhere' / 'out' / out_key('x.mojo') / '0'
    xd.mkdir(parents=True)
    (sx / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tx.mojo\t1\tsm_80\n')
    xs = {'x_a.nvptx.ll': 'mystery_kernel_1', 'x_b.nvptx.ll': 'x_own_2',
          'x_c.nvptx.ll': 'xt_7_0123abcd'}
    for f, k in xs.items():
        (xd / f).write_text(f'define ptx_kernel void @{k}() {{\n}}\n')
    (xd / 'x.ll').write_text('x')
    (sx / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
        ['x.mojo', 'sm_80', '0', '1', '-', '900', '0', ','.join(xs), '-', 'yes', '0']) + '\n')
    (o / 'src' / 'x.mojo').write_text(
        'def x_own():\n    pass\n\n@__name(t"xt_{n}")\ndef x_t[n: Int]():\n    pass\n')
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        got = cmd_keep(o / 'src', sx, sx / 'kept', o / 'lib')
    check('keep: a kernel credited to no function, a row with function `-`; the controls',
          (got, buf.getvalue().split('; ', 2)[2:], read_tsv(sx / 'kept.tsv'),
           read_tsv(sx / 'ambiguous.tsv')),
          (0, ['ambiguous.tsv: 0 rows, of 0 test files that emitted a kernel whose name is '
               'ambiguous (uncredited), and 1 rows of kernels credited to no function, of 1 '
               'test files\n'], [],
           [dict(file='x_a.nvptx.ll', source='x.mojo', function='-', path='-',
                 kernel='mystery_kernel_1', why=NO_MATCH)]))
    # keep credits a kernel by the name its function gives it (`@__name`, the library's
    # nn/arg_nonzero.mojo read from the tree given): kept as `_arg_nonzero_offsets_kernel`;
    # the control, a tree without that file: not kept
    sn, an = o / 'named', src + 'nn/arg_nonzero.mojo'
    (sn / 'out' / out_key('n.mojo') / '0').mkdir(parents=True)
    (sn / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tn.mojo\t1\tsm_80\n')
    (sn / 'out' / out_key('n.mojo') / '0' / 'n_a.nvptx.ll').write_text(
        'define ptx_kernel void @arg_nonzero_gpu_offsets_256_cad0f700() {\n}\n')
    (sn / 'out' / out_key('n.mojo') / '0' / 'n.ll').write_text('x')
    (sn / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
        ['n.mojo', 'sm_80', '0', '1', '-', '900', '0', 'n_a.nvptx.ll', '-', 'yes', '0']) + '\n')
    (o / 'src' / 'n.mojo').write_text('def main():\n    pass\n')
    (o / 'nlib' / an).parent.mkdir(parents=True)
    (o / 'nlib' / an).write_text('@__name(t"arg_nonzero_gpu_offsets_{BLOCK_SIZE}")\n'
                                 'def _arg_nonzero_offsets_kernel[BLOCK_SIZE: Int]():\n'
                                 '    pass\n')
    kept_named = []
    for t in ('nlib', 'nolib'):
        with contextlib.redirect_stdout(io.StringIO()):
            cmd_keep(o / 'src', sn, sn / t, o / t)
        kept_named.append([(k['file'], k['function']) for k in read_tsv(sn / 'kept.tsv')])
    check('keep: a kernel credited by the name its function gives it (@__name), the control',
          kept_named, [[('n_a.nvptx.ll', '_arg_nonzero_offsets_kernel')], []])
    # keep records the path of the function it matched (kept.tsv's `path`), under each credit
    # rule, and the table reads it from there: the universe's two `_pack_fcrs` (sm100's f192
    # and k1x5 modules, each with its `@__name` template, as the library's) and its two
    # `_im2col_nhwc_kernel` (no template here). p.mojo imports `_pack_fcrs` from the f192
    # module and emits k1x5's name: kept at k1x5's path (its name read back through p.mojo's
    # imports gives f192's); p.mojo's `_im2col_nhwc_kernel_...` (the prefix rule, both
    # modules') at the one path order.tsv's `reaches` names; q.mojo's, whose imports and
    # reaches name neither, not kept, a row of ambiguous.tsv per module. The table gives
    # k1x5's function p.mojo's kept row and f192's p.mojo's launch row; q.mojo's launch, at
    # `-` (its imports do not say which), is of a file that emitted an uncredited one
    sp, conv = o / 'pathed', src + 'nn/conv/gpu/'
    f192, k1x5 = conv + 'nvidia/sm100/conv2d_f192_fprop.mojo', \
        conv + 'nvidia/sm100/conv2d_k1x5_fprop.mojo'
    i2c, rdna = conv + 'im2col_matmul_2d.mojo', conv + 'amd/rdna/dispatch.mojo'
    for f, d in ((f192, '@__name(t"pack_fcrs_to_krsc_f192_{dtype}")\ndef _pack_fcrs'),
                 (k1x5, '@__name(t"pack_fcrs_to_krsc_k1x5_{dtype}")\ndef _pack_fcrs'),
                 (i2c, 'def _im2col_nhwc_kernel'), (rdna, 'def _im2col_nhwc_kernel')):
        (o / 'plib' / f).parent.mkdir(parents=True, exist_ok=True)
        (o / 'plib' / f).write_text(d + '[dtype: DType]():\n    pass\n')
    pq = {'p_a.nvptx.ll': ('p', 'pack_fcrs_to_krsc_k1x5_bfloat16_ad51c77c'),
          'p_b.nvptx.ll': ('p', '_im2col_nhwc_kernel_float32_0123abcd'),
          'q_a.nvptx.ll': ('q', '_im2col_nhwc_kernel_bfloat16_0123abcd')}
    for f, (s, k) in pq.items():
        (sp / 'out' / out_key(s + '.mojo') / '0').mkdir(parents=True, exist_ok=True)
        (sp / 'out' / out_key(s + '.mojo') / '0' / f).write_text(
            f'define ptx_kernel void @{k}() {{\n}}\n')
        (sp / 'out' / out_key(s + '.mojo') / '0' / f'{s}.ll').write_text('x')
    pq_order = [dict(rank='0', path='p.mojo', bytes='1', arch='sm_100a',
                     launches='_pack_fcrs', reaches=f'_im2col_nhwc_kernel@{i2c}<conv2d'),
                dict(rank='1', path='q.mojo', bytes='1', arch='sm_100a',
                     launches='_im2col_nhwc_kernel', reaches='-')]
    (sp / 'order.tsv').write_text('\t'.join(pq_order[0]) + '\n' + ''.join(
        '\t'.join(r.values()) + '\n' for r in pq_order))
    (sp / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(
        '\t'.join([q, 'sm_100a', '0', '1', '-', '900', '0', ks, '-', 'yes', '0']) + '\n'
        for q, ks in (('p.mojo', 'p_a.nvptx.ll,p_b.nvptx.ll'), ('q.mojo', 'q_a.nvptx.ll'))))
    pq_src = {'p.mojo': f'from {f192[len(src):-5].replace("/", ".")} import _pack_fcrs\n'
                        'def main():\n    pass\n', 'q.mojo': 'def main():\n    pass\n'}
    for f, x in pq_src.items():
        (o / 'src' / f).write_text(x)
    with contextlib.redirect_stdout(io.StringIO()):
        got = cmd_keep(o / 'src', sp, sp / 'kept', o / 'plib')
    ufns = universe_rows(UNIVERSE.read_text())
    pq_where = lambda n, t: fn_path(n, pq_src[t], [p for p, m in ufns if m == n])
    pq_kept, none_at = read_tsv(sp / 'kept.tsv'), 'not attempted at revision r1'
    pq_table = [l.split('\t')[:3] + l.split('\t')[5:7] for l in table(
        ufns, pq_where, pq_order, read_tsv(sp / 'compile.tsv'), pq_kept, [], 'r1', {}, '# h',
        lambda f: digest_of(sp / 'kept' / f), amb=read_tsv(sp / 'ambiguous.tsv')
    ).split('\n')[2:] if l.split('\t')[0] in ('_pack_fcrs', '_im2col_nhwc_kernel')
        and l.split('\t')[2] != '-']
    check('keep: a kept row at the path of the function keep matched (template, prefix and '
          'reaches), a path no rule decides not kept; the table at that path',
          (got, [(k['file'], k['function'], k['path']) for k in pq_kept],
           [(a['file'], a['path']) for a in read_tsv(sp / 'ambiguous.tsv')], pq_table),
          (0, [('p_a.nvptx.ll', '_pack_fcrs', k1x5),
               ('p_b.nvptx.ll', '_im2col_nhwc_kernel', i2c)],
           [('q_a.nvptx.ll', rdna), ('q_a.nvptx.ll', i2c)],
           [['_im2col_nhwc_kernel', '-', 'q.mojo', 'not compiled', 'the file built at sm_100a '
             'and emitted a specialization whose name is ambiguous (uncredited)'],
            ['_im2col_nhwc_kernel', i2c, 'p.mojo', 'automation failure', none_at],
            ['_pack_fcrs', f192, 'p.mojo', 'not compiled',
             'the file built at sm_100a and emitted no specialization of it'],
            ['_pack_fcrs', k1x5, 'p.mojo', 'automation failure', none_at]]))
    # (sweep.tsv is the state's here, so that a table step that does not refuse writes no
    # file of the repository)
    (st / 'ambiguous.tsv').unlink()
    buf, real_sweep = io.StringIO(), SWEEP
    try:
        S.SWEEP = st / 'sweep.tsv'
        with contextlib.redirect_stdout(buf):
            got = cmd_table(o / 'src', st, st / 'lib2', 'c', 'n', '1')
    finally:
        S.SWEEP = real_sweep
    check('table: a state with no ambiguous.tsv refused',
          (got, buf.getvalue(), (st / 'sweep.tsv').exists()),
          (1, f'table: {st / "ambiguous.tsv"} is missing (kept.tsv is of a keep step that did '
           f'not write it); run `safe_sweep.py keep` again; {st / "sweep.tsv"} not written\n',
           False))
    # one keep step's pair (`pair_refused`), a keep at the library `lib` (2 ambiguous rows)
    # after one at `lib2` (none): stopped between its two writes (a fake `Path.write_text`
    # that raises at ambiguous.tsv.new), it leaves the earlier pair, one generation; stopped
    # between its two renames (a fake `os.replace` that raises after the first, kept.tsv's),
    # kept.tsv of the new generation and ambiguous.tsv of the earlier: the table refuses the
    # pair, writing nothing; uninterrupted, a pair of one generation, the digest of both
    # files' rows; a pair with no generation line (written before generations) refused
    plain_replace, plain_write = os.replace, pathlib.Path.write_text

    def gens() -> tuple:
        return (generation_of(st / 'kept.tsv'), generation_of(st / 'ambiguous.tsv'),
                pair_refused(st))

    def stop_keep() -> str:
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                return str(cmd_keep(o / 'src', st, st / 'lib', o / 'lib'))
        except OSError as e:
            return str(e)
        finally:
            os.replace, pathlib.Path.write_text = plain_replace, plain_write

    def refused_table() -> tuple:
        # (a table step that does not refuse goes on to read this state's order.tsv, which has
        # no `launches` column: its error is recorded as the result, `result`)
        buf = io.StringIO()
        S.SWEEP = st / 'sweep.tsv'
        try:
            with contextlib.redirect_stdout(buf):
                got = result(cmd_table, o / 'src', st, st / 'lib2', 'c', 'n', '1')
        finally:
            S.SWEEP = real_sweep
        return got, buf.getvalue(), (st / 'sweep.tsv').exists()
    with contextlib.redirect_stdout(io.StringIO()):
        cmd_keep(o / 'src', st, st / 'lib2', o / 'lib2')
    g_lib2 = gens()

    def write_stop(self, *a, **kw):
        if self.name == 'ambiguous.tsv.new':
            raise OSError('stopped between the writes')
        return plain_write(self, *a, **kw)
    pathlib.Path.write_text = write_stop
    between_writes = (stop_keep(), gens())
    renames = []

    def rename_stop(a, b):
        renames.append(pathlib.Path(b).name)
        if len(renames) > 1:
            raise OSError('stopped between the renames')
        return plain_replace(a, b)
    os.replace = rename_stop
    between_renames = (stop_keep(), renames, gens(), refused_table())
    g_lib = (stop_keep(), gens())
    pair_rows = [(st / n).read_text().split('\n') for n in ('kept.tsv', 'ambiguous.tsv')]
    want_gen = hashlib.sha256('\n'.join([l for r in pair_rows for l in (
        [r[0]] + r[2:-1] + ['\0'])][:-1]).encode()).hexdigest()[:16]
    for n, r in zip(('kept.tsv', 'ambiguous.tsv'), pair_rows):
        (st / n).write_text('\n'.join(r[:1] + r[2:]))
    mixed = (f'table: kept.tsv is of generation {g_lib[1][0]}, ambiguous.tsv of {g_lib2[0]} '
             "(not one keep step's pair: a keep step stopped between its two renames); run "
             f'`safe_sweep.py keep` again; {st / "sweep.tsv"} not written\n')
    check('keep: one generation of kept.tsv and ambiguous.tsv; stopped between the writes, '
          'between the renames (the table refuses); a pair with no generation refused',
          (g_lib2[0] == g_lib2[1] and g_lib2[2] is None, between_writes, between_renames,
           g_lib[1][0] == g_lib[1][1] != g_lib2[0] and g_lib[1][2] is None and g_lib[0] == '0',
           g_lib[1][0] == want_gen, refused_table()),
          (True, ('stopped between the writes', g_lib2),
           ('stopped between the renames', ['kept.tsv', 'ambiguous.tsv'],
            (g_lib[1][0], g_lib2[0], mixed[7:mixed.index('; run')]), (1, mixed, False)),
           True, True,
           (1, f'table: {st / "kept.tsv"} has no generation line (written by a keep step '
            'before kept.tsv and ambiguous.tsv carried one); run `safe_sweep.py keep` again; '
            f'{st / "sweep.tsv"} not written\n', False)))
    # corpus reads only the bytes kept.tsv names: after a keep into the state's kept/, the
    # corpus step adds each picked file (a fake `corpus.py add`, its files recorded); then
    # v.mojo's v_c.nvptx.ll compiled again to new bytes and a keep stopped before its first
    # rename (a fake `os.replace` that raises): the new bytes under the earlier generation's
    # kept.tsv, which records the old bytes' digest; the corpus step refuses, naming the
    # file, and adds nothing; after a keep run again it adds the files
    real_run, added = subprocess.run, []

    def corpus_add(args, *a, **kw):
        if args[1:2] != [str(ROOT / 'scripts' / 'corpus.py')]:
            return real_run(args, *a, **kw)
        added.append(pathlib.Path(args[-1]).name)
        return subprocess.CompletedProcess(args, 0, '', '')

    def corpus() -> tuple:
        buf = io.StringIO()
        subprocess.run = corpus_add
        try:
            with contextlib.redirect_stdout(buf):
                got = result(cmd_corpus, o / 'src', st, 'c', 'n')
        finally:
            subprocess.run = real_run
        names = added[:]
        added.clear()
        return got, buf.getvalue(), names

    def stopped_keep(a, b):
        raise OSError('stopped before the renames')
    with contextlib.redirect_stdout(io.StringIO()):
        cmd_keep(o / 'src', st, st / 'kept', o / 'lib2')
    kept_files = sorted(k['file'] for k in read_tsv(st / 'kept.tsv'))
    size = sum((st / 'kept' / n).stat().st_size for n in kept_files)
    added_all = (0, f'added 4 files; the sweep corpus holds {size} bytes of kept files\n',
                 kept_files)
    before, g_kept = corpus(), gens()
    old_digest = {k['file']: k['sha256'] for k in read_tsv(st / 'kept.tsv')}['v_c.nvptx.ll']
    emitted_c = st / 'out' / out_key('v.mojo') / '0' / 'v_c.nvptx.ll'
    emitted_c.write_text(emitted_c.read_text() + '; compiled again\n')
    os.replace = stopped_keep
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            stop = result(cmd_keep, o / 'src', st, st / 'kept', o / 'lib2')
    finally:
        os.replace = plain_replace
    new_digest = hashlib.sha256(emitted_c.read_bytes()).hexdigest()
    left = (stop, gens() == g_kept,
            hashlib.sha256((st / 'kept' / 'v_c.nvptx.ll').read_bytes()).hexdigest())
    refused = corpus()
    with contextlib.redirect_stdout(io.StringIO()):
        cmd_keep(o / 'src', st, st / 'kept', o / 'lib2')
    size += len('; compiled again\n')
    check('corpus: the kept bytes a keep stopped before its renames left under the earlier '
          'kept.tsv refused, the file named; added after a keep run again',
          (before, left, refused, corpus()),
          (added_all, ('raised OSError: stopped before the renames', True, new_digest),
           (1, f'corpus: v_c.nvptx.ll: bytes at digest {new_digest}, kept.tsv records '
            f'{old_digest}; kept.tsv is stale: run `safe_sweep.py keep` again; nothing '
            'added\n', []),
           (0, f'added 4 files; the sweep corpus holds {size} bytes of kept files\n',
            kept_files)))
    return {}


def part_cut(env: dict) -> dict:
    """Checks keep's cut names against the module's file (`--lib`), in `env['o']` (a part of
    `self_test`: see safe_sweep_test.py)."""
    check, o = env['check'], env['o']
    # keep's cut names against the module's file (`--lib`): the real kernel of
    # init_vector_gpu, kept when the library's _utils.mojo defines that function, not when
    # it also defines init_vector_launch, nor when the module has no file
    st = o / 'cutkeep'
    d = st / 'out' / out_key('v.mojo') / '0'
    d.mkdir(parents=True)
    kn = 'internal_utils__utils_init_vec6A6A6A6A_70eb9d040aeb37d2'
    (d / 'v.ll').write_text('x')
    (d / f'v_{kn}.nvptx.ll').write_text(f'define ptx_kernel void @{kn}() {{\n}}\n')
    (o / 'src' / 'v.mojo').write_text('from kernels import copy_rows_kernel\n\ndef main():\n'
                                      '    pass\n')
    (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tv.mojo\t1\tsm_80\n')
    (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
        ['v.mojo', 'sm_80', '0', '1', '-', '900', '0', f'v_{kn}.nvptx.ll', '-', 'yes', '0'])
        + '\n')
    mod = o / 'cutlib' / LIB / 'internal_utils' / '_utils.mojo'
    mod.parent.mkdir(parents=True)
    got = []
    for text in ('', 'def init_vector_launch():\n    pass\n', None):
        if text is None:
            mod.unlink()
        else:
            mod.write_text('def init_vector_gpu():\n    pass\n' + text)
        with contextlib.redirect_stdout(io.StringIO()):
            got.append((main(['', 'keep', str(o / 'src'), str(st), str(st / 'kept'), '--lib',
                              str(o / 'cutlib')]),
                        [k['function'] for k in read_tsv(st / 'kept.tsv')]))
    check('keep: a cut name against the module\'s file', got,
          [(0, ['init_vector_gpu']), (0, []), (0, [])])
    return {}
