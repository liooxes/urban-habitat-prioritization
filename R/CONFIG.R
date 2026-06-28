# Input paths
paths <- list(
  municipality_bounds = "data/raw/municipality_bounds.gpkg",
  av_gpkg             = "data/raw/av.gpkg",         # Amtliche Vermessung
  swisstlm            = "data/raw/swisstlm3d.gpkg", # SwissTLM3D barriers
  veg_height          = "data/raw/vegetation_height.tif",
  lulc_mapping        = "data/raw/lulc_resistance_mapping.csv"
)

# Output paths
out <- list(
  resistance = "data/processed/resistance.tif",
  priority   = "output/priority_scores.tif"
)

# Framework parameters
params <- list(
  # Buffer around municipality boundary (metres)
  extent_buffer   = 500,
  
  # Cost surface resolution (metres) — 1 m is recommended
  surface_res     = 1,
  
  # Candidate grid resolution (metres) — 5 m is a good balance of speed/detail
  candidate_res   = 5,
  
  # Movement threshold (cost-distance units ≈ metres); based on Bufo bufo
  threshold       = 800,
  
  # Buffer around each focal node when cropping for resistance computation
  focal_extension = 900,
  
  # Adjacency type for raster graph: "rook" (4-dir) or "queen" (8-dir)
  directions      = "queen",
  
  # Cholesky solve batch size (lower = less memory use)
  batch_size      = 100,
  
  # Prioritisation weights (must sum to 1, or will be renormalised)
  w_global = 0.50,
  w_degree = 0.25,
  w_access = 0.25
)
