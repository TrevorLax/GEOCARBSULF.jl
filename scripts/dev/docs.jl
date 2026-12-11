# pre-push hook `docs-build`: set up the docs environment (as Docs.yml does), then build.
#   julia --startup-file=no --project=docs scripts/dev/docs.jl
using Pkg
# docs/Project.toml finds the package through its relative `[sources]` entry; no
# Pkg.develop, which would write this computer's absolute path into that file.
Pkg.resolve()
Pkg.instantiate()
include(joinpath(@__DIR__, "..", "..", "docs", "make.jl"))
