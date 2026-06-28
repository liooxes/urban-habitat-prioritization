# 02_cost_distance.R
# Compute cost distance rasters for each focal point and derive movement-range
# polygons. These feed into the graph construction and candidate zone steps.

library(terra)

# --- single-node cost distance ------------------------------------------------

#' Compute cost distance from one focal node, cropped to a movement threshold
#'
#' The origin cell is temporarily set to 0 so that cost distance radiates
#' outward. Cells with value 0 in the cost surface are not allowed (they would
#' be indistinguishable from the origin).
#'
#' @param node          Single-row SpatVector point
#' @param cost_surface  SpatRaster resistance surface
#' @param max_distance  Movement threshold; raster is cropped to this extent
#' @param ...           Additional arguments passed to terra::costDist()
limited_cost_distance <- function(node, cost_surface, max_distance, ...) {
  mask <- buffer(node, max_distance)
  limited_surface <- crop(cost_surface, mask, mask = TRUE)

  zero_cells <- sum(values(limited_surface) == 0, na.rm = TRUE)
  if (zero_cells > 0) {
    stop(sprintf("Cost raster contains %d cell(s) with value 0.", zero_cells))
  }

  # set origin cell to 0 so cost radiates outward
  i <- terra::cells(limited_surface, node, method = "simple")[, 2]
  limited_surface[i] <- 0

  costDist(limited_surface, ...)
}

# --- iterate over all focal nodes ---------------------------------------------

#' Compute cost distances for all focal points
#'
#' Returns a SpatRasterCollection (layers can have different extents because
#' each raster is cropped to the individual movement range).
#'
#' @param nodes        SpatVector of focal points
#' @param cost_surface SpatRaster resistance surface
#' @param max_distance Movement threshold in cost-distance units (≈ metres)
create_cost_distances <- function(nodes, cost_surface, max_distance) {
  cost_distances <- lapply(seq_len(nrow(nodes)), function(i) {
    limited_cost_distance(
      node         = nodes[i, ],
      cost_surface = cost_surface,
      max_distance = max_distance
    )
  })
  sprc(cost_distances)
}

# --- movement-range polygons --------------------------------------------------

#' Convert one cost-distance raster into a movement-range polygon
#'
#' All cells below `threshold_distance` are retained and polygonised.
#'
#' @param cost_distance_raster  SpatRaster for one focal node
#' @param threshold_distance    Cost-distance threshold
#' @param id                    Optional integer ID written as attribute
#' @param field                 If given, the raster layer is renamed to this
threshold_cost_distance <- function(cost_distance_raster, threshold_distance,
                                     id = NULL, field = NULL) {
  value      <- 1
  keep_values <- FALSE

  if (!is.null(id))    value <- id
  if (!is.null(field)) {
    keep_values <- TRUE
    names(cost_distance_raster) <- field
  }

  binary_raster <- classify(
    cost_distance_raster,
    cbind(-Inf, threshold_distance, value),
    others = NA
  )

  as.polygons(binary_raster, na.rm = TRUE, values = keep_values)
}

#' Create movement-range polygons for all focal nodes
#'
#' @param cost_distance_collection SpatRasterCollection from create_cost_distances()
#' @param threshold_distance       Cost-distance threshold
#' @param field                    Optional attribute field name
create_isolines <- function(cost_distance_collection, threshold_distance,
                             field = NULL) {
  isolines <- lapply(seq_along(cost_distance_collection), function(i) {
    threshold_cost_distance(
      cost_distance_raster = cost_distance_collection[i],
      threshold_distance   = threshold_distance,
      id                   = i,
      field                = field
    )
  })
  svc(isolines) |> vect()
}
