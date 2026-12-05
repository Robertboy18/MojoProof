"""The self-test's checks of the build-directory layout the check's closure reads a module's
package from (sweep_closure.py's `owner`, `built`, `LAYOUT`): a package whose `buildDir` is
configured outside its own directory, in a shared build tree under the workspace, refused with the
rule named, and the same package with Lake's default `buildDir` mapped to it. Parts as
safe_sweep_test.py's docstring says."""
import sweep_closure
import sweep_test_closure as B
import sweep_witness as W


def part_layout(env: dict) -> dict:
    """A workspace `proj` requiring the `path` package `../P` (its module D.X, D/X.lean under P),
    P's lakefile setting `buildDir = "../proj/shared-build/P"` (so Lake writes D/X.olean under the
    workspace's shared-build/P/lib/lean), `lake build M.W` (M.W imports D.X): Lake's own layout
    (the .olean there, none under P); `built` of a theorem importing M.W: refused, its built
    module read as the repository's and its source as P's, the layout rule named (`LAYOUT`); the
    control, P's lakefile with Lake's default `buildDir` and built again: D.X mapped to P's
    .lake/build/lib/lean. Two `lake build`s of three one-line modules: about 10 s of the part's
    time, the cost of Lake's own layout rather than a stand-in."""
    check, result, h = env['check'], env['result'], env['o'] / 'layout'
    lib = 'name = "P"\n{}\n[[lean_lib]]\nname = "D"\n'
    dep = B.project(h, 'P', lib.format('buildDir = "../proj/shared-build/P"\n'),
                    {'D/X.lean': 'def dx := 1\n'})
    lf = ('name = "t"\n\n[[require]]\nname = "P"\npath = "../P"\n\n[[lean_lib]]\n'
          'name = "M"\n')
    cq = B.project(h, 'proj', lf, {'M/W.lean': 'import D.X\ndef w := dx\n'})
    th = h / 'th.lean'
    th.write_text('import M.W\n\nexample : w = 1 := rfl\n')
    shared = cq.resolve() / 'shared-build' / 'P' / 'lib' / 'lean' / 'D' / 'X.olean'
    own = dep.resolve() / W.OLEAN / 'D' / 'X.olean'
    got = [B.lake_build(cq, 'M.W'), shared.is_file(), own.is_file(),
           result(W.built, cq, th, {})]
    (dep / 'lakefile.toml').write_text(lib.format(''))
    got.append(B.lake_build(cq, 'M.W'))
    mods = result(W.built, cq, th, {})
    got.append(mods.get('D.X') if isinstance(mods, dict) else mods)
    check('layout: a package whose buildDir is the workspace\'s shared-build/P: Lake writes its '
          'D/X.olean there; built refused, the rule named; the control, Lake\'s default buildDir: '
          'D.X mapped to the package\'s .lake/build',
          got, [0, True, False,
                f'raised Unbuilt: the module D.X: its built module is the repository\'s '
                f'(shared-build/P/lib/lean/D/X.olean), its source the package at '
                f'{dep.resolve()}\'s: not one package\'s ({sweep_closure.LAYOUT})', 0, own])
    return {}
