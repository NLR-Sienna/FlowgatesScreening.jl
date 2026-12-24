function _digest(write_payload::Function)
    io = IOBuffer()
    write(io, "FlowgatesScreening/v0.1\n")
    write_payload(io)
    return bytes2hex(SHA.sha256(take!(io)))
end

function _digest_record!(io::IO, fields)
    show(IOContext(io, :limit => false, :compact => false), fields)
    write(io, UInt8('\n'))
    return
end

function _system_digest(sys::PSY.System, mapping::NamedTuple)
    return PSY.with_units_base(sys, PSY.UnitSystem.SYSTEM_BASE) do
        _digest() do io
            _digest_record!(
                io,
                (IS.get_uuid(sys), mapping.base, _ptdf_tol,
                    Base.pkgversion(PSY), Base.pkgversion(PNM), mapping.buses, mapping.arcs,
                    mapping.references, sort!(collect(mapping.bus_map); by = first),
                    sort!(collect(mapping.direct); by = first)),
            )
            buses = sort!(collect(PSY.get_components(PSY.ACBus, sys)); by = PSY.get_number)
            for bus in buses
                _digest_record!(
                    io,
                    (IS.get_uuid(bus), PSY.get_number(bus), PSY.get_name(bus),
                        PSY.get_available(bus), PSY.get_bustype(bus),
                        PSY.get_base_voltage(bus)),
                )
            end
            for branch in
                sort!(collect(PSY.get_components(PSY.Branch, sys)); by = _circuit_id)
                _digest_record!(
                    io,
                    (IS.get_uuid(branch), _circuit_id(branch), PSY.get_available(branch)),
                )
                if branch isa
                   Union{PSY.Line, PSY.MonitoredLine, PSY.Transformer2W, PSY.TapTransformer}
                    _digest_record!(
                        io,
                        (_endpoints(branch), PSY.get_r(branch), PSY.get_x(branch),
                            PSY.get_rating(branch), PSY.get_rating_b(branch),
                            PSY.get_rating_c(branch)),
                    )
                    branch isa PSY.TapTransformer &&
                        _digest_record!(io, PSY.get_tap(branch))
                    branch isa PSY.MonitoredLine &&
                        _digest_record!(io, PSY.get_flow_limits(branch))
                end
            end
        end
    end
end
