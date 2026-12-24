_store_path(uc::PSI.SimulationProblemResults) =
    joinpath(PSI.get_execution_path(uc), "data_store", PSI.HDF_FILENAME)

function _receipt_path(uc::PSI.SimulationProblemResults)
    key = bytes2hex(SHA.sha256(PSI.get_model_name(uc)))
    return joinpath(PSI.get_execution_path(uc), "flowgates-producer-$key.toml")
end

function _store_digest(uc::PSI.SimulationProblemResults)
    path = _store_path(uc)
    isfile(path) || throw(ArgumentError("saved PSI store is unavailable at $path"))
    return open(io -> bytes2hex(SHA.sha256(io)), path)
end

function _receipt_identity(uc::PSI.SimulationProblemResults, network::FGS.PTDFNetwork)
    starts = PSI.get_timestamps(uc)
    return Dict(
        "schema" => 1,
        "system_uuid" => string(PSI.get_system_uuid(uc)),
        "system_digest" => network.system_digest,
        "problem" => PSI.get_model_name(uc),
        "start" => string(first(starts)),
        "stop" => string(last(starts) + PSI.get_interval(uc)),
        "interval_ms" => Dates.value(Millisecond(PSI.get_interval(uc))),
        "resolution_ms" => Dates.value(Millisecond(PSI.get_resolution(uc))),
        "psi_version" => string(Base.pkgversion(PSI)),
        "pnm_version" => string(Base.pkgversion(PNM)),
        "ptdf_tolerance" => FGS._ptdf_tol,
        "store_digest" => _store_digest(uc),
    )
end

function _write_receipt(
    uc::PSI.SimulationProblemResults, model::PSI.DecisionModel;
    network::FGS.PTDFNetwork, metadata::Dict{String, String},
)
    template = PSI.get_template(model)
    network_model = _validate_network_model(template)
    _require_matching_ptdf(PSI.get_PTDF_matrix(network_model), network)
    String(PSI.get_name(model)) == PSI.get_model_name(uc) ||
        throw(ArgumentError("decision model does not own the saved results"))
    IS.get_uuid(PSI.get_system(model)) == PSI.get_system_uuid(uc) ||
        throw(ArgumentError("saved results do not identify the producer system"))
    identity = _receipt_identity(uc, network)
    identity["run_metadata"] = metadata
    path = _receipt_path(uc)
    if ispath(path) || islink(path)
        TOML.parsefile(path) == identity ||
            throw(ArgumentError("refusing to overwrite a different producer receipt at $path"))
    else
        mktemp(dirname(path)) do temporary, io
            TOML.print(io, identity; sorted = true)
            close(io)
            mv(temporary, path; force = false)
        end
    end
    return path
end

function FGS.write_producer_receipt(sim::PSI.Simulation; problem::AbstractString)
    PSI.get_simulation_status(sim) == PSI.RunStatus.SUCCESSFULLY_FINALIZED ||
        throw(ArgumentError("producer simulation did not finish successfully"))
    model = PSI.get_simulation_model(sim, Symbol(problem))
    model isa PSI.DecisionModel || throw(ArgumentError("$problem is not a decision problem"))
    sys = PSI.get_system(model)
    network = FGS._build_network(sys)
    _validate_uc_template(sys, PSI.get_template(model); network)
    results = PSI.SimulationResults(sim)
    uc = PSI.get_decision_problem_results(results, String(problem))
    metadata = _run_metadata(PSI.get_template(model))
    return _write_receipt(uc, model; network, metadata)
end

function _verify_receipt(uc::PSI.SimulationProblemResults, network::FGS.PTDFNetwork)
    path = _receipt_path(uc)
    isfile(path) || throw(ArgumentError("missing producer receipt for $(PSI.get_model_name(uc)); write it from the finalized producer simulation"))
    receipt = TOML.parsefile(path)
    for (key, value) in _receipt_identity(uc, network)
        get(receipt, key, nothing) == value ||
            throw(ArgumentError("producer receipt field $key does not match the saved run"))
    end
    metadata = get(receipt, "run_metadata", nothing)
    metadata isa AbstractDict && all(v -> v isa String, values(metadata)) ||
        throw(ArgumentError("producer receipt has invalid run metadata"))
    return Dict{String, String}(metadata)
end
