"""
    FlowgateBundle

Describe a verified native PowerSystems bundle produced by [`export_flowgates`](@ref).

Keep the JSON and its sidecars together when moving or sharing the bundle.

# Fields

 * `system_path::String`: Absolute path to the verified system JSON; [`get_system_path`](@ref).
 * `manifest::DataFrame`: Audit table of exported outage–monitor associations; [`get_manifest`](@ref) returns a copy.
"""
struct FlowgateBundle
    system_path::String
    manifest::DataFrame
end

"""
    get_system_path(bundle::FlowgateBundle) -> String

Return the absolute path to the verified system JSON, next to its sidecars.
"""
get_system_path(bundle::FlowgateBundle) = bundle.system_path

"""
    get_manifest(bundle::FlowgateBundle) -> DataFrame

Return a copy of the verified manifest, one row per exported outage–monitor pair.
Rows are sorted by outage and monitor IDs. The manifest records physical
circuit IDs and UUIDs, the outage supplemental attribute UUID and status,
and the monitor's emergency limit in MW. It is not a solver input.
"""
get_manifest(bundle::FlowgateBundle) = copy(bundle.manifest)

function _outage_inventory(sys::PSY.System)
    rows = PSY.get_component_supplemental_attribute_pairs(PSY.Component, PSY.Outage, sys)
    result = Dict{UUID, NamedTuple}()
    for (component, attribute) in rows
        attribute isa PSY.FixedForcedOutage ||
            throw(ArgumentError("unexpected outage attribute after export"))
        owner = IS.get_uuid(component)
        haskey(result, owner) && throw(ArgumentError("multiple outages for owner $owner"))
        result[owner] =
            (uuid = IS.get_uuid(attribute), status = PSY.get_outage_status(attribute),
                monitors = copy(PSY.get_monitored_components(attribute)))
    end
    return result
end

function _time_series_key_fields(key::T) where {T <: IS.TimeSeriesKey}
    # Compare durations by value; persisted keys can use a different Dates unit.
    return NamedTuple{fieldnames(T)}(ntuple(i -> getfield(key, i), fieldcount(T)))
end

_time_series_data(series::IS.TimeSeriesData) = IS.get_data(series)
_time_series_data(series::IS.DeterministicSingleTimeSeries) =
    IS.get_data(IS.get_single_time_series(series))

_owner_payload(owner) = IS.serialize(owner)
function _owner_payload(owner::PSY.FixedForcedOutage)
    payload = IS.serialize(owner)
    # Native serialization can change the iteration order of the monitor UUIDs.
    payload["monitored_components"] = PSY.get_monitored_components(owner)
    return payload
end

function _verify_owners(original, reloaded)
    new = Dict(IS.get_uuid(owner) => owner for owner in reloaded)
    length(original) == length(new) ||
        throw(ArgumentError("round trip changed owner count"))
    for owner in original
        uuid = IS.get_uuid(owner)
        counterpart = get(new, uuid, nothing)
        !isnothing(counterpart) &&
            isequal(_owner_payload(owner), _owner_payload(counterpart)) ||
            throw(ArgumentError("round trip changed system data for $uuid"))
        keys_before = PSY.get_time_series_keys(owner)
        keys_after = PSY.get_time_series_keys(counterpart)
        Set(_time_series_key_fields.(keys_before)) ==
        Set(_time_series_key_fields.(keys_after)) ||
            throw(
                ArgumentError(
                    "round trip changed time-series keys for $(typeof(owner)) $uuid",
                ),
            )
        for key in keys_before
            before = PSY.get_time_series(owner, key)
            after = PSY.get_time_series(counterpart, key)
            (
                IS.compare_values(
                    nothing,
                    before,
                    after;
                    compare_uuids = true,
                    exclude = Set([:data]),
                ) &&
                isequal(_time_series_data(before), _time_series_data(after))
            ) ||
                throw(ArgumentError("round trip changed a time series for $uuid"))
        end
    end
    return
end

function _verify_reload(original::PSY.System, reloaded::PSY.System)
    IS.get_uuid(original) == IS.get_uuid(reloaded) &&
        PSY.get_base_power(original) == PSY.get_base_power(reloaded) ||
        throw(ArgumentError("round trip changed the system identity or base MVA"))
    _verify_owners(
        collect(PSY.iterate_components(original)),
        PSY.iterate_components(reloaded),
    )
    _verify_owners(collect(PSY.iterate_supplemental_attributes(original)),
        PSY.iterate_supplemental_attributes(reloaded))
    associations(sys) = Set(
        (IS.get_uuid(c), IS.get_uuid(a)) for (c, a) in
        PSY.get_component_supplemental_attribute_pairs(
            PSY.Component,
            PSY.SupplementalAttribute,
            sys,
        )
    )
    associations(original) == associations(reloaded) ||
        throw(ArgumentError("round trip changed supplemental attribute ownership"))
    before = _outage_inventory(original)
    after = _outage_inventory(reloaded)
    before == after ||
        throw(ArgumentError("round trip changed outage ownership or monitor UUIDs"))
    return after
end

"""
    export_flowgates(sys::PSY.System, selection::ValidatedSelection;
                     directory::AbstractString) -> FlowgateBundle

Publish a new native PowerSystems JSON bundle and CSV manifest after reloading
and verifying the staged files. Refuse an existing file, directory, or symlink.
"""
function export_flowgates(
    sys::PSY.System,
    selection::ValidatedSelection;
    directory::AbstractString,
)
    destination = abspath(directory)
    (ispath(destination) || islink(destination)) &&
        throw(ArgumentError("export destination already exists: $destination"))
    parent = dirname(destination)
    isdir(parent) || throw(ArgumentError("export parent directory does not exist: $parent"))
    annotated = annotate_flowgates(sys, selection)
    manifest = mktempdir(parent) do staging
        path = joinpath(staging, "system.json")
        try
            PSY.to_json(annotated, path; runchecks = true)
            reloaded = PSY.System(path; time_series_read_only = true)
            inventory = _verify_reload(annotated, reloaded)
            pairs = selection.pairs
            data =
                DataFrame(; outage = copy(pairs.outage), monitor = copy(pairs.monitor),
                    outage_uuid = copy(pairs.outage_uuid),
                    monitor_uuid = copy(pairs.monitor_uuid),
                    attribute_uuid = [
                        string(inventory[UUID(id)].uuid) for id in pairs.outage_uuid
                    ],
                    outage_status = [
                        inventory[UUID(id)].status for id in pairs.outage_uuid
                    ],
                    emergency_mw = copy(pairs.emergency_mw))
            sort!(data, [:outage, :monitor])
            CSV.write(joinpath(staging, "flowgate_manifest.csv"), data)
            (ispath(destination) || islink(destination)) &&
                throw(ArgumentError("export destination already exists: $destination"))
            mv(staging, destination; force = false)
            return data
        catch err
            @error "Flowgate export did not publish" stage = :export exception_type =
                typeof(err)
            rethrow()
        end
    end
    system_path = joinpath(destination, "system.json")
    @info "Verified flowgate bundle published" stage = :export system_path
    return FlowgateBundle(system_path, manifest)
end
