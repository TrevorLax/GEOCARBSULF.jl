@testset "precalibration engine" begin
    cfg = small_config()                       # 60 samples in 3 chunks, accept everything scored
    res = run_precalibration(cfg; max_parallel=1, verbose=false)
    n = n_accepted(res)
    @test res.n_simulated == 60
    @test 0 < n <= 60
    @test size(res.constants) == (n, 56)
    @test size(res.time_series) == (58, n, 12)
    @test size(res.co2) == size(res.temp) == size(res.status) == (58, n)
    @test length(res.prcout_co2) == length(res.prcout_temp) == n
    @test all(0 .<= res.prcout_co2 .<= 1) && all(0 .<= res.prcout_temp .<= 1)
    @test all(1 .<= res.sample_keys[:, 1] .<= 3)
    # dependency versions and the manifest are recorded (J-05)
    @test occursin("Distributions=", res.provenance["dependency_versions"])
    @test res.provenance["active_project"] == something(Base.active_project(), "none")
    @test occursin(r"^([0-9a-f]{64}|none)$", res.provenance["manifest_sha256"])
    # every result says whether its model options reproduce the legacy code (1.x contract)
    @test res.provenance["legacy_compatible"] == "true"
    res64 = run_precalibration(small_config(; model=ModelOptions(; float64_literals=true)); verbose=false)
    @test res64.provenance["legacy_compatible"] == "false"

    # stored samples reproduce their stored model output
    k = 1
    r = run_geocarb(G.sample_constants_params(res, k), G.sample_forcings(res, k))
    @test isequal(r.co2, res.co2[:, k]) && isequal(r.temp, res.temp[:, k])

    # results do not depend on the number of parallel chunks
    res3 = run_precalibration(cfg; max_parallel=3, verbose=false)
    @test res3.constants == res.constants && isequal(res3.co2, res.co2) && res3.sample_keys == res.sample_keys

    # stopping rule: exactly n_accept_min samples are kept
    few = run_precalibration(with_overrides(cfg; n_accept_min=5); max_parallel=1, verbose=false)
    @test n_accepted(few) == 5 && few.n_simulated == 20
    # acceptance rates use the simulations up to the last kept sample (J-17)
    @test few.n_evaluated == few.sample_keys[end, 2] <= 20
    @test acceptance_rate(few) == 5 / few.n_evaluated
    @test res.n_evaluated == res.n_simulated                     # target not reached
    late = run_precalibration(with_overrides(cfg; n_accept_min=n - 1); max_parallel=2, verbose=false)
    k = late.sample_keys[end, :]
    @test late.n_evaluated == 20 * (k[1] - 1) + k[2]
    @test few.constants == res.constants[1:5, :]

    # a single chunk works (a stub in the R code, finding F-12)
    one = run_precalibration(with_overrides(cfg; n_sample=15, n_per_chunk=100); verbose=false)
    @test one.n_simulated == 15

    # strict thresholds can accept nothing without failing
    none = run_precalibration(with_overrides(cfg; threshold=1e-9); verbose=false)
    @test n_accepted(none) == 0 && size(none.time_series) == (58, 0, 12)

    # other samplers, designs and options run (smoke tests; the Cretaceous run usually
    # accepts nothing with 20 draws, so its rule is tested directly below)
    for kw in (
        (time_sampler=:multivariate_t,),
        (constant_design=:global_lhs,),
        (save_covariances=true,),
        (cretaceous_age=90.0, run_on_time_centers=true),
        (model=ModelOptions(; dT2X_ramp=true),),
    )
        rr = run_precalibration(with_overrides(cfg; n_sample=20, n_per_chunk=10, kw...); verbose=false)
        @test rr.n_simulated == 20
        if haskey(kw, :save_covariances)
            @test size(rr.covariances) == (58, 58, n_accepted(rr), 12)
        end
    end

    # reject_failed_runs in the engine: only ~0.6 % of prior draws have no failed step,
    # so draw up to 2000 and stop at the first acceptance
    rf = run_precalibration(
        with_overrides(cfg; reject_failed_runs=true, threshold=0.99, n_sample=2000, n_per_chunk=500, n_accept_min=1);
        verbose=false,
    )
    @test n_accepted(rf) == 1
    @test all(==(UInt8(Converged)), rf.status)

    @testset "stop_on_failure in the engine (F-08)" begin
        draw(; kw...) = run_precalibration(with_overrides(cfg; n_sample=400, n_per_chunk=200, kw...); verbose=false)
        stop = ModelOptions(; stop_on_failure=true)
        # CO2: a failed step already scores 1, so the same samples are accepted
        a = draw(; constraint=:co2, threshold=0.99)
        b = draw(; constraint=:co2, threshold=0.99, model=stop)
        @test n_accepted(a) > 0 && a.constants == b.constants && isequal(a.co2, b.co2)
        # temperature only: runs that failed before the present day are no longer accepted
        c = draw(; constraint=:temp, threshold=0.99)
        d = draw(; constraint=:temp, threshold=0.99, model=stop)
        early = [any(!=(UInt8(Converged)), view(c.status, 1:57, j)) for j in 1:n_accepted(c)]
        @test any(early) && d.constants == c.constants[.!early, :]
        @test !any(==(UInt8(NotRun)), d.status)
        @test d.provenance["legacy_compatible"] == "false"
    end

    @testset "acceptance rules on known runs" begin
        p0, f0 = default_inputs()
        r0 = run_geocarb(p0, f0)                 # prior means: every step valid
        @test succeeded(r0)
        copyres(r) = GeocarbResult(r.age, copy(r.co2), copy(r.o2), copy(r.temp), copy(r.status), copy(r.iterations))
        n0 = length(f0.age)
        wide = Windows(f0.age, fill(-1e6, n0), fill(1e6, n0))
        ctx_wide = EvaluationContext(wide, wide)
        bad = copyres(r0)
        bad.status[10] = NotConverged            # a failed step; temperatures unchanged
        @test accepts(OutboundRule(:temp, 0.5; reject_failed=true), r0, ctx_wide)
        @test !accepts(OutboundRule(:temp, 0.5; reject_failed=true), bad, ctx_wide)
        @test accepts(OutboundRule(:temp, 0.5), bad, ctx_wide)          # legacy semantics (finding F-04)
        @test accepts(AllOf(), r0, ctx_wide)

        tw = temperature_windows(read_temperature_data(TEMP_FILE), f0.age)
        ctx = EvaluationContext(wide, tw)
        i90 = findfirst(==(90.0), f0.age)
        inside = copyres(r0)
        inside.temp[i90] = (tw.low[i90] + tw.high[i90]) / 2 - 15
        above = copyres(r0)
        above.temp[i90] = tw.high[i90] + 1 - 15
        below = copyres(r0)
        below.temp[i90] = tw.low[i90] - 1 - 15
        nanr = copyres(r0)
        nanr.temp[i90] = NaN
        rule = CretaceousWindowRule(90.0)
        @test accepts(rule, inside, ctx)
        @test !accepts(rule, above, ctx) && !accepts(rule, below, ctx) && !accepts(rule, nanr, ctx)
        @test_throws ArgumentError accepts(CretaceousWindowRule(95.0), r0, ctx)
        cret = build_rule(with_overrides(cfg; cretaceous_age=90.0, threshold=1.0))
        @test accepts(cret, inside, ctx) && !accepts(cret, above, ctx)
    end

    # save → load round trip, CSV summaries
    dir = mktempdir()
    path = save_result(joinpath(dir, "result.jld2"), res)
    back = load_result(path)
    @test back.constants == res.constants && isequal(back.co2, res.co2) && back.time_series == res.time_series
    @test back.tag == res.tag && back.n_simulated == res.n_simulated && back.provenance == res.provenance
    @test back.n_evaluated == res.n_evaluated
    # the stored configuration rebuilds the experiment and re-running reproduces it (J-16)
    @test config_summary(ExperimentConfig(back.config)) == config_summary(cfg)
    @test run_precalibration(ExperimentConfig(back.config); verbose=false).constants == res.constants
    @test !haskey(res.provenance, "config_overrides")
    @test few.provenance["config_overrides"] == "n_accept_min"
    bad = joinpath(dir, "bad.jld2")
    cp(path, bad)
    G.JLD2.jldopen(bad, "r+") do f
        delete!(f, "config_toml")
        f["config_toml"] = "this is = = not toml"
    end
    @test_throws ArgumentError load_result(bad)
    # result files record their layout; format 1 must stay readable in every later version,
    # and a file from a newer version is refused with a message that says so
    @test G.JLD2.load(path, "format_version") == 1 == G.RESULT_FORMAT_VERSION
    newer = joinpath(dir, "newer.jld2")
    cp(path, newer)
    G.JLD2.jldopen(newer, "r+") do f
        delete!(f, "format_version")
        f["format_version"] = G.RESULT_FORMAT_VERSION + 1
    end
    err = try
        load_result(newer)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError && occursin("newer", err.msg)
    files = write_summary_csvs(dir, res)
    @test all(isfile, files)
    @test size(read_csv_table(joinpath(dir, "constants.csv")).rows, 1) == n

    # checkpoint / resume gives the same result
    ck = mktempdir()
    a = run_precalibration(cfg; checkpoint_dir=ck, verbose=false)
    @test length(filter(endswith(".jld2"), readdir(ck))) == 3
    b = run_precalibration(cfg; checkpoint_dir=ck, verbose=false)
    @test a.constants == b.constants == res.constants
    @testset "checkpoints are tied to their configuration (J-03)" begin
        @test isfile(joinpath(ck, G.CHECKPOINT_MANIFEST))
        @test !any(endswith(".tmp"), readdir(ck))
        msg(f) =
            try
                f()
                ""
            catch e
                e isa ArgumentError ? e.msg : rethrow()
            end
        m = msg(() -> run_precalibration(with_overrides(cfg; seed=8); checkpoint_dir=ck, verbose=false))
        @test occursin("config.seed", m)
        m = msg(() -> run_precalibration(with_overrides(cfg; n_per_chunk=30); checkpoint_dir=ck, verbose=false))
        @test occursin("config.n_per_chunk", m)
        # changing a label or the acceptance target does not invalidate chunks
        c = run_precalibration(
            with_overrides(cfg; output_dir="elsewhere", n_accept_min=5); checkpoint_dir=ck, verbose=false
        )
        @test c.constants == res.constants[1:5, :]
        # an input file with different content is detected
        alt = joinpath(mktempdir(), "temp.csv")
        write(alt, read(TEMP_FILE, String) * "\n")
        m = msg(() -> run_precalibration(with_overrides(cfg; temperature_file=alt); checkpoint_dir=ck, verbose=false))
        @test occursin("inputs_sha256.temperature_file", m)
        # the same content at another path (a moved or synced project) can resume
        same = joinpath(mktempdir(), "temp.csv")
        cp(TEMP_FILE, same)
        e = run_precalibration(
            with_overrides(cfg; temperature_file=same, tag="renamed"); checkpoint_dir=ck, verbose=false
        )
        @test e.constants == res.constants
        # a truncated chunk (e.g. a crash of an older version) is detected and recomputed
        f2 = G._chunk_file(ck, 2)
        bytes = read(f2)
        write(f2, bytes[1:(length(bytes) ÷ 2)])
        d = @test_logs (:warn, r"cannot be read") match_mode = :any run_precalibration(
            cfg; checkpoint_dir=ck, verbose=false
        )
        @test d.constants == res.constants
        # a chunk carrying another fingerprint is refused
        G._save_chunk(f2, G._load_chunk(f2), "0000")
        @test occursin("different configuration", msg(() -> run_precalibration(cfg; checkpoint_dir=ck, verbose=false)))
        # the same error, not a TaskFailedException, when chunks run on several threads
        @test occursin(
            "different configuration",
            msg(() -> run_precalibration(cfg; checkpoint_dir=ck, max_parallel=3, verbose=false)),
        )
        # a failed chunk write leaves neither a temporary file nor a partial chunk
        f9 = G._chunk_file(mktempdir(), 9)
        @test_throws ErrorException G._atomic_write_path(tmp -> (write(tmp, "partial"); error("disk full")), f9)
        @test !isfile(f9 * ".tmp") && !isfile(f9)
        # waiting on a batch holds back task failures only; other exceptions propagate
        ok = Threads.@spawn 1
        bad = Threads.@spawn error("chunk failed")
        @test_throws ErrorException G._fetch_all([ok, bad])           # rethrown as itself
        @test_throws InterruptException G._fetch_all([Threads.@spawn throw(InterruptException())])
        # chunk files without a manifest (older versions) are refused
        old = mktempdir()
        cp(G._chunk_file(ck, 1), G._chunk_file(old, 1))
        @test occursin("no checkpoint_manifest", msg(() -> run_precalibration(cfg; checkpoint_dir=old, verbose=false)))
    end

    # time_center_from: centres from a previous result
    c2 = with_overrides(cfg; time_center_from=path, n_sample=10, n_per_chunk=10)
    setup = G.prepare_precalibration(c2)
    @test setup.center.Sr ≈ vec(Statistics.mean(res.time_series[:, :, 1]; dims=2))

    # time_center_from pointing at a run_on_time_centers result is refused unless
    # explicitly allowed: its saved series did not influence acceptance (J-11)
    roc = run_precalibration(with_overrides(cfg; run_on_time_centers=true, n_sample=20, n_per_chunk=20); verbose=false)
    @test n_accepted(roc) >= 1
    roc_path = save_result(joinpath(dir, "roc.jld2"), roc)
    c_roc = with_overrides(cfg; time_center_from=roc_path, n_sample=10, n_per_chunk=10)
    err = try
        G.prepare_precalibration(c_roc)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError && occursin("allow_uninformative_centers", err.msg)
    allowed = run_precalibration(with_overrides(c_roc; allow_uninformative_centers=true); verbose=false)
    @test allowed.provenance["uninformative_time_centers"] == "true"
    @test allowed.config["allow_uninformative_centers"] == true
    @test !haskey(run_precalibration(c2; verbose=false).provenance, "uninformative_time_centers")

    # merging results
    m = merge_results([res, few])
    @test n_accepted(m) == n + 5 && m.n_simulated == 80 && m.n_evaluated == res.n_evaluated + few.n_evaluated
    # a merged result is legacy compatible only if every part is
    @test m.provenance["legacy_compatible"] == "true"
    @test merge_results([res, res64]).provenance["legacy_compatible"] == "false"
    # parts from before version 1.0 have no entry: it is worked out from their model options
    pre1(r) = (o=deepcopy(r); delete!(o.provenance, "legacy_compatible"); o)
    @test merge_results([pre1(res), few]).provenance["legacy_compatible"] == "true"
    @test merge_results([res, pre1(res64)]).provenance["legacy_compatible"] == "false"
    # files written before #16 stored infinities as strings (the default glacial
    # intervals hold -Inf), and 0.1.0 accepted gym_factor = 0 and iteration_threshold = 1,
    # which validate_options now rejects
    strinf(x) =
        if x isa AbstractDict
            Dict{String,Any}(String(k) => strinf(v) for (k, v) in x)
        elseif x isa AbstractVector
            Any[strinf(v) for v in x]
        elseif x isa AbstractFloat && isinf(x)
            string(x)
        else
            x
        end
    function oldfile(r; kw...)
        o = pre1(r)
        o.config["model"] = merge(strinf(o.config["model"]), Dict{String,Any}(String(k) => v for (k, v) in kw))
        return o
    end
    @test "-Inf" in Iterators.flatten(oldfile(res).config["model"]["glacial_intervals"])
    @test merge_results([oldfile(res), few]).provenance["legacy_compatible"] == "true"
    @test merge_results([oldfile(res64), few]).provenance["legacy_compatible"] == "false"
    @test merge_results([oldfile(res; gym_factor=0.0), few]).provenance["legacy_compatible"] == "true"
    @test merge_results([oldfile(res; iteration_threshold=1), few]).provenance["legacy_compatible"] == "true"
    @test merge_results([oldfile(res64; iteration_threshold=1), few]).provenance["legacy_compatible"] == "false"
    # a hard-coded option at a value no longer accepted is not at its default
    @test merge_results([oldfile(res; dt=-1.0), few]).provenance["legacy_compatible"] == "false"
end
