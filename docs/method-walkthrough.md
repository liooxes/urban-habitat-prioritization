# Method Walkthrough

This document explains the logic behind each pipeline step, the ecological
reasoning that motivates it, and what the code is actually doing under the hood.
It is meant to be read alongside the code in `R/` and the thesis (Section 3).

<!-- FIGURE: insert Figure 1 from thesis — the full sequential framework overview -->

---

## Step (a) — Cost Surface and Focal Points

**What it does.** Translates land cover, infrastructure barriers, and vegetation
structure into a single resistance raster where each cell holds a value
representing the relative cost of moving through that location.

**Why this matters ecologically.** A flat Euclidean distance between two ponds
ignores whether the path crosses a motorway or a garden. The resistance surface
encodes that difference. The framework inherits all the strengths and weaknesses
of this representation: it is biologically plausible and data-efficient, but the
resistance values are assumptions, not measurements (Wade et al., 2015).

**What the code does.**

`build_lulc_resistance()` reads land-use polygons and joins them to a lookup
table (`lulc_resistance_mapping.csv`) by the attribute field `Art`. The joined
vector is rasterised using `fun = max` so that where polygons overlap, the more
restrictive value wins. Unmatched codes produce a warning rather than silently
becoming `NA`.

`build_barrier_resistance()` rasterises linear features (roads, railways,
rivers) with `touches = TRUE`. This is critical for line features: without it,
narrow barriers between cell centres would be missed entirely and the resistance
surface would contain gaps that do not reflect real impermeability.

`build_vegetation_resistance()` applies a 21-pixel focal window to a canopy
height raster, deriving local mean and standard deviation of vegetation height.
These are independently classified and then combined as `10 * sd + mean` before
a final reclassification into resistance classes. The combined score rewards
structurally complex, forest-like vegetation (high SD, moderate mean height)
with low resistance.

`combine_resistance_layers()` takes the cell-wise maximum across all three
layers. Addition is deliberately avoided: barriers and vegetation modifiers raise
resistance on surfaces, they do not accumulate.

**Focal points** are the centroids of lentic water bodies from the AV dataset.
Only still water bodies are used; flowing water bodies are excluded because they
represent a different habitat type and are not connectivity targets for the
species assemblage considered.

<!-- FIGURE: insert Figure 2 from thesis — the resistance map of Windisch showing
     Aare, Reuss, railways, and roads as dominant barriers -->

---

## Step (b) — Cost Distance and Movement Ranges

**What it does.** Computes the minimum accumulated movement cost from each focal
node to every reachable cell in the landscape, then derives the area reachable
within the movement threshold as a polygon.

**Why this matters ecologically.** Cost distance is a more realistic proxy for
functional isolation than Euclidean distance because it accounts for landscape
permeability (Adriaensen et al., 2003). Two ponds 200 m apart but separated by
a railway are more isolated than two ponds 500 m apart through a park. The
movement-range polygon is the cost-distance equivalent of a Euclidean buffer: it
defines where a species starting from a given habitat node could plausibly
reach.

**What the code does.**

`limited_cost_distance()` crops the resistance surface to a Euclidean buffer
around each node before calling `terra::costDist()`. This is purely a
performance optimisation: cost distance cannot exceed the Euclidean distance
times the minimum resistance value, so cells far beyond the threshold cannot
contribute to candidate zones and need not be computed.

The origin cell is temporarily set to 0. `terra::costDist()` treats cells with
value 0 as sources; any other pre-existing zero in the raster would be
misinterpreted as an additional source, which is why a check is included.

`create_isolines()` iterates over all focal nodes and converts the continuous
cost-distance surface to a binary polygon by retaining all cells below the
threshold. The results are collected into a `SpatRasterCollection` rather than a
stack because individual rasters are cropped to different extents and cannot be
aligned into a common stack.

<!-- FIGURE: insert Figure 3b from thesis — movement ranges for all focal nodes,
     showing how ranges contract within the residential fabric compared to rural areas -->

---

## Step (c) — Habitat Network Graph

**What it does.** Translates the set of focal nodes and their movement ranges
into a graph where an edge between two nodes means a species starting from one
could reach the other within its movement threshold.

**Why this matters ecologically.** Graph theory provides a compact representation
of the habitat network that supports both global measures (number of isolated
components) and local measures (degree, centrality). An unconnected component is
a set of habitat patches functionally isolated from all others under the assumed
movement capacity. Reducing the number of components is the primary structural
goal of habitat creation.

**What the code does.**

`.build_distance_matrix()` identifies connected pairs by checking whether the
movement-range polygon of node *i* intersects that of node *j*, subject to two
filters. First, only forward indices are checked (upper triangle), so each pair
is evaluated once. Second, pairs where one node already lies inside the other's
polygon are excluded — these represent nodes that are co-located or nested, not
separate nodes that benefit from connection.

`build_graph()` uses `igraph::graph_from_edgelist()` on the resulting index
pairs. Nodes beyond the highest edge index must be appended explicitly because
`graph_from_edgelist()` silently drops trailing isolated nodes.

Edges are unweighted. The graph is used only to identify connected components
and to decide which node pairs qualify as candidate zone targets. Resistance
distances computed later carry the weight information.

<!-- FIGURE: insert Figure 3a from thesis — the habitat network graph over Windisch
     showing connected components and isolated singleton nodes in the residential area -->

---

## Step (d) — Candidate Zones

**What it does.** Identifies the spatial areas where placing a new habitat node
could bridge two currently disconnected components — the geometrical intersection
of movement ranges belonging to nodes in different graph components.

**Why this matters ecologically.** Not every location in the landscape is worth
evaluating. A candidate location must satisfy two conditions simultaneously: it
must be reachable from at least two existing habitat nodes, and those nodes must
currently be in different components (so adding the candidate actually improves
structural connectivity). This step enforces both conditions geometrically before
any expensive computation is attempted.

**What the code does.**

`.intersect_one_step()` checks each forward node pair for two conditions before
calling `terra::intersect()`: the nodes must be in different graph components
(checked via `igraph::components()`), and neither node should already lie inside
the other's movement polygon. The second filter prevents spurious intersection
areas from forming where one polygon nearly contains the other.

`terra::intersect()` does not support self-intersection within a single layer,
so pairwise intersection is implemented manually rather than using a single
`st_intersection()` call. Remaining within the `terra` ecosystem avoids the
coordinate system conversion overhead that `sf` operations would introduce on
`SpatVector` objects.

<!-- FIGURE: insert Figure 4a from thesis — the 12 candidate zones (purple) overlaid
     on movement ranges, showing that zones are concentrated at the outer edges of ranges -->

---

## Step (e) — Candidate Grid

**What it does.** Samples the candidate zones with a regular point grid at the
target resolution to generate the discrete set of locations that will be
evaluated individually.

**Why this matters ecologically.** Circuit-theoretic resistance must be computed
for each candidate node separately, so the number of candidates directly controls
runtime. The grid spacing is a deliberate trade-off: finer spacing recovers more
spatial detail but increases computation time nonlinearly. At 5 m spacing the
priority rank order retains a Pearson correlation of r = 0.88 with the 1 m
baseline (see thesis Section 5.7 and Table 3).

Buildings and other high-resistance cells are NA in the resistance raster and
therefore produce no grid points, so no explicit masking step is needed.

**What the code does.**

`sample_grid()` rasterises the candidate zone polygons onto the target raster
and converts non-NA cells to points using `terra::as.points()`. The `fun = max`
argument resolves conflicts where two candidate zones overlap at the same cell.

<!-- FIGURE: insert Figure 4b from thesis — the candidate node grid at 5 m resolution
     within one candidate zone, showing the implicit exclusion of building footprints -->

---

## Step (f) — Resistance Distance

**What it does.** Computes the effective resistance between each candidate node
and all reachable focal nodes across the resistance surface, treated as an
electrical network.

**Why this matters ecologically.** Unlike least-cost path distance, effective
resistance accounts for the full ensemble of possible routes between two
locations, not just the single optimal path (McRae & Beier, 2007). A location
with many alternative low-resistance routes to a focal node has lower effective
resistance than one reachable only through a narrow corridor, even if the
single best path is the same length. This makes resistance distance a better
measure of how well-integrated a candidate location would be once habitat is
established there.

**What the code does.**

The resistance raster is converted to a weighted graph where adjacent cells are
connected by resistors whose conductance is the inverse of mean resistance
between cells. Diagonal edges are scaled by √2 to account for longer traversal
distance. The graph Laplacian is then computed and reduced by dropping one row
and column (grounding). A sparse Cholesky factorisation of the reduced Laplacian
is computed once per focal node and reused for all candidate-to-focal solves,
avoiding repeated matrix decomposition.

Effective resistance between node pairs is recovered as the voltage drop across
each pair from the solution of the linear system. Results are assembled in
batches to manage memory allocation, which profiling revealed to be the dominant
cost at the spatial scales tested (see thesis Appendix F).

The analysis extent is cropped individually for each focal node to the movement
range plus a buffer. This keeps the resistance grid as small as possible for
each solve.

<!-- FIGURE: insert Figure 5c from thesis — the underlying cost surface for the
     Königsfelden extent, used as visual reference when interpreting resistance distances -->

---

## Steps (g) and (h) — Prioritisation

**What it does.** Scores each candidate on three metrics and combines them into
a single priority index.

**Why this matters ecologically.** No single metric captures all relevant
aspects of a candidate's contribution. The global metric (delta_components)
measures structural gain at network scale. Degree centrality measures how many
existing nodes a candidate connects locally. Accessibility centrality measures
how easily the candidate can be reached from all its connected nodes, penalising
locations that rely on a single favourable pathway. Together the three metrics
provide a multi-scale picture that reflects both the topological and the
resistance-based value of each location.

**What the code does.**

`global_connectivity()` first reduces the resistance matrix to unique binary
connection patterns. Candidates sharing an identical pattern are evaluated once,
which is efficient because many candidates in the same zone connect the same pair
of components. The function copies the graph, adds the candidate as a new vertex,
adds edges for all connections, and records the change in component count.

`access_centrality()` applies `1 / max(resistance)` per row. The inverse of the
maximum rather than the sum is used deliberately: the sum would reward candidates
close to one node while far from all others, whereas the maximum penalises any
single long connection and rewards candidates that are uniformly accessible
across their neighbourhood.

`compute_score()` min-max normalises each metric independently before combining
with weights. Normalisation is performed jointly across all candidates in the
scenario, so scores are comparable within but not across scenarios with different
parameter settings.

<!-- FIGURE: insert Figure 5a and 5b from thesis side by side — the priority score
     raster vs. current centrality for the same extent, illustrating how the two
     metrics identify fundamentally different locations -->
