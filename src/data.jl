# Part of TiMBA.jl [https://github.com/forestmod/TiMBA.jl] - AGPL-3.0-or-later licence
#
# The default scenario. Its input workbook lives in the data repository of
# TiMBA (CC0, built from FAO data under CC BY 4.0), and is fetched on first
# use from a fixed commit, so that the results do not move when the
# repository does.

"""
The input workbooks this package knows how to fetch: a name, the URL of a
fixed revision and the SHA-256 of the file.
"""
const SCENARIOS = Dict(
    "default" => (
        url = "https://raw.githubusercontent.com/TI-Forest-Sector-Modelling/" *
              "TiMBA_Additional_Information/e8bf019a95620fe416dbd08cfc543fcd07cabc37/" *
              "Input_Data/default_scenario/01_Input_Files/scenario_input.xlsx",
        sha256 = "573a0843f2fe4d484b8ecdb2ba67772b95c531c5a486c80eb28ef2e04c50d211",
        description = "TiMBA default scenario, base year 2020, ten periods to 2050 " *
                      "(the scenario_input.xlsx of TiMBA 1.4)"),
)

"""
    input_path(name = "default") -> String

The local path of the input workbook of scenario `name`, downloaded into a
scratch space of this package on first use and checked against its SHA-256.
Setting the environment variable `TIMBA_INPUT` to the path of a workbook
makes it the `"default"` one instead, which is how to work without a network.
"""
function input_path(name::AbstractString = "default")
    name == "default" && haskey(ENV, "TIMBA_INPUT") && return ENV["TIMBA_INPUT"]
    haskey(SCENARIOS, name) || throw(ArgumentError(
        "no scenario $(repr(name)) is known; the known ones are " *
        join(repr.(keys(SCENARIOS)), ", ") * ". Read a workbook of your own with read_input"))
    spec = SCENARIOS[name]
    path = joinpath(@get_scratch!("inputs"), "$(name)_$(spec.sha256[1:12]).xlsx")
    if !isfile(path) || checksum(path) != spec.sha256
        @info "Downloading the TiMBA input workbook of the $name scenario" spec.url
        partial = path * ".part"
        Downloads.download(spec.url, partial)
        sum = checksum(partial)
        sum == spec.sha256 || (rm(partial; force = true); error(
            "the downloaded workbook of the $name scenario has SHA-256 $sum, " *
            "not the $(spec.sha256) expected"))
        mv(partial, path; force = true)
    end
    return path
end

checksum(path) = open(io -> bytes2hex(sha256(io)), path)

"""
    default_input(name = "default") -> TimbaInput

The input of a scenario known to this package, read with
[`read_input`](@ref) from a workbook fetched by `input_path`. The `"default"`
scenario is the one TiMBA 1.4 shipped: base year 2020, ten periods (five of
one year, then five of five years) to 2050.
"""
default_input(name::AbstractString = "default") = read_input(input_path(name))
