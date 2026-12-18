# Model API

Running the GEOCARBSULFvolc model, its results, and the package data. The building
blocks of a time step (fluxes, CO2 solver, climate, vegetation, reservoirs) are internal;
see [Internals](internals.md).

## Running the model

```@autodocs
Modules = [GEOCARBSULF]
Private = false
Pages = ["src/model/geocarb.jl"]
Order = [:module, :constant, :type, :function]
```

## Results and step status

```@autodocs
Modules = [GEOCARBSULF]
Private = false
Pages = ["src/model/result.jl"]
Order = [:module, :constant, :type, :function]
```

## Package data

```@autodocs
Modules = [GEOCARBSULF]
Private = false
Pages = ["src/constants.jl"]
Order = [:module, :constant, :type, :function]
```
