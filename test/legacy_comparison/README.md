# Comparison with the original R/Fortran code

This test runs the **unmodified** R and Fortran code (in `legacy/`) on a small sample
and checks that the Julia port gives the same numbers, to within floating-point
rounding.

```text
julia --project=. test/legacy_comparison/run_comparison.jl
```

or, as part of the test suite,

```text
julia --project=. -e "using Pkg; Pkg.test(test_args = [\"legacy\"])"
```

## Requirements

- **R** (tested with R ≥ 4.1). The script finds `Rscript` on the `PATH`, in
  `C:\Program Files\R\R-*\bin`, or wherever the `RSCRIPT` environment variable
  points.
- The R packages `lhs`, `CholWishart`, `abind` and `MASS`. Missing ones are installed
  into your user library from CRAN on the first run.
- The compiled Fortran. `legacy/fortran/run_geocarb.dll` (Windows) or `.so` is used if
  present. Otherwise both libraries are compiled with `R CMD SHLIB`, which needs a
  Fortran compiler (on Windows, Rtools). By hand:
  `gfortran -shared -fPIC -fno-range-check -o run_geocarb_supp.dll src/run_geocarb_supp.f90`
  in `legacy/fortran`.

## What is compared

`run_legacy.R` calls the original `lhs.R` with `prcout_threshold = 1`, so every
simulation is kept (1000 by default, drawn with the original LHS, inverse-Wishart
and `mvrnorm` sampling). It exports all inputs and outputs with 17 significant
digits. `compare.jl` then runs the Julia code on **exactly those inputs** and checks:

1. time-array centres and σ, inverse-Wishart degrees of freedom, CO2 and temperature
   windows;
2. the truncated-prior quantile transform;
3. CO2, O2 and temperature at every time step of every sample, including the
   positions of failed (`Inf`) and `NaN` steps;
4. % outbound;
5. the run at the prior means;
6. the six supplemental-experiment settings of `run_geocarb_supp.f90`;
7. if the Fortran library can be loaded from Julia, a direct `ccall` check: the same
   library called from Julia must return R's CO2 bit for bit. `fortran_ffi.jl` makes
   the call under R's x87 control word (`0x037F`, 64-bit precision). Without that, a
   library built by Rtools on Windows, whose `exp`, `log` and `**` run in x87 extended
   precision, rounds differently under Julia's `0x027F` and the check fails.

`Inf`/`NaN` must be in exactly the same places and % outbound must be identical.
Finite values must satisfy `|a − b| ≤ atol + rtol·max(|a|, |b|)` with `atol = 1e-10`
and

- `rtol = 1e-8` **before** a run's first failed step,
- `rtol = 1e-4` **at or after** it.

Julia's `exp`/`log`/`^` and the C runtime used by gfortran sometimes round the last
bit differently. That stays below about 4e-9 in valid steps, but the legacy model
keeps integrating after a failed step (finding F-08), which amplifies it (up to
9.0e-6 relative so far). `docs/src/testing.md` explains this in detail. The random numbers themselves
are not compared: R and Julia use different generators, which is why the Julia code
is fed R's samples.

The original Fortran stores decimal literals such as `0.01`, `0.7` and `log(2.0)`
in single precision (finding F-05). Julia reproduces this by default
(`ModelOptions()`, whose `float64_literals = false`), and the comparison runs the
default options, because the 1.x contract is that the defaults reproduce the legacy
code (`CONTRIBUTING.md`, "Versioning"). For information, the report also says how far
Float64 literals (`float64_literals = true`) would be from the legacy output.

Options of `run_comparison.jl`: `--legacy-dir`, `--out`, `--n`, `--n-supp`, `--seed`,
`--rtol-clean`, `--rtol-post`, `--atol`, `--worst N` (worst cells listed per region),
`--skip-r` (reuse the R exports), `--rscript`. See the header of the script.

The report is written to `test/legacy_comparison/output/comparison_report.txt`.
The Julia outputs are saved next to the R exports (`output/julia/`), and the
statistics of every check go to `output/comparison_stats.csv`.

`output/legacy_meta.txt`, which the report repeats at the top, records how the R run was
made. For each Fortran library it gives the path, date, MD5, the compiler named inside the
file, and whether this run compiled it. It also gives the compiler and flags that
`R CMD SHLIB` uses on this computer. Those describe a library only if it says
`compiled by this run: yes`: an existing library is used as it is, whatever built it. To
test with a library of known origin, delete the two in `legacy/fortran/` and any `.o` in
`legacy/fortran/src/` first.

### The libraries on the maintainer's computer

Git ignores the compiled libraries, and `legacy_meta.txt` is overwritten by every run, so
the last rebuild is recorded here. If the MD5 sums in `legacy_meta.txt` match, the run
used these libraries.

| | |
|---|---|
| built | 18 December 2026, by `run_legacy.R` (both libraries deleted first) |
| OS | Windows 11 (x86-64) |
| compiler | GNU Fortran (GCC) 14.3.0 from Rtools 4.5, called through `R CMD SHLIB` of R 4.6.1 |
| compile flags | `-fno-range-check -O2 -mfpmath=sse -msse2 -mstackrealign` (`PKG_FCFLAGS`, then R's `FCFLAGS`; R's `FPICFLAGS` is empty on Windows) |
| link | `gcc -shared -s -static-libgcc … -lgfortran -lquadmath … -lR`, gfortran and quadmath runtimes linked statically |
| `run_geocarb.dll` | MD5 `ea6e07fc7ee4b367df99b8c483343d15` |
| `run_geocarb_supp.dll` | MD5 `9f13958d21b141fea7b5ae5c32f3ab98` |

The MD5 sums identify these two files only: each build contains its own time stamp, so
building again with the same flags gives other sums. The compile commands were, in
`legacy/fortran/src`:

```text
gfortran -fno-range-check -O2 -mfpmath=sse -msse2 -mstackrealign -c run_geocarb.f90 -o run_geocarb.o
gfortran -fno-range-check -O2 -mfpmath=sse -msse2 -mstackrealign -c run_geocarb_supp.f90 -o run_geocarb_supp.o
```

All 84 comparisons pass with them. Until then `run_geocarb.dll` was an unoptimised WinLibs
GCC 16.1.0 build, the one behind the `original_main_*` fixtures
(`test/fixtures/README.md`, "Provenance").

## Figures

If [CairoMakie](https://docs.makie.org) can be loaded, `run_comparison.jl` finishes by
drawing figures into `test/legacy_comparison/output/figures/` (skip them with
`--no-plots`). CairoMakie is not a dependency of the package; install it once in your
default environment with `julia -e "using Pkg; Pkg.add(\"CairoMakie\")"`. To redraw
the figures from an earlier run without running anything else:

```text
julia --project=. test/legacy_comparison/plot_comparison.jl [output folder]
```

| figure | shows |
|:--|:--|
| `01_check_overview.png` | every value check: largest relative difference next to its tolerance, pass/fail |
| `02_centre_run.png` | the run at the prior means: legacy and Julia CO2, O2 and temperature, and their relative difference at each age |
| `03_ensemble.png` | quantile bands of CO2 and temperature over all samples (legacy filled, Julia as lines), and the share of valid steps at each age |
| `04_one_to_one.png` | Julia against legacy for every finite cell, coloured by region |
| `05_reldiff_histograms.png` | distribution of the relative differences before and at/after a run's first failed step, with both tolerances |
| `06_reldiff_heatmaps.png` | relative difference for every run and age; failed steps grey, first failure marked |
| `07_reldiff_by_age.png` | largest and median relative difference at each age, per region |
| `08_percent_outbound.png` | % outbound (the acceptance criterion), Julia against legacy |
| `09_literals.png` | CO2 differences with single- vs double-precision literals (finding F-05) |

Relative differences are `|a − b| / max(|a|, |b|)` as in the checks; exactly equal
values are drawn at 10⁻¹⁸ and labelled 0.
