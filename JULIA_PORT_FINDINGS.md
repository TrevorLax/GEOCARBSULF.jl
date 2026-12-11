# GeocarbPrecalibration (Julia): Compiled Findings and Recommended Fixes

This file combines two reviews of the Julia package, both from 2026-11-25:

- **§7 of `JULIA_IMPROVEMENTS_AND_FRAMEWORKS.md`** (findings J-01 to J-10). That review compared the
  Julia code with the legacy R/Fortran and the porting design.
- **An independent review of the Julia code on its own.** It covered `src/`, `ext/`, `scripts/`,
  `experiments/` and the unit and workflow tests, and did not consult `legacy/` or the porting
  documents. Its findings are J-11 to J-32.

Nothing was executed for either review; every finding comes from reading the source. Where both
reviews found the same issue, there is one entry and its **Source** line says "both". The §7 IDs are
unchanged, because the code and docs may already refer to them. Line numbers are those of the files on
2026-11-25.

**Severity** uses the scale of `JULIA_IMPROVEMENTS_AND_FRAMEWORKS.md`:

- **High:** can change scientific results or crash a run.
- **Medium:** a latent risk to results, or a risk of limited scope.
- **Low:** maintainability, robustness against bad input, or documentation.

**Related** gives the legacy finding (F-xx) that describes the same behaviour in the R/Fortran, where
one exists.

---

## Summary

| ID | Sev. | Finding | Source |
|---|---|---|---|
| J-03 | **High** (was Medium) | Checkpoints are reused without checking which configuration produced them; files are not written atomically | both |
| J-11 | **High** | Cretaceous stage 2 takes its centres from stage-1 series that did not affect acceptance | independent |
| J-12 | **High** | `gym_factor = 0` passes validation but makes every run fail at the start of the ramp | independent |
| J-13 | **High** | The hindcast figure plots a different temperature (with GEOG) than acceptance used (without) | independent |
| J-01 | Medium | The Cretaceous analysis uses about a third of the intended control ensemble | §7 |
| J-05 | Medium | No pinned environment or Manifest hash is recorded with results | §7 |
| J-14 | Medium | The analysis scripts rebuild inputs from defaults instead of the result's config | independent |
| J-15 | Medium | The docs describe the solar-luminosity term in contradictory ways | independent |
| J-16 | Medium | Stored provenance doesn't describe what actually ran; the config round trip is lossy; load errors are swallowed | independent |
| J-17 | Medium | `n_simulated` counts the whole last chunk, so acceptance rates come out too low | independent |
| J-18 | Medium | `correlation_screen` ranks NaN correlations first | independent |
| J-19 | Medium | `DEFAULT_MODEL_OPTIONS` holds a mutable vector shared by every run | independent |
| J-20 | Medium | "Present day" is assumed to be the last grid step but never checked | independent |
| J-02 | Low | `hindcast` is inconsistent for `run_on_time_centers` results | both |
| J-04 | Low | Re-running a tag overwrites the previous results | §7 |
| J-06 | Low | The `dt` check uses exact floating-point equality | §7 |
| J-07 | Low | `fortran_single_literals` also rounds values the user sets | both |
| J-08 | Low | Non-Float64 inputs run with Float64 constants (type instability) | §7 |
| J-09 | Low | Documentation drift (extended list) | both |
| J-10 | — | ~~No config validation for `seed`~~: already fixed | §7, re-checked |
| J-21 | Low | A NaN mass-balance target is classified NotConverged instead of NaNEncountered | independent |
| J-22 | Low | The 380–350 Ma blend uses different intervals in the solver and in fE/fBB | independent |
| J-23 | Low | `TruncatedPrior` doesn't guard against zero-mass or far-tail truncation | independent |
| J-24 | Low | Windows and proxy rows are not checked for `low ≤ high` | independent |
| J-25 | Low | `run_geocarb!` doesn't check `out.age == f.age` | independent |
| J-26 | Low | `iteration_threshold = 1` passes validation but can never converge | independent |
| J-27 | Low | CSV error positions are approximate; Float32 values don't round-trip | independent |
| J-28 | Low | Tags can collide; unshipped data-file choices are offered | independent |
| J-29 | Low (maint.) | Docstrings refer to legacy files, line numbers and internal documents | independent |
| J-30 | Low (maint.) | `solve_rco2` has three copies of the same Newton loop | independent |
| J-31 | Low (perf.) | Abstract types in the sampling loop; `_assemble` splats every chunk into `cat` | independent |
| J-32 | Low (maint.) | Dead or duplicated code, a docstring/signature mismatch, generic exported names | independent |

---

## High

### J-03: Checkpoints are reused without checking which configuration produced them

- **Where:** `src/precalibration/run.jl:179-226` (`_save_chunk`, `_compute_or_load_chunk`)
- **Source:** both. §7 rated it Medium; it is raised to High here because silently mixing samples
  from different configurations changes the accepted ensemble, which matches the definition of High.
- **Problem:** `_compute_or_load_chunk` loads `chunk_NNNNNN.jld2` whenever the file exists. If the
  seed, sampler, priors, data files, model options or `n_per_chunk` change but the checkpoint
  directory stays the same, chunks from different configurations are silently mixed. A changed
  `n_per_chunk` also changes chunk sizes. `JLD2.jldsave` writes straight to the final path, so a
  crash mid-write leaves a truncated file that the next run tries to load.
- **Fix:**
  1. Write `checkpoint_manifest.toml` into the checkpoint directory. It should hold a hash of
     `config_summary(cfg)` (excluding `output_dir`, `description`, `source`), SHA-256 hashes of the
     input files, and the package version.
  2. On resume, compare the manifest and stop with an `ArgumentError` naming the differing keys.
     Also store the hash inside each chunk file and check it on load.
  3. Write each chunk to `chunk_NNNNNN.jld2.tmp`, then `mv(tmp, final; force = true)`.
- **Test:** run with a checkpoint directory, change `seed`, rerun with the same directory, and expect
  an error. Also test that a truncated chunk file is detected.

### J-11: Cretaceous stage 2 takes its centres from stage-1 series that did not affect acceptance

- **Where:** `src/precalibration/run.jl:55-61`; `experiments/cretaceous/stage1.toml`,
  `stage2.toml`
- **Related:** F-02, F-29
- **Problem:** stage 1 sets `run_on_time_centers = true`. The model therefore runs on the forcing
  centres, and the sampled series that get saved never affect acceptance. Stage 2 sets
  `time_center_from` to the stage-1 result, and `mean_time_forcings` averages those saved series.
  Because the series are independent of acceptance, their mean is the prior centre plus sampling
  noise, so stage 2 carries no information from stage 1. Both stages also use `seed = 3702`, so each
  chunk draws the same constant parameters in both stages. Stage 2 is therefore close to re-filtering
  stage 1 at a tighter threshold.
- **Fix:** in `prepare_precalibration`, after `load_result(cfg.time_center_from)`, stop with an
  error if `get(prev.config, "run_on_time_centers", false) == true`. The message should explain that
  the centres would be uninformative. If the parity run is still wanted, add an explicit opt-in
  config key (for example `allow_uninformative_centers = true`) and record it in provenance. Decide
  with the authors whether stage 2 should use a different seed (F-29).
- **Test:** build a result with `run_on_time_centers = true`, use it as `time_center_from`, and
  expect an error.

### J-12: `gym_factor = 0` passes validation but makes every run fail

- **Where:** `src/model/vegetation.jl:32-34`; `src/model/fluxes.jl:103-104`;
  `src/parameters/options.jl:107-108`
- **Related:** F-09 (the legacy NaN with `gym_fac = 0` has a different cause)
- **Problem:** at `t = start` of `gym_angio_transition`, the ramp gives
  `fE = (1 − gym)·0 + gym = gym_factor·GYM`. With `gym_factor = 0` that is 0. `fE` is a factor in the
  denominator of `silicate_weathering_no_climate`, so the mass-balance target becomes ±Inf and the
  step fails. With the default transition, `start = 130` is a grid point, so **every** run fails at
  130 Ma. `validate` accepts `gym_factor ≥ 0`, and the docstring of `vegetation_fE`
  (`vegetation.jl:17-18`) says `gym_factor = 0` is "well defined".
- **Fix:** require `gym_factor > 0` in `validate(::ModelOptions)` and correct the docstring. If a
  zero factor is scientifically meaningful, define what `silicate_weathering_no_climate` should do
  when `fE = 0` and document it.
- **Test:** `@test_throws ArgumentError ModelOptions(gym_factor = 0)`.

### J-13: The hindcast figure plots a different temperature than acceptance used

- **Where:** acceptance in `src/constraints/percent_outbound.jl:44` and
  `src/precalibration/acceptance.jl:71` (compares `temp + T0`); plotting in
  `src/analysis/hindcast.jl:19, 39` (`include_geog = true` by default) and
  `ext/GeocarbMakieExt.jl:55, 65-66`
- **Related:** F-20
- **Problem:** runs are accepted by comparing `temp + T0` with the Mills windows.
  `plot_model_vs_proxy` calls `hindcast(res)`, which adds each sample's GEOG series, and draws
  `temp + T0 + GEOG` against **the same windows**. The figure doesn't show the fit that was tested,
  so accepted runs can appear to miss the windows, or the reverse.
- **Fix:** have `plot_model_vs_proxy` plot `temp + T0` against the windows (`include_geog = false`),
  or draw the GEOG version against windows shifted with `shift(w, geog)`. If the R figure's
  convention must be kept, label the panel and the caption to say which quantity is shown.
- **Test:** check that the quantity the plot helper passes to `_bands!` matches the one used by
  `percent_outbound`.

---

## Medium

### J-01: The Cretaceous analysis uses about a third of the intended control ensemble

- **Where:** `scripts/analysis_cretaceous.jl:19`
- **Source:** §7
- **Problem:** the control is only `main/ct_out30/result.jld2`, which reaches the `n_sample` cap with
  about 4,400 accepted samples. The intended control is all three 30 % ct seeds (about 13,000
  samples). The script also lacks a 50 % ct control for the stage-1 comparison.
- **Fix:** merge `ct_out30`, `ct_out30_seed11` and `ct_out30_seed2020` with `merge_results`, as
  `scripts/analysis_main.jl:31-36` already does. Add a `ct_out50` control entry for stage 1. Fix
  together with J-14.

### J-05: No pinned environment is recorded for result runs

- **Where:** `.gitignore` (excludes `/Manifest.toml`, `/docs/Manifest.toml`,
  `/benchmark/timing/Manifest.toml`, `/notebooks/Manifest.toml`); `src/precalibration/run.jl:324-330`
- **Source:** §7, re-checked
- **Problem:** published numbers can't be tied to exact dependency versions. Distributions.jl and
  StatsBase can change results between versions; StableRNGs fixes only the random stream.
- **Fix:** commit `reproduce/Project.toml` and `reproduce/Manifest.toml` for the paper runs. Record
  `Base.active_project()`, a SHA-256 of the active Manifest and the `Pkg.dependencies()` versions in
  `provenance`.

### J-14: The analysis scripts rebuild inputs from defaults instead of the result's config

- **Where:** `scripts/analysis_main.jl:63, 79-83`; `scripts/analysis_cretaceous.jl:31-32`
- **Problem:**
  - `analysis_main.jl` reads the prior table, proxies and temperature windows from the default
    `datapath(...)` files with the default `nsig`, not the files and `nsig` the experiment used.
  - `analysis_cretaceous.jl` hard-codes `+ 15` instead of the configured `T0`, and doesn't handle
    `findfirst(==(90.0), r.age)` returning `nothing`.
- **Fix:** read `prior_file`, `proxy_file`, `temperature_file`, `nsig`, `T0` and `cretaceous_age`
  from `r.config` (after J-16, this round trip is reliable). Fail with a clear message if the age is
  not on the grid.

### J-15: The docs describe the solar-luminosity term in contradictory ways

- **Where:** `src/model/result.jl:36, 86, 92`; `src/constraints/windows.jl:61-62`
- **Related:** F-20
- **Problem:**
  - `r.temp = GCM·ln(RCO2) − Ws·t/570` includes the cooling from a fainter Sun.
  - The `GeocarbResult` table says the solar term is "removed".
  - `temperature(r; Ws)` is said to add the solar term "back in", which actually cancels it and
    leaves only the CO2 warming.
  - `temperature_windows` says the windows "include the solar-luminosity effect" and are compared
    with that same `temp + 15`.

  The same quantity is called both "removed" and "included", which invites sign errors in analysis
  and in the paper.
- **Fix:** use one wording everywhere. For example: "`r.temp` includes the solar-luminosity term
  (`−Ws·t/570`). `temperature(r; Ws = p.Ws)` removes it, giving the CO2-only temperature change." Do
  the same in `docs/src/temperature_conventions.md`, and consider renaming the keyword (for example
  `remove_solar = p.Ws`).

### J-16: Stored provenance doesn't describe what ran; config round trip is lossy

- **Where:** `src/precalibration/run.jl:333`; `src/precalibration/config.jl:250`;
  `src/io/outputs.jl:46-50, 85-86`
- **Problem:**
  1. `config_text` is the original TOML text (`cfg.source`). Configs changed with `with_overrides`
     (including `run_experiment.jl --dry-run`) and every experiment expanded from a `[grid]` table
     store text that doesn't describe their actual settings.
  2. `_tomlable` turns `nothing` into `"none"` and ±Inf into strings. The default
     `glacial_intervals` contains `-Inf`, so a saved config can't rebuild its `ModelOptions`.
  3. `load_result` silently replaces an unreadable `config_toml` with an empty `Dict`.
- **Fix:**
  - Treat `config_summary(cfg)` as the authoritative record. Keep `config_text` as "source file
    text", and record in provenance which fields were overridden.
  - Omit `nothing` keys instead of writing `"none"`. TOML 1.0 supports `inf`, `-inf` and `nan`;
    check whether Julia's `TOML.print` writes them, and drop the string conversion if it does.
    Otherwise use one documented encoding and decode it on load.
  - In `load_result`, rethrow parse errors with the file path.
  - Add `ExperimentConfig(res.config)` (or `config_from_summary`) so results can be re-run, and
    test the round trip.

### J-17: `n_simulated` counts the whole last chunk

- **Where:** `src/precalibration/run.jl:273-281, 295-306`; enforced by `few.n_simulated == 20` in
  `test/workflow/test_precalibration.jl`; reported in `scripts/analysis_main.jl:47`
- **Problem:** the run stops once `n_accept_min` samples are accepted and keeps exactly that many,
  but `n_simulated` includes every simulation in the last chunk, including those after the last kept
  sample. `n_accepted / n_simulated` therefore underestimates the acceptance rate. The kept samples
  themselves are fine: they are the first accepted ones within each chunk, so there is no selection
  bias.
- **Fix:** keep `n_simulated` (work done), and add `n_evaluated`: the simulations up to and including
  the last kept sample, that is, the sizes of all earlier chunks plus `o.idx[k]` of the last kept
  sample. Compute acceptance rates from `n_evaluated`, store it in the result and the CSV
  summaries, and update the test.

### J-18: `correlation_screen` ranks NaN correlations first

- **Where:** `src/analysis/correlations.jl:17-19`; used in `scripts/analysis_cretaceous.jl:33, 38`
- **Problem:** `res.constants` holds all 56 constants, including fixed ones (`calib = 0`). A column
  with zero variance has correlation NaN, and `sortperm(abs.(r); rev = true)` puts NaN first because
  Julia sorts NaN as the largest value. The "top 5" would then be fixed parameters. All parameters
  are calibrated in the shipped prior file, so this is latent, but it appears with any other prior
  file.
- **Fix:** drop columns with zero variance (or return them last with a flag), for example by sorting
  with `by = x -> isnan(x) ? -Inf : abs(x)`.
- **Test:** a result with one constant column; check that it is not ranked first.

### J-19: `DEFAULT_MODEL_OPTIONS` holds a mutable vector shared by every run

- **Where:** `src/parameters/options.jl:34, 125-128, 131`
- **Problem:** `glacial_intervals::Vector{Tuple{Float64,Float64}}` can be changed in place. Because
  `DEFAULT_MODEL_OPTIONS` is the shared default of `run_geocarb`, changing it affects every later
  run, skips `validate` and changes the object's hash. `==` is defined without `isequal`, so the
  hash contract also breaks for `0.0` and `-0.0`. That edge case is minor.
- **Fix:** store the intervals as an immutable `Tuple` of pairs (or copy the vector in the
  constructor and never return it). Define `isequal` alongside `==`.

### J-20: "Present day" is assumed to be the last grid step but never checked

- **Where:** `src/sampling/time_series_sampler.jl:104-111` (`x[end]`);
  `src/io/time_arrays_csv.jl:45`; `src/model/geocarb.jl:100` (`t == 0`);
  `src/model/fluxes.jl:87` (first step assumed to be 570 Ma); `src/parameters/time_forcings.jl:58-68`
- **Related:** F-07
- **Problem:** `TimeForcings` only requires ages inside [0, 570], strictly decreasing. A grid that
  ends at 10 Ma would normalise by a value that is not present day and skip the present-day check
  without any warning. A grid that doesn't start at 570 applies the O2 update to the `*_570` initial
  values at its first step.
- **Fix:** require `age[end] == 0` wherever "present" is assumed (in `read_time_arrays`, in the
  samplers' constructors, and in `run_geocarb!`, or in `TimeForcings` itself). Either require
  `age[1] == AGE_MAX` or document what a later start means.

---

## Low

### J-02: `hindcast` is inconsistent for `run_on_time_centers` results

- **Where:** `src/analysis/hindcast.jl:30-39`
- **Source:** both
- **Problem:** with `options = nothing`, `hindcast` reuses the saved outputs (computed on the forcing
  centres) but adds each sample's **sampled** GEOG. With a `ModelOptions`, it reruns the model on
  the sampled forcings, which did not drive acceptance. Both are wrong for Cretaceous results, and
  `plot_model_vs_proxy` inherits the problem (see also J-13).
- **Fix:** when `res.config["run_on_time_centers"] == true`, use the centre forcings and centre GEOG,
  or stop with an informative error.

### J-04: Re-running a tag overwrites the previous results

- **Where:** `scripts/run_experiment.jl:83`
- **Source:** §7
- **Fix:** refuse to overwrite an existing `result.jld2` without `--force`, or use timestamped
  directories plus a `latest` link that `time_center_from` can follow.

### J-06: The `dt` check uses exact floating-point equality

- **Where:** `src/model/geocarb.jl:122-133`
- **Source:** §7
- **Fix:** `isapprox(age[i-1] - age[i], dt; rtol = 1e-9)`.

### J-07: `fortran_single_literals` also rounds values the user sets

- **Where:** `src/parameters/options.jl:193-209`
- **Source:** both
- **Problem:** `convergence_tol`, `newton_damping`, `newton_shrink`, `rco2_bounds` and the
  present-day bounds are all rounded through Float32, so `convergence_tol = 1e-6` silently becomes
  9.99999997e-7. The docstring says only the original decimal literals are rounded.
- **Fix:** round only when a value equals the original default, or document the behaviour in the
  `ModelOptions` table.

### J-08: Non-Float64 inputs run with Float64 constants

- **Where:** `src/parameters/options.jl:179-191`; `src/model/co2_solver.jl`
- **Source:** §7
- **Problem:** `ResolvedConstants` is all Float64, so for Float32 inputs `rco2` changes type inside
  `solve_rco2`, and BigFloat runs use constants with only Float64 precision. The existing test only
  checks the output type.
- **Fix:** make it `ResolvedConstants{T}`, or document the package as Float64-only (plus ForwardDiff
  Duals) and test Duals explicitly.

### J-09: Documentation drift

- **Source:** both; §7 items re-checked
- **Items:**
  - `docs/src/porting_notes.md:49` says "101 runs"; it should be 101 time steps (F-05).
  - The `corrected_newton_derivative` docstring (`options.jl:24`) mentions only the pre-380 Ma
    regime; the code also corrects the blend (F-01).
  - The `read_variance_reduction` docstring (`time_series_sampler.jl:4-6`) claims variance matching
    (F-32).
  - The `run_legacy.R:24-25, 83` comments call `ceil` "not base R" without naming Hmisc (F-13).
  - `CITATION.cff` placeholders remain: `TODO` author names, `OWNER` in `repository-code`, and the
    Zenodo DOI is commented out.
  - **New:** `src/plotting.jl:10` documents a `probs_bands` keyword for `plot_model_vs_proxy`; the
    implementation takes `xlims`.
  - **New:** `vegetation.jl:17-18` says `gym_factor = 0` is "well defined" (see J-12).
  - **New:** the solar-term wording in `result.jl` and `windows.jl` (see J-15).
- **Fix:** correct these together.

### J-10: No config validation for `seed`. **Already fixed.**

- **Source:** §7, re-checked
- **Status:** `validate(::ExperimentConfig)` already checks `cfg.seed >= 0` (`config.jl:88`), and
  `test/workflow/test_config.jl:39` tests it. `run_precalibration` calls `validate` through
  `prepare_precalibration`. No action needed; update §7 of `JULIA_IMPROVEMENTS_AND_FRAMEWORKS.md`.

### J-21: A NaN mass-balance target gets the wrong failure status

- **Where:** `src/model/co2_solver.jl:86-92` (and the same pattern at 106-112 and 121-127)
- **Related:** F-33 (the legacy code behaves the same way)
- **Problem:** the NaN test covers `fw + W + V` but not the target `fwsi_nc`. If the target is NaN,
  the step is NaN, `rco2 > step` is false, and the solver keeps shrinking RCO2 until it reaches
  `iteration_threshold`. The step is reported as `NotConverged` instead of `NaNEncountered`. Model
  outputs are unaffected; only the failure statistics are.
- **Fix:** check `isnan(fwsi_nc)` before the loop and return `NaNEncountered`. To keep strict
  parity, put this behind a `ModelOptions` flag.

### J-22: The 380–350 Ma blend uses different intervals in the solver and in fE/fBB

- **Where:** `src/model/co2_solver.jl:102-105`; `src/constants.jl:51-53`;
  `src/model/vegetation.jl:27, 57-59`
- **Related:** F-10
- **Problem:** the solver blends over 31 Myr ending at 381; `fE` and `fBB` blend over 30 Myr ending
  at 380. At 380 Ma the solver is 1/31 vascular while `fBB` is purely non-vascular. `BLEND_UPPER`
  has no docstring of its own.
- **Fix:** keep it for parity, but make it an explicit `ModelOptions` flag, like
  `corrected_newton_derivative`. Give `BLEND_UPPER` its own docstring.

### J-23: `TruncatedPrior` doesn't guard against zero-mass or far-tail truncation

- **Where:** `src/priors/priors.jl:27-47`
- **Problem:** there is no check that `cdf_upper > cdf_lower`. With a bound far in the upper tail,
  both CDF values round to 1.0 and `quantile_from_unit` can return Inf or a value outside
  `[lower, upper]`; nothing clamps it. The shipped priors don't trigger this.
- **Fix:** check `cdf_upper > cdf_lower` in the constructor. For bounds in the upper tail, work with
  `ccdf` / `invccdf`. Clamp results to `[lower, upper]`.

### J-24: Windows and proxy rows are not checked for `low ≤ high`

- **Where:** `src/constraints/windows.jl:10-14, 35-53`; `src/io/proxy_data.jl:44-46`
- **Problem:** a proxy row with `co2_high < co2` produces an inverted window that rejects every run.
  `Windows` accepts `low > high`.
- **Fix:** validate `co2_low ≤ co2 ≤ co2_high` (where `co2_low` is given) in `read_proxy_data`, and
  `low ≤ high` in the `Windows` constructor.

### J-25: `run_geocarb!` doesn't check `out.age == f.age`

- **Where:** `src/model/geocarb.jl:59`
- **Problem:** only the length is checked. `CretaceousWindowRule` and the analysis code read `r.age`.
- **Fix:** check `out.age == f.age`, or copy `f.age` into `out.age`.

### J-26: `iteration_threshold = 1` passes validation but can never converge

- **Where:** `src/parameters/options.jl:111`; `src/model/co2_solver.jl:87`
- **Problem:** the step at which `count == iteration_threshold` counts as a failure, so a threshold of
  1 allows zero Newton updates.
- **Fix:** require `iteration_threshold ≥ 2`, and say in the table that `N` allows `N − 1` updates.

### J-27: CSV error positions are approximate; Float32 values don't round-trip

- **Where:** `src/io/csv_utils.jl:73, 155-159, 193-200`
- **Problem:**
  - "row N" in `numeric_column` errors is the data-row index plus 1, not the file line, so it's off
    when there are blank lines or multi-line quoted fields.
  - A CRLF inside a quoted field counts as two lines.
  - `repr(::Float32)` writes `1.0f0`, which `parse_number` can't read.
- **Fix:** keep the line number of each record in `CSVTable` and use it in error messages. Count
  CRLF once. Write floats with `string(Float64(x))`, or reject non-Float64 values.

### J-28: Tags can collide; unshipped data-file choices are offered

- **Where:** `src/precalibration/config.jl:107-111, 173-178, 283-296`
- **Related:** F-14
- **Problem:** `default_tag` rounds the threshold to a whole percent, and duplicate grid entries are
  allowed, so two experiments can share one output directory. `_FSR_FILES` offers `LENTON` and
  `PR2011`, whose files are not in `data/`. `validate` catches the missing file, but only later.
- **Fix:** check that tags are unique in `load_experiments`. Remove the unshipped choices or mark
  them unavailable when loading the config.

### J-29: Docstrings refer to legacy files, line numbers and internal documents

- **Where:** throughout `src/` and `ext/`: about 46 `f90:NNN`, 33 `*.R:NN` and 21 `finding F-xx`
  references, plus "improvements doc" (`constant_sampler.jl:7`, `time_series_sampler.jl:53`),
  "TIMING_BENCHMARK_PLAN.md §6.8" (`timing.jl:2`) and "decision D2/D3" (experiment TOMLs).
- **Problem:** read on its own, the package doesn't explain these references. Line numbers drift,
  and the references appear in the rendered API docs.
- **Fix:** move legacy traceability into one table in `docs/src/porting_notes.md`, keyed by function
  name. Docstrings should describe the behaviour, and at most name the F-ID.

### J-30: `solve_rco2` has three copies of the same Newton loop

- **Where:** `src/model/co2_solver.jl:81-129`
- **Problem:** the three loops differ only in how `fw` and the slope are computed. The
  `status == Converged` guards between them do nothing, because the age ranges don't overlap.
- **Fix:** one loop, with a function per regime returning `(fw, slope, nan_flag)`. Every expression
  and its order of operations stays the same, so the parity tests should still pass bit for bit.
  Run the golden-master and legacy comparisons after the change.

### J-31: Abstract types in the sampling loop; heavy final concatenation

- **Where:** `src/precalibration/run.jl:5-15, 307-320`; `src/precalibration/acceptance.jl:61-63`
- **Problem:** `priors::Vector{TruncatedPrior}` (`TruncatedPrior` has an unbound type parameter),
  `sampler::TimeSeriesSampler`, `rule::AcceptanceRule` and `AllOf.rules::Vector{AcceptanceRule}`
  force a runtime method lookup per element per sample. `_assemble` passes every chunk to
  `cat(...; dims)` as a separate argument, which gets slow to compile and run with thousands of
  chunks.
- **Fix:** measure first, because the model probably dominates. If it matters, make
  `PrecalibrationSetup` parametric in the sampler and rule types, use a concrete prior vector, and
  preallocate the assembled arrays instead of splatting.

### J-32: Dead or duplicated code, a docstring/signature mismatch, generic exported names

- **Problem:**
  - `proxy_step_index` (`proxy_data.jl:56-65`) repeats the binning in `co2_windows`, and both guess
    `dt` from the first two ages with a hard-coded fallback of `10.0`.
  - `shift`, `quantile_from_cdf`, `forcing_matrix` and `isfailure` aren't used inside `src/`.
  - The exported names `update`, `validate` and `temperature` are very generic and may clash with
    other packages.
- **Fix:** share one binning helper that takes `dt` explicitly. Move test- or legacy-only helpers
  next to their users or mark them internal. Consider more specific names (for example
  `update_params`), or stop exporting these names.

---

## Open questions (method, not code)

1. **F-32, with a units issue:** `inverse_wishart_dof` computes `ν = n + 3 + ⌈2·max σ²/(1 − f)⌉`,
   adding a count to σ² in each forcing's own units. Changing Sr's units would move ν away from 193
   and change the tail weight of its prior. What was `f_var_red` meant to achieve?
2. **Pairing of seeds:** every supplemental experiment uses `seed = 3702`, so they share random
   numbers with each other. The control they are compared against (`main` `ct_out50`) uses
   1234 × 15 = 18510, so the control comparisons are not paired. Was that intended?
3. **F-29:** should the two Cretaceous stages share a seed? See J-11.

## Tests to add

- Checkpoint resume after a config change, and a truncated chunk file (J-03).
- `time_center_from` pointing at a `run_on_time_centers` result (J-11).
- `ModelOptions(gym_factor = 0)` (J-12).
- The plotted temperature matches the accepted quantity (J-13).
- Round trip `config_summary → save → load → ExperimentConfig` (J-16).
- `n_evaluated` matches the index of the last kept sample (J-17).
- `correlation_screen` with a constant column (J-18).
- Changing `DEFAULT_MODEL_OPTIONS` is impossible or has no effect (J-19).
- A grid that doesn't end at 0 is rejected (J-20).
- A NaN target gives `NaNEncountered` (J-21, if the fix is adopted).

## Suggested order of work

1. J-03, J-11, J-12, J-13: these affect results or how results are presented.
2. J-16 then J-14 and J-01: reliable configs first, then analysis scripts that use them.
3. J-17, J-18, J-19, J-20, J-05.
4. J-15 and J-09 together (one documentation pass), then J-29.
5. The remaining Low items. Do J-30 only with the parity tests in place.
