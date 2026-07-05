# Parameter Guide

All parameters are set in the `params` list at the top of `main.R`. This
document explains what each parameter controls, how sensitive the outputs are to
it, and how to choose sensible values for a new study area.

---

## Movement Threshold (`threshold`)

**What it controls.** The maximum cost-distance a species can travel from a
focal node. It governs three things simultaneously: which focal nodes are
connected by an edge in the habitat graph, which movement-range polygons are
large enough to overlap and form candidate zones, and which candidate nodes are
evaluated for resistance distance.

**Ecological interpretation.** The threshold should be grounded in the
documented movement capacity of a species or species group relevant to the
planning context. In the Windisch case study, 800 m corresponds to the movement
radius of the common toad (*Bufo bufo*, Sinsch, 1990), used as a conservative
proxy for a broader wetland species assemblage. Species with greater mobility
(birds, dragonflies) benefit from a network designed around this proxy.

**Sensitivity.** Threshold distance is the single most influential parameter in
the framework. Increasing it connects more nodes, reduces the number of isolated
components, and progressively eliminates candidate zones as previously
disconnected pairs become directly linked. At very high thresholds, almost all
nodes are connected and no candidate zones remain. At very low thresholds, no
movement ranges overlap and no candidate zones are generated.

<!-- FIGURE: insert Table 2 from thesis — the sensitivity table showing how network
     edges, component count, candidate zone count, and candidate node count change
     across threshold distances from 400 to 1,600 m -->

<!-- FIGURE: insert Figures B1–B6 from thesis Appendix B — the six threshold
     sensitivity figures showing graph, movement ranges, and candidate zones
     at each tested distance; these make the nonlinear behaviour visible -->

**How to choose.** Start with a published movement radius for a species or guild
relevant to your target habitat type. Then run the framework at that value and at
±25% and ±50% to assess stability (see thesis Appendix B for an example). If
candidate zones appear and disappear dramatically across a small range, the
threshold is sitting at a tipping point and results should be interpreted with
caution.

**Recommended range.** For urban wetland connectivity in central Europe: 600–
1,200 m. Below 600 m, few overlaps emerge in dense urban fabric. Above 1,200 m,
most nodes are already connected and the analysis loses discriminatory power.

---

## Candidate Resolution (`candidate_res`)

**What it controls.** The spacing of the regular point grid used to sample
candidate zones, in metres. This directly determines both the spatial precision
of the output and the number of candidate nodes that must be evaluated in the
resistance distance step.

**Sensitivity.** The relationship between resolution and runtime is
approximately quadratic: halving the grid spacing roughly quadruples the number
of candidate nodes. The relationship between resolution and output quality,
measured as Pearson correlation with the 1 m baseline, is sublinear: moving from
1 m to 5 m costs r = 0.12 in rank correspondence; moving from 5 m to 10 m costs
only a further r = 0.08.

<!-- FIGURE: insert Table 3 from thesis — the resolution sensitivity table with
     node counts, runtimes, and correlations at 1, 5, and 10 m -->

<!-- FIGURE: insert Figure 6 from thesis — the priority rasters at 1 m and 10 m
     side by side, showing that the spatial pattern is largely preserved -->

**How to choose.** Match candidate resolution to the planning decision scale. If
the output is used to identify individual parcels or garden plots, 1–2 m is
appropriate but computationally demanding. For neighbourhood-scale or municipal-
scale planning, 5 m provides a good balance. Use 10 m for rapid exploratory
analysis or large study areas.

| Resolution | Nodes (Windisch) | Runtime | Use case |
|-----------|-----------------|---------|----------|
| 1 m | 80,338 | ~6 hours | High-precision output |
| 5 m | 3,211 | ~21 min | Standard analysis |
| 10 m | 797 | ~8 min | Rapid exploration |

Note: runtimes are specific to the Windisch extent and will scale with study
area size and the number of candidate zones.

---

## Priority Weights (`w_global`, `w_degree`, `w_access`)

**What they control.** The relative contribution of the three scoring metrics to
the final priority index. Weights are renormalised automatically if they do not
sum to 1.

**Interpretation of each metric:**

`w_global` (default 0.50) — weight for the reduction in isolated components.
A candidate scoring highly here bridges previously unconnected parts of the
network. This is the most structurally meaningful gain and receives the highest
default weight.

`w_degree` (default 0.25) — weight for the number of focal nodes reachable from
the candidate. Higher degree means the candidate plugs into a larger portion of
the existing network, not just two nodes.

`w_access` (default 0.25) — weight for accessibility, defined as the inverse of
the maximum resistance to any connected focal node. A high score means the
candidate is easily reachable from all connected nodes, not just one. This
penalises locations that depend on a single narrow corridor for their
connectivity.

**How to adjust.** The default weights balance the absence of a second global
metric (which would otherwise make local metrics collectively outweigh global
ones). Adjust them to reflect planning objectives:

- If the primary goal is to reduce fragmentation at network scale, increase
  `w_global` (e.g. 0.6 / 0.2 / 0.2).
- If the goal is to identify well-integrated stepping stones regardless of
  whether they bridge components, increase `w_access` (e.g. 0.3 / 0.3 / 0.4).
- If the number of connected habitat patches matters more than resistance
  quality, increase `w_degree`.

Weights should be documented and justified alongside any planning output, as
they encode a value judgement about what kind of connectivity improvement is
most desirable.

**Comparability.** Scores are normalised within a single run. Changing weights
or running the framework with different parameters produces scores that are not
directly comparable across scenarios. If comparing scenarios is needed, define a
fixed normalisation range before computing scores.

---

## Extent Buffer (`extent_buffer`)

**What it controls.** How far beyond the municipal boundary the resistance
surface and focal point search extend, in metres.

**Why it matters.** Focal nodes just outside the study area boundary contribute
movement ranges that may overlap with nodes inside. Excluding them would create
artificial edge effects at the boundary. The 500 m default is a conservative
choice: it exceeds the movement range of most candidate pairs at the 800 m
threshold while keeping the resistance raster manageable in size.

---

## Focal Extension (`focal_extension`)

**What it controls.** The buffer distance around each focal node used to crop
the resistance surface before computing effective resistance. Setting this larger
than the movement threshold ensures that the resistance graph includes all cells
reachable within the threshold plus a margin.

**Recommended value.** Set to `threshold + candidate_res * 10` as a rule of
thumb. For the Windisch defaults this gives 800 + 50 = 850 m; the value used
is 900 m to add a small safety margin. If candidate nodes near zone edges are
returning `NA` resistances unexpectedly, increasing this value is the first
thing to try.

---

## Adjacency Type (`directions`)

**What it controls.** Whether the resistance graph uses 4-connectivity (rook,
cardinal directions only) or 8-connectivity (queen, including diagonals).

**Recommendation.** Use `"queen"` (default). Rook adjacency forces movement
through a grid that systematically underestimates diagonal routes, producing
resistance values biased toward rectilinear paths. Queen adjacency with diagonal
edges scaled by √2 better approximates continuous movement. The computational
cost difference is modest.

---

## Batch Size (`batch_size`)

**What it controls.** The number of node pairs solved per Cholesky solve call
in the resistance distance computation.

**When to adjust.** If the session crashes with out-of-memory errors during
step (f), reduce `batch_size` (e.g. to 50 or 25). The results are identical
regardless of batch size; only memory usage changes. Increasing it above 100
rarely improves speed because memory allocation is already the dominant cost at
this scale (see thesis Appendix F).
