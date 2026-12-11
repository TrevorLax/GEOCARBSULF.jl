# GEOCARB-precalibration → Julia: Rewrite Plan

**Status:** plan only. No code has been written or changed.
**Scope:** every R script in `R/` plus both Fortran subroutines in `fortran/src/` (`run_geocarb.f90`, `run_geocarb_supp.f90`).
**Companion document:** `JULIA_IMPROVEMENTS_AND_FRAMEWORKS.md` covers the defects found in the current code, package choices and longer-term improvements. This plan refers to those findings by ID (for example **F-03**).

---

## 1. Goals and guiding principles

| Goal | What it means in practice |
|---|---|
| **Faithful first, better second** | Version 1.0 reproduces the Fortran model within floating-point tolerance and keeps the R workflow's statistical behaviour. Every intentional change in behaviour sits behind an option that is off by default, and each one is recorded in `docs/src/porting_notes.md`. |
| **Robust** | Inputs are checked at the boundary (CSV schema, parameter names, age grid). The model never throws in the middle of a run; numerical failures are returned as explicit status codes. |
| **Readable** | Parameters are referred to by **name**, never by position. The model is split into small, pure functions that mirror the equations in Berner (2004/2006) and Park & Royer (2011). |
| **Maintainable and extensible** | A single model function with an options struct replaces the two copy-pasted Fortran subroutines. Experiments are config files, not edited scripts. Plotting is optional and lives in a package extension. |
| **Tested** | Golden-master tests against the existing Fortran, unit tests for each physics piece, statistical tests for the samplers, and an end-to-end smoke test, all run in CI. |
| **Documented** | Every exported name has a docstring, and a Documenter.jl site covers the model equations, parameter reference, experiment guide and R→Julia mapping. |

**Non-goals for v1.0:** changing the science (priors, windows, acceptance rule), new calibration methods (MCMC/ABC), or producing figures pixel-identical to the R ones.

**Target Julia:** `julia = "1.10"` in `[compat]` (1.10 is the current LTS). CI also tests the latest stable release (1.13 at the time of writing).

---

## 2. What exists today

### 2.1 Inventory and data flow

```
input_data/*.csv
   │  parameterSetup.R, getData.R, model_setup.R        (globals via source())
   ▼
priors (68 params) + time-array centres/σ (12 × 58) + proxy data
   │  constraints.R                                      → windows$co2, windows$temp (58 × 2)
   │  lhs_sampling*.R  (randomLHS → truncated N/LN quantiles; rInvWishart → mvrnorm)
   ▼
model_run*.R → run_geocarb*F.R → .Fortran('run_geocarb[_supp]')   (58 time steps, 570→0 Ma)
   │  percent_outbound.R                                 (fraction of steps outside windows)
   ▼
accepted samples → output/*.RData
   │  analysis_and_plots.R, analysis_supplemental_experiments.R, cretaceous_experiment.R
   ▼
figures/*.pdf, output/*.csv, numbers printed to console
```

| File | Lines | Role | Julia destination |
|---|---:|---|---|
| `fortran/src/run_geocarb.f90` | 572 | GEOCARBSULFvolc model | `src/model/*.jl` |
| `fortran/src/run_geocarb_supp.f90` | 607 | Same model plus GYM/timing/ΔT2x-ramp experiments | merged into `src/model/*.jl` via `ModelOptions` |
| `run_geocarbF.R`, `run_geocarb_suppF.R` | 69 / 75 | `.Fortran` wrappers, positional reordering | removed (no FFI needed) |
| `model_run.R`, `model_run_supp.R` | 75 / 76 | Builds `Matrix_56`/`Matrix_12` from index vectors | removed (named structs) |
| `parameterSetup.R` | 207 | Reads priors and time arrays, Goddéris switch, fAw/fA normalisation, index juggling | `src/io/priors_csv.jl`, `src/io/time_arrays_csv.jl`, `src/parameters/*.jl` |
| `model_setup.R` | 121 | Switches (`fSR_choice` …), bounds, preliminary run | `src/precalibration/config.jl` |
| `getData.R` | 39 | Reads proxy CSV, filters proxy types, maps data to steps | `src/io/proxy_data.jl` |
| `constraints.R` | 85 | CO2 and temperature windows | `src/constraints/windows.jl` |
| `percent_outbound.R` | 23 | % outbound metric | `src/constraints/percent_outbound.jl` |
| `time_series_df.R` | 25 | Inverse-Wishart degrees of freedom | `src/sampling/time_series_sampler.jl` |
| `lhs.R`, `lhs_supp.R`, `lhs_cret.R` | 111 / 105 / 109 | Experiment wrappers (near-duplicates) | `src/precalibration/run.jl` + TOML configs |
| `lhs_sampling.R`, `_supp.R`, `_cret.R` | 189 / 184 / 192 | Core sampling loop (near-duplicates) | `src/precalibration/run.jl`, `src/sampling/*.jl`, `src/precalibration/acceptance.jl` |
| `lhs_driver.R`, `_supp.R`, `_cret.R` | 96 / 96 / 73 | Experiment grids, seeds, file copies | `experiments/**/*.toml` + `scripts/run_experiments.jl` |
| `run_experiment.R` | 147 | Single-experiment entry point with CONFIG block | `scripts/run_experiment.jl` + `experiments/example.toml` |
| `analysis_and_plots.R` | 855 | Quantiles, hindcasts, KDEs, ESS numbers, correlations, ACFs, figures | `src/analysis/*.jl` + `ext/GeocarbMakieExt.jl` + `scripts/analysis_main.jl` |
| `analysis_supplemental_experiments.R` | 543 | Same for supplemental runs | reuses `src/analysis/*.jl`; `scripts/analysis_supplemental.jl` |
| `cretaceous_experiment.R` | 360 | Cretaceous analysis, writes `par_time_mean_cret.csv` | `scripts/analysis_cretaceous.jl` |
| `time_series_plot.R` | 37 | Plot helper | `ext/GeocarbMakieExt.jl` |
| `install_packages.R` | 26 | Package installs (many unused) | `Project.toml` / `Manifest.toml` |

### 2.2 Behaviour the port must reproduce (the "parity contract")

These are the observable semantics of `run_geocarb.f90`. The golden tests in §6 check them.

1. **Time grid.** `age = 570:-10:0` (58 steps). `Dt = 10` is hard-coded (`run_geocarb.f90:273`) and does not depend on `age`.
2. **Initial state** comes from the `*_570` parameters. `dlsa` and `dlca` are derived by mass balance (`:291-292`). `RCO2` is seeded at 10 (`:276`) and then carried from step to step.
3. **Per-step order of operations** (`:300-568`):
   GCM factor, with the glacial multiplier for 260–330 Ma and ≤ 40 Ma
   → vegetation factors `fE`, `fBB` (these use the *previous* step's RCO2)
   → source fluxes → isotope fractionations → burial fluxes
   → Sr/volcanic weathering (`Xvolc`, `fvolc`)
   → O2 update (skipped at t = 570)
   → `fwsi_no_climate`
   → damped Newton solve for RCO2 (one of three regimes: >380, 380–350 blended, ≤350)
   → range check (0.6 < RCO2 < 200)
   → reservoir and isotope updates
   → outputs.
4. **Outputs per step:** `co2 = 250·RCO2`, `o2 = 100·O2/(O2+143)`, `temp = GCM·ln(RCO2) − Ws·t/570`.
5. **Failure semantics.** `failed_run` is **reset at every step** (`:302`). A failed step sets `co2` and `o2` (but **not** `temp`) to `+Inf` (`:561-566`). The present-day check (19–23 % O2, 0.8 < RCO2 < 1.2) applies only at `t == 0`. Later steps keep running from whatever state is left over.
6. **Solver details.** Convergence is declared when `|RCO2/RCO2_old − 1| ≤ 0.01`. Each update is damped by 0.9, with a fallback of ×0.2 shrinkage. The iteration count is capped by `iteration_threshold` (10 in `parameterSetup.R:15`). NaN detection marks the step failed.
7. **Supplemental variant** (`run_geocarb_supp.f90`) differs only in:
   - the configurable gymnosperm→angiosperm transition ages;
   - `GYM·gym_fac` during the transition ramp;
   - a ΔT2x ramp from 1 to `GLAC` over (40, 130] Ma when `dT2X_fac ≥ 0`.
   With `(130, 80, 1, −1)` it must equal the main model **exactly**. `analysis_supplemental_experiments.R` already relies on this when it hindcasts the control ensemble.

Known quirks are kept for parity and recorded in the improvements document. They are: the single-precision literals (**F-05**), the Newton derivative that is only valid when `exp_fnBb = 0.5` (**F-01**), the inconsistent /31 and 381 blending weights (**F-10**), and the per-step failure reset (**F-08**).

---

## 3. Target architecture

### 3.1 Package layout

One registered-style package, `GeocarbPrecalibration.jl`. The model core does not depend on the workflow code, so it can be split out later as its own `GEOCARBSULFvolc.jl` (see improvements doc §4).

```
GeocarbPrecalibration/
├── Project.toml                        # [compat] bounds; no Manifest (package convention)
├── reproduce/Project.toml + Manifest.toml   # pinned environment for reproducing the paper runs
├── README.md  LICENSE (GPL-3.0)  CITATION.cff  CHANGELOG.md  .gitattributes  .JuliaFormatter.toml
├── src/
│   ├── GeocarbPrecalibration.jl        # module, exports, includes; nothing else
│   ├── constants.jl                    # named constants: PLEISTOCENE_CO2_PPM=250, O2_MASS_PRESENT=38, O2_PCT_DENOM=143, AGE_MAX=570, ...
│   ├── parameters/
│   │   ├── constant_params.jl          # ConstantParams{T}: 56 documented fields, by-name construction
│   │   ├── time_forcings.jl            # TimeForcings{T}: 12 named vectors + age grid
│   │   ├── options.jl                  # ModelOptions: vegetation timing, gym factor, ΔT2x ramp, glacial intervals, solver settings
│   │   └── names.jl                    # canonical name lists, unit strings, descriptions (single source of truth)
│   ├── model/
│   │   ├── result.jl                   # GeocarbResult, StepStatus enum, temperature conventions
│   │   ├── numerics.jl                 # nanpow, nanlog (Fortran-like NaN instead of DomainError)
│   │   ├── climate.jl                  # gcm_factor, glacial_state
│   │   ├── vegetation.jl               # vegetation_fE, carbonate_fBB
│   │   ├── fluxes.jl                   # source_fluxes, burial_fluxes (return NamedTuples)
│   │   ├── strontium.jl                # volcanic_weathering (Roc, Rg, Xvolc, fvolc)
│   │   ├── co2_solver.jl               # solve_rco2 for the three vegetation regimes
│   │   ├── state.jl                    # ReservoirState (masses, isotopes), initial_state, update_state
│   │   └── geocarb.jl                  # run_geocarb / run_geocarb! (time loop only, ~60 lines)
│   ├── io/
│   │   ├── csv_utils.jl                # BOM / CRLF / CR-only tolerant reading, schema validation
│   │   ├── priors_csv.jl               # GEOCARB_input_summaries_calib_*.csv → PriorTable
│   │   ├── time_arrays_csv.jl          # GEOCARB_input_arrays_*.csv → TimeArrayPrior (centres, σ; Goddéris switch; normalisation)
│   │   ├── proxy_data.jl               # CO2 proxy CSV → ProxyData (type filter, step mapping)
│   │   ├── temperature_data.jl         # Mills et al. 2019 CSV → TemperatureData
│   │   └── outputs.jl                  # save/load PrecalibrationResult (JLD2 + CSV summaries + provenance)
│   ├── priors/priors.jl                # truncated Normal / LogNormal from PriorTable
│   ├── sampling/
│   │   ├── lhs.jl                      # random_lhs(rng, n, d)
│   │   ├── constant_sampler.jl         # LHS → truncated prior quantiles
│   │   └── time_series_sampler.jl      # inverse-Wishart dof, IW+MvNormal sampler, normalisation rules
│   ├── constraints/
│   │   ├── windows.jl                  # co2_windows, temperature_windows → Windows
│   │   └── percent_outbound.jl
│   ├── precalibration/
│   │   ├── config.jl                   # ExperimentConfig (@kwdef), TOML load + validation
│   │   ├── acceptance.jl               # AcceptanceRule types: OutboundRule(:co2/:temp/:both), CretaceousWindowRule, AllOf
│   │   └── run.jl                      # run_precalibration: chunked, threaded, deterministic, resumable
│   └── analysis/
│       ├── summaries.jl                # parameter/time-series quantiles, prior vs posterior table (som_parameters_table)
│       ├── hindcast.jl                 # re-run ensembles, model quantiles
│       ├── sensitivity_numbers.jl      # ΔT2x, GLAC, ΔT2x·GLAC ranges, Pr(ΔT2x ≥ 6), KDEs, Park & Royer comparison
│       └── correlations.jl             # Pearson/Spearman screens, ACF quantiles
├── ext/GeocarbMakieExt.jl              # all figures; loads only when CairoMakie is loaded
├── data/                               # copy of input_data/ (unchanged content; normalised line endings)
├── experiments/
│   ├── main/grid.toml                  # thresholds × {c, t, ct}, seeds
│   ├── main/ct_out30_extra_seeds.toml  # the two additional 30 % ct runs
│   ├── supplemental/*.toml             # gym, timing, gym+timing, dT2X, gym+timing+dT2X
│   └── cretaceous/{stage1,stage2}.toml
├── scripts/                            # thin CLIs: run_experiment.jl, run_experiments.jl, analysis_*.jl
├── test/                               # see §6
├── benchmark/benchmarks.jl             # BenchmarkTools suite (model run, samplers)
├── docs/                               # Documenter.jl
└── legacy/                             # untouched R/ and fortran/ until parity sign-off (test oracle)
```

### 3.2 Core types (signatures only)

```julia
"""
    ConstantParams{T<:Real}

The 56 time-invariant GEOCARBSULFvolc parameters. Field order matches the order
the original Fortran expected. Construct by name; positional construction is not exported.
"""
Base.@kwdef struct ConstantParams{T<:Real}
    "Activation energy for dissolution of Mg/Ca silicates on land (0.03 ≈ 20 kJ/mol). Berner (2004) p. 28."
    ACT::T
    "Activation energy for dissolution of carbonates on land."
    ACTcarb::T
    # ... 54 more fields, each with the docstring taken from run_geocarb.f90:49-104
    kwcy::T
end

ConstantParams(d::AbstractDict{Symbol}) -> ConstantParams   # errors on missing or unknown names
Base.Vector(p::ConstantParams); ConstantParams(names, values)  # flat-vector bridge for samplers

"""
    TimeForcings{T}

The 12 time-varying forcings on a common age grid (Myr ago, strictly decreasing).
"""
struct TimeForcings{T<:Real, V<:AbstractVector{T}}
    age::V
    Sr::V; d13C::V; d34S::V; fR::V; fL::V; fA::V; fAw_fA::V; fD::V; GEOG::V; RT::V; fSR::V; fC::V
end   # inner constructor checks equal lengths, finite values, uniform Dt, 0 ≤ age ≤ 570

"""
    ModelOptions(; kwargs...)

Defaults reproduce run_geocarb.f90 exactly.
"""
Base.@kwdef struct ModelOptions{T<:Real}
    dt::T                          = 10.0
    glacial_intervals::Vector{Tuple{T,T}} = [(260.0, 330.0), (-Inf, 40.0)]   # inclusive bounds as in Fortran
    gym_angio_transition::Tuple{T,T} = (130.0, 80.0)   # supp: age_gym_ang_beg, age_gym_ang_end
    gym_factor::T                  = 1.0               # supp: gym_fac
    dT2X_ramp::Bool                = false             # supp: dT2X_fac ≥ 0
    dT2X_ramp_interval::Tuple{T,T} = (130.0, 40.0)
    iteration_threshold::Int       = 10
    convergence_tol::T             = 0.01
    rco2_bounds::Tuple{T,T}        = (0.6, 200.0)
    present_day_o2_pct::Tuple{T,T} = (19.0, 23.0)
    present_day_rco2::Tuple{T,T}   = (0.8, 1.2)
    corrected_newton_derivative::Bool = false          # F-01 fix, off for parity
end

@enum StepStatus::UInt8 Converged NotConverged NaNEncountered RCO2OutOfRange PresentDayCheckFailed

struct GeocarbResult{T}
    age::Vector{T}
    co2::Vector{T}      # ppmv; +Inf on failed steps (legacy convention)
    o2::Vector{T}       # %;    +Inf on failed steps
    temp::Vector{T}     # GCM·ln(RCO2) − Ws·t/570 (°C relative to present, solar term removed)
    status::Vector{StepStatus}
    iterations::Vector{Int}
end
isvalid(r::GeocarbResult)                                   # all steps Converged
temperature(r, forcings; T0=15.0, include_geog=false)       # explicit naming of the temperature conventions used in R
```

Main API:

```julia
run_geocarb(p::ConstantParams, f::TimeForcings; options=ModelOptions()) -> GeocarbResult
run_geocarb!(out::GeocarbResult, p, f; options)              # allocation-free hot path
```

Types are parametric in `T`, so the model also runs with `Float32`, `BigFloat` or `ForwardDiff.Dual`. That keeps the door open for gradient-based calibration later.

---

## 4. Porting the Fortran model

### 4.1 Decomposition

The 270-line loop body becomes small functions. Each docstring cites the equation and the Fortran lines it replaces.

| Julia function | Fortran lines | Notes |
|---|---|---|
| `gcm_factor(t, p, opt)` | 309–315 (supp 322–336) | Glacial intervals and the optional ΔT2x ramp. Pure function; **no mutation** of inputs (the supp version mutates `dT2X_fac`, see **F-09**). |
| `vegetation_fE(t, p, opt)` | 319–359 (supp 374–395) | Piecewise: LIFE → ramp → GYM → ramp (×`gym_factor`) → 1. |
| `carbonate_fBB(t, i, rco2_prev, gcm, p, f)` | 325, 336–343 | Uses the previous step's RCO2. |
| `source_fluxes(i, state, fE, fBB, p, f)` | 363–378 | Returns a `NamedTuple`. |
| `isotope_fractionations(oxygen, p)` | 381–382 | |
| `burial_fluxes(i, state, src, frac, f)` | 383–390 | |
| `volcanic_weathering(i, src, burial, state, p, f)` | 393–400 | |
| `update_oxygen(t, oxygen, burial, src, dt)` | 403–405 | |
| `silicate_weathering_no_climate(...)` | 416 | |
| `solve_rco2(t, i, rco2, fwsi_nc, gcm, p, f, opt)` | 431–521 | Three regime kernels: `_regime_nonvascular`, `_regime_blend`, `_regime_vascular`. Each returns `(fwsi, dfwsi)`; one shared damped-Newton driver. Removes ~90 duplicated lines. |
| `update_state(state, i, src, burial, frac, roc, p, f, dt)` | 529–545 | Returns a new immutable `ReservoirState`. |
| `run_geocarb!` | 300–568 | The loop, output writing, failure and present-day checks. |

### 4.2 Translation hazards (each one gets a test)

1. **`x^y` with a negative base.** Fortran returns NaN, which the code then detects with `ISNAN`. Julia throws `DomainError`. Replace every non-integer power on a quantity that can go negative (`(1 + RT·GCM·ln RCO2 − …)^exp_fD` and its relatives) with `nanpow(x, y) = (x < 0 && !isinteger(y)) ? oftype(x, NaN) : x^y`. Do the same for `log` with `nanlog`. **Test:** inputs that drive the base negative return `NaNEncountered`, not an exception.
2. **Single-precision literals** (**F-05**). Literals such as `log(2.0)`, `0.01`, `0.9`, `0.2`, `0.6`, `0.8` and `1.2` are default-REAL (`float32`) in the Fortran. The Julia port uses Float64 constants. The golden fixtures are therefore generated from a build with `-fdefault-real-8`, which promotes the literals and should allow tight agreement. A second build with the original flags is used only for a diagnostic report of how large the precision effect is (§6.2).
   *Update after the first test run:* the effect turned out to be large (101 of 1000 pass/fail decisions change), so version 1 reproduces the single-precision literals by default (`fortran_single_literals = true`) and the golden fixtures come from the original build.
3. **`Matrix_12` declared `dimension(58, ageN)`** (`:40`) but indexed `(:, j)` for `j ≤ 12`. This works only because ageN = 58. Julia uses named vectors, so the issue disappears, but the FFI oracle (§6.2) must pass a 58×12 column-major array.
4. **Infinity creation.** `1.0/0.0` relies on `-fno-range-check`. Julia uses `oftype(x, Inf)`.
5. **Float equality `t == 0.0`.** Keep this for parity. The age grid is validated as exact multiples of `dt`, so the comparison is safe.
6. **Undefined `fE`/`fBB` for t > 570.** The `TimeForcings` constructor rejects ages outside [0, 570], so this can't arise.
7. **Index ↔ name mapping.** `parameterSetup.R:184-203` overrides the computed mapping with a hard-coded permutation `c(1,2,3,4,5,6,8,7,10,9,11,12)`. Julia maps by name only. **Test:** shuffling the CSV columns does not change results.
8. **Supplemental default footgun** (**F-09**). The R default `supp_experiment_parameters = c(130, 80, 1, 1)` *enables* the ΔT2x ramp. In Julia the ramp is `dT2X_ramp::Bool = false`, so the default is "off" and explicit.
9. **`gym_factor = 0`.** The Fortran divides `GYM` back by `gym_fac` (supp `:389`), which yields NaN. Julia never mutates `GYM`: it passes `gym_factor * p.GYM` into the ramp. The constructor allows 0 and the test covers it.

### 4.3 Performance design

- `run_geocarb!` writes into a preallocated `GeocarbResult`. Its state is an immutable `ReservoirState` struct of scalars, so the loop allocates nothing. A test checks `@allocated run_geocarb!(...) == 0`.
- The expectation is microseconds per run, so the model will not be the bottleneck; the time-series sampler will (improvements doc §3.2). This is to be confirmed with `benchmark/benchmarks.jl`.
- Thread-level parallelism happens across samples within a chunk. Each task owns its own buffers and RNG.

---

## 5. Porting the R workflow

### 5.1 Inputs (`src/io/`)

- `read_prior_table(path)` reads the columns `parameter, type, resample, distribution_type, mean, two_sigma, lower_limit, upper_limit, calib`. It parses `_inf`/`inf` explicitly, checks for exactly 56 constants and 12 time arrays with known names, and checks `distribution_type ∈ {gaussian, lognormal, uniform}`. Errors name the row and column at fault.
- `read_time_arrays(path; use_godderis=true)` replaces `fA, fAw_fA, fD, GEOG` and their errors with the `_Godderis` columns (`parameterSetup.R:45-53`). It normalises `fAw_fA` by its present-day value (`:56-57`, using `end` rather than the hard-coded row 58) and returns a `TimeArrayPrior` with `center::TimeForcings` and `sigma::TimeForcings`.
- `read_proxy_data(path; proxies=(:paleosols, :alkenones, :stomata, :boron, :liverworts))` replaces `getData.R`. It maps each data point to a model step with a half-open ±dt/2 bin, derived from the age grid rather than the hard-coded 10.
- `read_temperature_data(path)` handles the UTF-8 BOM in `Mills_GR_2019_temp_co2.csv`. A `read_park_royer_2011` helper handles the CR-only line endings in `ParkRoyer2011_Fig3_85varred.csv`.
- `fSR_choice` (`PR2011 | LENTON | DT2019`) becomes a config field mapping to a file path. A missing file raises an error that names the expected file. (Two of those three files are missing from the repo, **F-14**.)

### 5.2 Priors and samplers (`src/priors/`, `src/sampling/`)

- `build_priors(table)` returns a `NamedTuple` of `Distributions.truncated(Normal(μ, two_sigma/2), lo, hi)` or `truncated(LogNormal(log μ, log(two_sigma/2)), lo, hi)`. This is exactly the R parameterisation (`lhs_sampling.R:42-65`, where "two_sigma" for log-normal is a multiplicative factor). The docstring says so explicitly.
- `random_lhs(rng, n, d)` reproduces `lhs::randomLHS`: for each column, `(randperm(rng, n) .- rand(rng, n)) ./ n`.
- `sample_constants(rng, priors, n)` applies `quantile.(prior, u)`. That is mathematically identical to R's "rescale *u* into [F(lo), F(hi)] then `qnorm`".
- Time-series sampling sits behind an interface:

  ```julia
  abstract type TimeSeriesSampler end
  struct InverseWishartSampler <: TimeSeriesSampler   # faithful: Σ ~ IW(ν, (ν−p−1)·diag(σ²)), x ~ N(μ, Σ)
      dof::NamedTuple; center::TimeForcings; sigma::TimeForcings
  end
  sample_time_forcings!(rng, out::TimeForcings, s::TimeSeriesSampler)
  ```

  It applies the normalisation rules from `lhs_sampling.R:108-112`: divide by the present value for `fR, fL, fA, fAw_fA, fC`; subtract the present value for `GEOG`. The degrees of freedom come from `time_series_df.R`, with the variance-reduction factors stored **by name** in `data/variance_reduction.toml`, not as a positional vector. An equivalent multivariate-t sampler that is O(p) instead of O(p³) is proposed in the improvements doc (§3.2); the interface allows adding it without touching the driver.

### 5.3 Constraints (`src/constraints/`)

- `co2_windows(proxy, age; nsig=1, bounds=(0, 50_000))` replaces `constraints.R:28-43`: per-step log10 envelope of `co2 ± nsig·log10(co2_high/co2)`.
- `temperature_windows(temp_data, age; nsig=1)` replaces `constraints.R:51-71`. The `temp_sol`/`temp_sol_geog` variants become functions of the actual `Ws` and `GEOG`, not the hard-coded 7.4 and 58 (**F-19**).
- `percent_outbound(series, window)` replaces `percent_outbound.R`, with one deliberate signature change: it takes the `GeocarbResult` so failure is decided from `status`, not from `Inf` sniffing. A `legacy_percent_outbound` method keeps the R semantics (returns 1 if any `Inf`, propagates NaN) so that the parity tests can use it.

### 5.4 Precalibration engine (`src/precalibration/`)

`lhs_sampling.R`, `lhs_sampling_supp.R` and `lhs_sampling_cret.R` (≈ 560 near-duplicate lines) collapse into one function:

```julia
run_precalibration(cfg::ExperimentConfig; rng_seed=cfg.seed, checkpoint_dir=nothing) -> PrecalibrationResult
```

- **Acceptance rules are values, not branches:**
  - `OutboundRule(:co2, threshold)`
  - `OutboundRule(:temp, threshold)`
  - `AllOf(rules...)`
  - `CretaceousWindowRule(age=…)`, which selects by **age**, not index (index 49 is 90 Ma, not the "~100 Ma" in the comments, **F-03**).

  New experiments then need no new code.
- **Chunking:** work proceeds in chunks of `n_per_chunk`. A chunk's RNG is derived deterministically from `(seed, chunk_index)` with `StableRNG`, so results are **independent of the number of threads**. Chunks are evaluated in parallel batches and accepted in chunk order, which preserves the "first `n_accept_min` accepted" stopping rule.
- **Constant-parameter design:** the `GlobalLHS` mode is faithful (memory ≈ 9 GB at 20 M × 56, **F-11**). The `ChunkedLHS` mode builds an independent LHS per chunk, bounded in memory. The proposed default is `ChunkedLHS`, with the rationale in improvements §3.3. This needs sign-off (§9).
- **Outputs saved:** accepted constants, accepted time series, model outputs (co2, o2, temp, status), % outbound, `n_simulated`, and per-sample `(chunk, index)` so any sample (including its covariance draw) can be regenerated. Covariance matrices are **not** stored by default (≈ 3.2 GB for 10 k accepted samples; they are never read by the analysis). `save_covariances=true` restores the old behaviour.
- **Provenance** stored with every result: config TOML text, package version, git commit, Julia version, `Manifest.toml` hash, thread count, wall time and timestamp. This replaces `run_info_*.txt`.
- **Checkpoint/resume:** with a `checkpoint_dir` set, accepted chunks are flushed to disk, so a 20 M-sample run that dies on a cluster can resume.
- **Edge cases fixed by construction:** a single chunk (`n_sample ≤ n_per_chunk`) works (it is a stub in R, **F-12**). `n_accept_min > n_sample` means "run everything". Zero accepted samples gives an empty result plus a warning, not a crash.

### 5.5 Experiments as configuration

```toml
# experiments/main/grid.toml
name            = "main"
description     = "Main-text experiments of Wong et al. (2021)"
param_choice    = "all"
data_choice     = "F2017"
fsr_choice      = "DT2019"
n_sample        = 20_000_000
n_per_chunk     = 10_000
n_accept_min    = 10_000
constant_design = "chunked_lhs"

[grid]
threshold  = [0.30, 0.35, 0.40, 0.45, 0.50]
constraint = ["co2", "temp", "both"]
seed_rule  = "1234 * experiment_index"   # reproduces the lhs_driver.R seeds as integers

[model]                                  # ModelOptions overrides; empty = run_geocarb.f90
```

The supplemental experiments differ only in `[model]` (for example `gym_angio_transition = [110, 60]`, `gym_factor = 0.25`, `dT2X_ramp = true`). The two-stage Cretaceous workflow becomes two configs. The second declares `time_center_from = "results/cretaceous_stage1"`, which removes the manual `use_cret_means` edit (**F-21**) and the threshold/file-name mismatch.

CLI: `julia --project scripts/run_experiment.jl experiments/main/grid.toml --only threshold=0.3,constraint=both --threads=auto`.

### 5.6 Analysis and figures

- Numerical analysis stays in the core package (`src/analysis/`) and returns tables and `NamedTuple`s, without printing. That covers parameter and time-series quantiles, the hindcast ensembles, the ΔT2x / GLAC / ΔT2x·GLAC 5–95 % ranges, Pr(ΔT2x ≥ 6), the prior/posterior table (`som_parameters_table.csv`), Spearman/Pearson screens, ACF quantiles and survival curves of % outbound.
- KDEs use `KernelDensity.jl`. Its default bandwidth is Silverman's rule, the same formula as R's `bw.nrd0`. The R `from`/`to` arguments become evaluation grids.
- Hindcasts reuse the saved model outputs when they exist, rather than re-running the model (improvements §3.6).
- All the PDF figures (17 `pdf()` calls across the three analysis scripts) move into `ext/GeocarbMakieExt.jl` as functions (`plot_model_vs_proxy`, `plot_deltaT2X_distributions`, …). They load only with `using CairoMakie`, so the core package stays light. Scripts in `scripts/analysis_*.jl` reproduce the manuscript figures and numbers and write a `numbers.toml` instead of printing to the console.
- Analysis bugs (**F-17**) are fixed in the Julia version and noted in porting notes, since they don't affect accepted samples.

---

## 6. Testing strategy

The current code has no tests. The Julia suite has six layers. Everything except §6.2b runs in CI on Linux, macOS and Windows with Julia 1.10 and the latest release.

### 6.1 Unit tests (`test/model/`, fast, analytic)

| Area | Example assertions |
|---|---|
| `gcm_factor` | Glacial multiplier at t = 330, 260, 40 (inclusive) and none at 331, 259, 41. With the ramp on: factor 1 at 130 Ma, `GLAC` at 40 Ma, linear in between. |
| `vegetation_fE` | Continuity at 380/350/130/80 Ma. The value at each knot equals LIFE/GYM/1. `gym_factor` changes only the ramp interval. Configurable transition ages are honoured. |
| Fluxes | With unit forcings and present-day values, the source fluxes equal their `*_0` parameters. Burial conserves mass: `Fbs + Fbp = Σ S sources`, `Fbc + Fbg = Σ C sources`. |
| Strontium | `Xvolc = Xvolc_0` ⇒ `fvolc = 1`. |
| `solve_rco2` | For each regime, a manufactured case with known root `RCO2*` converges within `convergence_tol`. `iteration_threshold = 1` gives `NotConverged`. The `nanpow` paths give `NaNEncountered`, never an exception. |
| Output checks | 0.6/200 bounds give `RCO2OutOfRange`. The present-day O2/CO2 window is checked at t = 0 only. `co2`/`o2` are `Inf` on failure and `temp` stays finite (parity). |
| Type genericity | `run_geocarb` works with `Float32` and `ForwardDiff.Dual` inputs (smoke). |
| Allocation | `@allocated run_geocarb!(buf, p, f) == 0` after warm-up. |

### 6.2 Golden-master regression against the Fortran (`test/regression/`)

**a. Committed fixtures (always run).** `test/fixtures/generate_fortran_fixtures.jl` is run once by a maintainer on a machine with gfortran. It `ccall`s the compiled library directly (`:run_geocarb_` / `:run_geocarb_supp_`, all arguments by reference), so R is **not** needed. It writes inputs **and** outputs to `test/fixtures/fortran/*.arrow` (or CSV), so the test never depends on any RNG. The cases are:

1. Prior means with time-array centres (the "preliminary simulation" in `lhs.R:30-44`).
2. About 300 draws from the priors (constants and sampled time series), so that both passing and failing runs are represented. The fraction failing is recorded.
3. Each of the 6 supplemental configurations × 50 draws.
4. Edge cases: forced non-convergence (`iteration_threshold = 1`), RCO2 out of range (extreme ΔT2x), a negative-base power, and `gym_fac = 0` (where the Fortran yields NaN; the expected Julia value is documented separately).

**Tolerance policy:** against the `-fdefault-real-8` build, `rtol = 1e-9`, `atol = 1e-12` on finite outputs, and an **identical** per-step failure mask (Inf positions). Any knife-edge case that still differs is listed explicitly in `test/fixtures/fortran/KNOWN_DIFFERENCES.md` with the reason.

*Update after the first test run:* `1e-9` is too tight after a run's first failed step, where the legacy model integrates from an invalid state and amplifies last-bit differences between maths libraries to about 1e-6. The implemented policy is: identical `Inf`/`NaN` mask and % outbound; `rtol = 1e-8` before a run's first failed step; `rtol = 1e-4` at or after it; `atol = 1e-10` (see `docs/src/testing.md` in the Julia package).

**b. Live differential test (opt-in).** If the environment variable `GEOCARB_FORTRAN_LIB` points to a compiled library, `test/regression/live_fortran.jl` compares 10 000 random draws on the fly. The repo already contains `fortran/run_geocarb.dll`, the original Windows build, which can be used for this. Not run in CI by default.

**c. Precision diagnostic (not pass/fail).** `scripts/diagnostics/precision_report.jl` compares Julia with the *original-flags* build and reports the distribution of relative differences and the number of runs whose pass/fail flips. This puts a number on **F-05** for the porting notes.

### 6.3 R-side deterministic fixtures (`test/fixtures/r/`)

`test/fixtures/generate_r_fixtures.R` sources the legacy scripts once and writes the following, none of which involve random numbers:

- `par_time_center` / `par_time_stdev` after the Goddéris switch and normalisation;
- `windows$co2`, `windows$temp`, `windows$temp_sol`;
- `ind_mod2obs` (the proxy-to-step mapping);
- inverse-Wishart degrees of freedom (`df`);
- truncated-prior 5/95 % quantiles from the `som_parameters_table` logic;
- `percout` on a few handcrafted series.

The Julia tests must match these to `rtol = 1e-12`. This pins down the whole input pipeline.

### 6.4 Statistical tests for the samplers (`test/sampling/`, seeded with `StableRNG`)

- **LHS:** each column has exactly one point in each of the n strata, values lie in (0, 1), and the same seed gives the same design.
- **Constants:** every sample lies inside its truncation bounds, and a one-sample KS test against the truncated prior passes at α = 0.001 with n = 20 000 (seed fixed, so the test is deterministic).
- **Time series:** the empirical mean of the IW draws ≈ `diag(σ²)`, the mean of the series ≈ centre (before normalisation), present-day values after normalisation are exactly 1 (or 0 for GEOG), and the normalisation is applied to exactly the listed variables.
- If the multivariate-t sampler is added, a two-sample test shows its marginals and scale match the IW sampler (improvements §3.2).

### 6.5 Workflow, I/O and property tests (`test/workflow/`, `test/io/`)

- **Property:** the supplemental options at their "control" values ≡ default options, **bitwise** (`==`), over 1 000 random draws.
- **Determinism:** the same config and seed give identical results with `JULIA_NUM_THREADS = 1` and `4` (run in CI with both).
- **End-to-end smoke:** a tiny experiment (`n_sample = 400`, `n_per_chunk = 100`, `n_accept_min = 50`) completes in seconds. Save → load round-trips, provenance fields are present, and checkpoint-resume gives the same result as an uninterrupted run.
- **Config validation:** unknown keys, a threshold outside (0, 1], a missing data file and an empty constraint set all raise clear errors.
- **I/O robustness:** BOM, CRLF and CR-only files parse identically. Missing or duplicate columns and non-numeric cells produce errors that name the row and column.
- **Name mapping:** permuting the CSV row and column order does not change model results.

### 6.6 Code-quality gates

`Aqua.test_all` (ambiguities, unbound type parameters, stale dependencies, compat bounds), `JET.test_package` (type instabilities and errors in `src/model`), Documenter doctests, and JuliaFormatter check in CI. Coverage goes to Codecov, with the target of ≥ 90 % line coverage for `src/model`, `src/sampling` and `src/constraints`.

### 6.7 Test layout

```
test/
├── runtests.jl                  # includes groups; GROUP env var selects (unit | regression | statistical | workflow | quality)
├── model/        test_climate.jl test_vegetation.jl test_fluxes.jl test_solver.jl test_run_geocarb.jl
├── regression/   test_fortran_golden.jl live_fortran.jl
├── io/           test_priors_csv.jl test_time_arrays.jl test_proxy.jl test_temperature.jl
├── sampling/     test_lhs.jl test_constant_sampler.jl test_time_series_sampler.jl
├── constraints/  test_windows.jl test_percent_outbound.jl
├── workflow/     test_config.jl test_precalibration_smoke.jl test_determinism.jl test_outputs.jl
├── quality/      test_aqua.jl test_jet.jl
└── fixtures/     fortran/ r/ generate_fortran_fixtures.jl generate_r_fixtures.R README.md
```

---

## 7. Documentation

- **Docstrings** on every exported function and type, with an `# Examples` block that is doctested. Every `ConstantParams` field carries its physical meaning and units (taken from the Fortran comments). Units are 10¹⁸ mol for masses, 10¹⁸ mol Myr⁻¹ for fluxes, Myr⁻¹ for rate constants and ‰ for isotopes (`parameterSetup.R:28-33`).
- **Documenter.jl site** (`docs/src/`):
  1. `index.md`: what the package does, a quick start, and how to cite.
  2. `model.md`: GEOCARBSULFvolc equations in LaTeX, organised like §4.1, with references to Berner (2004, 2006a/b, 2008), Park & Royer (2011), Royer et al. (2014), Goddéris et al. (2012), Krause et al. (2018) and Mills et al. (2019).
  3. `parameters.md`: generated from `names.jl` and the prior CSV (name, meaning, units, prior, bounds).
  4. `precalibration.md`: windows, % outbound, acceptance rules, samplers, the reasoning behind degrees of freedom.
  5. `experiments.md`: how to run and add experiments, config reference, running on a cluster.
  6. `temperature_conventions.md`: the `+15`, `−Ws·t/570` and `+GEOG` conventions in one place (they are currently spread across comments that contradict each other, **F-20**).
  7. `porting_notes.md`: R/Fortran → Julia mapping table, every parity decision and every deliberate deviation.
  8. `api.md`: `@autodocs`.
- **README:** install, a 10-line example, how to reproduce the paper, how to run tests, and the GPL-3 notice with credit to the original authors (Tony Wong, Ying Cui).
- **CONTRIBUTING.md:** style guide (BlueStyle), how to regenerate fixtures, how to add a forcing or parameter (a checklist that touches `names.jl`, the CSV, a docstring and a test).

---

## 8. Phased work plan

Sizes are rough estimates for one developer familiar with Julia: S ≈ ≤ 2 days, M ≈ 3–5 days, L ≈ 1–2 weeks.

| # | Phase | Deliverables | Exit criteria | Size |
|---|---|---|---|---|
| 0 | **Freeze the reference** | Tag the current repo `r-fortran-final`. Build the Fortran twice (original flags; `-fdefault-real-8 -fno-range-check -fPIC`). Write and run `generate_fortran_fixtures.jl` and `generate_r_fixtures.R`. Commit the fixtures. | Fixtures reproducible from a documented command. Fortran and R versions recorded. | M |
| 1 | **Skeleton and CI** | PkgTemplates scaffold, `Project.toml` compat, GitHub Actions (test matrix, docs, format, Aqua), `.gitattributes`, LICENSE, CITATION.cff, `legacy/` folder. | Empty test suite green on all platforms. | S |
| 2 | **Types and input I/O** | `names.jl`, `ConstantParams`, `TimeForcings`, `ModelOptions`, CSV readers with validation. | §6.3 input-pipeline fixtures pass. I/O tests pass. | M |
| 3 | **Model core** | `src/model/*`, with the decomposition of §4.1 and the hazards of §4.2. | §6.1 and §6.2a pass. Zero allocations. Supplemental ≡ main property passes. Benchmark recorded. | L |
| 4 | **Priors and samplers** | LHS, truncated priors, IW sampler, normalisation, dof from TOML. | §6.4 passes. Degrees of freedom match the R fixture. | M |
| 5 | **Constraints and engine** | Windows, % outbound, acceptance rules, chunked/threaded `run_precalibration`, outputs and provenance, checkpointing. | §6.5 passes, including thread-count determinism. A 1 M-sample run completes and its acceptance rate matches R's within Monte-Carlo error. | L |
| 6 | **Experiments** | TOML configs for the main grid, extra seeds, 5 supplemental and 2 Cretaceous runs. CLI scripts. | Each config dry-runs (validation plus 1 chunk). | S |
| 7 | **Analysis and figures** | `src/analysis/*`, Makie extension, `scripts/analysis_*.jl`, `numbers.toml`. | With the legacy `.RData` outputs loaded through RData.jl, the Julia analysis reproduces the R numbers (quantiles to 1e-10; KDE-based numbers to about 1e-3). All figures render. | M–L |
| 8 | **Scientific validation** | Rerun the main 30 % ct experiment in Julia at full size. | Posterior ΔT2x 5/50/95 % and acceptance rates agree with the R results within Monte-Carlo uncertainty (bootstrap CI). Differences documented. | M (mostly compute time) |
| 9 | **Docs and release** | Documenter site, README, porting notes, `v1.0.0` tag. Remove `legacy/` or keep it frozen. | Docs build with doctests. All gates green. | M |

Phases 2 → 3 → 5 are the critical path. Phase 4 can run in parallel with 3, and phase 7 can start as soon as phase 2 is done, because it can work from the legacy `.RData` outputs.

---

## 9. Decisions needed before or while building

These need sign-off, ideally from someone who knows the science (the original authors if possible). Defaults are proposed.

| # | Decision | Proposed default |
|---|---|---|
| D1 | Ship v1.0 with known quirks preserved (**F-01, F-05, F-08, F-10**) and fixes behind options? | **Yes.** Fixes are opt-in in 1.x and made the default in 2.0 after scientific review. |
| D2 | Cretaceous stage-1 sampler runs the model on the *centres* but saves *sampled* series (**F-02**). Port the bug, or fix it? | Add `cretaceous_use_centers = true` for parity, `false` for the fixed behaviour. Ask the authors which was intended. |
| D3 | Cretaceous step: index 49 (90 Ma) or 100 Ma (**F-03**)? | Keep 90 Ma for parity. The config takes an age. |
| D4 | Temperature-only experiments accept runs with failed steps (**F-04**). Keep? | Parity mode keeps it. The new `percent_outbound` rejects failed runs by default in 2.0. |
| D5 | `ChunkedLHS` (memory-bounded) vs faithful `GlobalLHS` as default. | `ChunkedLHS` (improvements §3.3). |
| D6 | Store covariance draws? | No, but store regeneration keys (improvements §3.2). |
| D7 | Output format. | JLD2 for full results plus CSV/Arrow summaries (improvements §2). |
| D8 | Package name: `GeocarbPrecalibration.jl`, or split into `GEOCARBSULFvolc.jl` + workflow now? | Single package now; split once a second consumer of the model appears. |
| D9 | Licence. | GPL-3.0-or-later (required: the port is a derivative work). Keep the original copyright notices. |

---

## 10. Risks and mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| Floating-point differences near thresholds (0.6/200, the present-day check, convergence 0.01) flip pass/fail | Small differences in acceptance | Golden fixtures against the `real-8` build. Precision diagnostic (§6.2c). Decide acceptability statistically (phase 8), not bitwise. |
| R and Julia RNG streams differ, so samples are not reproducible across languages | Can't compare ensembles 1:1 | All cross-language tests use stored inputs. Ensemble-level agreement is judged with Monte-Carlo CIs. |
| Sampler cost dominates (O(p³) per IW draw × 12 × millions) | Long runs | Threading. Improvements §3.2 offers an exact O(p) alternative. |
| Hidden behaviour in global-variable R code (the `source()` chain) | Missed logic | §2.1 mapping table is the checklist. The R-side fixtures pin the intermediate values. Code review per file. |
| Scientific owners unavailable for D1–D4 | Ambiguity | Parity defaults keep the published results reproducible. Each fix is a switch. |
| Julia RNG stream changes across Julia versions | Results not reproducible after an upgrade | `StableRNGs.jl` for all experiment RNGs. Manifest committed. Julia version recorded in provenance. |

---

## Appendix A: Parameter name ↔ Fortran position

Field order of `ConstantParams` = `Matrix_56` order (`parameterSetup.R:114-169`, `run_geocarb.f90:201-256`):
`ACT, ACTcarb, VNV, NV, exp_NV, LIFE, GYM, FERT, exp_fnBb, deltaT2X, GLAC, J, n, Ws, exp_fD, Fwpa_0, Fwsa_0, Fwga_0, Fwca_0, Fmg_0, Fmc_0, Fmp_0, Fms_0, Fwsi_0, Xvolc_0, CAPd13C_0, CAPd34S_0, oxygen_570, Gy_570, Cy_570, Ca_570, Ssy_570, Spy_570, dlsy_570, dlcy_570, dlpy_570, dlpa_570, dlgy_570, dlga_570, Rcy_570, Rca_570, Rv_570, Rg_570, Fob, COC, Ga, Ssa, Spa, ST, dlst, CT, dlct, kwpy, kwsy, kwgy, kwcy`.

Fortran `Matrix_12` column order (`run_geocarb.f90:260-271`): `Sr, d13C, d34S, fR, fL, fA, fAw_fA, fD, GEOG, RT, fSR, fC`. Note that the prior CSV lists `fD` before `fAw_fA` and `RT` before `GEOG`, which is why R needs the hard-coded permutation. Julia uses names only.

## Appendix B: Constants that become named

| Literal | Meaning | Source |
|---|---|---|
| 250 | Pleistocene mean CO2 (ppmv) for RCO2 → ppm | f90:549 |
| 38 | Present-day atmospheric O2 mass | f90:274 |
| 143 | O2 mass for % conversion | f90:550 |
| 570 | Model start age / solar-luminosity scaling | throughout |
| 10 | Time step (Myr) | f90:273; getData.R:28; constraints.R:32 (±5) |
| 15 | Present-day global temperature T0 (°C) | lhs_sampling.R:137 |
| 15/8 | O2 stoichiometry for pyrite | f90:404 |
| 0.7 / 10000 | Sr conversion `Roc = Sr/1e4 + 0.7` | f90:393 |
| 0.6, 200 | RCO2 failure bounds (150 ppm, 50 000 ppm) | f90:524 |
| 19, 23, 0.8, 1.2 | Present-day O2 % / RCO2 checks | f90:561-562 |
| 0.01, 0.9, 0.2 | Solver tolerance, damping, shrinkage | f90:435, 450, 452 |
| 380, 350, 130, 80 | Vegetation transition ages | f90:319-359 |
| 330, 260, 40 | Glacial intervals | f90:309 |
