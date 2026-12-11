# Internals

Docstrings of names that are **not** part of the public API: neither exported nor
declared `public`. They are listed for maintainers and for links from the public
pages. They may change or disappear in any release, including a patch release; see
"Versioning" in `CONTRIBUTING.md`.

The sections follow the public pages and list every source file, so a file whose
names are all public has an empty section here.

## Model

### Running the model

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/geocarb.jl"]
Order = [:module, :constant, :type, :function]
```

### Results and step status

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/result.jl"]
Order = [:module, :constant, :type, :function]
```

### Reservoir state

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/state.jl"]
Order = [:module, :constant, :type, :function]
```

### Fluxes

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/fluxes.jl"]
Order = [:module, :constant, :type, :function]
```

### CO2 solver

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/co2_solver.jl"]
Order = [:module, :constant, :type, :function]
```

### Climate

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/climate.jl"]
Order = [:module, :constant, :type, :function]
```

### Vegetation

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/vegetation.jl"]
Order = [:module, :constant, :type, :function]
```

### Strontium and volcanic weathering

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/model/strontium.jl"]
Order = [:module, :constant, :type, :function]
```

### Physical constants

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/constants.jl"]
Order = [:module, :constant, :type, :function]
```

### Numerical helpers

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/numerics.jl"]
Order = [:module, :constant, :type, :function]
```

## Parameters and priors

### Parameter names

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/parameters/names.jl"]
Order = [:module, :constant, :type, :function]
```

### Constant parameters

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/parameters/constant_params.jl"]
Order = [:module, :constant, :type, :function]
```

### Time-varying forcings

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/parameters/time_forcings.jl"]
Order = [:module, :constant, :type, :function]
```

### Model options

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/parameters/options.jl"]
Order = [:module, :constant, :type, :function]
```

### Truncated priors

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/priors/priors.jl"]
Order = [:module, :constant, :type, :function]
```

## Samplers

### Latin hypercube

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/sampling/lhs.jl"]
Order = [:module, :constant, :type, :function]
```

### Constant-parameter designs

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/sampling/constant_sampler.jl"]
Order = [:module, :constant, :type, :function]
```

### Time-series samplers

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/sampling/time_series_sampler.jl"]
Order = [:module, :constant, :type, :function]
```

## Input data and output files

### CSV utilities

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/io/csv_utils.jl"]
Order = [:module, :constant, :type, :function]
```

### Prior tables

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/io/priors_csv.jl"]
Order = [:module, :constant, :type, :function]
```

### Time arrays

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/io/time_arrays_csv.jl"]
Order = [:module, :constant, :type, :function]
```

### CO2 proxy data

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/io/proxy_data.jl"]
Order = [:module, :constant, :type, :function]
```

### Temperature data

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/io/temperature_data.jl"]
Order = [:module, :constant, :type, :function]
```

### Saving and loading results

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/io/outputs.jl"]
Order = [:module, :constant, :type, :function]
```

## Constraints and precalibration

### Windows

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/constraints/windows.jl"]
Order = [:module, :constant, :type, :function]
```

### Percent outbound

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/constraints/percent_outbound.jl"]
Order = [:module, :constant, :type, :function]
```

### Acceptance rules

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/precalibration/acceptance.jl"]
Order = [:module, :constant, :type, :function]
```

### Experiment configuration

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/precalibration/config.jl"]
Order = [:module, :constant, :type, :function]
```

### Running a precalibration

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/precalibration/run.jl"]
Order = [:module, :constant, :type, :function]
```

### Checkpoints

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/precalibration/checkpoints.jl"]
Order = [:module, :constant, :type, :function]
```

### Precalibration results

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/precalibration/result.jl"]
Order = [:module, :constant, :type, :function]
```

## Analysis and plotting

### Summaries

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/analysis/summaries.jl"]
Order = [:module, :constant, :type, :function]
```

### Correlations and survival

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/analysis/correlations.jl"]
Order = [:module, :constant, :type, :function]
```

### Kernel density estimates

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/analysis/kde.jl"]
Order = [:module, :constant, :type, :function]
```

### Climate sensitivity

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/analysis/sensitivity_numbers.jl"]
Order = [:module, :constant, :type, :function]
```

### Hindcast

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/analysis/hindcast.jl"]
Order = [:module, :constant, :type, :function]
```

### Plotting

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/plotting.jl"]
Order = [:module, :constant, :type, :function]
```

## Package

### The package

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/GeocarbPrecalibration.jl"]
Order = [:module, :constant, :type, :function]
```

### Timing instrumentation

```@autodocs
Modules = [GeocarbPrecalibration]
Public = false
Pages = ["src/timing.jl"]
Order = [:module, :constant, :type, :function]
```
