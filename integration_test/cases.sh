#!/bin/sh
# shellcheck shell=sh
#
# Declarative registry of integration test cases. Each case is a function
# that calls `run_integration_case` (defined in `runner.sh`) with the
# per-scenario parameters. Adding a new case is a single function block
# and one entry in `ALL_INTEGRATION_CASES`.
#
# Expected environment:
#   PROJECT_ROOT — absolute path to the sqlode checkout
#   INTEGRATION_TMP_BASE — directory under which per-case temp trees live
#     (default: $PROJECT_ROOT/test_integration_tmp).
#
# Parameter reference for run_integration_case:
#   label         Human-readable name printed in section headers.
#   project_name  gleam.toml `name`. Must be a valid Gleam project name.
#   engine        postgresql | sqlite | mysql.
#   runtime       raw | native.
#   schema        Absolute path to the schema SQL fixture.
#   queries       Absolute path to the queries SQL fixture.
#   expected_files Space-separated list of files under src/db/ that must exist
#                  after `sqlode generate`.
#   dev_deps      Optional: `gleeunit` or a verbatim TOML snippet.
#   test_module_src   Optional: tracked .gleam test module to copy into
#                     $INTEGRATION_DIR/test/ before building.
#   test_module_name  Required when test_module_src is set — the filename to
#                     write it as (the gleam test runner module name).
#   generated_src     Optional: a directory of code an earlier release
#                     generated; it is used instead of `sqlode generate`.

case_compile_raw() {
  run_integration_case \
    label="raw mode" \
    project_name="integration_compile_raw" \
    engine="postgresql" \
    runtime="raw" \
    schema="$PROJECT_ROOT/test/fixtures/schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/query.sql" \
    expected_files="params.gleam queries.gleam models.gleam"
}

case_compile_complex() {
  run_integration_case \
    label="raw mode with complex schema" \
    project_name="integration_compile_complex" \
    engine="postgresql" \
    runtime="raw" \
    schema="$PROJECT_ROOT/test/fixtures/complex_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/complex_query.sql" \
    expected_files="params.gleam queries.gleam models.gleam"
}

case_compile_all_types() {
  run_integration_case \
    label="raw mode with all types" \
    project_name="integration_compile_all_types" \
    engine="postgresql" \
    runtime="raw" \
    schema="$PROJECT_ROOT/test/fixtures/all_types_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/all_types_query.sql" \
    expected_files="params.gleam queries.gleam models.gleam"
}

# Verify the self-contained generation mode produces a project that
# builds with no sqlode dependency. The generated gleam.toml created
# below deliberately does NOT depend on sqlode (unlike every other
# case), and the vendored runtime.gleam in src/db/ must provide
# everything the other generated modules need.
case_compile_vendor_runtime() {
  _icv_label="raw mode with vendor_runtime"
  _icv_dir="$INTEGRATION_TMP_BASE/integration_compile_vendor_runtime"

  echo ""
  echo "--- $_icv_label ---"

  integration_clean "$_icv_dir"
  mkdir -p "$_icv_dir/src/db"

  cat > "$_icv_dir/gleam.toml" <<TOML
name = "integration_compile_vendor_runtime"
version = "0.1.0"
target = "erlang"

[dependencies]
gleam_stdlib = ">= 0.44.0 and < 2.0.0"
TOML

  cat > "$_icv_dir/sqlode.yaml" <<YAML
version: "2"
sql:
  - schema: "$PROJECT_ROOT/test/fixtures/schema.sql"
    queries: "$PROJECT_ROOT/test/fixtures/query.sql"
    engine: "postgresql"
    gen:
      gleam:
        out: "$_icv_dir/src/db"
        runtime: "raw"
        vendor_runtime: true
YAML

  echo "Generating code..."
  integration_generate "$_icv_dir"

  for f in params.gleam queries.gleam models.gleam runtime.gleam; do
    if [ ! -f "$_icv_dir/src/db/$f" ]; then
      echo "FAIL: expected file $f not generated" >&2
      return 1
    fi
  done

  echo "Building generated project (no sqlode dependency)..."
  integration_build "$_icv_dir"

  echo "PASS: $_icv_label"
}

# Builds the modules of integration_test/fixtures/modules: small sql
# blocks for shapes whose generated module once missed an import or a
# type, or had one it did not use.
case_compile_modules() {
  _icm_label="single-query modules"
  _icm_dir="$INTEGRATION_TMP_BASE/integration_compile_modules"

  echo ""
  echo "--- $_icm_label ---"

  integration_clean "$_icm_dir"
  mkdir -p "$_icm_dir"
  cp -R "$PROJECT_ROOT/integration_test/fixtures/modules/." "$_icm_dir"
  _integration_write_manifest "$_icm_dir"

  cat > "$_icm_dir/gleam.toml" <<TOML
name = "integration_compile_modules"
version = "0.1.0"
target = "erlang"

[dependencies]
gleam_stdlib = ">= 0.44.0 and < 2.0.0"
pog = ">= 4.0.0 and < 5.0.0"
sqlight = ">= 1.0.0 and < 2.0.0"
shork = ">= 1.0.0 and < 2.0.0"
sqlode = { path = "$PROJECT_ROOT" }
TOML

  echo "Generating code..."
  integration_generate "$_icm_dir"

  echo "Building generated project..."
  integration_build "$_icm_dir"

  echo "PASS: $_icm_label"
}

case_sqlite_basic() {
  run_integration_case \
    label="SQLite real database" \
    project_name="sqlite_integration_test" \
    engine="sqlite" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/sqlite_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/sqlite_crud_query.sql" \
    dev_deps="gleeunit" \
    expected_files="params.gleam queries.gleam models.gleam sqlight_adapter.gleam" \
    test_module_src="$PROJECT_ROOT/integration_test/fixtures/sqlite_basic_test.gleam" \
    test_module_name="sqlite_integration_test_test.gleam"
}

case_sqlite_extended() {
  run_integration_case \
    label="SQLite extended features" \
    project_name="sqlite_extended_test" \
    engine="sqlite" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/sqlite_extended_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/sqlite_extended_query.sql" \
    dev_deps="gleeunit" \
    expected_files="params.gleam queries.gleam models.gleam sqlight_adapter.gleam" \
    test_module_src="$PROJECT_ROOT/integration_test/fixtures/sqlite_extended_test.gleam" \
    test_module_name="sqlite_extended_test_test.gleam"
}

case_sqlite_advanced() {
  run_integration_case \
    label="SQLite advanced features" \
    project_name="sqlite_advanced_test" \
    engine="sqlite" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/sqlite_advanced_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/sqlite_advanced_query.sql" \
    dev_deps="gleeunit" \
    expected_files="params.gleam queries.gleam models.gleam sqlight_adapter.gleam" \
    test_module_src="$PROJECT_ROOT/integration_test/fixtures/sqlite_advanced_test.gleam" \
    test_module_name="sqlite_advanced_test_test.gleam"
}

case_sqlite_text_pk() {
  run_integration_case \
    label="SQLite text primary key and CHECK IN column" \
    project_name="sqlite_text_pk_test" \
    engine="sqlite" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/sqlite_text_pk_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/sqlite_text_pk_query.sql" \
    dev_deps="gleeunit" \
    expected_files="params.gleam queries.gleam models.gleam sqlight_adapter.gleam" \
    test_module_src="$PROJECT_ROOT/integration_test/fixtures/sqlite_text_pk_test.gleam" \
    test_module_name="sqlite_text_pk_test_test.gleam"
}

# Code that sqlode 0.36.0 generated from the same schema and queries as
# case_sqlite_text_pk, built and tested against this checkout's runtime.
# Generated code stays in users' repositories while sqlode moves within
# their version range, so a runtime change that breaks it fails here.
case_sqlite_generated_by_0_36_0() {
  run_integration_case \
    label="SQLite code generated by sqlode 0.36.0" \
    project_name="sqlite_generated_0_36_0_test" \
    engine="sqlite" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/sqlite_text_pk_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/sqlite_text_pk_query.sql" \
    dev_deps="gleeunit" \
    expected_files="params.gleam queries.gleam models.gleam sqlight_adapter.gleam" \
    test_module_src="$PROJECT_ROOT/integration_test/fixtures/sqlite_text_pk_test.gleam" \
    test_module_name="sqlite_generated_0_36_0_test_test.gleam" \
    generated_src="$PROJECT_ROOT/integration_test/fixtures/generated_0_36_0/sqlite_text_pk"
}

# Requires a running PostgreSQL server reachable through $DATABASE_URL.
# Not included in ALL_INTEGRATION_CASES because most local runs do not
# have Postgres available; invoke explicitly:
#
#   DATABASE_URL=postgresql://postgres:postgres@localhost:5432/sqlode_test \
#     sh integration_test/run.sh case_postgresql_real
#
# In CI, `.github/workflows/ci.yml` provisions a postgres service
# container and runs this case with DATABASE_URL pointing at it. The
# gleeunit test module itself checks DATABASE_URL at startup and
# prints a skip message if it is missing, so the case still exits 0
# when executed without Postgres available (e.g. in a local "all
# integration cases" run that accidentally picks it up).
case_postgresql_real() {
  run_integration_case \
    label="PostgreSQL real database" \
    project_name="postgresql_real_test" \
    engine="postgresql" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/postgresql_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/postgresql_crud_query.sql" \
    dev_deps="gleeunit+envoy+otp" \
    expected_files="params.gleam queries.gleam models.gleam pog_adapter.gleam" \
    test_module_src="$PROJECT_ROOT/integration_test/fixtures/postgresql_real_test.gleam" \
    test_module_name="postgresql_real_test_test.gleam"
}

# Compile-only MySQL lanes: verify that `sqlode generate` for both
# raw and native runtimes produces a project that builds against the
# pinned dependencies in `integration_test/warmup/manifest.toml`.
case_mysql_compile_raw() {
  run_integration_case \
    label="MySQL raw mode" \
    project_name="mysql_compile_raw" \
    engine="mysql" \
    runtime="raw" \
    schema="$PROJECT_ROOT/test/fixtures/mysql_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/mysql_query.sql" \
    expected_files="params.gleam queries.gleam models.gleam"
}

case_mysql_compile_native() {
  run_integration_case \
    label="MySQL native mode" \
    project_name="mysql_compile_native" \
    engine="mysql" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/mysql_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/mysql_query.sql" \
    expected_files="params.gleam queries.gleam models.gleam mysql_adapter.gleam"
}

# Requires a running MySQL server reachable through $MYSQL_URL.
# Not included in ALL_INTEGRATION_CASES because most local runs do not
# have MySQL available; invoke explicitly:
#
#   MYSQL_URL=mysql://root:root@localhost:3306/sqlode_test \
#     sh integration_test/run.sh case_mysql_real
#
# In CI, `.github/workflows/ci.yml` provisions a mysql service
# container and runs this case with MYSQL_URL pointing at it. The
# gleeunit test module checks MYSQL_URL at startup and skips if it is
# missing, so running this case without MySQL still exits 0.
case_mysql_real() {
  run_integration_case \
    label="MySQL real database" \
    project_name="mysql_real_test" \
    engine="mysql" \
    runtime="native" \
    schema="$PROJECT_ROOT/test/fixtures/mysql_real_schema.sql" \
    queries="$PROJECT_ROOT/test/fixtures/mysql_real_query.sql" \
    dev_deps="gleeunit+envoy" \
    expected_files="params.gleam queries.gleam models.gleam mysql_adapter.gleam" \
    test_module_src="$PROJECT_ROOT/integration_test/fixtures/mysql_real_test.gleam" \
    test_module_name="mysql_real_test_test.gleam"
}

# Every case listed here runs by default in `run.sh` without arguments.
# `case_postgresql_real` and `case_mysql_real` are intentionally
# excluded because they need a live database; pass them explicitly to
# `run.sh` when DATABASE_URL / MYSQL_URL is set.
ALL_INTEGRATION_CASES="
  case_compile_raw
  case_compile_complex
  case_compile_all_types
  case_compile_vendor_runtime
  case_compile_modules
  case_sqlite_basic
  case_sqlite_extended
  case_sqlite_advanced
  case_sqlite_text_pk
  case_sqlite_generated_by_0_36_0
  case_mysql_compile_raw
  case_mysql_compile_native
"
