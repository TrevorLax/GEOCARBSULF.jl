# Test fixtures

`fortran/` holds golden-master outputs of the legacy Fortran model. Each fixture set
`<label>_*.csv` contains inputs *and* outputs, so `test/regression/test_fortran_golden.jl`
needs neither R, nor a Fortran compiler, nor random numbers.

## Format

| File | Contents |
|---|---|
| `<label>_inputs.csv` | one row per case: `case`, `iteration_threshold`, the 56 constants (canonical names, see `CONSTANT_PARAMETER_NAMES`), and the 12 forcings as `<forcing>_<k>` for steps `k = 1..58` (570 → 0 Ma) |
| `<label>_main_{co2,o2,temp15}.csv` | output of `run_geocarb.f90`; one row per case, columns `step_1..step_58` |
| `<label>_supp_<variant>_{co2,o2,temp15}.csv` | output of `run_geocarb_supp.f90` for the variants `control`, `gym`, `timing`, `gym_timing`, `dT2X`, `gym_timing_dT2X` (optional) |

Temperatures are stored as `temp + 15`, the quantity the R code exports. Failed steps
appear as `inf` (CO2, O2) exactly as the Fortran wrote them.

## The shipped `original` fixtures

The `original_*` files were produced by the **unmodified R/Fortran code** on Windows: the first
100 prior samples of the legacy comparison (`test/legacy_comparison/run_legacy.R`,
seed 2026, `iteration_threshold = 10`) and the same 100 samples through the six
supplemental variants. They were converted from the R exports in
`test/legacy_comparison/output/` to the format above. The values are full-precision
decimal representations of the Fortran's doubles.

### Provenance

The two libraries came from **different compilers**. Nothing was recorded when the set was
made. This table was worked out on 18 December 2026 from the two DLLs. They were replaced
in `legacy/fortran/` the same day (`test/legacy_comparison/README.md`). The old ones are
kept in `test/legacy_comparison/output/libraries_2026-10/` on the maintainer's computer,
which git ignores.

| | `original_inputs`, `original_main_*` | `original_supp_*` |
|---|---|---|
| generated | between 30 October 2026 (date of the supp library) and 6 November 2026 (first commit) | the same |
| OS | Windows 11 (x86-64) | the same |
| library | `run_geocarb.dll`, 29 October 2026, MD5 `8bb3c354d8acd0ad32b25818d845a728` | `run_geocarb_supp.dll`, 30 October 2026, MD5 `d4946f2f4d52c9bef91c419106f7b203` |
| compiler | GCC 16.1.0 from WinLibs (MinGW-W64 x86_64-ucrt-posix-seh, r2) | GCC 14.3.0 from Rtools 4.5 |
| compile flags | command not recorded. No optimisation: the machine code of `run_geocarb` has the same instruction sequence as an Rtools build with `-O0`. `-fno-range-check` is needed to compile the file at all | command not recorded. Consistent with `R CMD SHLIB` in `run_legacy.R`: `-fno-range-check -O2 -mfpmath=sse -msse2 -mstackrealign` |
| `exp`, `log`, `**` | from the Windows C runtime (UCRT) | from MinGW's runtime, linked statically (x87) |
| x87 control word | `0x037F`, set by R | the same |
| generator | `test/legacy_comparison/run_legacy.R`, seed 2026, first 100 samples | the same |

How far this is verified, with `run_legacy.R` under R 4.6.1:

* with these two old DLLs it reproduces all 21 output files bit for bit;
* with both libraries freshly built by `R CMD SHLIB` (Rtools gfortran 14.3.0), it
  reproduces the 18 `original_supp_*` files bit for bit, but not the three
  `original_main_*` files: 357 to 611 of the 5,800 cells differ, by at most 3.7e-9
  relative. The main files therefore did not come from an Rtools build;
* an Rtools build without optimisation gives the same numbers as the `-O2` build, so the
  difference comes from the maths library, not from the optimisation level. For the same
  reason the fixtures cannot confirm the flags of the supp library.

The differences are far inside the tolerances below, so the golden test is unaffected.
`run_legacy.R` now writes the date, MD5 and compiler of each library, and the compiler and
flags of `R CMD SHLIB`, to `legacy_meta.txt`. That file is not committed, so copy those
lines into this table if the set is ever regenerated.

## Regenerating, or adding another build

`generate_fortran_fixtures.jl` calls compiled Fortran libraries directly with `ccall`
and writes a new fixture set (300 prior draws plus edge cases):

```text
# in legacy/fortran: the original build, and a build with double-precision literals
gfortran -shared -fPIC -fno-range-check -o original/run_geocarb.so src/run_geocarb.f90
gfortran -shared -fPIC -fno-range-check -o original/run_geocarb_supp.so src/run_geocarb_supp.f90
gfortran -shared -fPIC -fno-range-check -fdefault-real-8 -o real8/run_geocarb.so src/run_geocarb.f90
gfortran -shared -fPIC -fno-range-check -fdefault-real-8 -o real8/run_geocarb_supp.so src/run_geocarb_supp.f90

julia --project=. test/fixtures/generate_fortran_fixtures.jl legacy/fortran/original original
julia --project=. test/fixtures/generate_fortran_fixtures.jl legacy/fortran/real8 real8
```

On Windows use `.dll` instead of `.so`. Running the generator with label `original`
overwrites the shipped files.

## The shipped `real8` fixtures

`real8_*` checks Julia's `float64_literals = true` path against compiled Fortran. The
shipped `original` set checks only the default (`false`).

### What `-fdefault-real-8` changes

Both Fortran files declare every variable as `real(DP)`, with
`DP = Selected_Real_Kind(15,307)`. The flag leaves explicit kinds alone, so it changes
only the **unsuffixed real literals**, which become 8-byte instead of 4-byte. Most
literals (`1.0`, `2.0`, `570.0`, `0.0`, …) are exact in single precision, so for them
nothing changes. These are the only ones that are not exact (line numbers from
`run_geocarb.f90`; `run_geocarb_supp.f90` has the same literals):

| literal | use | lines | Julia counterpart |
|---|---|---|---|
| `log(2.0)` | `GCM = deltaT2X/log(2.0)`; evaluated in single precision in the original build | 310, 313 | `ln2` in `resolve_constants` |
| `0.01` | Newton stopping criterion | 435, 461, 497 | `convergence_tol` |
| `0.9` | Newton damping | 450, 489, 515 | `newton_damping` |
| `0.2` | step shrink after a negative RCO2 | 452, 491, 517 | `newton_shrink` |
| `0.7` | Sr offset in `Roc` | 393 | `SR_OFFSET` (`src/constants.jl`) |
| `0.6` | lower RCO2 bound (the upper bound, `200.0`, is exact) | 524 | `rco2_bounds` |
| `0.8`, `1.2` | present-day RCO2 check | 562 | `present_day_rco2` |

These are the constants `resolve_constants` rounds through `Float32` unless
`float64_literals = true`. A `real8` build therefore corresponds to
`float64_literals = true` with the other options at their defaults, apart from the
last-bit `exp`/`log`/`^` differences the tolerances allow for. If `original` passes and
`real8` fails, a literal is mapped wrongly on the `true` path, or a new non-exact
literal was added to the Fortran and not to `resolve_constants`.

`-fdefault-real-8` also promotes `DOUBLE PRECISION` declarations and `1.0d0`-style
literals to 16 bytes. The sources use neither. If they ever do, add
`-fdefault-double-8`, or the `ccall` interface (which passes `Float64`) breaks.

### Rebuilding it

* **The label must be exactly `real8`.** `test_fortran_golden.jl` sets
  `float64_literals = true` only for that label; under any other name the set is
  tested with `false` and fails.
* **Build both libraries the same way as the reference you compare with**, so that
  `-fdefault-real-8` is the only difference. Keep `-fno-range-check`: the failure flag
  `1.0/0.0` is folded at compile time and needs it.
* **Build from a copy of the sources in a fresh directory.** `R CMD SHLIB` writes the
  `.o` next to the source and reuses an up-to-date one, so a build in a folder that
  already holds a single-precision object can silently link it.
* **On Windows, Rtools links the gfortran runtime statically**, so the DLLs need only
  the Windows C runtime. With another toolchain, put its runtime DLLs on `PATH`, or
  `fortran_symbol` warns and the generator stops with `could not load run_geocarb`.
* **x87 precision.** The Rtools build takes `exp`, `log` and `**` from MinGW's runtime,
  which computes them in x87 extended precision, so their last bits depend on the
  caller's x87 control word. R runs with `0x037F` (64-bit precision), Julia on Windows
  with `0x027F` (53-bit). `fortran_ffi.jl` therefore calls the Fortran under R's
  control word (`with_r_x87`), so the generator writes what `.Fortran` from R would
  return. A set generated without it differs from R by up to 1.3e-7 relative, and
  Julia's agreement with it drops from about 2e-11 to about 1e-7 before a failure.

The commands used for the shipped set, from a copy of `legacy/fortran/src/*.f90` in a
new directory (PowerShell):

```text
$env:PKG_FCFLAGS = '-fno-range-check -fdefault-real-8'
$env:PKG_FFLAGS  = '-fno-range-check -fdefault-real-8'
R CMD SHLIB -o run_geocarb.dll run_geocarb.f90
R CMD SHLIB -o run_geocarb_supp.dll run_geocarb_supp.f90
julia --project=. test/fixtures/generate_fortran_fixtures.jl <that directory> real8 100
```

### What it contains

103 cases: `means` (prior means on the forcing centres), `draw1`…`draw100`
(constants and forcings drawn from the priors with `StableRNG(20260101)`), and two
edge cases, `huge_sensitivity` (`deltaT2X = 50`) and `negative_power_base`
(`GEOG = -1e4`). All go through `run_geocarb` and the six supplemental variants
(22 files, about 3 MB).

The inputs are **not** those of `original`. The `original` rows are the R samples of
the legacy comparison (seed 2026); `real8` uses the generator's own draws. To compare
the two builds on identical inputs (for example, how many runs change acceptance,
finding F-05), generate the single-precision build with the same generator and `N`
under a new label (such as `original_gen`), so the shipped files stay intact.

### Provenance

| | |
|---|---|
| generated | 13 December 2026 |
| OS | Windows 11 (x86-64) |
| compiler | GNU Fortran (GCC) 14.3.0 from Rtools 4.5, called through `R CMD SHLIB` of R 4.6.1 |
| compile flags | `-fno-range-check -fdefault-real-8 -O2 -mfpmath=sse -msse2 -mstackrealign` (`PKG_FCFLAGS` followed by R's `FCFLAGS`) |
| link | `-shared -s -static-libgcc`, gfortran and quadmath runtimes linked statically |
| x87 control word | `0x037F` (64-bit precision, as in R), set by `fortran_ffi.jl` |
| generator | `generate_fortran_fixtures.jl` with the `fortran_ffi.jl` of the commit that adds this set, `N = 100` (103 cases) |

Before a failed step, Julia with `float64_literals = true` agrees with this set to
2.4e-11 relative at most (CO2 1.7e-11, O2 2.4e-11). A single-precision build made the
same way (flags without `-fdefault-real-8`) on the same inputs differs from `real8` in
about 12,000–12,150 cells per variant, and 27–32 CO2 cells per variant switch between
valid and failed. So the flag does take effect.

## How the golden test judges a fixture

The test runs Julia with `float64_literals = false` (the 1.x default) for every
label except `real8` (exact match), which uses `true`. For each quantity it requires

* the positions of `inf`/`NaN` to be identical (same steps fail);
* values **before** a run's first failed step to agree within `rtol = 1e-8`;
* values **at or after** the first failed step to agree within `rtol = 1e-4`.

The split exists because Julia's `exp`/`log`/`^` and the C runtime used by gfortran
round differently in the last bit now and then. In a healthy run that stays below
about 4e-9 relative. After a failed step the legacy model keeps integrating from an
invalid state, which amplifies those last-bit differences (up to 9.0e-6 relative so
far, in fixtures regenerated from the Fortran compiled in CI). See
`docs/src/testing.md` for details.
