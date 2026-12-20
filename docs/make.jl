using Documenter
using Literate
using TiMBA

# The comparison with the Python model is a runnable script with its
# explanation in comments; Literate turns it into a page whose code Documenter
# executes, so every number on it is a projection of this package.
const EXAMPLES = [joinpath(@__DIR__, "..", "examples", "compare_with_timba.jl")]
const GENERATED = joinpath(@__DIR__, "src", "generated")
rm(GENERATED; recursive = true, force = true)
for example in EXAMPLES
    Literate.markdown(example, GENERATED; documenter = true,
                      repo_root_url = "https://github.com/forestmod/TiMBA.jl/blob/main")
end

# On CI the pages link to their source on GitHub; a local build, perhaps of a
# repository with no commit yet, does without.
const ONLINE = get(ENV, "CI", nothing) == "true"

makedocs(
    sitename = "TiMBA.jl",
    repo     = ONLINE ? Remotes.GitHub("forestmod", "TiMBA.jl") : "",
    remotes  = ONLINE ? Dict() : nothing,
    authors  = "Antonello Lobianco",
    modules  = [TiMBA],
    pages = [
        "Home"                  => "index.md",
        "The model"             => "model.md",
        "Porting notes"         => "porting.md",
        "Comparison with TiMBA" => "generated/compare_with_timba.md",
        "API reference"         => "api.md",
        "References"            => "references.md",
    ],
    format = Documenter.HTML(prettyurls = get(ENV, "CI", nothing) == "true"),
)

deploydocs(
    repo = "github.com/forestmod/TiMBA.jl.git",
    devbranch = "main",
    versions = ["stable" => "v^", "v#.#.#", "dev" => "dev"],
)
