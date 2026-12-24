import HDF5
import InfrastructureSystems as IS
import TOML

function measure_archive(run, phase; format)
    stats = @timed run()
    @info "Archive prototype" format phase os = Sys.KERNEL arch = Sys.ARCH seconds =
        stats.time allocated_bytes = stats.bytes process_peak_rss_bytes = Sys.maxrss()
    return stats.value
end

function prototype_archive(screen; directory)
    hours = screen.input.layout.hours
    mw = screen.input.mw
    scores = get_selected_pairs(screen)
    native_dir = mkdir(joinpath(directory, "native time series"))
    native_path = joinpath(native_dir, "inputs.h5")
    measure_archive(:write; format = :is_time_series) do
        storage = IS.Hdf5TimeSeriesStorage(true; filename = native_path)
        IS.open_store!(storage, "r+") do
            for (i, arc) in enumerate(screen.input.layout.arcs)
                name = "$(arc[1])-$(arc[2])"
                data = IS.TimeSeries.TimeArray(hours, mw[:, i])
                series = IS.SingleTimeSeries(; name, data)
                IS.serialize_time_series!(storage, series)
                metadata = IS.SingleTimeSeriesMetadata(series)
                IS.to_json(metadata, joinpath(native_dir, "$name.json"))
            end
        end
    end
    measure_archive(:reopen; format = :is_time_series) do
        storage = IS.from_file(IS.Hdf5TimeSeriesStorage, native_path; read_only = true)
        IS.open_store!(storage) do
            for (i, (from, to)) in enumerate(screen.input.layout.arcs)
                metadata_path = joinpath(native_dir, "$from-$to.json")
                metadata = IS.from_json(IS.SingleTimeSeriesMetadata, metadata_path)
                series = IS.deserialize_time_series(IS.SingleTimeSeries, storage, metadata,
                    1:length(hours), 1:1)
                data = IS.get_data(series)
                @assert IS.TimeSeries.timestamp(data) == hours
                @assert IS.TimeSeries.values(data) == mw[:, i]
            end
        end
    end

    columnar_path = joinpath(directory, "columnar_inputs.h5")
    selected_path = joinpath(directory, "columnar_selected.h5")
    metadata_path = joinpath(directory, "manifest.toml")
    columns = Dict(name => scores[!, name] for name in names(scores))
    expected_arcs = reduce(hcat, [collect(arc) for arc in screen.input.layout.arcs])
    measure_archive(:write_inputs; format = :columnar) do
        HDF5.h5open(columnar_path, "w") do file
            file["hours"] = string.(hours)
            file["mw"] = mw
            file["arcs"] = expected_arcs
        end
    end
    measure_archive(:write_selected; format = :columnar) do
        HDF5.h5open(selected_path, "w") do file
            for (name, data) in columns
                file[name] = if eltype(data) == DateTime
                    string.(data)
                elseif eltype(data) == Bool
                    UInt8.(data)
                else
                    data
                end
            end
        end
        open(metadata_path, "w") do io
            TOML.print(
                io,
                Dict("version" => 1, "columns" => names(scores),
                    "system_digest" => screen.input.layout.system_digest),
            )
        end
    end
    measure_archive(:reopen; format = :columnar) do
        HDF5.h5open(columnar_path, "r") do file
            @assert DateTime.(read(file["hours"])) == hours
            @assert read(file["mw"]) == mw
            @assert read(file["arcs"]) == expected_arcs
        end
    end
    measure_archive(:selected_read; format = :columnar) do
        metadata = TOML.parsefile(metadata_path)
        @assert metadata["version"] == 1 && metadata["columns"] == names(scores)
        HDF5.h5open(selected_path, "r") do file
            for name in metadata["columns"]
                expected = columns[name]
                T = eltype(expected)
                actual = T.(read(file[name]))
                @assert eltype(actual) == T && isequal(actual, expected)
            end
        end
    end
    @info "Archive prototype sizes" is_input_bytes =
        sum(filesize(joinpath(native_dir, f)) for f in readdir(native_dir)) columnar_input_bytes =
        filesize(columnar_path) columnar_selected_bytes =
        filesize(selected_path) + filesize(metadata_path)
    return
end
