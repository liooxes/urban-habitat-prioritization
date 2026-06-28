# 06_prioritization.R
# Score candidate nodes on three complementary metrics and combine them into a
# single priority index (Ipriority).
#
# Metrics:
#   - global_connectivity : reduction in isolated graph components (Iglobal)
#   - degree_centrality   : number of habitat nodes reachable (cdegree)
#   - access_centrality   : inverse of maximum resistance to any connected node
#                           (caccess) — rewards well-integrated locations

library(igraph)

# --- global connectivity contribution -----------------------------------------

#' Evaluate the change in connected-component count after adding each candidate
#'
#' Candidates sharing the same binary connection pattern are evaluated once,
#' which substantially reduces redundant graph operations.
#'
#' @param edge_weight_matrix Numeric matrix (candidates x focal nodes); NA means
#'                           no connection; non-NA means resistance distance
#' @param graph              igraph object of the existing habitat network
#' @return list with:
#'   - n_components_before     : component count before any addition
#'   - unique_configurations   : number of distinct connection patterns evaluated
#'   - results                 : list of per-pattern results including
#'                               delta_components and n_components_after
global_connectivity <- function(edge_weight_matrix, graph) {
  n <- length(components(graph)$csize)

  binary_patterns <- apply(edge_weight_matrix, 1,
                           function(row) row != 0 & !is.na(row))
  binary_patterns <- t(binary_patterns)   # rows = candidates, cols = focal nodes
  unique_patterns <- unique(binary_patterns)

  results <- vector("list", nrow(unique_patterns))

  for (i in seq_len(nrow(unique_patterns))) {
    pattern <- unique_patterns[i, ]
    g_temp  <- add_vertices(graph, 1)
    new_node <- vcount(g_temp)

    connected_nodes <- which(pattern)
    if (length(connected_nodes) > 0) {
      edge_list <- as.vector(rbind(rep(new_node, length(connected_nodes)),
                                   connected_nodes))
      g_temp <- add_edges(g_temp, edge_list)
    }

    n_new <- length(components(g_temp)$csize)
    results[[i]] <- list(
      pattern            = pattern,
      delta_components   = n - n_new,   # positive = merges components
      n_components_after = n_new
    )
  }

  list(
    n_components_before   = n,
    unique_configurations = nrow(unique_patterns),
    results               = results
  )
}

#' Extract per-candidate delta_components from global_connectivity() output
#'
#' @param edge_weight_matrix Same matrix passed to global_connectivity()
#' @param gc_result          Return value of global_connectivity()
#' @return Numeric vector of length nrow(edge_weight_matrix)
extract_global_scores <- function(edge_weight_matrix, gc_result) {
  binary_patterns <- apply(edge_weight_matrix, 1,
                           function(row) row != 0 & !is.na(row))
  binary_patterns <- t(binary_patterns)
  unique_patterns <- do.call(rbind,
                             lapply(gc_result$results, `[[`, "pattern"))

  sapply(seq_len(nrow(binary_patterns)), function(i) {
    match_idx <- which(apply(unique_patterns, 1,
                             function(p) identical(p, binary_patterns[i, ])))
    if (length(match_idx) == 0) return(0)
    gc_result$results[[match_idx[1]]]$delta_components
  })
}

# --- local connectivity metrics -----------------------------------------------

#' Accessibility centrality: inverse of the maximum resistance across connections
#'
#' Rewards candidates that remain easily reachable from ALL connected habitat
#' nodes, penalising locations that rely on a single favourable connection.
#'
#' @param edge_weight_matrix Numeric matrix (candidates x focal nodes)
#' @param func Aggregation function applied per row (default max)
access_centrality <- function(edge_weight_matrix, func = max) {
  raw <- apply(edge_weight_matrix, MARGIN = 1, FUN = func, na.rm = TRUE)
  1 / raw   # invert so lower resistance = higher score
}

#' Degree centrality: number of focal nodes reachable from each candidate
#'
#' @param edge_weight_matrix Numeric matrix (candidates x focal nodes)
degree_centrality <- function(edge_weight_matrix) {
  apply(edge_weight_matrix, MARGIN = 1,
        FUN = function(x) length(na.omit(x)))
}

# --- combined priority index --------------------------------------------------

#' Compute the weighted priority score for all candidate nodes
#'
#' All three input score vectors are min-max normalised jointly before combining,
#' so the function can handle multiple candidate sets from different zones.
#' Weights are renormalised automatically if they do not sum to 1.
#'
#' @param global_score  Numeric vector (delta_components per candidate)
#' @param degree_score  Numeric vector (degree centrality per candidate)
#' @param access_score  Numeric vector (access centrality per candidate)
#' @param global_weight Weight for global metric (default 0.50)
#' @param degree_weight Weight for degree metric (default 0.25)
#' @param access_weight Weight for access metric (default 0.25)
#' @return Numeric vector of priority scores in [0, 1]
compute_score <- function(global_score,
                           degree_score,
                           access_score,
                           global_weight = 0.50,
                           degree_weight = 0.25,
                           access_weight = 0.25) {

  weight_sum <- global_weight + degree_weight + access_weight
  if (!isTRUE(all.equal(weight_sum, 1))) {
    warning(sprintf("Weights sum to %.4f; renormalising.", weight_sum))
    global_weight <- global_weight / weight_sum
    degree_weight <- degree_weight / weight_sum
    access_weight <- access_weight / weight_sum
  }

  nor <- function(x) {
    mx <- max(x, na.rm = TRUE)
    if (mx == 0) return(x)
    x / mx
  }

  global_norm <- nor(global_score)
  degree_norm <- nor(degree_score)
  access_norm <- nor(access_score)

  global_weight * global_norm +
    degree_weight * degree_norm +
    access_weight * access_norm
}

# --- rasterise output ---------------------------------------------------------

#' Write priority scores back to a raster at the candidate grid resolution
#'
#' @param candidates     SpatVector of candidate points with attribute `id`
#' @param priority_score Numeric vector aligned to candidates
#' @param target_raster  Reference raster (defines extent, resolution, CRS)
#' @param output_path    Optional path to save the raster (.tif)
#' @return SpatRaster of priority scores
scores_to_raster <- function(candidates, priority_score, target_raster,
                              output_path = NULL) {
  candidates$priority <- priority_score
  r <- rasterize(candidates, target_raster, field = "priority", fun = max)

  if (!is.null(output_path)) {
    writeRaster(r, output_path, overwrite = TRUE)
    message("Priority raster written to: ", output_path)
  }
  r
}
