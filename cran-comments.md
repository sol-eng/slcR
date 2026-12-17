## Test environments

* local macOS (aarch64), R 4.4.1
* Windows Server 2022, R-devel (win-builder)

## R CMD check results

0 errors | 0 warnings | 2 notes

* This is a new submission.
* Assignments to the global environment in `R/engine.R` (explained below).

## Notes for reviewers

* The package is an interface to RapidMiner SLC, which is proprietary software
  that cannot be redistributed. It is listed in `SystemRequirements`. All
  examples that need an SLC installation are wrapped in `\dontrun{}`, and tests
  that need it are skipped when SLC is not found, so the package checks cleanly
  on machines without it.
* The knitr engine assigns the data frame requested through the `output_data`
  chunk option into `knitr::knit_global()`. This is the documented purpose of
  the option, so the user can use the result in later R chunks, and it only
  happens when the user asks for it. This may appear as a note about
  assignments to the global environment.
* Starting an SLC session is not currently supported on Windows (the named pipe
  transport is only implemented for Unix-alikes). Tests that need SLC are
  skipped whenever SLC is not found, which includes CRAN's Windows machines.
* There are no published references describing the methods in this package.
