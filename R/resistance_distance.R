# 05_resistance_distance.R
# Compute effective resistance between focal nodes and candidate nodes via
# sparse Cholesky factorisation of the graph Laplacian.
#
# The implementation follows the sparse linear algebra approach described by
# Anantharaman et al. (2020). The resistance network is built from the raster,
# its Laplacian is factorised once, and resistance is then recovered by solving
# batches of linear systems — avoiding explicit inversion of the Laplacian.
#
# Parts of this file were drafted with assistance from Claude (Anthropic,
# Sonnet 4.6) and validated against small networks where resistance can be
# computed by hand.

library(terra)
library(igraph)
library(Matrix)

# --- edge list assembly -------------------------------------------------------

#' Assemble focal-to-candidate and focal-to-focal connection pairs
#'
#' @param candidates  Integer vector of raster cell IDs for candidate nodes
#' @param focal_points Integer vector of raster cell IDs for focal nodes
#' @return data.frame with columns `from` and `to`
build_connections <- function(candidates, focal_points) {
  stopifnot(is.numeric(focal_points))
  stopifnot(is.numeric(candidates))

  candidates <- candidates[!candidates %in% focal_points]
  connections <- expand.grid(from = focal_points, to = candidates)

  if (length(focal_points) > 1) {
    f_conn <- as.data.frame(t(combn(focal_points, 2)))
    names(f_conn) <- c("from", "to")
    connections <- rbind(f_conn, connections)
  }
  connections
}

# --- raster-to-graph ----------------------------------------------------------

#' Extract adjacency weights from a resistance raster
#'
#' @param x     Single-layer SpatRaster
#' @param dir   "rook" (4-connectivity) or "bishop" (diagonal only)
#' @param valid Integer vector of valid cell IDs; defaults to all non-NA cells
.get_adjacent_weights <- function(x, dir = c("rook", "bishop"), valid = NULL) {
  if (is.null(valid)) valid <- cells(x)
  dir <- match.arg(dir)

  adj <- adjacent(x, cells = valid, directions = dir,
                  pairs = TRUE, symmetrical = TRUE)
  adj <- adj[adj[, 1] %in% valid & adj[, 2] %in% valid, ]

  w <- ((x[adj[, 1]] + x[adj[, 2]]) / 2)
  if (dir == "bishop") w <- w * sqrt(2)   # longer diagonal traversal

  data.frame(from = adj[, 1], to = adj[, 2], weight = w)
}

#' Convert a resistance raster to a weighted igraph object
#'
#' Cell IDs are stored as vertex attribute `cid` to allow mapping back to
#' raster positions.
#'
#' @param x          Single-layer SpatRaster
#' @param directions "rook" (4-connectivity) or "queen" (8-connectivity)
.graph_from_raster <- function(x, directions = c("rook", "queen")) {
  stopifnot(nlyr(x) == 1)
  directions <- match.arg(directions)

  valid     <- cells(x)
  edge_list <- .get_adjacent_weights(x, dir = "rook", valid = valid)

  if (directions == "queen") {
    edge_list <- rbind(edge_list,
                       .get_adjacent_weights(x, dir = "bishop", valid = valid))
  }

  el <- cbind(match(edge_list[, 1], valid), match(edge_list[, 2], valid))
  g  <- graph_from_edgelist(el, directed = FALSE)
  E(g)$weight <- edge_list[, 3]
  V(g)$cid    <- valid
  g
}

# --- Laplacian & Cholesky -----------------------------------------------------

#' Build a sparse Cholesky factorisation of the reduced graph Laplacian
#'
#' The last row/column is dropped to ground the system (set reference voltage).
#'
#' @param x igraph object with edge weights
.graph_to_laplacian <- function(x) {
  l  <- laplacian_matrix(x, weights = 1 / E(x)$weight, sparse = TRUE)
  n  <- nrow(l)
  lr <- l[-n, -n]
  Matrix::Cholesky(lr, LDL = FALSE)
}

# --- resistance solver --------------------------------------------------------

#' Solve for effective resistance of all node pairs
#'
#' Uses the pre-computed Cholesky factorisation to avoid repeated decomposition.
#' Pairs are processed in batches to manage memory.
#'
#' @param cholesky_laplacian Result of .graph_to_laplacian()
#' @param v          Two-column integer matrix of vertex index pairs
#' @param batch_size Number of pairs solved per batch
compute_resistance_matrix <- function(cholesky_laplacian, v, batch_size = 100) {
  n <- nrow(cholesky_laplacian) + 1
  k <- nrow(v)
  
  b <- sparseMatrix(
    i    = c(v[, 1], v[, 2]),
    j    = rep(seq_len(k), 2),
    x    = c(rep(1, k), rep(-1, k)),
    dims = c(n, k)
  )
  br <- b[-n, , drop = FALSE]
  
  batches <- split(seq_len(k), ceiling(seq_len(k) / batch_size))
  
  r_list <- lapply(batches, function(idx) {
    phi_r <- as.matrix(solve(cholesky_laplacian, br[, idx, drop = FALSE]))
    
    # rows in the reduced system (grounded node n is dropped, so index as-is)
    # if v[,1] or v[,2] == n, voltage is 0 — handle via pmin
    row1 <- v[idx, 1]
    row2 <- v[idx, 2]
    
    phi1 <- ifelse(row1 == n, 0, phi_r[cbind(row1, seq_along(idx))])
    phi2 <- ifelse(row2 == n, 0, phi_r[cbind(row2, seq_along(idx))])
    
    phi1 - phi2
  })
  
  unlist(r_list, use.names = FALSE)
}

# --- main entry point ---------------------------------------------------------

#' Compute effective resistance for a set of node pairs on a resistance raster
#'
#' Only the largest connected component of the raster graph is used. Pairs
#' whose cells fall outside this component are dropped silently.
#'
#' @param resistance_map SpatRaster (single layer) cropped to the analysis extent
#' @param connections    data.frame with columns `from` and `to` (raster cell IDs)
#' @param directions     "rook" or "queen" adjacency
#' @param batch_size     Pairs per Cholesky solve batch
#' @return data.frame with columns `from`, `to`, `resistance`
calc_effective_resistance <- function(resistance_map, connections,
                                       directions = c("rook", "queen"),
                                       batch_size = 100) {
  g <- .graph_from_raster(resistance_map, directions)
  g <- induced_subgraph(g, which(components(g)$membership ==
                                   which.max(components(g)$csize)))
  cholesky_laplacian <- .graph_to_laplacian(g)

  v1 <- match(connections[, 1], V(g)$cid)
  v2 <- match(connections[, 2], V(g)$cid)
  v  <- cbind(v1, v2)
  v  <- v[complete.cases(v), , drop = FALSE]

  if (nrow(v) == 0) stop("No valid point pairs found within the graph component.")

  resistance <- compute_resistance_matrix(cholesky_laplacian, v, batch_size)

  data.frame(
    from       = V(g)$cid[v[, 1]],
    to         = V(g)$cid[v[, 2]],
    resistance = abs(resistance)
  )
}

# --- outer iteration over focal nodes -----------------------------------------

#' Compute resistance distances from each focal node to all candidate nodes
#'
#' For each focal node, the resistance surface is cropped to a buffer around
#' that node before solving. Returns a matrix where rows are candidates and
#' columns are focal nodes.
#'
#' @param focal_points       SpatVector of focal nodes
#' @param candidates         SpatVector of candidate nodes (with attribute `id`)
#' @param intersection_areas SpatVector of candidate zone polygons
#'                           (attributes `id_1` and `id_2` referencing focal nodes)
#' @param resistance         SpatRaster resistance surface
#' @param extension          Buffer distance around each focal node for cropping
#' @param directions         "rook" or "queen" adjacency
#' @param batch_size         Cholesky solve batch size
compute_all_resistances <- function(focal_points, candidates, intersection_areas,
                                     resistance, extension,
                                     directions = "queen", batch_size = 100) {
  start <- Sys.time()

  results <- lapply(seq_len(nrow(focal_points)), function(i) {
    step <- Sys.time()

    # relevant candidate zones for this focal node
    area_sel    <- (intersection_areas$node_id_1 == i |
                    intersection_areas$node_id_2 == i)
    node_overlaps <- intersection_areas[area_sel, ]
    if (nrow(node_overlaps) < 1) {
      message(sprintf("[%d/%d] No overlap areas.", i, nrow(focal_points)))
      return(NULL)
    }

    # candidate nodes within those zones
    cand_sel       <- is.related(candidates, node_overlaps, "intersects")
    node_candidates <- candidates[cand_sel, ]
    if (nrow(node_candidates) < 1) {
      message(sprintf("[%d/%d] No candidate nodes.", i, nrow(focal_points)))
      return(NULL)
    }

    # crop resistance surface to buffered focal node extent
    invest_ext <- buffer(focal_points[i, ], extension)
    invest_res <- crop(resistance, invest_ext, mask = TRUE)

    cand_cell  <- cellFromXY(invest_res, crds(node_candidates, df = TRUE))
    focal_cell <- cellFromXY(invest_res, crds(focal_points[i, ]))

    conn <- build_connections(cand_cell, focal_cell)
    res  <- calc_effective_resistance(invest_res, conn,
                                      directions = directions,
                                      batch_size = batch_size)

    mapping <- data.frame(id = node_candidates$id, res_val = res[, 3])

    elapsed_total <- round(difftime(Sys.time(), start, units = "mins"), 1)
    elapsed_step  <- round(difftime(Sys.time(), step,  units = "secs"), 1)
    message(sprintf("[%d/%d] done  |  total: %s min  |  step: %s s",
                    i, nrow(focal_points), elapsed_total, elapsed_step))

    all_cands <- data.frame(id = candidates$id)
    merge(all_cands, mapping, by = "id", all.x = TRUE)[, 2]
  })

  do.call(cbind, results)
}
