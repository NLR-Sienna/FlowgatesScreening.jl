"""
    FlowgatesScreening

Screen transmission circuit pairs using DC sensitivities.
"""
module FlowgatesScreening

using Dates: DateTime, Hour
using UUIDs: UUID
import LinearAlgebra
import SHA
import TOML
import CSV
using DataFrames: DataFrame
import InfrastructureSystems as IS
import PowerFlows as PF
import PowerNetworkMatrices as PNM
import PowerSystems as PSY

include("screening_configuration/screening_methods.jl")
include("screening_configuration/circuit_filters.jl")
include("screening_configuration/geographic_filters.jl")
include("screening_configuration/tolerances.jl")
include("screening_configuration/screening_settings.jl")
include("network_mapping/circuit_identity.jl")
include("network_mapping/ptdf_network.jl")
include("operating_data/input_fingerprints.jl")
include("operating_data/screening_inputs.jl")
include("operating_data/realized_branch_flows.jl")
include("screening_methods/outage_sensitivities.jl")
include("network_mapping/circuit_eligibility.jl")
include("screening_results/screening_result.jl")
include("screening_results/result_accessors.jl")
include("screening_methods/lodf_screening.jl")
include("screening_methods/pair_ranking.jl")
include("screen_flowgates.jl")
include("flowgate_validation/validation_report.jl")
include("flowgate_validation/powerflows_fixed_injections.jl")
include("flowgate_validation/validate_flowgates.jl")
include("system_export/attach_outage_monitors.jl")
include("system_export/export_flowgates.jl")
include("utils/print.jl")

export AbstractScreeningMethod, LODFScreening, CircuitFilter, Tolerances
export get_denominator_tolerance, get_selector, get_types, get_min_kv, get_allowlist
export get_areas, get_load_zones
export get_mw_tolerance, get_coefficient_tolerance
export AbstractScreeningInput, ScreeningResult, Coverage, screen_flowgates
export get_branches, get_pair_scores, get_selected_pairs, get_exclusions
export get_coverage, get_settings, get_provenance, get_realized_hours, get_screened_hours
export get_evaluated_pair_count, get_selected_pair_count, get_excluded_outage_count
export get_excluded_monitor_count, get_screened_timestamps
export ValidationReport, ValidatedSelection, validate_flowgates, get_status
export get_dc_checks, get_modf_checks, validated_selection, annotate_flowgates
export FlowgateBundle, export_flowgates, get_system_path, get_manifest

end
