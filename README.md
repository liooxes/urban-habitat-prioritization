---
editor_options: 
  markdown: 
    wrap: 72
---

# Urban Habitat Prioritisation

Identifies priority locations for new habitat creation in urban
landscapes by combining cost distance analysis, graph theory, and
circuit theory. The framework shifts the focus from bottleneck
identification (current centrality) toward **opportunity
identification** (resistance distance). Therefore, it locates sites
where a new habitat patch would be most accessible and best integrated
into the existing ecological network.

Developed as part of a Master's thesis at ZHAW (Zurich University of
Applied Sciences), it was first applied to the municipalities of
Windisch and Brugg (CH) in support of a legally mandated wetland
restoration target.

![Unlike the current centrality method, which identifies bottlenecks, this toolbox uses resistance distance to detect opportunities. Priority areas are placed in larger open spaces between nodes rather than close to existing ones or in narrow corridors.](docs/img/opportunities_vs_bottleneck.png)

------------------------------------------------------------------------

## How it works

The key idea is to calculate the resistance between the existing nodes and the regular point grid.
Computing these resistances is computationally demanding. Therefore, candidate zones in which the grid is placed are delineated using cost and threshold movement distances. The threshold movement distance is a crucial parameter. Along with the cost surface and focal points, it should be considered from a biological perspective. Aside from being within the threshold distance, candidate zones are constrained by the existing network graph. Construction of this graph also relies on the threshold distance. If two nodes are connected in the graph, no candidate zone is created between them. After computing the resistance distances between the existing and candidate nodes, they are prioritized using three complementary metrics. The difference in separated components acts as a global metric. Degree centrality and an access metric assess the local contribution. The access metric is similar to closeness centrality, except it uses the maximum edge weight instead of the sum. All metrics are normalized and combined into a weighted sum before the point grid is transformed into a raster representation.

![The general workflow consist of data preparation (a), the main
contribution including pre-filtering, graph construction and resistance
distance computation (b-f) and finally the prioritization
(g-h)](docs/img/overview.png)

The workflow runs in eight sequential steps:

| Step | Script | Description |
|------------------|---------------------|----------------------------------|
| a | `R/01_cost_surface.R` | Build resistance surface and extract focal points |
| b | `R/02_cost_distance.R` | Compute cost distances and movement-range polygons |
| c | `R/03_graph.R` | Construct the habitat network graph |
| d | `R/04_candidate_nodes.R` | Identify candidate zones (overlapping movement ranges of disconnected nodes) |
| e | `R/04_candidate_nodes.R` | Sample candidate grid at target resolution |
| f | `R/05_resistance_distance.R` | Compute effective resistance to all reachable focal nodes |
| g | `R/06_prioritization.R` | Score global connectivity contribution |
| h | `R/06_prioritization.R` | Score local metrics and combine into priority index |

------------------------------------------------------------------------

Additional information is available in `docs`.

## Inputs

Two user-supplied datasets are required:

| Input | Format | Description |
|------------------|---------------------|---------------------------------|
| Cost raster | GeoTIFF | Landscape resistance to movement (cell values = relative movement cost) |
| Focal points | GeoPackage | Existing habitat patches as point geometries |

The case study uses openly available Swiss geodata: - **Land use / land
cover**: Amtliche Vermessung (AV), DM.01-AV-CH - **Barriers**:
SwissTLM3D (roads, railways, rivers) - **Vegetation structure**:
Vegetationshöhe 0.5-Meter (Canton of Aargau)

See `data/raw/lulc_resistance_mapping.csv` for the resistance lookup
table.

## Key parameters

The parameters located in `R/CONFIG.R` and listed below affect the framework's outcome and runtime considerably.
The cost surface computed using `R/01_cost_surface.R` is simple and uses the common toad as a proxy species. The `threshold` should correspond to the same proxy species used to build the cost surface. If the cost surface changes, consider adapting the `threshold` as well.

The impact of target resolution (`candidate_res`) on the outcomes is smaller than that of `threshold`. However, a smaller value can drastically increase the runtime. It is recommended to start with higher values and slowly approach the desired resolution.

The weights can be adopted to the study aim. Raising `w_global` highlight locations that connect more separated components. The same is achieved on a local scale by increasing `w_degree` whereas a higher value for `w_access` favours locations that can be easily reached.


| Parameter | Default | Description |
|------------------------|--------------------|----------------------------|
| `threshold` | 800 m | Movement threshold (cost-distance units); determines graph connectivity and candidate zones. Derived from the movement radius of *Bufo bufo*. |
| `candidate_res` | 5 m | Candidate grid spacing. Coarser = faster; 5 m retains r = 0.88 correlation with 1 m baseline. |
| `w_global` / `w_degree` / `w_access` | 0.50 / 0.25 / 0.25 | Priority index weights. Increase `w_global` to emphasise structural gains; increase `w_access` to favour well-integrated locations. |

------------------------------------------------------------------------

## Usage

### 1. Install dependencies

``` r
install.packages(c("terra", "igraph", "Matrix"))
```

### 2. Place input data

```         
data/
  raw/
    municipality_bounds.gpkg   # study area boundary
    av.gpkg                    # Amtliche Vermessung
    swisstlm3d.gpkg            # SwissTLM3D barrier layers
    vegetation_height_all.tif  # vegetation height model
    lulc_resistance_mapping.csv  # resistance lookup (provided)
```

### 3. Configure and run

Open `main.R`, adjust the `paths` and `params` sections at the top, then
run:

``` r
source("main.R")
```

The priority raster is written to `output/priority_scores.tif`.


## Output

A single GeoTIFF (`output/priority_scores.tif`) at `candidate_res`
resolution where each cell value is the priority score ∈ [0, 1]. Higher
values indicate locations where habitat creation is expected to yield
the greatest improvement in functional connectivity.

<!-- PLACEHOLDER: example output map (Figure 5a from thesis) -->

------------------------------------------------------------------------

## Repository structure

```         
.
├── main.R                        # end-to-end workflow
├── R/
│   ├── cost_surface.R         # resistance surface construction
│   ├── cost_distance.R        # cost distance and movement ranges
│   ├── graph.R                # habitat network graph
│   ├── candidate_nodes.R      # candidate zones and grid sampling
│   ├── resistance_distance.R  # effective resistance (circuit theory)
│   └── prioritization.R       # scoring and priority index
├── data/
│   ├── raw/
│   │   └── lulc_resistance_mapping.csv
│   └── processed/                # intermediate rasters (gitignored)
├── output/                       # priority raster
├── LICENSE
└── README.md
```

------------------------------------------------------------------------

## Limitations and notes

-   The framework evaluates **single-patch additions** only.
    Connectivity gaps wider than twice the movement threshold cannot be
    bridged and will not produce candidate zones.
-   Results are conditional on the quality of the resistance surface and
    focal point dataset. Treat outputs as decision support, not ground
    truth.
-   Runtime scales with the number of candidate nodes. For large study
    areas, increase `candidate_res` or reduce `threshold` to manage
    computation time.

------------------------------------------------------------------------

## Citation

If you use this framework, please cite the underlying thesis:

> Zeltner, W. (2026). *From Bottlenecks to Opportunities: Prioritizing
> Urban Habitat Creation Using Resistance Distance*. Master's Thesis,
> ZHAW Zurich University of Applied Sciences.

Key methodological references: - McRae & Beier (2007) — circuit theory
for landscape connectivity - Anantharaman et al. (2020) — Circuitscape
in Julia

------------------------------------------------------------------------

## Licence

MIT — see [LICENSE](LICENSE).
