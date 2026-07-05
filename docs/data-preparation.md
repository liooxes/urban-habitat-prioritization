# Data Preparation Guide

This document describes how to obtain and prepare each input dataset for the
Swiss case study context, and how to adapt the framework to other countries or
data environments.

---

## Overview of Required Inputs

| File | Format | Source (Swiss) | Used in |
|------|--------|----------------|---------|
| `municipality_bounds.gpkg` | GeoPackage (polygon) | Swisstopo / cantonal GIS | Define extent |
| `av.gpkg` | GeoPackage (polygon + point) | Amtliche Vermessung | Land use resistance, focal points |
| `swisstlm3d.gpkg` | GeoPackage (line) | SwissTLM3D | Barrier resistance |
| `vegetation_height_all.tif` | GeoTIFF (raster) | Canton of Aargau | Vegetation resistance |
| `lulc_resistance_mapping.csv` | CSV | Provided in repo | Resistance lookup |

All Swiss datasets used in the Windisch case study are open government data
(OGD), freely accessible without registration.

---

## Municipality Boundary

**Swiss source.** The cantonal or municipal GIS portal provides boundaries as
GeoPackage or Shapefile. For Aargau: [geoportal.ag.ch](https://www.ag.ch/de/themen/staat-politik/daten-und-zahlen/geoportal). Swisstopo's
swissBOUNDARIES3D is an alternative national source.

**What is needed.** A single polygon representing the study area boundary. The
framework buffers this by `extent_buffer` metres and uses it only to define the
raster extent; the actual analysis is not clipped to it.

**Coordinate system.** All inputs must share the same CRS. The Windisch case
study uses LV95 (EPSG:2056). Reproject all inputs to a common CRS before
running the framework.

---

## Amtliche Vermessung (AV) — Land Use and Focal Points

**Source.** The AV dataset is managed by cantonal surveying offices and
available through cantonal open data portals. For Aargau:
[ag.ch geodata list](https://www.ag.ch/de/themen/staat-politik/daten-und-zahlen/geoportal/geodaten/geodatenliste).
The relevant data model is DM.01-AV-CH (Bund).

**What is needed.** Two layers from the AV GeoPackage:

- A land use / land cover polygon layer with an attribute field `Art` containing
  the DM.01-AV-CH classification codes. This layer feeds `build_lulc_resistance()`.
- A water body polygon layer from which lentic water bodies (`Art == 'Gewaesser.stehendes'`)
  are extracted as focal points via `extract_focal_points()`.

**Resistance mapping.** The file `data/raw/lulc_resistance_mapping.csv` maps
each `Art` code to a resistance value. Edit this file to adjust resistance values
without touching the R code. Any `Art` code present in the vector dataset but
absent from the CSV will trigger a warning; add it to the CSV with an appropriate
value before proceeding.

**Focal point quality.** The AV records lentic water bodies through formal
planning procedures, meaning small private ponds below the permit threshold
(~10 m²) are systematically absent. Manual inspection of aerial imagery is
recommended to identify missing features and remove records that do not
correspond to functional wetland habitat on inspection (see thesis Appendix D).

<!-- FIGURE: insert Figures D1 and D2 from thesis Appendix D — aerial images showing
     a pond absent from AV and an AV record that does not correspond to real wetland,
     illustrating the data quality issues discussed above -->

---

## SwissTLM3D — Barriers

**Source.** Swisstopo's Swiss topographic landscape model:
[swisstopo.admin.ch/swisstlm3d](https://www.swisstopo.admin.ch/de/landschaftsmodell-swisstlm3d).
Available as GeoPackage download (free, registration required).

**What is needed.** Three line layers:

| Layer name | Filter applied | Barrier |
|-----------|---------------|---------|
| `tlm_strasse_strasse` | `bedeutung != 'k_W'` | Major roads and motorways |
| `oev_eisenbahn` | none | Railways |
| `gewaesser_fliessgewaesser` | `name LIKE '%Aar%' OR '%Reuss%'` | Named rivers |

The road filter retains only roads classified as having regional or national
significance. Local residential streets are not treated as barriers for the
proxy species. Adjust the river name filter to match the major watercourses in
your study area.

**Resistance value.** All three barrier types are assigned resistance 100 by
default, treating them as near-impassable for a ground-bound species. This is
a modelling choice, not an empirically derived value. See the thesis sensitivity
analysis (Appendix C.1) for the effect of varying this to 0 and 500.

<!-- FIGURE: insert Figure C1 and C2 from thesis Appendix C — movement ranges and
     candidate zones at barrier resistance 0 and 500, showing how barrier
     parameterisation affects the spatial extent of candidate zones -->

**Underpasses and wildlife crossings.** Culverts, railway underpasses, and
dedicated amphibian crossing structures are not captured in the TLM and will be
treated as full barriers. Where such features are known to exist and are
ecologically relevant, the corresponding barrier cells can be manually set to a
lower resistance value in the raster before running the framework (see thesis
Appendix D.2).

---

## Vegetation Height Model

**Source.** The vegetation height dataset used for Windisch is the
*Vegetationshöhe 0.5-Meter 2024* provided by the Canton of Aargau at 0.5 m
resolution. Available via the cantonal geodata portal.

**What is needed.** A single-band raster in which each cell holds the estimated
vegetation height in metres above ground. The raster should cover the full
buffered study extent.

**Processing.** `build_vegetation_resistance()` applies a 21-pixel focal window
(≈ 5 m radius at 0.5 m resolution) to compute local mean and standard deviation
of canopy height. These are independently classified into structural complexity
classes and combined before a final reclassification into resistance values.
The window size of 21 pixels is hardcoded as the default but can be changed via
the `window_size` argument.

**Adapting to other sources.** Any canopy height model at ≤ 2 m resolution is
suitable. The classification breakpoints in `build_vegetation_resistance()` are
calibrated to the Aargau dataset. If using a different source, inspect the
height distribution and adjust the `mean_mapping`, `sd_mapping`, and
`combined_mapping` matrices accordingly.

---

## Adapting to Other Countries

The framework is not Switzerland-specific. The data preparation steps that need
to be adapted for a different national context are:

**Land use data.** Replace the AV GeoPackage and `lulc_resistance_mapping.csv`
with the equivalent national or regional land cover dataset. Update the
`mapping_field` argument in `build_lulc_resistance()` to match the relevant
attribute field name. Update the CSV to cover all codes present in the new
dataset.

Common alternatives by country:
- Germany: ATKIS Basis-DLM, attribute `objart_bez`
- Austria: Digitale Katastralmappe (DKM) or LISA land use
- EU-wide: CORINE Land Cover (100 m, coarser than recommended for urban analysis)
- Global: ESA WorldCover 2021 (10 m, suitable for regional scale)

**Barrier data.** Replace the SwissTLM3D layers with the equivalent national
topographic dataset. OpenStreetMap is a viable free alternative for most
countries; extract motorways, primary roads, railways, and major rivers with
`osmextract` or `osmdata` in R.

**Vegetation height.** Any national or regional canopy height product is
suitable. Global alternatives include the ETH Global Sentinel-2 Canopy Height
(10 m, 2020) or the High Resolution Global Canopy Height Map by Meta/WRI (1 m).

**Focal points.** Water body data is available for most countries through
national topographic datasets or OpenStreetMap. For non-wetland applications,
replace with the relevant habitat type (forest patches, hedgerows, grassland
polygons) extracted from the land cover data.

**Coordinate system.** Ensure all inputs share a metric projected CRS
appropriate for the study region. The framework does not support geographic
(lat/lon) coordinates because cost distance computations require cell sizes in
consistent distance units.

---

## Data Quality Checks Before Running

Before sourcing `main.R`, verify the following:

1. All inputs share the same CRS (`terra::crs()` should return the same string).
2. The cost raster contains no cells with value 0 (these are interpreted as
   source cells by `terra::costDist()`). Replace zeros with a small positive
   value (e.g. 0.01) if present.
3. Focal points fall within the buffered study extent and on non-NA cells of the
   resistance raster.
4. The `lulc_resistance_mapping.csv` covers all `Art` codes in the AV layer.
   Run `build_lulc_resistance()` alone first and check for warnings.
5. The vegetation height raster covers the full buffered extent without large
   gaps. Gaps become NA in the resistance surface and break cost distance
   computation if they fall between focal nodes.
