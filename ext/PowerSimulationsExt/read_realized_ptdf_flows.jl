function _realized_calendar(uc::PSI.SimulationProblemResults)
    PSI.get_resolution(uc) == Hour(1) ||
        throw(ArgumentError("saved UC must have an hourly result resolution"))
    starts = PSI.get_timestamps(uc)
    interval = Millisecond(PSI.get_interval(uc))
    interval > Millisecond(0) && rem(Dates.value(interval), Dates.value(Millisecond(Hour(1)))) == 0 ||
        throw(ArgumentError("saved UC interval must be a positive multiple of one hour"))
    isempty(starts) && throw(ArgumentError("saved UC has no execution starts"))
    return collect(first(starts):Hour(1):(last(starts) + interval - Hour(1)))
end

function _read_realized_ptdf_flows(
    sys::PSY.System, uc::PSI.SimulationProblemResults;
    network::FGS.PTDFNetwork, source::Symbol,
)
    path = PSI.get_execution_path(uc)
    status = PSI.deserialize_status(joinpath(path, PSI.RESULTS_DIR))
    status == PSI.RunStatus.SUCCESSFULLY_FINALIZED ||
        throw(ArgumentError("saved UC execution did not finish successfully: $status"))
    PSI.get_system_uuid(uc) == IS.get_uuid(sys) ||
        throw(ArgumentError("saved UC system UUID differs from the screening system"))
    PSI.get_model_base_power(uc) == network.base_mva ||
        throw(ArgumentError("saved UC base MVA differs from the screening system"))
    producer = PSI.get_system(uc)
    if !isnothing(producer)
        FGS._build_network(producer).system_digest == network.system_digest ||
            throw(ArgumentError("saved UC system data differ from the screening system"))
    end
    hours = _realized_calendar(uc)
    metadata = _verify_receipt(uc, network)
    expression_names = PSI.list_expression_names(uc)
    any(startswith("PostContingencyBranchFlow__"), expression_names) &&
        throw(ArgumentError("saved UC contains post-contingency expressions"))
    keys = sort!(filter(startswith("PTDFBranchFlow__"), expression_names))
    isempty(keys) && throw(ArgumentError("saved UC has no PTDFBranchFlow expressions"))
    tables = PSI.read_realized_expressions(uc, keys; table_format = PSI.TableFormat.WIDE)
    layout = PNM.get_network_reduction_data(network.ptdf)
    type_maps = Dict("PTDFBranchFlow__$(nameof(T))" => T
                     for T in Base.keys(PNM.get_name_to_arc_maps(layout))
                     if T <: PSY.ACTransmission)
    columns = FGS._Arc[]
    values = Vector{Float64}[]
    for key in keys
        haskey(type_maps, key) || throw(ArgumentError("unexpected PTDF expression $key"))
        type = type_maps[key]
        flow_table = tables[key]
        flow_table.DateTime == hours ||
            throw(ArgumentError("realized calendar for $key differs from the producer calendar"))
        mapping = PNM.get_name_to_arc_map(layout, type)
        for column in propertynames(flow_table)
            column == :DateTime && continue
            name = string(column)
            haskey(mapping, name) || throw(ArgumentError("unmapped PTDF column $key/$name"))
            arc, _ = mapping[name]
            sign = PSI.get_ptdf_orientation_sign(layout, type, name)
            for (time, value) in zip(hours, flow_table[!, column])
                value isa Real && isfinite(value) ||
                    throw(DomainError(value, "nonfinite flow on $key/$name at $time"))
            end
            push!(columns, arc)
            push!(values, sign .* flow_table[!, column])
        end
    end
    isempty(values) && throw(ArgumentError("saved UC has no realized PTDF columns"))
    metadata["psi_version"] = string(Base.pkgversion(PSI))
    metadata["problem"] = PSI.get_model_name(uc)
    return FGS._realized_flows(network, hours; columns, mw = reduce(hcat, values), source,
        verified_origin = true, run_metadata = metadata)
end
