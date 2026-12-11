#' Find the `input_data` / `output_data` chunk option
#'
#' knitr does not normalise option names, so `input_data`, `input-data` (the
#' Quarto/YAML spelling) and `input.data` are all accepted.
#'
#' @param options knitr chunk options list.
#' @param which `"input"` or `"output"`.
#' @return The option value, or `NULL` if it is not set.
#' @keywords internal
#' @noRd
get_data_option <- function(options, which = c("input", "output")) {
  which <- match.arg(which)
  for (name in paste0(which, c("_data", "-data", ".data"))) {
    if (!is.null(options[[name]])) {
      return(options[[name]])
    }
  }
  NULL
}

#' Normalise the `input_data` / `output_data` chunk options
#'
#' Accepts
#' * a comma separated string (`"df1, df2"`) or character vector, which refer
#'   to datasets in `WORK`,
#' * a named list or character vector mapping libraries to datasets
#'   (`list(WORK = c("df1", "df2"), MYLIB = "cars")`), or
#' * a list mixing both (unnamed entries refer to `WORK`), which is what a
#'   YAML sequence mixing plain items and mappings produces.
#'
#' @param x The option value.
#' @param arg Option name, used in error messages.
#' @return A named list: library -> character vector of dataset names.
#' @keywords internal
#' @noRd
parse_data_spec <- function(x, arg = "input_data") {
  if (is.null(x)) {
    return(list())
  }

  abort_spec <- function() {
    stop(
      "Chunk option '", arg, "' must be a string, a character vector, or a ",
      "named list of datasets per library, e.g. \"df1, df2\" or ",
      "list(WORK = c(\"df1\", \"df2\")).",
      call. = FALSE
    )
  }

  collected <- list()
  add <- function(libref, datasets) {
    if (!is.character(datasets)) {
      abort_spec()
    }
    datasets <- trimws(unlist(strsplit(datasets, ",", fixed = TRUE)))
    datasets <- datasets[nzchar(datasets)]
    collected[[libref]] <<- c(collected[[libref]], datasets)
  }

  # `explicit` is TRUE once we are inside a named library, where a further
  # level of naming (a mapping inside a mapping) makes no sense.
  walk <- function(x, libref = "WORK", explicit = FALSE) {
    if (!(is.character(x) || is.list(x))) {
      abort_spec()
    }

    nms <- names(x)
    if (is.null(nms)) {
      if (is.character(x)) {
        add(libref, x)
      } else {
        for (el in x) {
          walk(el, libref, explicit)
        }
      }
      return(invisible())
    }

    if (explicit) {
      abort_spec()
    }
    for (i in seq_along(x)) {
      if (nzchar(nms[[i]])) {
        walk(x[[i]], nms[[i]], explicit = TRUE)
      } else {
        walk(x[[i]], libref, explicit)
      }
    }
  }

  walk(x)

  collected <- lapply(collected, unique)
  collected <- collected[lengths(collected) > 0]
  if (length(collected) == 0) list() else collected
}

#' Get a library of the SLC session, with a helpful error
#' @keywords internal
#' @noRd
get_chunk_library <- function(connection, libref, arg) {
  tryCatch(
    connection$get_library(libref),
    error = function(e) {
      stop(
        "Library '", libref, "' in chunk option '", arg, "' could not be ",
        "accessed. Is it assigned in the SLC session, e.g. with a libname ",
        "statement in an earlier chunk? (", conditionMessage(e), ")",
        call. = FALSE
      )
    }
  )
}

#' Copy R data frames to SLC before a chunk runs
#'
#' @param connection An [Slc] connection.
#' @param input_data The `input_data` chunk option.
#' @return The normalised specification, invisibly.
#' @keywords internal
#' @noRd
stage_input_data <- function(connection, input_data) {
  spec <- parse_data_spec(input_data, "input_data")
  env <- knitr::knit_global()

  for (libref in names(spec)) {
    lib <- NULL
    for (data_name in spec[[libref]]) {
      if (!exists(data_name, envir = env, inherits = TRUE)) {
        stop(
          "Object '", data_name, "' in chunk option 'input_data' was not ",
          "found in the global environment",
          call. = FALSE
        )
      }

      x <- get(data_name, envir = env, inherits = TRUE)
      if (!is.data.frame(x)) {
        stop(
          "input_data '", data_name, "' must refer to a data.frame",
          call. = FALSE
        )
      }

      lib <- lib %||% get_chunk_library(connection, libref, "input_data")
      lib$create_dataset_from_dataframe(x, name = data_name)
    }
  }

  invisible(spec)
}

#' Copy SLC datasets to R after a chunk has run
#'
#' @param connection An [Slc] connection.
#' @param output_data The `output_data` chunk option.
#' @return The normalised specification, invisibly.
#' @keywords internal
#' @noRd
collect_output_data <- function(connection, output_data) {
  spec <- parse_data_spec(output_data, "output_data")

  # Every dataset becomes an R object named after it, so names must be unique
  # across libraries.
  data_names <- unlist(spec, use.names = FALSE)
  dups <- unique(data_names[duplicated(data_names)])
  if (length(dups) > 0) {
    stop(
      "Dataset name(s) ", paste0("'", dups, "'", collapse = ", "),
      " in chunk option 'output_data' are listed for more than one library. ",
      "Each dataset becomes an R object with the same name, so they would ",
      "overwrite each other.",
      call. = FALSE
    )
  }

  doc_env <- knitr::knit_global()
  for (libref in names(spec)) {
    lib <- get_chunk_library(connection, libref, "output_data")
    for (data_name in spec[[libref]]) {
      df <- tryCatch(
        lib$get_dataset_as_dataframe(data_name),
        error = function(e) {
          stop(
            "Could not read dataset '", libref, ".", data_name, "' for chunk ",
            "option 'output_data'. Check that the chunk creates it and see ",
            "the SLC log for errors. (", conditionMessage(e), ")",
            call. = FALSE
          )
        }
      )
      # Intentional assignment to global environment for Quarto workflow
      assign(data_name, df, envir = doc_env)
    }
  }

  invisible(spec)
}
