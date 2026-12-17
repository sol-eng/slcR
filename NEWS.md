# slcR 0.4.0

* First CRAN release.
* New hex logo.
* The product is now referred to by its current name, RapidMiner SLC, throughout
  the documentation.
* Added `@return` documentation to all exported classes and functions.
* The newest installed SLC version is now detected automatically instead of
  assuming 2026.
* System options are now passed only when the SLC session is initialised.

# slcR 0.3.x

* HTML table output from `{slc}` chunks, shown in a collapsible block.
* Figures produced by ODS graphics are discovered and embedded automatically.
* All `{slc}` chunks in a document share one SLC session by default; use
  `new_session = TRUE` for an isolated process.
* Listing (LST) output is shown for chunks that produce no HTML tables.

# slcR 0.1.0 – 0.2.0

* Native R implementation of the ORB protocol and WPS Link interface, removing
  the Python dependency.
* Quarto extension and `{slc}` knitr engine.
