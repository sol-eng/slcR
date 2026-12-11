# Tests for the input_data / output_data chunk options (engine-data.R).
# These are pure R: SLC is replaced by a fake connection.

# A fake Slc connection.
# * `libs`: libraries that are assigned in the session.
# * `tables`: datasets that exist, named "LIB.NAME".
# `conn$state$sent` records the data frames sent to SLC.
fake_connection <- function(libs = "WORK", tables = list()) {
  state <- new.env()
  state$sent <- list()
  list(
    state = state,
    get_library = function(name) {
      libref <- toupper(name)
      if (!libref %in% toupper(libs)) {
        stop("Library ", name, " is not assigned")
      }
      list(
        create_dataset_from_dataframe = function(df, name, ...) {
          state$sent[[length(state$sent) + 1]] <- list(
            libref = libref,
            name = name,
            df = df
          )
          invisible(NULL)
        },
        get_dataset_as_dataframe = function(name) {
          key <- paste0(libref, ".", name)
          if (is.null(tables[[key]])) {
            stop("Failed to export dataset ", key)
          }
          tables[[key]]
        }
      )
    }
  )
}

# ---------------------------------------------------------------------------
# get_data_option() / parse_data_spec()
# ---------------------------------------------------------------------------

test_that("get_data_option() accepts all spellings", {
  get_data_option <- slcR:::get_data_option
  expect_equal(get_data_option(list(input_data = "a"), "input"), "a")
  expect_equal(get_data_option(list(`input-data` = "a"), "input"), "a")
  expect_equal(get_data_option(list(input.data = "a"), "input"), "a")
  expect_equal(get_data_option(list(`output-data` = "b"), "output"), "b")
  expect_null(get_data_option(list(input_data = "a"), "output"))
  expect_null(get_data_option(list(), "input"))
})

test_that("parse_data_spec() puts plain names in WORK", {
  parse_data_spec <- slcR:::parse_data_spec
  expect_equal(parse_data_spec(NULL), list())
  expect_equal(parse_data_spec("a"), list(WORK = "a"))
  expect_equal(parse_data_spec("a, b ,c"), list(WORK = c("a", "b", "c")))
  expect_equal(parse_data_spec(c("a", "b,c")), list(WORK = c("a", "b", "c")))
  expect_equal(parse_data_spec(c("a", "a")), list(WORK = "a"))
  expect_equal(parse_data_spec(""), list())
  expect_equal(parse_data_spec(list("a", "b")), list(WORK = c("a", "b")))
})

test_that("parse_data_spec() maps libraries to datasets", {
  parse_data_spec <- slcR:::parse_data_spec
  expect_equal(
    parse_data_spec(list(WORK = c("a", "b"), mylib = "c, d")),
    list(WORK = c("a", "b"), mylib = c("c", "d"))
  )
  expect_equal(
    parse_data_spec(c(WORK = "a", mylib = "b")),
    list(WORK = "a", mylib = "b")
  )
  # repeated libraries are merged and de-duplicated
  expect_equal(
    parse_data_spec(list(WORK = "a", WORK = c("a", "b"))),
    list(WORK = c("a", "b"))
  )
  expect_equal(parse_data_spec(list(WORK = character())), list())
})

test_that("parse_data_spec() mixes unnamed entries (WORK) and named libraries", {
  parse_data_spec <- slcR:::parse_data_spec
  # what YAML gives for `- t1` followed by `mylib: [t2]`
  expect_equal(
    parse_data_spec(list("t1", list(mylib = c("t2", "t3")))),
    list(WORK = "t1", mylib = c("t2", "t3"))
  )
  # a YAML sequence under a library
  expect_equal(
    parse_data_spec(list(WORK = list("a", "b"))),
    list(WORK = c("a", "b"))
  )
})

test_that("parse_data_spec() rejects unsupported input", {
  parse_data_spec <- slcR:::parse_data_spec
  expect_error(parse_data_spec(1), "must be a string")
  expect_error(parse_data_spec(list(WORK = 1)), "must be a string")
  expect_error(parse_data_spec(list(WORK = list(a = "x"))), "must be a string")
  expect_error(parse_data_spec(TRUE, "output_data"), "output_data")
  # a data frame (e.g. from `input_data=my_df` without quotes) is not a name
  expect_error(parse_data_spec(data.frame(x = 1)), "must be a string")
})

test_that("`#|` comment options in an slc chunk parse to the supported shapes", {
  skip_if_not_installed("xfun")
  parse <- function(code) xfun::divide_chunk("slc", code)$options

  opts <- parse(c(
    "#| input-data: [a, b]",
    "#| output-data:",
    "#|   WORK: [t1, t2]",
    "#|   mylib: t3",
    "data work.t1; run;"
  ))
  expect_equal(
    slcR:::parse_data_spec(slcR:::get_data_option(opts, "input")),
    list(WORK = c("a", "b"))
  )
  expect_equal(
    slcR:::parse_data_spec(slcR:::get_data_option(opts, "output")),
    list(WORK = c("t1", "t2"), mylib = "t3")
  )

  # no blank line is needed between the options and the code
  opts <- parse(c(
    "#| output-data:",
    "#|   - t1",
    "#|   - mylib: [t2]",
    "run;"
  ))
  expect_equal(
    slcR:::parse_data_spec(opts[["output-data"]]),
    list(WORK = "t1", mylib = "t2")
  )
})

# ---------------------------------------------------------------------------
# stage_input_data()
# ---------------------------------------------------------------------------

test_that("stage_input_data() sends each data frame to its library", {
  env <- new.env()
  env$a <- data.frame(x = 1)
  env$b <- data.frame(y = "z")
  env$c <- data.frame(z = 1L)
  local_mocked_bindings(knit_global = function() env, .package = "knitr")

  conn <- fake_connection(libs = c("WORK", "mylib"))
  slcR:::stage_input_data(
    conn,
    list(WORK = c("a", "b"), mylib = "c")
  )

  sent <- conn$state$sent
  expect_equal(
    vapply(sent, function(s) paste(s$libref, s$name, sep = "."), ""),
    c("WORK.a", "WORK.b", "MYLIB.c")
  )
  expect_equal(sent[[1]]$df, env$a)
  expect_equal(sent[[3]]$df, env$c)
})

test_that("stage_input_data() keeps the comma separated WORK shorthand", {
  env <- new.env()
  env$a <- data.frame(x = 1)
  env$b <- data.frame(x = 2)
  local_mocked_bindings(knit_global = function() env, .package = "knitr")

  conn <- fake_connection()
  slcR:::stage_input_data(conn, "a, b")
  expect_equal(
    vapply(conn$state$sent, function(s) s$name, ""),
    c("a", "b")
  )
})

test_that("stage_input_data() does nothing without input_data", {
  conn <- fake_connection()
  expect_no_error(slcR:::stage_input_data(conn, NULL))
  expect_length(conn$state$sent, 0)
})

test_that("stage_input_data() errors on missing and non data frame objects", {
  env <- new.env()
  env$x <- 1:3
  local_mocked_bindings(knit_global = function() env, .package = "knitr")
  conn <- fake_connection()

  expect_error(slcR:::stage_input_data(conn, "nope"), "was not found")
  expect_error(slcR:::stage_input_data(conn, "x"), "must refer to a data.frame")
})

test_that("stage_input_data() explains an unassigned library", {
  env <- new.env()
  env$a <- data.frame(x = 1)
  local_mocked_bindings(knit_global = function() env, .package = "knitr")
  conn <- fake_connection(libs = "WORK")

  expect_error(
    slcR:::stage_input_data(conn, list(mylib = "a")),
    "Library 'mylib'.*libname"
  )
})

# ---------------------------------------------------------------------------
# collect_output_data()
# ---------------------------------------------------------------------------

test_that("collect_output_data() assigns datasets from each library", {
  env <- new.env()
  local_mocked_bindings(knit_global = function() env, .package = "knitr")

  conn <- fake_connection(
    libs = c("WORK", "mylib"),
    tables = list(
      WORK.t1 = data.frame(a = 1),
      WORK.t2 = data.frame(a = 2),
      MYLIB.t3 = data.frame(a = 3)
    )
  )
  slcR:::collect_output_data(
    conn,
    list(WORK = c("t1", "t2"), mylib = "t3")
  )

  expect_equal(env$t1, data.frame(a = 1))
  expect_equal(env$t2, data.frame(a = 2))
  expect_equal(env$t3, data.frame(a = 3))
})

test_that("collect_output_data() keeps the comma separated WORK shorthand", {
  env <- new.env()
  local_mocked_bindings(knit_global = function() env, .package = "knitr")

  conn <- fake_connection(
    tables = list(WORK.t1 = data.frame(a = 1), WORK.t2 = data.frame(a = 2))
  )
  slcR:::collect_output_data(conn, "t1,t2")
  expect_setequal(ls(env), c("t1", "t2"))
})

test_that("collect_output_data() does nothing without output_data", {
  env <- new.env()
  local_mocked_bindings(knit_global = function() env, .package = "knitr")
  expect_no_error(slcR:::collect_output_data(fake_connection(), NULL))
  expect_length(ls(env), 0)
})

test_that("collect_output_data() rejects a dataset listed under two libraries", {
  env <- new.env()
  local_mocked_bindings(knit_global = function() env, .package = "knitr")
  conn <- fake_connection(libs = c("WORK", "mylib"))

  expect_error(
    slcR:::collect_output_data(conn, list(WORK = "t1", mylib = "t1")),
    "more than one library"
  )
  expect_length(ls(env), 0)
})

test_that("collect_output_data() explains missing datasets and libraries", {
  env <- new.env()
  local_mocked_bindings(knit_global = function() env, .package = "knitr")
  conn <- fake_connection(libs = "WORK")

  expect_error(
    slcR:::collect_output_data(conn, "nope"),
    "Could not read dataset 'WORK.nope'"
  )
  expect_error(
    slcR:::collect_output_data(conn, list(mylib = "t1")),
    "Library 'mylib'.*libname"
  )
})

# ---------------------------------------------------------------------------
# slc_engine()
# ---------------------------------------------------------------------------

test_that("slc_engine() reads the options in all spellings and libraries", {
  env <- new.env()
  env$a <- data.frame(x = 1)
  local_mocked_bindings(knit_global = function() env, .package = "knitr")

  conn <- fake_connection(
    libs = c("WORK", "mylib"),
    tables = list(MYLIB.t3 = data.frame(a = 3))
  )
  local_mocked_bindings(get_shared_connection = function() conn)
  # no code, so the session is not asked for logs, listings or figures
  slcr_env <- slcR:::.slcr_env
  old <- slcr_env$slc_work_path
  slcr_env$slc_work_path <- tempdir()
  on.exit(slcr_env$slc_work_path <- old, add = TRUE)

  opts <- list(
    engine = "slc",
    label = "data-options",
    echo = FALSE,
    code = character(),
    `input-data` = list(mylib = "a"),
    `output-data` = list(mylib = "t3")
  )
  slcR::slc_engine(opts)

  expect_equal(conn$state$sent[[1]]$libref, "MYLIB")
  expect_equal(env$t3, data.frame(a = 3))
})

test_that("slc_engine() does not touch the data options when eval = FALSE", {
  conn <- fake_connection()
  local_mocked_bindings(get_shared_connection = function() {
    stop("should not connect")
  })
  opts <- list(
    engine = "slc",
    label = "no-eval",
    eval = FALSE,
    echo = FALSE,
    code = "data x; run;",
    `input-data` = "does_not_exist",
    `output-data` = "nor_this"
  )
  expect_no_error(slcR::slc_engine(opts))
})
