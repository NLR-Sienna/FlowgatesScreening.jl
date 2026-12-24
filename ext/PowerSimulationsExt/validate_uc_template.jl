function _validate_network_model(template::PSI.ProblemTemplate)
    model = PSI.get_network_model(template)
    PSI.get_network_formulation(model) == PSI.PTDFPowerModel ||
        throw(ArgumentError("screening requires a PSI.PTDFPowerModel network"))
    !model.reduce_radial_branches && !model.reduce_degree_two_branches ||
        throw(ArgumentError("radial and degree-two reductions are not supported by this screening layout"))
    isnothing(PSI.get_subsystem(model)) ||
        throw(ArgumentError("PTDF template subsystem filtering is unsupported"))
    !PSI.get_use_slacks(model) || throw(ArgumentError("network balance slacks are unsupported"))
    isnothing(PSI.get_MODF_matrix(model)) ||
        throw(ArgumentError("the baseline must not contain a contingency matrix"))
    return model
end

function _validate_uc_template(sys::PSY.System, template::PSI.ProblemTemplate; network)
    network_model = _validate_network_model(template)
    ptdf = PSI.get_PTDF_matrix(network_model)
    !isnothing(ptdf) && _require_matching_ptdf(ptdf, network; require_result_maps = false)
    devices = vcat(collect(values(PSI.get_device_models(template))),
        collect(values(PSI.get_branch_models(template))))
    by_type = Dict(PSI.get_component_type(model) => model for model in devices)
    selected = Set(
        IS.get_uuid(component) for model in devices
        for component in PSI.get_available_components(model, sys)
    )
    for device in PSY.get_available_components(PSY.Device, sys)
        if device isa PSY.FixedAdmittance
            iszero(real(PSY.get_Y(device))) ||
                throw(ArgumentError("active shunt consumption is unsupported for $(FGS._circuit_id(device))"))
            continue
        end
        T = typeof(device)
        formulation = get(by_type, T, nothing)
        isnothing(formulation) &&
            throw(ArgumentError("template is missing a device model for $(FGS._circuit_id(device))"))
        IS.get_uuid(device) in selected ||
            throw(
                ArgumentError("$(FGS._circuit_id(device)) is excluded by its device model"),
            )
        psi_formulation = PSI.get_formulation(formulation)
        if device isa PSY.ACTransmission
            psi_formulation == PSI.StaticBranch ||
                throw(ArgumentError("$(FGS._circuit_id(device)) requires a static bounded branch formulation"))
            rating = PSY.with_units_base(sys, PSY.UnitSystem.SYSTEM_BASE) do
                device isa PSY.MonitoredLine ? FGS._normal_rating(device, PSY.get_rating(device)) :
                PSY.get_rating(device)
            end
            FGS._positive(rating, "normal rating for $(FGS._circuit_id(device))")
            for name in values(PSI.get_time_series_names(formulation))
                any(key -> key.name == name, PSY.get_time_series_keys(device)) &&
                    throw(ArgumentError("dynamic branch limits are unsupported for $(FGS._circuit_id(device))"))
            end
        elseif device isa PSY.ThermalGen
            psi_formulation <: PSI.AbstractThermalUnitCommitment ||
                throw(ArgumentError("$(FGS._circuit_id(device)) is not configured for unit commitment"))
        end
    end
    for service in PSY.get_available_components(PSY.Service, sys)
        name = PSY.get_name(service)
        service isa PSY.Reserve ||
            throw(ArgumentError("unsupported baseline service $(FGS._circuit_id(service))"))
        model = _service_model(template, service)
        isnothing(model) && throw(ArgumentError("template is missing a service model for $name"))
        isempty(PSY.get_contributing_devices(sys, service)) &&
            throw(ArgumentError("service $name has no contributing devices"))
    end
    return by_type
end

function _service_model(template::PSI.ProblemTemplate, service::PSY.Service)
    models = PSI.get_service_models(template)
    type_key = Symbol(typeof(service))
    return get(models, (PSY.get_name(service), type_key),
        get(models, (PSI.NO_SERVICE_NAME_PROVIDED, type_key), nothing))
end

function _require_matching_ptdf(matrix, network::FGS.PTDFNetwork; require_result_maps::Bool = true)
    matrix isa PNM.VirtualPTDF ||
        throw(ArgumentError("producer PTDF must be a verifiable VirtualPTDF"))
    matrix.tol == network.ptdf.tol && isempty(matrix.dist_slack) ||
        throw(ArgumentError("producer PTDF tolerance or slack convention is unsupported"))
    PNM.get_arc_axis(matrix) == network.arcs && PNM.get_bus_axis(matrix) == network.buses &&
        PNM.get_ref_bus(matrix) == network.reference_buses ||
        throw(ArgumentError("producer PTDF axes or reference differ from the screening layout"))
    expected = PNM.get_network_reduction_data(network.ptdf)
    actual = PNM.get_network_reduction_data(matrix)
    PNM.get_bus_reduction_map(actual) == PNM.get_bus_reduction_map(expected) ||
        throw(ArgumentError("producer PTDF bus reduction differs from the screening layout"))
    if require_result_maps
        PNM.get_name_to_arc_maps(actual) == PNM.get_name_to_arc_maps(expected) &&
            PNM.get_component_to_reduction_name_map(actual) ==
            PNM.get_component_to_reduction_name_map(expected) ||
            throw(ArgumentError("producer PTDF branch result maps differ from the screening layout"))
    end
    for arc in network.arcs
        isapprox(matrix[arc, :], network.ptdf[arc, :]; atol = 1e-12, rtol = 0) ||
            throw(ArgumentError("producer PTDF coefficients differ on arc $arc"))
    end
    return
end
