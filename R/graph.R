# 03_graph.R
# Build the habitat network graph from focal nodes and their movement-range
# polygons. Nodes are connected whenever their movement ranges overlap, i.e.
# their pairwise cost distance falls below the threshold.

library(terra)
library(igraph)

# --- edge detection -----------------------------------------------------------

#' Identify which node pairs are within each other's movement range
#'
#' Iterates over nodes in the upper triangle only (no duplicates). A pair is
#' connected if the movement-range polygon of node i intersects the movement-
#' range polygon of node j, but neither node lies inside the other's polygon
#' (that would mean they are already co-located, not truly separate).
#'
#' @param nodes    SpatVector of focal points
#' @param polygons SpatVector of movement-range polygons (one per node)
#' @return data.frame with columns id_1, id_2 (1-based node indices)
.build_distance_matrix <- function(nodes, polygons) {
  results <- lapply(seq_len(nrow(nodes) - 1), function(i) {
    forward_idx <- (i + 1):nrow(nodes)
    candidates  <- polygons[forward_idx,]

    # keep only pairs where the source node is NOT inside the candidate polygon
    not_inside <- !is.related(nodes[i,], candidates, "intersects")
    
    if (all(not_inside)) return(NULL)
    outside_idx <- forward_idx[not_inside]

    cands_filtered <- polygons[outside_idx,]
    intersects     <- is.related(polygons[i,], cands_filtered, "intersects")
    connected_idx  <- outside_idx[intersects]

    if (length(connected_idx) == 0) return(NULL)
    data.frame(id_1 = i, id_2 = connected_idx)
  })

  do.call(rbind, Filter(Negate(is.null), results))
}

#' Build edge geometries (lines) connecting paired node centroids
#'
#' @param pts SpatVector of points
#' @param m   Two-column integer matrix of index pairs (1-based)
point_pairs_as_lines <- function(pts, m) {
  stopifnot(inherits(pts, "SpatVector"))
  stopifnot(geomtype(pts) == "points")

  if (missing(m)) {
    m <- combn(seq_len(nrow(pts)), m = 2) |> t()
  }

  xy <- crds(pts)
  # terra::as.lines expects column order: x1, x2, y1, y2
  l <- cbind(xy[m[, 1], ], xy[m[, 2], ])[, c(1, 3, 2, 4)]
  as.lines(l, crs = crs(pts))
}

#' Construct edges as a spatial line dataset with node index attributes
#'
#' @param nodes    SpatVector of focal points
#' @param polygons SpatVector of movement-range polygons
#' @return SpatVector of lines with attributes id_1 and id_2
build_edges <- function(nodes, polygons) {
  dm <- .build_distance_matrix(nodes, polygons)
  if (is.null(dm) || nrow(dm) == 0) {
    message("No edges found at this threshold distance.")
    return(NULL)
  }
  l <- point_pairs_as_lines(nodes, dm[, 1:2])
  values(l) <- dm
  l
}

# --- igraph object ------------------------------------------------------------

#' Build an igraph graph from nodes and edges
#'
#' Nodes that do not appear in any edge but whose index falls within the range
#' of the edge list are retained automatically by graph_from_edgelist(). Nodes
#' beyond the highest edge index must be appended explicitly.
#'
#' @param nodes SpatVector of focal points
#' @param edges SpatVector of edges (with id_1/id_2 attributes), or NULL
#' @return igraph graph object
build_graph <- function(nodes, edges) {
  if (is.null(edges) || nrow(edges) == 0) {
    # all nodes are isolated components
    return(make_empty_graph(n = nrow(nodes), directed = FALSE))
  }

  g <- edges[, c("id_1", "id_2")] |>
    values() |>
    as.matrix() |>
    graph_from_edgelist(directed = FALSE)

  # append any trailing isolated nodes not covered by edge indices
  if (vcount(g) < nrow(nodes)) {
    g <- add_vertices(g, nrow(nodes) - vcount(g))
  }

  g
}
