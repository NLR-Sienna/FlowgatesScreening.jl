function build_triangle_flows(network)
    return FGS._realized_flows(
        network,
        [DateTime(2026, 1, 1)];
        columns = [(10, 70), (10, 30), (70, 30)],
        mw = reshape([200 / 3, 100 / 3, -100 / 3], 1, 3),
        source = :test,
        verified_origin = true,
    )
end
