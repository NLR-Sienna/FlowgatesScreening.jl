# Validation evidence

For representative sampled hours, reconstruct nodal injections from the
realized branch flows and hold them fixed for independent base and
branch-removal DC solves. Separately compare the LODF prediction with native
MODF evidence for every selected pair. Both checks use signed MW; a sign
error does not pass merely because its absolute loading matches.

![Validation reports empty selection, incomplete evidence, failed checks or passed checks. Only passed permits annotation.](../assets/generated_validation.svg)

*Figure: Validation statuses are alternative outcomes, not successive steps.*

Validation does not test voltage, reactive power, transient stability,
operator actions, or post-contingency redispatch. For downstream SCUC use
native PowerSimulations formulations outside this package.

For screens with active geographical restrictions, validation compares the
current bus assignments against the stored evidence for each active
dimension. Annotation and export repeat that check on the sealed selection.
If a relevant assignment changes, rescreen and validate before exporting.
Geography is separate from the electrical layout of the saved UC dispatch;
an assignment edit alone does not require rerunning UC for this workflow.
An unrestricted study does not enforce a geography check. Native export
copies the full system and attaches only validated physical outage/monitor
associations; it does not imply coverage beyond the screened roles.
