# Build the resistance surface from land use, barrier, and vegetation inputs.

library(terra)

# --- helpers ------------------------------------------------------------------

#' Rasterize a land-use vector with resistance values from a lookup CSV
#'
#' @param lulc_path  Path to the land-use GeoPackage
#' @param mapping_path CSV with columns `code` and `resistance`
#' @param target_raster Reference raster (extent, resolution, CRS)
#' @param mapping_field Attribute field in lulc used for matching (default "Art")
build_lulc_resistance <- function(lulc_path, mapping_path, target_raster,
                                   mapping_field = "Art") {
  lulc <- vect(lulc_path)
  lulc_mapping <- read.csv(mapping_path)

  lulc_resistance_v <- merge(
    lulc[, mapping_field], lulc_mapping,
    by.x = mapping_field, by.y = "code",
    all.x = TRUE
  )

  # warn about unmatched codes
  unmatched <- lulc_resistance_v[is.na(lulc_resistance_v$resistance), mapping_field] |>
    as.data.frame() |>
    unique()

  if (nrow(unmatched) > 0) {
    warning(
      "LULC codes with no resistance value (will be NA): ",
      paste(unmatched[[1]], collapse = ", ")
    )
  }

  rasterize(lulc_resistance_v, target_raster,
    field      = "resistance",
    fun        = max,
    background = NA,
    touches    = TRUE
  )
}

#' Rasterize line barriers (roads, railways, rivers) with a fixed resistance
#'
#' @param swisstlm_path Path to the SwissTLM3D GeoPackage
#' @param target_raster Reference raster
#' @param resistance Resistance value assigned to all barrier cells (default 100)
build_barrier_resistance <- function(swisstlm_path, target_raster,
                                      resistance = 100) {
  roads    <- vect(swisstlm_path, layer = "tlm_strassen_strasse")
  railways <- vect(swisstlm_path, layer = "tlm_oev_eisenbahn")
  rivers   <- vect(swisstlm_path, layer = "tlm_gewaesser_fliessgewaesser")

  # keep only major roads and the two named rivers
  roads   <- roads[roads$bedeutung != "k_W", ]
  rivers  <- rivers[grepl("Aar|Reuss", rivers$name, ignore.case = TRUE), ]

  roads$resistance    <- resistance
  railways$resistance <- resistance
  rivers$resistance   <- resistance

  barriers <- rbind(
    roads[, "resistance"],
    railways[, "resistance"],
    rivers[, "resistance"]
  )

  rasterize(barriers, target_raster,
    touches    = TRUE,
    field      = "resistance",
    background = 0,
    fun        = max
  )
}

#' Classify vegetation height into resistance values using focal statistics
#'
#' Uses a 21-pixel moving window (≈ 5 m radius at 0.5 m resolution) to compute
#' local mean and SD of canopy height, then maps them to resistance classes.
#'
#' @param veg_path     Path to vegetation height raster (.tif)
#' @param target_extent Extent to crop to (SpatExtent or SpatVector)
#' @param window_size  Side length of the focal window in pixels (must be odd)
build_vegetation_resistance <- function(veg_path, target_extent,
                                         window_size = 21) {
  vegetation_height <- rast(veg_path) |>
    crop(target_extent)

  # classification matrices: (from, to, new_value)
  mean_mapping <- c(
    -Inf, 1.2, 1,
    1.2,  3,   2,
    3,    5,   3,
    5,    10,  4,
    10,   Inf, 5
  ) |> matrix(ncol = 3, byrow = TRUE)

  sd_mapping <- c(
    -Inf, 0.1, 1,
    0.1,  0.5, 2,
    0.5,  1,   3,
    1,    3,   4,
    3,    Inf, 5
  ) |> matrix(ncol = 3, byrow = TRUE)

  combined_mapping <- c(
    0,  14, 2,
    14, 20, 1.75,
    20, 23, 2,
    23, 30, 1.75,
    30, 33, 2,
    33, 40, 1.5,
    40, 43, 1.75,
    43, 50, 1.25,
    50, Inf, 1
  ) |> matrix(ncol = 3, byrow = TRUE)

  mean_height <- focal(vegetation_height, w = window_size, fun = "mean") |>
    classify(mean_mapping)

  sd_height <- focal(vegetation_height, w = window_size, fun = "sd") |>
    classify(sd_mapping)

  (10 * sd_height + mean_height) |>
    classify(combined_mapping)
}

#' Combine all resistance layers by taking the cell-wise maximum
#'
#' @param lulc_resistance      SpatRaster from build_lulc_resistance()
#' @param barrier_resistance   SpatRaster from build_barrier_resistance()
#' @param vegetation_resistance SpatRaster from build_vegetation_resistance()
#' @param output_path          Where to write the result (.tif)
combine_resistance_layers <- function(lulc_resistance, barrier_resistance,
                                       vegetation_resistance, output_path = NULL) {
  resistance_stack <- sds(lulc_resistance, barrier_resistance, vegetation_resistance)
  total_resistance <- app(resistance_stack, max)

  if (!is.null(output_path)) {
    writeRaster(total_resistance, output_path, overwrite = TRUE)
    message("Resistance raster written to: ", output_path)
  }

  total_resistance
}

# --- focal point extraction ---------------------------------------------------

#' Extract focal points (pond centroids) from the AV land-use dataset
#'
#' @param av_path   Path to AV GeoPackage
#' @param art_value Attribute value for lentic water bodies
#' @param ...       additional values for `vect`, e.g. `layer`
extract_focal_points <- function(av_path,
                                  art_value = "Gewaesser.stehendes",
                                 ...) {
  av <- vect(av_path, ...)
  av[av$Art == art_value, ] |>
    centroids()
}

# --- define study extent ------------------------------------------------------

#' Build a reference raster from municipal boundaries + buffer
#'
#' @param bounds_path Path to municipality boundary GeoPackage
#' @param buffer_dist Buffer distance in metres
#' @param resolution  Raster resolution in metres (default 1 m)
#' @param crs         CRS string or EPSG code; if NULL, taken from bounds
#' @param ...         additional values for `vect`, e.g. `layer`
build_target_raster <- function(bounds_path, buffer_dist = 500,
                                 resolution = 1, crs = NULL, ...) {
  bounds <- vect(bounds_path, ...)
  target_extent <- bounds |>
    buffer(buffer_dist) |>
    ext()

  ref_crs <- if (!is.null(crs)) crs else terra::crs(bounds)
  rast(target_extent, resolution = resolution, crs = ref_crs)
}
