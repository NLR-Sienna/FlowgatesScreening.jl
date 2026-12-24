# LODF screening

A **flowgate pair** in this package is an ordered pair ``(o,m)``: take circuit
``o`` out of service and check the resulting flow on circuit ``m``. Reversing
the roles asks a different question. The screen starts with hourly active-power
flows (MW) from a verified base dispatch. It estimates the effect of each
eligible single-circuit outage without rerunning unit commitment or changing
the bus injections. Here, *flowgate pair* names a screening record; it does not
designate a formal operating limit or an available-transfer-capability flowgate.

## From a line outage to a flow prediction

Let ``H_{a,i}`` be the intact-network power transfer distribution factor (PTDF)
for directed arc ``a`` and bus ``i``: the change in flow on ``a`` for a unit
injection at ``i`` balanced at the reference bus. For an outaged arc ``o``
directed from bus ``u`` to bus ``v``, the balanced transfer response is

```math
D_{a,o} = H_{a,u} - H_{a,v}.
```

In the intact DC model, a fictitious transfer ``q_o`` from ``u`` to ``v``
changes the flow on ``o`` by ``D_{o,o}q_o``. To reproduce the surviving-line
flows of the outage at fixed injections, the transfer must replace the entire
flow that this calculation would put on the removed circuit:
``q_o = f_{o,t} + D_{o,o}q_o``, where ``f_{o,t}`` is its original MW at hour
``t``. Solving this balance gives the dimensionless line outage distribution
factor (LODF) for a surviving monitor ``m``:

```math
L_{m,o} = \frac{D_{m,o}}{1-D_{o,o}}, \qquad
\widehat f_{m,t}^{(o)} =
s_m\bigl(f_{m,t} + L_{m,o} f_{o,t}\bigr).
```

Both base flows and the coefficient use the canonical matrix-arc directions.
The sign ``s_m`` is ``+1`` if the monitor's physical direction agrees with the
matrix arc and ``-1`` if it is reversed. The prediction is therefore signed in
the monitor's physical direction; the loading check uses its magnitude.

Only circuits with supported, unambiguous mappings and eligible roles are
evaluated. The screen does not evaluate self-pairs, outages that disconnect
the network, or outages with a nonfinite or too-small ``1-D_{o,o}``. These
omissions are coverage limitations, not evidence that the circuits are safe.

## From hourly predictions to selected pairs

For each evaluated pair, let ``E_m`` be the monitor's emergency MW limit and
``\mathcal T`` the screened hours. Overlapping half-open screening windows
contribute each hour only once. The ranking statistic and selection rule are

```math
\rho_{o,m}
= \max_{t\in\mathcal T}\frac{|\widehat f_{m,t}^{(o)}|}{E_m},
\qquad
\text{select }(o,m)\text{ if }\rho_{o,m} > c,
```

where ``c`` is the caution fraction (default ``0.90``). A pair exactly at the
threshold is not selected. A selected pair can be below its emergency limit:
the caution fraction is a study setting, not a Facility Rating or a NERC
requirement. When an explicit emergency rating is missing and a positive
nameplate rating is available, the screen uses the nameplate and records that
fallback.

The score records the signed prediction and hour at the peak (the first
screened hour in a tie), and counts base-flow exceedances of the normal limit
and predicted post-outage exceedances of the emergency limit. These counts
compare magnitude with the respective limit **plus** the configured MW
tolerance; the selection comparison does not use this tolerance. Results are
sorted by descending peak loading, with ties broken by outage and monitor
identifiers. By default only selected score rows are retained; coverage still
counts all evaluated pairs. See [Validation evidence](validation.md) for what
is checked before selected pairs can be exported.

![Apply role filters, exclude unsupported candidates, score supported pairs and compare with the threshold.](../assets/generated_lodf.svg)

*Figure: Keep exclusions distinct from valid below-threshold evaluations.*

## Worked example: an intact dispatch can pass and still need an N−1 constraint

Take a three-bus triangle with equal line reactances, 90 MW injected at A,
90 MW withdrawn at C, and no net injection at B. Each line in this example
has a 60 MW normal rating and an 80 MW emergency rating. With all lines in
service, the direct A–C path has one unit of reactance and the A–B–C path
has two, so the 90 MW splits into 60 MW and 30 MW, respectively. All lines
are within their normal ratings. If A–C trips, the full 90 MW must travel
through A–B and B–C at the same dispatch.

![Three-bus triangle. Intact: A to C carries 60 MW and A to B to C carries 30 MW. After A to C trips, both surviving lines carry 90 MW and overload.](../assets/generated_lodf_triangle.svg)

*Figure: Solid arrows show real-power flow; the dashed line is the open
circuit. Both snapshots use the same injections.*

For outage ``o=\text{A--C}`` and monitor ``m=\text{B--C}``, a unit transfer
from A to C gives ``D_{m,o}=1/3`` and ``D_{o,o}=2/3``. So ``L_{m,o}=1``
and the prediction is ``30+1\times60=90`` MW in the B-to-C direction. The
pair scores ``90/80=1.125`` (112.5%), above both the default 90% caution
threshold and the emergency rating. The pair monitoring A–B is flagged for
the same reason.

A downstream security-constrained dispatch can constrain this pair without
solving a separate DC power flow inside the optimization:

```math
-E_m \le f_{m,t}+L_{m,o}f_{o,t}\le E_m.
```

Here that inequality restricts the net A-to-C transfer to 80 MW for the
illustrated outage. For example, if 10 MW of generation is available at C,
shifting 10 MW of production from A to C supplies the same load while
reducing the net transfer to 80 MW. This illustrates how a flowgate pair
exposes a constraint invisible to intact-network limits alone. The package
identifies candidate constraints; it does not perform that redispatch or
certify the resulting schedule.

## Reliability context

- **Planning:** [NERC TPL-001-5.1, Table 1, Category P1][tpl] includes loss of
  one transmission circuit among its single-contingency planning events. The
  example illustrates that event type only, not the full P1 event set or its
  performance requirements.
- **Operations:** [NERC FAC-011-4, R5.1.1 and R6.1.1–R6.2.1][fac] includes
  loss of a transmission circuit in the Reliability Coordinator's operating
  contingency methodology and distinguishes intact and post-contingency
  Facility Rating criteria. Its use of emergency ratings depends on the
  applicable rating and conditions; the toy example assumes the stated
  emergency rating is applicable during the post-outage interval.

This fixed-injection DC screen checks active-power loading only. It does not
check voltage, stability, cascading, or all required contingencies; nor does it
establish a System Operating Limit, approve use of an emergency rating, or
demonstrate compliance. Consult the applicable Reliability Coordinator
methodology and the [NERC Reliability Standards index][nerc] for the
requirements in the study's jurisdiction.

[tpl]: https://www.nerc.com/globalassets/standards/reliability-standards/tpl/tpl-001-5.1.pdf
[fac]: https://www.nerc.com/globalassets/standards/reliability-standards/fac/fac-011-4.pdf
[nerc]: https://www.nerc.com/standards/reliability-standards
