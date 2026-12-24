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
