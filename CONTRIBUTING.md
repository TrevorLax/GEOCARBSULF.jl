# Contributing

Contributions, bug reports and questions are welcome. Everyone taking part is expected
to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Reporting bugs and requesting features

Open an [issue](../../issues/new/choose) using the bug-report or feature-request form.
For a bug, include a minimal example, the full error message, and the output of
`versioninfo()` and `Pkg.status()`. If you suspect a numerical difference from the
original R/Fortran code, say whether `test/legacy_comparison/run_comparison.jl` passes.

## Getting help

Ask usage questions in GitHub Discussions, or open an issue. The documentation
(model, precalibration, experiments, API) is the first place to look.

## Pull requests

1. Fork, create a branch, and install the git hooks once (see *Git hooks* below).
2. Make your change with tests, and add an entry to the top, unreleased section of
   `CHANGELOG.md`. Every change needs one; there is no label to skip it.
3. Run the test suite. The pre-push hook runs the golden test and the live comparison
   with the original R/Fortran code on every push; run them by hand if you skip the
   hooks.
4. Build the documentation (`julia --project=docs docs/make.jl`). This also runs every
   `jldoctest`. After an intended change of output, regenerate the expected output
   with `doctest(GEOCARBSULF; fix = true)` (see the header of `docs/make.jl`)
   and review the diff. If you changed `notebooks/tour.jl` or
   `notebooks/tour_helpers.jl`, first regenerate the "Notebook tour" page with
   `julia --project=notebooks -t auto notebooks/build.jl --docs-page` (15-30 minutes;
   level C needs R and a Fortran compiler) and commit `docs/src/generated/` and
   `notebooks/GEOCARBSULF_tour.ipynb`; otherwise the build fails.
5. Open the pull request and fill in the template, including exactly one of the two AI
   boxes. CI must be green. The required checks are "CI result", "Legacy comparison",
   "Documentation", "Formatting", "Metadata", "Changelog and AI usage" and "Lint".

## Git hooks

The hooks in `.pre-commit-config.yaml` run with [prek](https://github.com/j178/prek)
(`pre-commit` reads the same file). Install prek (for example `uv tool install prek`,
`pipx install prek` or the standalone installer), then, once per clone:

```text
prek install                               # pre-commit and pre-push hooks
```

Then run every hook once over all files. The `legacy/` guard has to be skipped for that
run, and the syntax for setting `SKIP` depends on the shell:

```bat
rem cmd.exe
set "SKIP=legacy-untouched"
prek run --all-files
set "SKIP="
```

```powershell
# PowerShell
$env:SKIP = "legacy-untouched"; prek run --all-files; Remove-Item Env:SKIP
```

```sh
# bash, zsh (Git Bash, Linux, macOS)
SKIP=legacy-untouched prek run --all-files
```

In cmd and PowerShell, `SKIP` stays set until you clear it, and while it is set every
later commit skips that hook too. Always clear it, as above.

- **On commit:** whitespace, end-of-file and line-ending fixes, YAML/TOML checks,
  actionlint and zizmor on the workflows, JuliaFormatter, and a guard that refuses
  changes to `legacy/`.
- **On push:** `scripts/ci/check_changes.jl` (CHANGELOG entry and AI usage, the same
  check as the "Changelog and AI usage" CI job), the `regression` test group, the full
  live comparison with the original R/Fortran code (needs R; see
  `test/legacy_comparison/README.md`), and the documentation build when docs or
  docstrings may have changed.

The formatter is JuliaFormatter 2.x, pinned exactly in `tools/format/Project.toml`; the
hook and the "Formatting" CI check use that environment, so they always agree. To
format everything by hand: `prek run juliaformatter --all-files`.

Hooks can be skipped (`git commit --no-verify`, or the `SKIP` variable set to a
comma-separated list of hook ids as above), but CI runs the same checks and `main`
requires them.

## AI-assisted contributions

You may use generative-AI tools, but you must:

- say in the pull request which tools you used and for what (the template asks);
- understand, review and test every AI-assisted change yourself, because you are
  responsible for it;
- not submit AI output you could not explain in review.

AI-assisted changes say so in their `CHANGELOG.md` entry, and the project-level report
is kept in [`AI_USAGE.md`](AI_USAGE.md). CI checks that:

- exactly one AI box of the pull-request template is ticked;
- every AI tool named in a commit's `Co-Authored-By` trailer is listed in the *Tools*
  table of `AI_USAGE.md`, and the CHANGELOG entry mentions AI;
- if the *Summary* of `AI_USAGE.md` changes, the paper's *AI usage disclosure* changes
  too.

Pull requests opened by Dependabot are exempt from the CHANGELOG and disclosure rules.

## Code guidelines

- **Style**: [BlueStyle](https://github.com/JuliaDiff/BlueStyle) (`.JuliaFormatter.toml`).
  Keep the physics variable names of Berner / the Fortran (`Fwsi_0`, `dlsy`, …) so the
  code can be traced to the literature, and document each one.
- **Tests**: every change needs a test. Run `julia --project=. -e "using Pkg; Pkg.test()"`.
  The pre-push hook runs `test/legacy_comparison/run_comparison.jl` on every push.
- **Tolerances and fixtures**: the agreement with the Fortran is judged with
  `test/tolerances.toml`. Changing it, the golden fixtures in `test/fixtures/fortran/` or
  anything in `legacy/` needs a CHANGELOG entry that names it ("tolerance", "fixture",
  "legacy/") and explains why; CI enforces this.
- **Do not "simplify" the model expressions** in `src/model/co2_solver.jl` and
  friends. They follow the Fortran's order of operations so that results agree to
  rounding error.

## Versioning

The package follows [semantic versioning](https://semver.org), with one extra promise
for all of version 1.x.

### The 1.x contract

**With default options, the model passes the legacy comparison within
`test/tolerances.toml`.** `ModelOptions()` reproduces `run_geocarb.f90` (and, with the
supplemental settings, `run_geocarb_supp.f90`). The live comparison
(`test/legacy_comparison/`) and the golden test (`test/regression/`) both run the
default options and are required checks.

The contract covers the model core and what the comparison checks: the input
pipeline, the prior transform, the model outputs and % outbound. It does **not** cover
the precalibration workflow (samplers, random streams, chunking, acceptance rules),
which differs from the R code by design (`docs/src/porting_notes.md`).

| release | allowed changes | output with default options |
|:--|:--|:--|
| 1.x.**y** (patch) | bug fixes in the port, speed-ups, documentation, refactors | unchanged (within tolerance) |
| 1.**x**.0 (minor) | new opt-in flags, new experiments, analyses or readers, new public names | unchanged (within tolerance) |
| **2**.0.0 (major) | defaults change to the corrected behaviour; the flags are removed | may change; every change documented |

"Within tolerance" rather than bit-for-bit: a new Julia version or maths library can
move the last digits, and no flag can switch that off. The weekly job runs the
comparison with the newest toolchain to catch such drift.

### When a change needs a flag

**Exactly when it alters the output of something the legacy comparison checks.**
Refactors, speed-ups, fixes of bugs in the Julia port (which bring it closer to the
legacy code) and new features off the legacy path need no flag.

A change that does need one becomes a `ModelOptions` field that:

1. is named after its fix and is `false` by default: **`false` = legacy**
   (`float64_literals`, `corrected_newton_derivative`, `report_nan_target`,
   `unified_vascular_blend`, `stop_on_failure`);
2. cites its finding (F-xx) in the `ModelOptions` docstring and in
   `docs/src/porting_notes.md`;
3. is listed in `LEGACY_FIX_FLAGS` in `src/parameters/options.jl`. The test of
   `is_legacy` fails until every option is in exactly one of its three groups (fix
   flags, values hard-coded in the Fortran, inputs of the legacy code);
4. has a test that the default is unaffected (the legacy comparison and golden test
   still pass) and a test of the new behaviour.

`is_legacy(options)` says whether a set of options
reproduces the legacy code, and every precalibration result records it as
`legacy_compatible` in its provenance.

### What is frozen in 1.x

The public API is every exported name plus the names declared `public` in
`src/GEOCARBSULF.jl` (Julia's `public` keyword); the documentation lists only
these, and everything else is on the "Internals" page and may change in any release.
Through 1.x the following only grow, never shrink or change meaning:

- public names and their documented signatures;
- the fields of `ModelOptions`, `ExperimentConfig` and `GeocarbResult`;
- the keys of experiment TOML files, including those named after the R driver
  (`param_choice`, `fsr_choice`, `data_choice`, `tag_suffix`);
- result files. `load_result` reads every earlier `format_version` for as long as the
  package exists, so the layout only changes by raising `RESULT_FORMAT_VERSION` in
  `src/io/outputs.jl` and keeping a reader for the old layout. The `StepStatus` codes
  stored in them (`Converged = 0` to `NotRun = 6`) are never renumbered or reused.

`test/quality/test_api.jl` compares the public names, the struct fields and the TOML
keys with the lists in `test/quality/api/`. If it fails, either undo the change or, for
an addition in a minor release, update the list and name the addition in
`CHANGELOG.md`. A removal or rename waits for 2.0.

The `[compat]` floor for Julia is 1.13, the stable release when 1.0.0 was prepared.
Raising it later is allowed in a minor release: Julia's package manager keeps users of
older Julia versions on the last release that supports them.

### Version 2.0 and the `release-1.x` branch

When 2.0 is prepared, a `release-1.x` branch starts from the last 1.x tag. It keeps the
legacy comparison as a required check and receives bug fixes as 1.x.y patch releases;
anyone reproducing the published results uses 1.x. On `main`, 2.0 switches the defaults
to the corrected behaviour and deletes the flags and the legacy code paths behind them.
The defaults of three experiment settings change with them: `reject_failed_runs`,
`time_sampler`, and `run_on_time_centers` in the Cretaceous experiment files. The 1.x
contract does not cover these, but they keep their present defaults until 2.0 all the
same. `docs/src/porting_notes.md` ("Defaults that change in version 2.0") lists them all.
The legacy comparison then stops being a test of `main`; its place is taken by
reference outputs of the last 1.x release, with every intended difference listed in
`CHANGELOG.md`.

## Adding a constant parameter or forcing

1. add the name to `CONSTANT_PARAMETER_NAMES` (or `TIME_FORCING_NAMES`) and its
   description and units to `PARAMETER_INFO` in `src/parameters/names.jl`;
2. add the field to `ConstantParams` (or `TimeForcings`);
3. add the row (or columns) to the input CSV in `data/`;
4. use it in `src/model/`, and add a unit test and a note in `docs/src/porting_notes.md`.

## Adding a model variant

Add a `ModelOptions` field whose default keeps today's behaviour, implement it,
validate it in `validate_options(::ModelOptions)`, and test both the default (the legacy
comparison must still pass) and the new behaviour. Put it in one of the three groups in
`src/parameters/options.jl` that `is_legacy` uses: a fix of a legacy quirk goes in
`LEGACY_FIX_FLAGS` and follows the flag rules under *Versioning*; a Fortran constant
made adjustable goes in `FORTRAN_FIXED_OPTIONS`; a setting the legacy code already took
as an input goes in `LEGACY_INPUT_OPTIONS`. Adding a field is allowed in a minor
release; update `test/quality/api/` (see *What is frozen in 1.x*).

## Regenerating fixtures

See `test/fixtures/README.md` and `test/legacy_comparison/README.md`.
