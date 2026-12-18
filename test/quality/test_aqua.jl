@testset "Aqua" begin
    Aqua.test_all(GEOCARBSULF; ambiguities=false)
    # ambiguities among this package's own methods only
    Aqua.test_ambiguities(GEOCARBSULF; recursive=false)
end
