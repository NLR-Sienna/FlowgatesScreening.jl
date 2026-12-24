# Internal API

The PowerSimulations extension checks the caller template or receipt and
normalizes realized branch flows into a common hourly MW layout. The core
builds the circuit inventory and reduces pair-hour predictions to bounded
samples and pair summaries. Validation checks the sampled flows with
PowerFlows and the selected coefficient rows with PowerNetworkMatrices.
Only the export stage publishes files.

The in-memory layouts, result fields, and evidence binding are internal.
Depend on the [public accessors](public.md) rather than these representations.
