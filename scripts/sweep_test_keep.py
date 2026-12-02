"""The self-test's checks of keep's crediting rules and of the keep and corpus steps
(scripts/safe_sweep_test.py's `self_test` runs them, in its order, with the other modules'):
`universe_fn`, `credited`, `ambiguous`, `module_defs`, `name_templates`, `keep_credit` and
`def_line` on their
cases, then keep's ambiguous.tsv, `@__name` credits, recorded paths and lines, generations and
the corpus step on states in the self-test's temporary directory, and keep's cut names against a
module file."""
from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)
from sweep_test_deps import evident, keep_ev, table_ev  # noqa: E402

# an order.tsv's header and format line, at the universe.tsv the steps read (`order_refused`)
U_AT = universe_commit(UNIVERSE.read_text())
ORDER_AT = order_line(U_AT) + '\n'
ORDER_HEAD = 'rank\tpath\tbytes\tarch\n' + ORDER_AT


def part_names(env: dict) -> dict:
    """Checks `universe_fn` (exact, longest, cut names), `credited` (a template against a name
    prefix), `ambiguous`, `module_defs` and `name_templates` (a part of `self_test`: see
    safe_sweep_test.py)."""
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
    # a template that reads more of a name than the longest universe name it begins with, of a
    # function of another name, decides: mha.mojo's `_bmm0_bs` (`t"mha_bmm0_{q_type}_..."`,
    # line 6273) and mha_cross.mojo's (`t"mha_cross_bmm0_..."`), not `mha` (`t"mha_depth..."`);
    # the controls: `mha_splitk_reduce_...` (the templates of the name the prefix gives read it:
    # that name, at both its paths), a name no template reads (`mha`), a template of a function
    # outside the universe (none), two of other names that read it alike (none; `ambiguous`);
    # keep credits the first to `_bmm0_bs` at mha.mojo (no `UNREACHED` row of `mha`)
    mt = ('@__name(\n    t"mha_depth{d}_{q}",\n)\ndef mha[d: Int, q: DType]():\n    pass\n\n'
          '@__name(t"mha_splitk_reduce_{a}_{b}")\ndef mha_splitk_reduce[a: DType]():\n    pass\n\n'
          '@__name(t"mha_bmm0_{q}_{p}_{r}")\ndef _bmm0_bs[q: DType, p: DType]():\n    pass\n\n'
          '@__name(t"mha_helper_{q}")\ndef helper[q: DType]():\n    pass\n\n'
          '@__name(t"mha_twin_{q}")\ndef twin_a[q: DType]():\n    pass\n\n'
          '@__name(t"mha_twin_{q}")\ndef twin_b[q: DType]():\n    pass\n')
    mc = ('@__name(t"mha_cross_bmm0_{q}_{p}")\ndef _bmm0_bs[q: DType]():\n    pass\n\n'
          '@__name(t"mha_splitk_reduce_{a}_{b}")\ndef mha_splitk_reduce[a: DType]():\n    pass\n')
    mp, cp = src + 'nn/attention/gpu/mha.mojo', src + 'nn/attention/gpu/mha_cross.mojo'
    mfs = [(mp, n) for n in ('mha', 'mha_splitk_reduce', '_bmm0_bs', 'twin_a', 'twin_b')]
    mfs += [(cp, '_bmm0_bs'), (cp, 'mha_splitk_reduce')]
    mn = {mp: name_templates(mt), cp: name_templates(mc)}
    mk = ('mha_bmm0_bfloat16_float32_False_ab03d094', 'mha_cross_bmm0_bfloat16_float32_0123abcd',
          'mha_splitk_reduce_bfloat16_bfloat16_0123abcd', 'mha_other_0123abcd',
          'mha_helper_bfloat16_0123abcd', 'mha_twin_bfloat16_0123abcd')
    check('credited: a template of another name reading more of the name than the prefix; the '
          'controls: a template of the prefix\'s name, none, one outside the universe, two alike',
          ([credited(k, mfs, {}, mn) for k in mk], [ambiguous(k, mfs, {}, mn) for k in mk],
           keep_credit(mk[0], 'max/kernels/test/gpu/nn/t.mojo', '', set(), {}, mfs, {}, mn, {})),
          ([[(mp, '_bmm0_bs')], [(cp, '_bmm0_bs')],
            [(mp, 'mha_splitk_reduce'), (cp, 'mha_splitk_reduce')], [(mp, 'mha')], [], []],
           [[], [], [], [], [], [(mp, 'twin_a'), (mp, 'twin_b')]], ('_bmm0_bs', mp, [])))
    # a template two functions share is no identity, though the prefix of one's name reads the
    # kernel's name too: `f` and `g` both `@__name(t"f_more_{n}")`, `f_more_7_...` is neither's
    # (`ambiguous`: both, keep a row each, `ALIKE`); with `g` no universe function, `f`'s row
    # alone; the control, the template `f`'s alone (`g`'s `g_more_{n}`): `f`'s
    fg = ('@__name(t"f_more_{n}")\ndef f[n: Int]():\n    pass\n\n'
          '@__name(t"f_more_{n}")\ndef g[n: Int]():\n    pass\n')
    fgp, fgk = src + 'nn/fg.mojo', 'f_more_7_0123abcd'
    fgs, fgn = [(fgp, 'f'), (fgp, 'g')], {fgp: name_templates(fg)}
    fg1 = {fgp: name_templates(fg.replace('f_more_{n}")\ndef g', 'g_more_{n}")\ndef g'))}
    check('credited: a template two functions share, the prefix\'s one\'s too, credits neither (a '
          'tie); the other no universe function; the control, a template of one function',
          [(credited(fgk, fs, {}, nm), ambiguous(fgk, fs, {}, nm),
            keep_credit(fgk, 'max/kernels/test/gpu/nn/t.mojo', '', set(), {}, fs, {}, nm,
                        {('max/kernels/test/gpu/nn/t.mojo', 'f'): {fgp}}))
           for fs, nm in ((fgs, fgn), (fgs[:1], fgn), (fgs, fg1))],
          [([], fgs, (None, None, [('f', fgp, ALIKE), ('g', fgp, ALIKE)])),
           ([], fgs[:1], (None, None, [('f', fgp, ALIKE)])),
           (fgs[:1], [], ('f', fgp, []))])
    # an equal-length tie (`tied`): `ab` and `g`'s template `t"ab{n}"` read 2 characters of
    # `ab_7_...` each, so neither is credited (`ambiguous`: both; with `g` no universe function,
    # none); two functions of that one template (`ab`'s and `g`'s): both; the controls:
    # `g`'s `t"ab_{n}"` reads more (`g`'s), the template `ab`'s own (`ab`'s)
    eq = 'def ab[n: Int]():\n    pass\n\n@__name(t"ab{n}")\ndef g[n: Int]():\n    pass\n'
    eqs = [(fgp, 'ab'), (fgp, 'g')]
    eqn = [{fgp: name_templates(t)} for t in (eq, eq.replace('t"ab{n}"', 't"ab_{n}"'),
                                              '@__name(t"ab{n}")\n' + eq.replace('@__name', '#'),
                                              '@__name(t"ab{n}")\n' + eq)]
    check('credited: an equal-length tie of a name and another function\'s template credits '
          'neither; the other no universe function; the controls, a longer template, the name\'s '
          'own template; both functions of one template',
          [(credited('ab_7_0123abcd', fs, {}, nm), ambiguous('ab_7_0123abcd', fs, {}, nm))
           for fs, nm in ((eqs, eqn[0]), (eqs[:1], eqn[0]), (eqs, eqn[1]), (eqs, eqn[2]),
                          (eqs, eqn[3]))],
          [([], eqs), ([], []), (eqs[1:], []), (eqs[:1], []), ([], eqs)])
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
    # a definition broken after its name (`def add` then `(x: Int):` on the next line, `fn brk`
    # then an indented `[n: Int]`, `fn sub   [`), read as `local_defs` reads it
    # (`kernel_universe.DEF`): the decorator above it gives its template, and its kernel's name
    # is credited by it; the control, `def mul[` on one line
    nt_broken = name_templates(
        '@__name("device_add")\ndef add\n(x: Int):\n    pass\n\n'
        '@__name(t"brk_{n}")\nfn brk\n    [n: Int](x: Int):\n    pass\n\n'
        '@__name(t"dev_sub_{n}")\nfn sub   [n: Int](x: Int):\n    pass\n\n'
        '@__name("device_mul")\ndef mul[n: Int](x: Int):\n    pass\n')
    wb = [(nf, n) for n in ('add', 'brk', 'sub', 'mul')]
    check('name_templates: a decorator above a definition broken after its name (a line break '
          'before `(`, before `[`, spaces before `[`); the control on one line',
          ({n: [r.pattern for _, r in ts] for n, ts in nt_broken.items()},
           [universe_fn(k, wb, {}, {nf: nt_broken}) for k in (
               'device_add_0123abcd', 'brk_4_0123abcd', 'dev_sub_2_0123abcd',
               'device_mul_0123abcd')]),
          ({'add': ['device_add_[0-9a-f]{8}'], 'brk': ['brk_.*_[0-9a-f]{8}'],
            'sub': ['dev_sub_.*_[0-9a-f]{8}'], 'mul': ['device_mul_[0-9a-f]{8}']},
           ['add', 'brk', 'sub', 'mul']))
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
    # (`keep_credit`, `explains`): library `foo` (lib/a.mojo) and an emitted `foo_local_...` of the
    # file's `foo_local`: the file's own, no row; the file's `bar` whose template `foo{n}` reads as
    # many characters as `foo` under another name: a row (`LOCAL`); a cut name of lib/a.mojo's
    # module (`lib_a_foo...`) against the file's same-named `foo` (the file's module names do not
    # begin it) or its `lib_a` (fewer characters than the text before the cut): credited, the cut's
    # module the path's evidence; a cut name of the file's own module (`t_foo...`) with no library
    # candidate: its own, no row; the file at lib/a.mojo (the module itself): credited, with its
    # path; `foo_7`, a name alone, from a file that neither reaches nor imports `foo`: a row
    # (`UNREACHED`); the controls: `foo_7` imported, with no function of the file's or with
    # `foo_local` only (it does not explain `foo_7`), and reached: credited; `t_foo...` with no
    # function of the file's: a row `-`
    la, kc, imp = 'lib/a.mojo', '0123456789abcdef', 'from lib.a import foo\n'
    kfs, kdefs = [(la, 'foo')], {la: {'foo'}}
    kbar = {'bar': [template([['foo', '']])]}
    credit = [keep_credit(k, here, text, mine, nm, kfs, kdefs, {}, r)
              for k, here, mine, nm, text, r in (
        ('foo_local_0123abcd', 't.mojo', {'foo_local'}, {}, imp, {}),
        ('foo_7_0123abcd', 't.mojo', {'bar'}, kbar, imp, {}),
        (f'lib_a_foo6A6A_{kc}', 't.mojo', {'foo'}, {}, '', {}),
        (f'lib_a_foo6A6A_{kc}', 't.mojo', {'lib_a'}, {}, '', {}),
        (f't_foo6A6A_{kc}', 't.mojo', {'foo'}, {}, '', {}), ('foo_7', la, {'foo'}, {}, '', {}),
        ('foo_7', 't.mojo', set(), {}, '', {}), ('foo_7', 't.mojo', set(), {}, imp, {}),
        ('foo_7', 't.mojo', {'foo_local'}, {}, imp, {}),
        ('foo_7', 't.mojo', set(), {}, '', {('t.mojo', 'foo'): {la}}),
        (f't_foo6A6A_{kc}', 't.mojo', set(), {}, '', {}))]
    check('keep_credit: the compiled file\'s own function that explains a name better, as well '
          'under another name; a cut name of the library\'s module and '
          'of the file\'s; the file at the library\'s path; a name alone unreached; the controls',
          credit,
          [(None, None, []), (None, None, [('foo', la, LOCAL)]),
           ('foo', la, []), ('foo', la, []), (None, None, []), ('foo', la, []),
           (None, None, [('foo', la, UNREACHED)]), ('foo', la, []), ('foo', la, []),
           ('foo', la, []), (None, None, [('-', '-', NO_MATCH)])])
    # the file's own `foo` explains `foo_7` as much as library `foo`, under the very name (the
    # file may launch its own or `a.foo`): the library's when the file reaches `foo` at
    # lib/a.mojo through must-edges only (`sure`, credited), else a row (`SAME_NAME`): a reach
    # through a may-edge only (a call two or more overloads bind, which the compiled call need not
    # take: `reach` without `sure`), an import of it (the file's definition takes the name), a
    # reach at another path; of two library paths, the one it must reach; the controls, no
    # function of the file's, reached through must-edges or a may-edge only: credited
    lb = 'lib/b.mojo'
    two, at = [(la, 'foo'), (lb, 'foo')], {('t.mojo', 'foo'): {la}}
    tie = [keep_credit('foo_7', 't.mojo', text, {'foo'}, {}, fs, {p: {'foo'} for p, _ in fs}, {},
                       r, s) for text, fs, r, s in (
        ('', kfs, at, at), ('', kfs, at, {}), ('', kfs, {}, {}), (imp, kfs, {}, {}),
        ('', kfs, {('t.mojo', 'foo'): {lb}}, {('t.mojo', 'foo'): {lb}}), ('', two, at, at),
        ('', two, at, {}), ('', two, {}, {}))]
    tie += [keep_credit('foo_7', 't.mojo', '', set(), {}, kfs, kdefs, {}, at, s) for s in (at, {})]
    check('keep_credit: a tie with the file\'s own function of the library\'s name: must-reached, '
          'reached through a may-edge only, not reached, imported, reached at another path, one of '
          'two paths must-reached, may-reached, neither; the controls without the file\'s function',
          tie,
          [('foo', la, []), (None, None, [('foo', la, SAME_NAME)]),
           (None, None, [('foo', la, SAME_NAME)]), (None, None, [('foo', la, SAME_NAME)]),
           (None, None, [('foo', la, SAME_NAME)]), ('foo', la, []),
           (None, None, [('foo', la, SAME_NAME), ('foo', lb, SAME_NAME)]),
           (None, None, [('foo', la, SAME_NAME), ('foo', lb, SAME_NAME)]),
           ('foo', la, []), ('foo', la, [])])
    # the definition a credited kernel specializes (`def_line`): a name's one definition, none
    # for a name of no definition; of m.mojo's two `run`s (`A.run` at line 3, `B.run` at 7), the
    # one whose template matches with the most literal characters (`h_one_{n}` over `h_{n}`), the
    # one whose template matches alone; with templates alike, the one the file reaches through
    # must-edges; none for a reach through a may-edge only, a reach of both, no evidence
    two_run = ('struct A:\n    @__name(t"h_one_{n}")\n    fn run[n: Int]():\n        pass\n'
               'struct B:\n    @__name(t"h_{n}")\n    fn run[n: Int]():\n        pass\n')
    dt, alike = def_templates(two_run), def_templates(two_run.replace('h_one_{n}', 'h_{n}'))
    dl = {('m.mojo', 'run'): [3, 7], ('m.mojo', 'one'): [9]}
    check('def_line: one definition, none; two told apart by their templates, by a must-reach; '
          'not by a may-reach, a reach of both, nothing',
          [def_line('one_1_0123abcd', 'm.mojo', 'one', dl, {}),
           def_line('x_1', 'm.mojo', 'x', dl, {}),
           def_line('h_one_7_0123abcd', 'm.mojo', 'run', dl, dt),
           def_line('h_two_7_0123abcd', 'm.mojo', 'run', dl, dt),
           def_line('h_two_7_0123abcd', 'm.mojo', 'run', dl, alike, {7}, {7}),
           def_line('h_two_7_0123abcd', 'm.mojo', 'run', dl, alike, {7}, set()),
           def_line('h_two_7_0123abcd', 'm.mojo', 'run', dl, alike, {3, 7}, {3, 7}),
           def_line('run_7_0123abcd', 'm.mojo', 'run', dl, {})],
          [9, None, 3, 7, 7, None, None, None])
    return {'both': both, 'names': names, 'only': only, 'real': real, 'src': src, 'ufs': ufs,
            'utils': utils}


def summary(n: int, m: int, by: dict[str, int], k: int, j: int) -> str:
    """keep's line about ambiguous.tsv, as the self-test expects it: `n` rows that name a function,
    of `m` test files, by why (`by`, a why's count; one it omits is 0), and `k` rows of kernels
    no function explains, of `j` test files."""
    whys = ['the file neither reaches nor imports the one function of its name',
            'two or more functions match its name alike',
            'a function of the compiled file matches its name as well',
            'the compiled file defines a function of its name too, and reaches no one library one',
            'the compiled file launches its own function of its name too, and nothing in its name '
            'tells which it specializes',
            'the imports name one path and the reaches others',
            'neither the imports nor the reaches decide among the paths',
            'two or more definitions of its function\'s name in one file, and nothing tells which '
            'of them it specializes',
            'the file reaches a function of its name at the path that is no universe definition, '
            'and nothing in its name tells which it specializes',
            'the @__name template that matches its name best is that of a definition of its '
            'function\'s name at the path that is no universe definition']
    return (f'ambiguous.tsv: {n} rows of a function a kernel keep credits to no function may be, '
            f'of {m} test files, by why: ' + ', '.join(f'{w} {by.get(w, 0)}' for w in whys) +
            f'; and {k} rows of kernels no function explains, of {j} test files\n')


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
    vw = ORDER_HEAD + '0\tv.mojo\t1\tsm_100a\n1\tw.mojo\t1\tsm_80\n'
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
            got = keep_ev(o / 'src', st, st / name, o / name)
        said.append((got, buf.getvalue().split('; ', 2)[2:],
                     [(k['file'], k['function']) for k in read_tsv(st / 'kept.tsv')],
                     read_tsv(st / 'ambiguous.tsv')))
    # (an ambiguous.tsv row's `line`, universe.tsv's of its function)
    u_at = {k: str(v[0]) for k, v in def_lines(universe_rows(UNIVERSE.read_text())).items()}
    check('keep: ambiguous.tsv from the real names, the controls', said, [
        (0, [summary(3, 2, {ALIKE: 3}, 0, 0)], [('v_c.nvptx.ll', 'copy_rows_kernel')],
         [dict(file='v_a.nvptx.ll', source='v.mojo', function='_init_block_scaled_scales_gpu',
               path=utils, kernel=real[0], why=ALIKE,
               line=u_at[utils, '_init_block_scaled_scales_gpu']),
          dict(file='v_b.nvptx.ll', source='v.mojo', function='init_vector_gpu', path=utils,
               kernel=real[1], why=ALIKE, line=u_at[utils, 'init_vector_gpu']),
          dict(file='w_a.nvptx.ll', source='w.mojo', function='init_vector_gpu', path=utils,
               kernel=emits['w'][1], why=ALIKE, line=u_at[utils, 'init_vector_gpu'])]),
        (0, [summary(0, 0, {}, 0, 0)],
         [('v_a.nvptx.ll', '_init_block_scaled_scales_gpu'),
          ('v_b.nvptx.ll', 'init_vector_gpu'), ('v_c.nvptx.ll', 'copy_rows_kernel'),
          ('w_a.nvptx.ll', 'init_vector_gpu')], [])])
    # a kernel no rule credits to a function nor names two or more functions for is a row
    # of ambiguous.tsv with function and path `-` (x.mojo's `mystery_kernel_1`), counted in
    # keep's line; the controls, a kernel of the file's own function (`x_own`) and one its
    # own template names (`xt_{n}`): no row
    sx, xd = o / 'nowhere', o / 'nowhere' / 'out' / out_key('x.mojo') / '0'
    xd.mkdir(parents=True)
    (sx / 'order.tsv').write_text(ORDER_HEAD + '0\tx.mojo\t1\tsm_80\n')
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
        got = keep_ev(o / 'src', sx, sx / 'kept', o / 'lib')
    check('keep: a kernel credited to no function, a row with function `-`; the controls',
          (got, buf.getvalue().split('; ', 2)[2:], read_tsv(sx / 'kept.tsv'),
           read_tsv(sx / 'ambiguous.tsv')),
          (0, [summary(0, 0, {}, 1, 1)], [],
           [dict(file='x_a.nvptx.ll', source='x.mojo', function='-', path='-',
                 kernel='mystery_kernel_1', why=NO_MATCH, line='-')]))
    # keep credits a kernel by the name its function gives it (`@__name`, the library's
    # nn/arg_nonzero.mojo read from the tree given, its definition at its universe line, 157: a
    # template at a line of no universe definition is another definition's): kept as
    # `_arg_nonzero_offsets_kernel`; the control, a tree without that file: not kept
    sn, an = o / 'named', src + 'nn/arg_nonzero.mojo'
    (sn / 'out' / out_key('n.mojo') / '0').mkdir(parents=True)
    (sn / 'order.tsv').write_text(ORDER_HEAD + '0\tn.mojo\t1\tsm_80\n')
    (sn / 'out' / out_key('n.mojo') / '0' / 'n_a.nvptx.ll').write_text(
        'define ptx_kernel void @arg_nonzero_gpu_offsets_256_cad0f700() {\n}\n')
    (sn / 'out' / out_key('n.mojo') / '0' / 'n.ll').write_text('x')
    (sn / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
        ['n.mojo', 'sm_80', '0', '1', '-', '900', '0', 'n_a.nvptx.ll', '-', 'yes', '0']) + '\n')
    (o / 'src' / 'n.mojo').write_text('def main():\n    pass\n')
    (o / 'nlib' / an).parent.mkdir(parents=True)
    (o / 'nlib' / an).write_text('\n' * 155 + '@__name(t"arg_nonzero_gpu_offsets_{BLOCK_SIZE}")\n'
                                 'def _arg_nonzero_offsets_kernel[BLOCK_SIZE: Int]():\n'
                                 '    pass\n')
    kept_named = []
    for t in ('nlib', 'nolib'):
        with contextlib.redirect_stdout(io.StringIO()):
            keep_ev(o / 'src', sn, sn / t, o / t)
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
    # `-` (its imports do not say which), is of a file that emitted an uncredited one (each
    # definition at its universe line)
    sp, conv = o / 'pathed', src + 'nn/conv/gpu/'
    u_def = {(p, n): line for p, n, line in universe_rows(UNIVERSE.read_text())}
    f192, k1x5 = conv + 'nvidia/sm100/conv2d_f192_fprop.mojo', \
        conv + 'nvidia/sm100/conv2d_k1x5_fprop.mojo'
    i2c, rdna = conv + 'im2col_matmul_2d.mojo', conv + 'amd/rdna/dispatch.mojo'
    for f, d in ((f192, '@__name(t"pack_fcrs_to_krsc_f192_{dtype}")\ndef _pack_fcrs'),
                 (k1x5, '@__name(t"pack_fcrs_to_krsc_k1x5_{dtype}")\ndef _pack_fcrs'),
                 (i2c, 'def _im2col_nhwc_kernel'), (rdna, 'def _im2col_nhwc_kernel')):
        (o / 'plib' / f).parent.mkdir(parents=True, exist_ok=True)
        (o / 'plib' / f).write_text('\n' * (u_def[f, d.split('def ')[1]] - 1 - d.count('\n'))
                                    + d + '[dtype: DType]():\n    pass\n')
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
    (sp / 'order.tsv').write_text('\t'.join(pq_order[0]) + '\n' + ORDER_AT + ''.join(
        '\t'.join(r.values()) + '\n' for r in pq_order))
    (sp / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(
        '\t'.join([q, 'sm_100a', '0', '1', '-', '900', '0', ks, '-', 'yes', '0']) + '\n'
        for q, ks in (('p.mojo', 'p_a.nvptx.ll,p_b.nvptx.ll'), ('q.mojo', 'q_a.nvptx.ll'))))
    pq_src = {'p.mojo': f'from {f192[len(src):-5].replace("/", ".")} import _pack_fcrs\n'
                        'def main():\n    pass\n', 'q.mojo': 'def main():\n    pass\n'}
    for f, x in pq_src.items():
        (o / 'src' / f).write_text(x)
    with contextlib.redirect_stdout(io.StringIO()):
        got = keep_ev(o / 'src', sp, sp / 'kept', o / 'plib')
    ufns = universe_rows(UNIVERSE.read_text())
    pq_where = lambda n, t: fn_path(n, pq_src[t], [p for p, m in universe_keys(ufns) if m == n])
    pq_kept, none_at = read_tsv(sp / 'kept.tsv'), 'not attempted at revision r1'
    pq_table = [l.split('\t')[:2] + l.split('\t')[3:4] + l.split('\t')[6:8] for l in table(
        ufns, pq_where, pq_order, read_tsv(sp / 'compile.tsv'), pq_kept, [], 'r1', {}, '# h',
        lambda f: digest_of(sp / 'kept' / f), amb=read_tsv(sp / 'ambiguous.tsv')
    ).split('\n')[2:] if l.split('\t')[0] in ('_pack_fcrs', '_im2col_nhwc_kernel')
        and l.split('\t')[3] != '-']
    check('keep: a kept row at the path of the function keep matched (template, prefix and '
          'reaches), a path no rule decides not kept; the table at that path',
          (got, [(k['file'], k['function'], k['path']) for k in pq_kept],
           [(a['file'], a['path']) for a in read_tsv(sp / 'ambiguous.tsv')], pq_table),
          (0, [('p_a.nvptx.ll', '_pack_fcrs', k1x5),
               ('p_b.nvptx.ll', '_im2col_nhwc_kernel', i2c)],
           [('q_a.nvptx.ll', rdna), ('q_a.nvptx.ll', i2c)],
           [['_im2col_nhwc_kernel', '-', 'q.mojo', 'not compiled', 'the file built at sm_100a '
             f'and emitted a specialization keep credits to no function, why: {UNDECIDED}'],
            ['_im2col_nhwc_kernel', i2c, 'p.mojo', 'automation failure', none_at],
            ['_pack_fcrs', f192, 'p.mojo', 'not compiled',
             'the file built at sm_100a and emitted no specialization of it'],
            ['_pack_fcrs', k1x5, 'p.mojo', 'automation failure', none_at]]))
    # two definitions of one name in one file (universe.tsv's two `run`s of int8_matmul.mojo, the
    # methods of two structs at lines 697 and 1045) are two functions: keep credits a kernel to
    # one only by evidence that tells them apart (`def_line`), and the table gives each its rows.
    # With a template each (`h_one_{n}`, `h_two_{n}`), h1.mojo's two kernels: kept, each at its
    # definition's line, a table row each. With none: h3.mojo, reaching the one at 1045 through
    # must-edges (`run@...:1045<`): kept at 1045; h2.mojo, reaching `run` there at no line, and
    # h4.mojo, at 1045 through a may-edge only (`?`): a row per definition (`SAME_NAME_DEF`),
    # and the table's row of the one at 697 gives h2.mojo's why (h4.mojo reaches 1045 only)
    i8, wg = src + 'linalg/matmul/gpu/apple/int8_matmul.mojo', src + 'linalg/w.mojo:go'
    h_seen = []
    for lib, ts, files in (
            ('hlib', ('h_one_{n}', 'h_two_{n}'), {'h1': (['h_one_7_0123abcd', 'h_two_7_0123abcd'],
                                                          '-')}),
            ('hlib0', ('', ''), {'h2': (['run_7_0123abcd'], f'run@{i8}<{wg}'),
                                 'h3': (['run_8_0123abcd'], f'run@{i8}:1045<{wg}'),
                                 'h4': (['run_9_0123abcd'], f'run@{i8}:1045?<{wg}')})):
        rows = [''] * 1047
        for at, s, t in ((697, 'AppleM5Int8MatMul', ts[0]), (1045, 'AppleInt8ActQuant', ts[1])):
            rows[at - 3:at + 1] = [f'struct {s}:', f'    @__name(t"{t}")' if t else '',
                                   '    fn run[n: Int]():', '        pass']
        (o / lib / i8).parent.mkdir(parents=True)
        (o / lib / i8).write_text('\n'.join(rows) + '\n')
        hs, h_order, h_comp = o / f'two_defs_{lib}', [], []
        for r, (t, (ks, reach)) in enumerate(files.items()):
            hd = hs / 'out' / out_key(t + '.mojo') / '0'
            hd.mkdir(parents=True)
            for j, k in enumerate(ks):
                (hd / f'{t}_{j}.nvptx.ll').write_text(f'define ptx_kernel void @{k}() {{\n}}\n')
            (hd / f'{t}.ll').write_text('x')
            (o / 'src' / f'{t}.mojo').write_text('def main():\n    pass\n')
            h_order.append(dict(rank=str(r), path=f'{t}.mojo', bytes='1', arch='sm_80',
                                launches='-', reaches=reach))
            h_comp.append('\t'.join([f'{t}.mojo', 'sm_80', '0', '1', '-', '900', '0', ','.join(
                f'{t}_{j}.nvptx.ll' for j in range(len(ks))), '-', 'yes', '0']) + '\n')
        (hs / 'order.tsv').write_text('\t'.join(h_order[0]) + '\n' + ORDER_AT + ''.join(
            '\t'.join(r.values()) + '\n' for r in h_order))
        (hs / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(h_comp))
        with contextlib.redirect_stdout(io.StringIO()):
            got = keep_ev(o / 'src', hs, hs / 'kept', o / lib)
        h_kept, h_amb = read_tsv(hs / 'kept.tsv'), read_tsv(hs / 'ambiguous.tsv')
        h_rows = [l.split('\t')[2:4] + l.split('\t')[6:8] for l in table(
            ufns, lambda n, t: None, h_order, read_tsv(hs / 'compile.tsv'), h_kept, [], 'r1', {},
            '# h', lambda f, hs=hs: digest_of(hs / 'kept' / f), amb=h_amb).split('\n')[2:]
            if l.split('\t')[:2] == ['run', i8]]
        h_seen.append((got, [(k['file'], k['function'], k['path'], k['line']) for k in h_kept],
                       [(a['file'], a['function'], a['path'], a['why'], a['line']) for a in h_amb],
                       h_rows))
    via = f'(1 of the 1 files that reach it: h2.mojo through go ({src}linalg/w.mojo))'
    check('keep: two definitions of one name in one file, told apart by their templates, by a '
          'must-reach of one; not by a reach at no line, nor by a may-reach; the table by line',
          h_seen,
          [(0, [('h1_0.nvptx.ll', 'run', i8, '697'), ('h1_1.nvptx.ll', 'run', i8, '1045')], [],
            [['697', 'h1.mojo', 'automation failure', none_at],
             ['1045', 'h1.mojo', 'automation failure', none_at]]),
           (0, [('h3_0.nvptx.ll', 'run', i8, '1045')],
            [(f, 'run', i8, SAME_NAME_DEF, d) for f in ('h2_0.nvptx.ll', 'h4_0.nvptx.ll')
             for d in ('697', '1045')],
            [['697', '-', 'no test launches it', 'the files that reach it built and emitted a '
              f'specialization keep credits to no function, why: {SAME_NAME_DEF} {via}'],
             ['1045', 'h3.mojo', 'automation failure', none_at]])])
    # (sweep.tsv is the state's here, so that a table step that does not refuse writes no
    # file of the repository)
    (st / 'ambiguous.tsv').unlink()
    buf, real_sweep = io.StringIO(), SWEEP
    try:
        S.SWEEP = st / 'sweep.tsv'
        with contextlib.redirect_stdout(buf):
            got = table_ev(o / 'src', st, st / 'lib2', U_AT[:8], 'n', '1')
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
                return str(keep_ev(o / 'src', st, st / 'lib', o / 'lib'))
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
                got = result(table_ev, o / 'src', st, st / 'lib2', U_AT[:8], 'n', '1')
        finally:
            S.SWEEP = real_sweep
        return got, buf.getvalue(), (st / 'sweep.tsv').exists()
    with contextlib.redirect_stdout(io.StringIO()):
        keep_ev(o / 'src', st, st / 'lib2', o / 'lib2')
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
        keep_ev(o / 'src', st, st / 'kept', o / 'lib2')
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
            stop = result(keep_ev, o / 'src', st, st / 'kept', o / 'lib2')
    finally:
        os.replace = plain_replace
    new_digest = hashlib.sha256(emitted_c.read_bytes()).hexdigest()
    left = (stop, gens() == g_kept,
            hashlib.sha256((st / 'kept' / 'v_c.nvptx.ll').read_bytes()).hexdigest())
    refused = corpus()
    with contextlib.redirect_stdout(io.StringIO()):
        keep_ev(o / 'src', st, st / 'kept', o / 'lib2')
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


def part_identity(env: dict) -> dict:
    """Checks keep's evidence of which definition a kernel is, in `env['o']` (a part of
    `self_test`: see safe_sweep_test.py): a reach of a function that is no universe definition
    (`OFF_DEF`), a file that launches its own function of a library function's name (`OWN_TOO`),
    and the refusals of an order.tsv with no format line or of another universe.tsv, of a
    universe.tsv of another revision than the sweep's source commit and of a kept.tsv of a keep
    step at another universe.tsv."""
    S, check, o, result, src = env['S'], env['check'], env['o'], env['result'], env['src']

    def small_keep(tag: str, lib: dict[str, str], tests: dict[str, tuple]) -> tuple:
        # a keep step over the library files `lib` (path -> text) and the test files `tests`
        # (name -> (its text, its kernels' names, its `reaches`, its `own`)): its exit, kept.tsv's
        # rows and ambiguous.tsv's
        ss, rows, comp = o / tag, [], []
        for f, x in lib.items():
            (ss / 'lib' / f).parent.mkdir(parents=True, exist_ok=True)
            (ss / 'lib' / f).write_text(x)
        for r, (t, (text, ks, reach, own)) in enumerate(tests.items()):
            d = ss / 'out' / out_key(t + '.mojo') / '0'
            d.mkdir(parents=True)
            for j, k in enumerate(ks):
                (d / f'{t}_{j}.nvptx.ll').write_text(f'define ptx_kernel void @{k}() {{\n}}\n')
            (d / f'{t}.ll').write_text('x')
            (o / 'src').mkdir(exist_ok=True)
            (o / 'src' / f'{t}.mojo').write_text(text)
            rows.append(f'{r}\t{t}.mojo\t1\tsm_80\t-\t{reach}\t{own}\n')
            comp.append('\t'.join([f'{t}.mojo', 'sm_80', '0', '1', '-', '900', '0', ','.join(
                f'{t}_{j}.nvptx.ll' for j in range(len(ks))), '-', 'yes', '0']) + '\n')
        (ss / 'order.tsv').write_text('rank\tpath\tbytes\tarch\tlaunches\treaches\town\n'
                                      + ORDER_AT + ''.join(rows))
        (ss / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(comp))
        with contextlib.redirect_stdout(io.StringIO()):
            got = keep_ev(o / 'src', ss, ss / 'kept', ss / 'lib')
        return (got, [(k['file'], k['function'], k['path'], k['line'])
                      for k in read_tsv(ss / 'kept.tsv')],
                [(a['file'], a['function'], a['path'], a['why'], a['line'])
                 for a in read_tsv(ss / 'ambiguous.tsv')])
    # a test that reaches `B.run` of fp4_matmul.mojo, whose one universe definition is `A.run`
    # (line 166): order.tsv's entry `:-` (`reached`), its kernel `run_...` credited to no
    # function (`OFF_DEF`), not to `A.run`; the controls: a reach of `A.run` (`:166`) credits it
    # there, and a kernel that `A.run`'s template names (`a_run_...`) is `A.run`'s
    fp4, wg = src + 'linalg/matmul/gpu/apple/fp4_matmul.mojo', src + 'linalg/w.mojo:go'
    rows = [''] * 172
    rows[163:167] = ['struct A:', '    @__name(t"a_run_{n}")', '    fn run[n: Int]():',
                     '        pass']
    rows[167:171] = ['struct B:', '', '    fn run[n: Int]():', '        pass']
    main = 'def main():\n    pass\n'
    check('keep: a reach of a function that is no universe definition, no credit (`OFF_DEF`); the '
          'controls: a reach of the definition, a kernel its template names',
          small_keep('off_def', {fp4: '\n'.join(rows) + '\n'}, {
              'off1': (main, ['run_7_0123abcd'], f'run@{fp4}:-<{wg}', '-'),
              'off2': (main, ['run_8_0123abcd'], f'run@{fp4}:166<{wg}', '-'),
              'off3': (main, ['a_run_9_0123abcd'], f'run@{fp4}:-<{wg}', '-')}),
          (0, [('off2_0.nvptx.ll', 'run', fp4, '166'), ('off3_0.nvptx.ll', 'run', fp4, '166')],
           [('off1_0.nvptx.ll', 'run', fp4, OFF_DEF, '166')]))
    # a template two definitions share is no identity: `B.run` (no universe definition) given
    # `A.run`'s `a_run_{n}`, a kernel `a_run_...` is neither's until a must-edge tells them apart:
    # a test reaching `B.run` (`:-`), no credit (`OFF_DEF`, not `A.run`); one that reaches
    # neither, a row (`SAME_NAME_DEF`); one that reaches `A.run` through a may-edge only, a row;
    # one that reaches `A.run` (`:166`) through must-edges, `A.run`'s. With `B.run`'s own
    # `b_run_{n}`, a kernel `b_run_...` is `B.run`'s, no universe definition's (`OFF_NAMED`, not
    # `A.run`); the control, `a_run_...` there, `A.run`'s template alone: `A.run`'s
    seen = []
    for tag, tb, tests in (
            ('same_template', 'a_run_{n}', {
                'st1': (main, ['a_run_1_0123abcd'], f'run@{fp4}:-<{wg}', '-'),
                'st2': (main, ['a_run_2_0123abcd'], '-', '-'),
                'st3': (main, ['a_run_3_0123abcd'], f'run@{fp4}:166?<{wg}', '-'),
                'st4': (main, ['a_run_4_0123abcd'], f'run@{fp4}:166<{wg}', '-')}),
            ('off_template', 'b_run_{n}', {
                'ot1': (main, ['b_run_5_0123abcd'], '-', '-'),
                'ot2': (main, ['a_run_6_0123abcd'], '-', '-')})):
        rows[167:171] = ['struct B:', f'    @__name(t"{tb}")', '    fn run[n: Int]():',
                         '        pass']
        seen.append(small_keep(tag, {fp4: '\n'.join(rows) + '\n'}, tests))
    check('keep: a template a definition that is no universe one shares, no credit until a '
          'must-edge (`OFF_DEF`, `SAME_NAME_DEF`, a may-edge, a must-edge); its own template '
          '(`OFF_NAMED`); the control, the universe definition\'s template alone', seen,
          [(0, [('st4_0.nvptx.ll', 'run', fp4, '166')],
            [('st1_0.nvptx.ll', 'run', fp4, OFF_DEF, '166'),
             ('st2_0.nvptx.ll', 'run', fp4, SAME_NAME_DEF, '166'),
             ('st3_0.nvptx.ll', 'run', fp4, SAME_NAME_DEF, '166')]),
           (0, [('ot2_0.nvptx.ll', 'run', fp4, '166')],
            [('ot1_0.nvptx.ll', 'run', fp4, OFF_NAMED, '166')])])
    # a test that launches its own `_gate_kernel` and reaches the library's (head_rms_norm_rope's,
    # line 260) through must-edges: its two `_gate_kernel_...` kernels, which nothing tells from
    # its own function's, a row each (`OWN_TOO`), not both the library's; a kernel the library's
    # template names (`gate_lib_...`) is the library's; the control: a file that defines a
    # `_gate_kernel` it does not launch (`own` `-`) is credited by its must-reach
    gp, gw = src + 'nn/head_rms_norm_rope.mojo', src + 'nn/w.mojo:go'
    mine = 'def _gate_kernel():\n    pass\n\ndef main():\n    pass\n'
    ks = ['_gate_kernel_1_0123abcd', '_gate_kernel_2_0123abcd']
    reach = f'_gate_kernel@{gp}:260<{gw}'
    seen = []
    for tag, t, tests in (
            ('own_too', '', {'own1': (mine, ks, reach, '_gate_kernel'),
                             'own2': (mine, ks, reach, '-')}),
            ('own_named', '@__name(t"gate_lib_{n}")',
             {'own3': (mine, ks[:1] + ['gate_lib_7_0123abcd'], reach, '_gate_kernel')})):
        rows = [''] * 262
        rows[258:261] = [t, 'def _gate_kernel[n: Int]():', '    pass']
        seen.append(small_keep(tag, {gp: '\n'.join(rows) + '\n'}, tests))
    check('keep: a file that launches its own function of the name and reaches the library\'s, '
          'a row per kernel (`OWN_TOO`); a kernel the library\'s template names; the control: '
          'its own function not launched', seen,
          [(0, [(f'own2_{j}.nvptx.ll', '_gate_kernel', gp, '260') for j in (0, 1)],
            [(f'own1_{j}.nvptx.ll', '_gate_kernel', gp, OWN_TOO, '260') for j in (0, 1)]),
           (0, [('own3_1.nvptx.ll', '_gate_kernel', gp, '260')],
            [('own3_0.nvptx.ll', '_gate_kernel', gp, OWN_TOO, '260')])])
    # the refusals, on off_def's state: keep and the table refuse an order.tsv with no format line
    # (written before it marked may-edges, so that its entries with no `?` would read as
    # must-edges, and before `:-` and `own`) or of another universe.tsv, saying `run order
    # again`, keep keeping nothing; the table refuses a universe.tsv of another revision than
    # the sweep's source commit (the one before 483e1348, as round 15's), and a kept.tsv of a
    # keep step at another universe.tsv or at none recorded (its lines are another revision's);
    # the control: the state at this universe.tsv, refused by neither
    ss, z = o / 'off_def', '0' * 40
    # (order.tsv with no `# read` line: `evident`'s, added by an earlier step, dropped)
    order_text, sweep = ''.join(l for l in (ss / 'order.tsv').read_text().splitlines(True)
                                if not l.startswith(READ_LINE)), ss / 'sweep.tsv'
    kept_text = [(ss / f).read_text() for f in ('kept.tsv', 'ambiguous.tsv')]

    def run(step, *a) -> tuple:
        buf, real_sweep = io.StringIO(), S.SWEEP
        S.SWEEP = sweep
        try:
            with contextlib.redirect_stdout(buf):
                got = result(step, *a)
        finally:
            S.SWEEP = real_sweep
        return got, buf.getvalue(), sweep.exists(), (ss / 'kept.tsv').read_text() == kept_text[0]

    def both_steps(order: str, commit: str = U_AT[:8], kept: list[str] = kept_text,
                   raw: bool = False) -> list:
        # the table and keep on the state at order.tsv `order`, given its evidence first
        # (`evident`) unless `raw` (the checks of the evidence)
        (ss / 'order.tsv').write_text(order)
        for f, x in zip(('kept.tsv', 'ambiguous.tsv'), kept):
            (ss / f).write_text(x)
        return [run(cmd_table if raw else table_ev, o / 'src', ss, ss / 'kept', commit, 'n', '1'),
                run(cmd_keep if raw else keep_ev, o / 'src', ss, ss / 'kept', ss / 'lib')]
    no_line = order_text.replace(ORDER_AT, '')
    other = [x.replace(f'modular/modular@{U_AT}', f'modular/modular@{z}') for x in kept_text]
    none_at = [x.replace(f'; universe.tsv at modular/modular@{U_AT}', '') for x in kept_text]
    fmt = ('order.tsv has no format line (written before it marked may-edges with `?` and '
           'definitions that are no universe definition with `:-`): run order again')
    at_z = f'order.tsv read the universe.tsv at modular/modular@{z}, universe.tsv is at {U_AT}'
    seen = (both_steps(no_line), both_steps(order_text.replace(U_AT, z)),
            both_steps(order_text, 'bead9c4f')[0], both_steps(order_text, kept=other)[0],
            both_steps(order_text, kept=none_at)[0],
            [(g, out.startswith(('table: ', 'keep: ')), w, k)
             for g, out, w, k in both_steps(order_text)])
    again = f'; run `safe_sweep.py keep` again; {sweep} not written\n'
    check('keep and table: an order.tsv with no format line, of another universe.tsv; the table: '
          'a universe.tsv of another revision, a kept.tsv of another universe.tsv, of none; the '
          'control', seen,
          ([(1, f'table: {fmt}; {sweep} not written\n', False, True),
            (1, f'keep: {fmt}; nothing kept\n', False, True)],
           [(1, f'table: {at_z}: run order again; {sweep} not written\n', False, True),
            (1, f'keep: {at_z}: run order again; nothing kept\n', False, True)],
           (1, f'table: universe.tsv is at modular/modular@{U_AT}, not the sweep\'s source commit '
            f'bead9c4f: run `kernel_universe.py universe` at bead9c4f, then order and keep again; '
            f'{sweep} not written\n', False, True),
           (1, f'table: kept.tsv is of a keep step at universe.tsv of modular/modular@{z}, '
            f'universe.tsv is at {U_AT}' + again, False, False),
           (1, 'table: kept.tsv is of a keep step at universe.tsv of no recorded commit, '
            f'universe.tsv is at {U_AT}' + again, False, False),
           [(0, False, True, True), (0, False, True, True)]))
    # the records bound to the bytes they read, on off_def's state: order.tsv's `# read` lines
    # (`READ_LINE`: its test files and its library module with their digests, `sources_changed`)
    # and each compiled file's compile.sha256 (the digest of the bytes compiled,
    # `compiled_changed`): a definition moved in the library, the universe unchanged, is refused
    # by keep and the table (`run order again`, naming the file); so is a changed test file, and a
    # compile of other bytes than order read (`compile it again`), and a directory with no
    # compile.sha256 (a compile that recorded none, its record there); the control, every digest
    # the bytes' and each compile's record verified (`record`, at the fake toolchain MOJO
    # names), by neither
    fl, sums = ss / 'lib' / fp4, {}
    tf = {f'{t}.mojo': o / 'src' / f'{t}.mojo' for t in ('off1', 'off2', 'off3')}
    reads = ''.join(f'{READ_LINE}{p}\t{file_digest(f)}\t{f}\n'
                    for p, f in [(fp4, fl)] + list(tf.items()))
    for t, f in tf.items():
        sums[t] = ss / 'out' / out_key(t) / '0' / 'compile.sha256'
        sums[t].write_text(file_digest(f) + '\n')
        (sums[t].parent / SNAPSHOT).write_text(record(inputs(f, toolchain_lines(toolchain())),
                                                      ir_digests(sums[t].parent)))
    texts = {f: f.read_text() for f in [fl, tf['off2.mojo'], sums['off2.mojo']]}

    def bound(f: pathlib.Path | None = None, text: str | None = None) -> list:
        sweep.unlink(missing_ok=True)
        if f is not None:
            f.unlink() if text is None else f.write_text(text)
        try:
            return [(g, out, w) for g, out, w, _ in both_steps(order_text + reads, raw=True)]
        finally:
            for x, t in texts.items():
                x.write_text(t)
    moved, edited = '\n' + texts[fl], texts[tf['off2.mojo']] + '# x\n'
    seen = (bound(fl, moved), bound(tf['off2.mojo'], edited),
            bound(sums['off2.mojo'], '0' * 64 + '\n'),
            [(g, out.split('\n')[0], w) for g, out, w in bound(sums['off2.mojo'])], bound())
    sha = lambda t: hashlib.sha256(t.encode()).hexdigest()

    def no(why: str) -> list:
        return [(1, f'table: {why}; {sweep} not written\n', False),
                (1, f'keep: {why}; nothing kept\n', False)]
    two = f'{fp4}: its bytes at {fl} are at digest {sha(moved)}, order.tsv records ' \
          f'{sha(texts[fl])}: run order again'
    t2 = f'off2.mojo: its bytes at {tf["off2.mojo"]} are at digest {sha(edited)}, order.tsv ' \
         f'records {file_digest(tf["off2.mojo"])}: run order again'
    c2 = f'off2.mojo: compiled from bytes at digest {"0" * 64} ({sums["off2.mojo"]}), order.tsv ' \
         f'records {file_digest(tf["off2.mojo"])}: compile it again'
    n2 = f'off2.mojo: its compile records no digest of the bytes it compiled ' \
         f'({sums["off2.mojo"]}): compile it again'
    check('keep and table: a definition moved in the library, the universe unchanged; a changed '
          'test file; a compile of other bytes than order read; a compile that recorded none '
          '(refused); the control', seen,
          (no(two), no(t2), no(c2), [(g, out.split('\n')[0], w) for g, out, w in no(n2)],
           [(0, out, True) for out in (seen[4][0][1], seen[4][1][1])]))
    check('keep and table: the control prints no refusal and no message',
          [out.startswith(('table: ', 'keep: ')) for _, out, _ in seen[4]], [False, False])
    return {'off_def': {'ss': ss, 'src': o / 'src',
                        'steps': lambda order, **kw: both_steps(order, raw=True, **kw),
                        'order': order_text + reads, 'sweep': sweep}}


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
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tv.mojo\t1\tsm_80\n')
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
        evident(o / 'src', st)
        with contextlib.redirect_stdout(io.StringIO()):
            got.append((main(['', 'keep', str(o / 'src'), str(st), str(st / 'kept'), '--lib',
                              str(o / 'cutlib')]),
                        [k['function'] for k in read_tsv(st / 'kept.tsv')]))
    check('keep: a cut name against the module\'s file', got,
          [(0, ['init_vector_gpu']), (0, []), (0, [])])
    return {}
