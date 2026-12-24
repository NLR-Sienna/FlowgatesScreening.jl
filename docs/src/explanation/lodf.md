# LODF screening

On the canonical directed arc for outage `o`, compute the PTDF response to a
unit transfer from its source to sink. Divide the response at monitor `m`
by one minus the response on `o`. This dimensionless LODF multiplies the
pre-outage MW on `o`; add the result to the pre-outage flow on `m` and return
the prediction in the monitored circuit's physical direction.

The peak absolute predicted MW divided by the emergency MW limit is the
loading ratio. Select only when that ratio is strictly above the caution
fraction. A selected pair need not exceed the emergency limit. When no
explicit emergency rating exists, use a positive nameplate rating and record
the fallback. Self-pairs, bridges, unsupported mappings, and near-singular
denominators are not evaluated. Overlapping half-open screening windows do
not double-count hours.

![Apply role filters, exclude unsupported candidates, score supported pairs and compare with the threshold.](../assets/generated_lodf.svg)

*Figure: Keep exclusions distinct from valid below-threshold evaluations.*
