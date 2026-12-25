include(joinpath(@__DIR__, "..", "..", "docs", "src", "tutorials", "_rts_setup.jl"))
include("benchmark_archive.jl")

const FGS = FlowgatesScreening
length(ARGS) == 2 || error("pass a retention mode (selected or full) and batch size")
ARGS[1] in ("selected", "full") || error("retention mode must be selected or full")
store_all_pairs = ARGS[1] == "full"
batch_size = parse(Int, ARGS[2])

function measure(run, phase)
    stats = @timed run()
    @info "RTS-GMLC benchmark" phase retention = ARGS[1] batch_size os = Sys.KERNEL arch =
        Sys.ARCH julia = VERSION seconds = stats.time allocated_bytes = stats.bytes process_peak_rss_bytes =
        Sys.maxrss()
    return stats.value
end

sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
mktempdir() do directory
    uc = measure(:produce_uc) do
        tutorial_saved_run(sys, directory; steps = 2)
    end
    screen = screen_flowgates(sys, uc; store_all_pairs)
    rank() = begin
        network = FGS._build_network(sys)
        settings = FGS._screening_settings(sys; store_all_pairs)
        circuits = FGS._build_circuits(sys, network; settings)
        hours = eachindex(get_screened_timestamps(get_coverage(screen)))
        FGS._rank_pairs(screen.input, circuits; hours, network, settings, batch_size)
    end
    rank()
    GC.gc()
    scores = measure(rank, :rank)
    @assert isequal(
        scores.scores,
        store_all_pairs ? get_pair_scores(screen) : get_selected_pairs(screen),
    )
    @assert isequal(scores.samples, screen.samples)
    @info "Retained score table" rows = size(scores.scores, 1) retained_bytes =
        Base.summarysize(scores.scores)
    report = measure(:validation) do
        validate_flowgates(sys, screen)
    end
    selection = validated_selection(report)
    measure(:export) do
        export_flowgates(sys, selection; directory = joinpath(directory, "bundle"))
    end
    store_all_pairs && batch_size == 32 && prototype_archive(screen; directory)
end
