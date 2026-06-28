# 04_candidate_nodes.R
# Identify candidate zones (overlapping movement ranges of disconnected nodes)
# and sample them with a regular point grid.

library(terra)
library(igraph)

# --- pairwise polygon intersection --------------------------------------------

#' Safely intersect two polygons; returns NULL if they do not overlap
.intersect_polygons <- function(x, y) {
  if (!is.related(x, y, "intersects")) return(NULL)
  intersect(x, y)
}

#' Intersect the movement-range polygon of one node against all forward nodes
#'
#' Only node pairs that are in different graph components qualify. Pairs where
#' one node already lies inside the other's polygon are skipped.
#'
#' @param index    Integer index of the current node (1-based)
#' @param points   SpatVector of all focal points
#' @param polygons SpatVector of all movement-range polygons
#' @param graph    igraph object; only cross-component pairs are evaluated
.intersect_one_step <- function(index, points, polygons, graph) {
  stopifnot(nrow(points) == nrow(polygons))

  forward_idx <- (index + 1):nrow(points)

  # keep only nodes in a different graph component
  comp <- components(graph)$membership
  diff_comp <- comp[forward_idx] != comp[index]
  forward_idx <- forward_idx[diff_comp]
  if (length(forward_idx) == 0) return(NULL)

  candidates <- polygons[forward_idx]

  # exclude candidates whose polygon already contains the source point
  not_at_source <- !is.related(points[index], candidates, "intersects")
  candidates <- candidates[not_at_source]
  if (nrow(candidates) == 0) return(NULL)

  .intersect_polygons(polygons[index], candidates)
}

#' Compute all candidate zones as intersection areas between movement ranges
#'
#' A candidate zone is the intersection of two movement-range polygons whose
#' corresponding focal nodes belong to different graph components.
#'
#' @param points   SpatVector of focal points
#' @param polygons SpatVector of movement-range polygons (same order as points)
#' @param graph    igraph object from build_graph()
#' @return SpatVector of candidate zone polygons
intersect_cost_polygons <- function(points, polygons, graph) {
  results <- lapply(
    seq_len(nrow(points) - 1),
    .intersect_one_step,
    points   = points,
    polygons = polygons,
    graph    = graph
  )

  non_null <- Filter(Negate(is.null), results)
  if (length(non_null) == 0) {
    message("No candidate zones found.")
    return(NULL)
  }

  svc(non_null) |> vect()
}

# --- sample candidate grid ----------------------------------------------------

#' Sample candidate zones with a regular point grid
#'
#' Cell centres of `target_raster` that fall within any candidate zone polygon
#' are returned as candidate nodes. Points within buildings (or other high-
#' resistance cells) are implicitly excluded because those cells are NA in the
#' raster.
#'
#' @param intersection_areas SpatVector of candidate zone polygons
#' @param target_raster      Reference raster defining the candidate grid spacing
#' @param field              Optional attribute field to carry into the points
#' @return SpatVector of candidate node points
sample_grid <- function(intersection_areas, target_raster, field = "") {
  rasterize(intersection_areas, target_raster, field, max, touches = FALSE) |>
    as.points(values = (field != ""))
}
