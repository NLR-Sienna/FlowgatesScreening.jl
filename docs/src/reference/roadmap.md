# Roadmap

The following is a proposed study workflow, not a feature of this release.
Run preventive SCUC externally, use its changed operating points to repeat
screening, and use AC checks to investigate assumptions that a DC study
cannot test. Revalidate any new selection before publishing it.

![Proposed loop from external SCUC through changed dispatch to AC checks and revalidation.](../assets/generated_roadmap.svg)

*Figure: Proposed refinement loop; no SCUC execution API is provided.*

Persistent screening-result archives are not part of the public interface.
A native system bundle preserves the selected outage mapping, not enough
evidence to reconstruct or replay a screening result.

The scheduled RTS benchmark includes test-only storage prototypes. The
InfrastructureSystems layout stores hourly inputs in its native time-series
format; it does not provide a reader for pair scores or validation evidence.
Compare the two layouts on identical hourly inputs and report the size and
selective read cost of the package-owned HDF5 pair table separately. Neither
prototype yet verifies a complete, replayable archive in a fresh process.
Defer a public archive format until that contract and integrity checks are
demonstrated.

On the two-hour analytical triangle, both prototypes reproduced the hourly
timestamps and signed MW exactly. The native input files occupied 3,883 bytes
and the columnar input file 6,272 bytes; the separate columnar selected-pair
file and metadata occupied 11,758 bytes.

On one 48-hour RTS-GMLC run (Linux x86-64, Julia 1.12.6), both prototypes again
reproduced the hourly timestamps and signed MW, and the columnar selected-pair
table reopened with matching types and order.

| Payload                              | Size (bytes) | Write (s) | Read (s) |
|:------------------------------------ | ------------:| ---------:| --------:|
| InfrastructureSystems inputs         | 162,987      | 0.162     | 0.130    |
| Columnar HDF5 inputs                 | 50,112       | 0.001     | 0.346    |
| Columnar selected pairs and metadata | 153,618      | 0.200     | 0.281    |

These are single-run, same-process measurements, not cold-start or isolated
memory benchmarks. The process peak RSS was about 3.8 GiB for all phases and
included the earlier UC solve. The results do not establish an archive
integrity or fresh-process replay contract.
