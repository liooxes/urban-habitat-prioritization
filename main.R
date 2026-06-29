# End-to-end workflow for urban habitat prioritisation.
# Source all R files and call the steps in sequence.
# Adjust the paths and parameters in the R/CONFIG.R section below.

# ── dependencies ──────────────────────────────────────────────────────────────
library(terra)
library(igraph)
library(Matrix)

source("R/CONFIG.R")
source("R/cost_surface.R")
source("R/cost_distance.R")
source("R/graph.R")
source("R/candidate_nodes.R")
source("R/resistance_distance.R")
source("R/prioritization.R")

# ── STEP (a): cost surface and focal points ────────────────────────────────────
message("=== Step (a): build cost surface ===")

target_raster <- build_target_raster(
  bounds_path  = paths$municipality_bounds,
  buffer_dist  = params$extent_buffer,
  resolution   = params$surface_res,
  layer        = 'windisch'
)

lulc_res <- build_lulc_resistance(
  lulc_path      = paths$av_gpkg,
  mapping_path   = paths$lulc_mapping,
  target_raster  = target_raster
)

barrier_res <- build_barrier_resistance(
  swisstlm_path = paths$swisstlm,
  target_raster = target_raster
)

veg_res <- build_vegetation_resistance(
  veg_path      = paths$veg_height,
  target_extent = target_raster
)

resistance <- combine_resistance_layers(
  lulc_resistance        = lulc_res,
  barrier_resistance     = barrier_res,
  vegetation_resistance  = veg_res,
  output_path            = out$resistance
)

focal_points <- extract_focal_points(paths$av_gpkg)
# debugging: select subset
focal_points <- focal_points[c(105,106),]

# ── STEP (b): cost distances ──────────────────────────────────────────────────
message("=== Step (b): compute cost distances ===")

cost_distances <- create_cost_distances(
  nodes        = focal_points,
  cost_surface = resistance,
  max_distance = params$threshold
)

# ── STEP (c): habitat network graph ──────────────────────────────────────────
message("=== Step (c): build habitat network graph ===")

movement_ranges <- create_isolines(
  cost_distance_collection = cost_distances,
  threshold_distance       = params$threshold,
  field                    = "node_id"
)

edges <- build_edges(focal_points, movement_ranges)
graph <- build_graph(focal_points, edges)

n_comp <- length(components(graph)$csize)
message(sprintf("Graph: %d nodes, %d components", vcount(graph), n_comp))

# ── STEP (d): candidate zones ─────────────────────────────────────────────────
message("=== Step (d): identify candidate zones ===")

candidate_zones <- intersect_cost_polygons(focal_points, movement_ranges, graph)

if (is.null(candidate_zones)) {
  stop("No candidate zones found. Try a larger threshold distance.")
}

message(sprintf("%d candidate zone(s) found.", nrow(candidate_zones)))

# ── STEP (e): candidate grid ──────────────────────────────────────────────────
message("=== Step (e): sample candidate grid ===")

target_candidate_raster <- rast(
  ext(target_raster),
  resolution = params$candidate_res,
  crs        = crs(target_raster)
)

candidates <- sample_grid(
  intersection_areas = candidate_zones,
  target_raster      = target_candidate_raster
)

# assign sequential IDs used for bookkeeping
candidates$id <- seq_len(nrow(candidates))
message(sprintf("%d candidate nodes generated.", nrow(candidates)))

# debugging: select random subset from candidates
idx <- sample(1:nrow(candidates), 100) |> sort()
candidates <- candidates[idx, ]

# ── STEP (f): resistance distance ─────────────────────────────────────────────
message("=== Step (f): compute resistance distances ===")

profvis({resistances <- compute_all_resistances(
  focal_points       = focal_points,
  candidates         = candidates,
  intersection_areas = candidate_zones,
  resistance         = resistance,
  extension          = params$focal_extension,
  directions         = params$directions,
  batch_size         = params$batch_size
)})

# ── STEP (g): global connectivity ────────────────────────────────────────────
message("=== Step (g): evaluate global connectivity ===")

gc_result    <- global_connectivity(resistances, graph)
global_score <- extract_global_scores(resistances, gc_result)

message(sprintf(
  "Component count before: %d  |  unique patterns: %d",
  gc_result$n_components_before,
  gc_result$unique_configurations
))

# ── STEP (h): prioritisation ──────────────────────────────────────────────────
message("=== Step (h): compute priority scores ===")

degree_score <- degree_centrality(resistances)
access_score <- access_centrality(resistances)

priority <- compute_score(
  global_score  = global_score,
  degree_score  = degree_score,
  access_score  = access_score,
  global_weight = params$w_global,
  degree_weight = params$w_degree,
  access_weight = params$w_access
)

priority_raster <- scores_to_raster(
  candidates     = candidates,
  priority_score = priority,
  target_raster  = target_candidate_raster,
  output_path    = out$priority
)

message("=== Done. Priority raster saved to: ", out$priority, " ===")
