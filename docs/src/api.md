# API

These pages document the **public API**: every exported name, and the names declared
`public` in `src/GeocarbPrecalibration.jl`. Public names that are not exported, such as
`datapath`, `accepts`, `Windows` and the [`StepStatus`](@ref) values (`Converged`, …),
are generic words that could clash with other packages: write them qualified
(`GeocarbPrecalibration.datapath`) or import them by name
(`using GeocarbPrecalibration: datapath`). The public API follows semantic versioning
and, through 1.x, its default options reproduce the legacy code (see "Versioning" in
`CONTRIBUTING.md`). Everything else is on the [Internals](api/internals.md) page and can
change in any release.

| page | covers |
|:--|:--|
| [Model](api/model.md) | `run_geocarb`, results and step status, package data (`src/model/`, `src/constants.jl`) |
| [Parameters and priors](api/parameters.md) | parameter names, `ConstantParams`, `TimeForcings`, `ModelOptions`, `is_legacy`, truncated priors (`src/parameters/`, `src/priors/`) |
| [Samplers](api/sampling.md) | Latin hypercube, constant-parameter designs, time-series samplers (`src/sampling/`) |
| [Input data and output files](api/data.md) | input CSV readers, proxy and temperature data, saving and loading results (`src/io/`) |
| [Constraints and precalibration](api/constraints.md) | windows, % outbound, acceptance rules, experiment configurations, the engine (`src/constraints/`, `src/precalibration/`) |
| [Analysis and plotting](api/analysis.md) | summaries, correlations, climate sensitivity, hindcast, plotting (`src/analysis/`, `src/plotting.jl`) |
| [Internals](api/internals.md) | everything that is not public: fluxes, CO2 solver, climate, vegetation, reservoirs, helpers |

!!! note "Adding a source file"
    The pages select docstrings by source file (`Pages = [...]` in each `@autodocs`
    block). A new file under `src/` with docstrings must be added to a public page
    (`Private = false`) if it has public names, and to `api/internals.md`
    (`Public = false`) in any case; `docs/make.jl` fails the build if a docstring's
    file is on no page, and `checkdocs = :public` fails it if a public name is
    missing.

## The package

```@autodocs
Modules = [GeocarbPrecalibration]
Private = false
Pages = ["src/GeocarbPrecalibration.jl"]
Order = [:module, :constant, :type, :function]
```
