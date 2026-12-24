# Glossary

| Term          | Meaning                                                                                                    |
|:------------- |:---------------------------------------------------------------------------------------------------------- |
| Circuit       | A physical branch identified by its type, name, and UUID.                                                  |
| Arc           | Directed network connection used to index the sensitivity matrices.                                        |
| Flowgate pair | One outaged circuit and one monitored circuit.                                                             |
| UC            | Unit commitment. A rolling solve implements only its first interval.                                       |
| LODF          | Line outage distribution factor; change in monitored MW per pre-outage MW on the removed circuit.          |
| MODF          | Multiple outage distribution factors supplied by PowerNetworkMatrices; used here for single-outage checks. |
| Native bundle | Annotated PowerSystems system JSON, its sidecars and a verified CSV manifest.                              |
