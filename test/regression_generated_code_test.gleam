//// Regression tests for generated modules that did not compile or that
//// compiled with warnings. Each test renders a small schema and query
//// file and checks that a module imports and declares what it uses, and
//// nothing else. `integration_test/cases.sh` builds the same shapes with
//// `--warnings-as-errors`.

import gleam/list
import gleam/option
import gleam/string
import gleeunit/should
import simplifile
import sqlode/internal/generate
import sqlode/internal/model
import sqlode/internal/naming

const work_dir = "test_output/regression_generated_code_test"

const mood_schema =
  "CREATE TYPE mood AS ENUM ('happy', 'sad');
CREATE TABLE people (id INTEGER PRIMARY KEY, ref UUID NOT NULL, mood mood NOT NULL, name TEXT);"

fn block(engine: model.Engine, runtime: model.Runtime) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine:,
    schema: [work_dir <> "/schema.sql"],
    queries: [work_dir <> "/query.sql"],
    gleam: model.GleamOutput(
      out: "src/db",
      runtime:,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: False,
      vendor_runtime: False,
      strict_views: False,
      query_parameter_limit: option.None,
    ),
    overrides: model.empty_overrides(),
  )
}

fn with_mapping(
  block: model.SqlBlock,
  type_mapping: model.TypeMapping,
) -> model.SqlBlock {
  model.SqlBlock(
    ..block,
    gleam: model.GleamOutput(..block.gleam, type_mapping:),
  )
}

/// Render the block and return a function from file name to content.
fn render(
  block: model.SqlBlock,
  schema: String,
  queries: List(String),
) -> fn(String) -> String {
  let assert Ok(Nil) = simplifile.create_directory_all(work_dir)
  let assert Ok(Nil) = simplifile.write(work_dir <> "/schema.sql", schema)
  let assert Ok(Nil) =
    simplifile.write(work_dir <> "/query.sql", string.join(queries, "\n"))
  let assert Ok(files) = generate.render_block(naming.new(), block)
  let _deleted = simplifile.delete(work_dir)
  fn(name) {
    let assert Ok(file) = list.find(files, fn(file) { file.path == name })
      as name
    file.content
  }
}

fn imports(source: String) -> List(String) {
  string.split(source, "\n")
  |> list.filter(string.starts_with(_, "import "))
}

fn assert_contains(source: String, expected: String) -> Nil {
  #(expected, string.contains(source, expected))
  |> should.equal(#(expected, True))
}

// --- Types that a parameter or column only holds in an array ---

pub fn array_of_uuid_parameter_imports_models_test() {
  use #(mapping, encoded) <- list.each([
    #(model.RichMapping, "runtime.String"),
    #(
      model.StrongMapping,
      "fn(v) { runtime.String(models.sql_uuid_to_string(v)) }",
    ),
  ])
  let file =
    block(model.PostgreSQL, model.Raw)
    |> with_mapping(mapping)
    |> render(mood_schema, [
      "-- name: DeleteByRefs :exec\nDELETE FROM people WHERE ref = ANY($1);",
    ])
  let params = file("params.gleam")
  imports(params)
  |> should.equal([
    "import gleam/list",
    "import sqlode/runtime.{type Value}",
    "import db/models",
  ])
  assert_contains(params, "ref: List(models.SqlUuid)")
  assert_contains(params, "list.map(params.ref, " <> encoded <> ")")
  imports(file("queries.gleam"))
  |> should.equal([
    "import sqlode/runtime", "import db/params", "import db/models",
  ])
}

pub fn array_of_enum_parameter_imports_models_test() {
  let file =
    block(model.PostgreSQL, model.Raw)
    |> render(mood_schema, [
      "-- name: DeleteByMoods :exec\nDELETE FROM people WHERE mood = ANY($1);",
    ])
  let params = file("params.gleam")
  assert_contains(params, "mood: List(models.Mood)")
  assert_contains(params, "import db/models\n")
  assert_contains(file("queries.gleam"), "import db/models\n")
}

pub fn array_column_declares_its_element_type_test() {
  use #(mapping, declaration, decoder) <- list.each([
    #(
      model.RichMapping,
      "pub type SqlJson =\n  String",
      "decode.field(0, decode.list(decode.string))",
    ),
    #(
      model.StrongMapping,
      "pub type SqlJson {\n  SqlJson(String)\n}",
      "decode.field(0, decode.list(decode.map(decode.string, models.SqlJson)))",
    ),
  ])
  let file =
    block(model.PostgreSQL, model.Native)
    |> with_mapping(mapping)
    |> render("CREATE TABLE logs (events JSON[] NOT NULL);", [
      "-- name: ListEvents :many\nSELECT events FROM logs;",
    ])
  assert_contains(file("models.gleam"), declaration)
  assert_contains(file("queries.gleam"), decoder)
  assert_contains(file("pog_adapter.gleam"), decoder)
}

pub fn array_of_custom_type_parameter_imports_the_type_test() {
  let base = block(model.PostgreSQL, model.Raw)
  let file =
    model.SqlBlock(
      ..base,
      overrides: model.Overrides(
        type_overrides: [
          model.ColumnOverride(
            table: "people",
            column: "id",
            gleam_type: "app/types.PersonId",
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )
    |> render(mood_schema, [
      "-- name: DeleteByIds :exec\nDELETE FROM people WHERE id = ANY($1);",
    ])
  use name <- list.each(["params.gleam", "queries.gleam"])
  assert_contains(file(name), "import app/types.{type PersonId}\n")
}

pub fn custom_types_of_one_module_share_an_import_test() {
  let base = block(model.PostgreSQL, model.Raw)
  let override = fn(column, gleam_type) {
    model.ColumnOverride(
      table: "people",
      column:,
      gleam_type:,
      codec: option.None,
    )
  }
  let file =
    model.SqlBlock(
      ..base,
      overrides: model.Overrides(
        type_overrides: [
          override("name", "app/types.Name"),
          override("ref", "app/ref.Ref"),
          override("id", "app/types.PersonId"),
        ],
        column_renames: [],
      ),
    )
    |> render(mood_schema, [
      "-- name: Rename :exec\nUPDATE people SET name = $1, ref = $2 WHERE id = $3;",
    ])
  use name <- list.each(["params.gleam", "queries.gleam", "models.gleam"])
  imports(file(name))
  |> list.filter(string.starts_with(_, "import app/"))
  |> should.equal([
    "import app/ref.{type Ref}",
    "import app/types.{type Name, type PersonId}",
  ])
}

// A decoder calls the type's `decode` hook through the module, whether or
// not a parameter names the type.
pub fn decode_hook_module_is_imported_test() {
  let base = block(model.PostgreSQL, model.Native)
  let block =
    model.SqlBlock(
      ..base,
      overrides: model.Overrides(
        type_overrides: [
          model.ColumnOverride(
            table: "people",
            column: "name",
            gleam_type: "app/types.Name",
            codec: option.Some(model.CodecHooks(
              encode: "name_to_string",
              decode: "name_from_string",
            )),
          ),
        ],
        column_renames: [],
      ),
    )
  let app_imports = fn(source) {
    imports(source) |> list.filter(string.starts_with(_, "import app/"))
  }
  use #(query, in_queries, in_adapter) <- list.each([
    #(
      "-- name: ListNames :many\nSELECT name FROM people;",
      ["import app/types"],
      ["import app/types"],
    ),
    #(
      "-- name: ListPeople :many\nSELECT sqlode.embed(people) FROM people;",
      ["import app/types"],
      ["import app/types"],
    ),
    #(
      "-- name: ByName :many\nSELECT name FROM people WHERE name = $1;",
      ["import app/types.{type Name}"],
      ["import app/types"],
    ),
    #(
      "-- name: IdsByName :many\nSELECT id FROM people WHERE name = $1;",
      ["import app/types.{type Name}"],
      [],
    ),
  ])
  let file =
    render(
      block,
      "CREATE TABLE people (id INTEGER PRIMARY KEY, code TEXT NOT NULL, name TEXT NOT NULL);",
      [query],
    )
  #(
    query,
    app_imports(file("queries.gleam")),
    app_imports(file("pog_adapter.gleam")),
  )
  |> should.equal(#(query, in_queries, in_adapter))
}

// `queries.gleam` names the parameter types in its `prepare_*` functions.
pub fn enum_parameter_without_result_imports_models_test() {
  let file =
    block(model.PostgreSQL, model.Raw)
    |> render(mood_schema, [
      "-- name: SetMood :exec\nUPDATE people SET mood = $1 WHERE id = $2;",
    ])
  let queries = file("queries.gleam")
  assert_contains(queries, "mood mood: models.Mood")
  assert_contains(queries, "import db/models\n")
}

pub fn parameter_type_without_tables_writes_models_test() {
  let file =
    block(model.PostgreSQL, model.Raw)
    |> with_mapping(model.StrongMapping)
    |> render("CREATE TYPE mood AS ENUM ('happy', 'sad');", [
      "-- name: Notify :exec\nSELECT pg_notify($1::uuid);",
    ])
  assert_contains(file("params.gleam"), "import db/models\n")
  assert_contains(file("models.gleam"), "pub type SqlUuid {")
}

// --- omit_unused_models ---

pub fn omit_unused_models_keeps_used_set_types_test() {
  let schema =
    "CREATE TABLE posts (id INTEGER PRIMARY KEY, tags SET('red', 'green') NOT NULL, state ENUM('on', 'off') NOT NULL);
CREATE TABLE unused (id INTEGER PRIMARY KEY, flags SET('p', 'q') NOT NULL);"
  let base = block(model.MySQL, model.Raw)
  let block =
    model.SqlBlock(
      ..base,
      gleam: model.GleamOutput(..base.gleam, omit_unused_models: True),
    )
  use query <- list.each([
    "-- name: ListTags :many\nSELECT tags FROM posts;",
    // Only the table record names the type.
    "-- name: ListIds :many\nSELECT id FROM posts;",
    // Only a parameter names the type.
    "-- name: SetTags :exec\nUPDATE posts SET tags = ? WHERE id = ?;",
    "-- name: ByTags :many\nSELECT 1 AS one FROM posts WHERE tags IN (sqlode.slice(tags));",
  ])
  let models = render(block, schema, [query])("models.gleam")
  assert_contains(models, "pub type PostsTagsValue {")
  assert_contains(models, "import gleam/list as mysql_set_list")
  #(query, string.contains(models, "UnusedFlags"))
  |> should.equal(#(query, False))
}

// --- The native adapter imports and defines only what it uses ---

const people_schema = "CREATE TABLE people (id INTEGER PRIMARY KEY, name TEXT);"

fn adapter_file(engine: model.Engine) -> #(String, String, String) {
  case engine {
    model.PostgreSQL -> #("pog_adapter.gleam", "pog", "$1")
    model.SQLite -> #("sqlight_adapter.gleam", "sqlight", "?")
    model.MySQL -> #("mysql_adapter.gleam", "shork", "?")
  }
}

pub fn adapter_imports_match_each_command_test() {
  use engine <- list.each([model.PostgreSQL, model.SQLite, model.MySQL])
  let #(file_name, driver, placeholder) = adapter_file(engine)
  let where = " WHERE id = " <> placeholder
  let option_import = "import gleam/option.{type Option, None, Some}"
  use #(annotation, sql, optional) <- list.each([
    #(":one", "SELECT id, name FROM people", [option_import]),
    #(":many", "SELECT id, name FROM people", []),
    #(":exec", "DELETE FROM people", []),
    #(":execrows", "DELETE FROM people", []),
  ])
  let is_select = string.starts_with(sql, "SELECT")
  // sqlight returns the rows themselves, so `:many` maps no result.
  let result_import = case engine, annotation {
    model.SQLite, ":many" -> []
    _, _ -> ["import gleam/result"]
  }
  let models_import = case is_select {
    True -> ["import db/models"]
    False -> []
  }
  use has_params <- list.each([True, False])
  let when_params = fn(lines) {
    case has_params {
      True -> lines
      False -> []
    }
  }
  let query =
    "-- name: Q "
    <> annotation
    <> "\n"
    <> sql
    <> string.concat(
      when_params([
        where,
      ]),
    )
    <> ";"
  let adapter =
    render(block(engine, model.Native), people_schema, [query])(file_name)
  #(query, imports(adapter))
  |> should.equal(#(
    query,
    list.flatten([
      ["import gleam/dynamic/decode"],
      when_params(["import gleam/list"]),
      result_import,
      optional,
      ["import " <> driver, "import sqlode/runtime"],
      models_import,
      when_params(["import db/params"]),
      ["import db/queries"],
    ]),
  ))
  // The helper that converts parameters is private, so it is only
  // written when a query has parameters.
  #(query, string.contains(adapter, "fn value_to_" <> driver <> "("))
  |> should.equal(#(query, has_params))
  #(query, string.contains(adapter, "fn bit_array_to_shork("))
  |> should.equal(#(query, has_params && engine == model.MySQL))
}

pub fn adapter_imports_nothing_for_parameter_types_test() {
  let nullable_enum =
    "CREATE TYPE mood AS ENUM ('happy', 'sad');
CREATE TABLE people (id INTEGER PRIMARY KEY, mood mood);"
  let file =
    block(model.PostgreSQL, model.Native)
    |> render(nullable_enum, [
      "-- name: AddPerson :exec\nINSERT INTO people (id, mood) VALUES ($1, $2);",
    ])
  imports(file("pog_adapter.gleam"))
  |> should.equal([
    "import gleam/dynamic/decode", "import gleam/list", "import gleam/result",
    "import pog", "import sqlode/runtime", "import db/params",
    "import db/queries",
  ])
}
