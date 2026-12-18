# The public API is frozen through 1.x (CONTRIBUTING.md, "Versioning"): public names,
# struct fields and experiment-file keys may be added in a minor release, but never
# removed or renamed before 2.0. The lists in test/quality/api/ record the API. If a
# test here fails, undo the change, or, for an addition, add the name to the list and
# mention it in CHANGELOG.md.

const API_DIR = joinpath(@__DIR__, "api")

"Entries of a list in test/quality/api/ (one per line; `#` starts a comment line)."
function api_list(file)
    lines = strip.(readlines(joinpath(API_DIR, file)))
    return sort!(String[l for l in lines if !isempty(l) && !startswith(l, "#")])
end

function check_api_list(file, current)
    expected = api_list(file)
    actual = sort!(String.(collect(current)))
    added = setdiff(actual, expected)
    removed = setdiff(expected, actual)
    if !(isempty(added) && isempty(removed))
        @info "test/quality/api/$file does not match the code" added removed
    end
    @test actual == expected
end

@testset "public API" begin
    # names(m) lists the exported names and those declared `public` (and m itself)
    public_names = filter(!=(nameof(G)), names(G))
    exported = filter(n -> Base.isexported(G, n), public_names)
    check_api_list("exported.txt", exported)
    check_api_list("public_not_exported.txt", setdiff(public_names, exported))

    # keyword-constructed structs: their field names are part of the API
    check_api_list("ModelOptions_fields.txt", fieldnames(ModelOptions))     # also the [model] TOML keys
    check_api_list("ExperimentConfig_fields.txt", fieldnames(ExperimentConfig))
    check_api_list("GeocarbResult_fields.txt", fieldnames(GeocarbResult))

    # keys users write in experiment files
    check_api_list("toml_keys.txt", G._TOP_KEYS)
    check_api_list("toml_grid_keys.txt", G._GRID_KEYS)

    # StepStatus codes are stored in result files: never renumbered or reused
    @test [String(Symbol(s)) => Int(Integer(s)) for s in instances(StepStatus)] == [
        "Converged" => 0,
        "NotConverged" => 1,
        "NaNEncountered" => 2,
        "RCO2OutOfRange" => 3,
        "PresentDayCheckFailed" => 4,
        "InvalidState" => 5,
        "NotRun" => 6,
    ]

    # every public name has a docstring; the StepStatus values are documented by StepStatus
    status_values = [Symbol(s) for s in instances(StepStatus)]
    @test isempty(setdiff(Docs.undocumented_names(G), status_values))
end
