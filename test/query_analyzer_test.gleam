import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import gleeunit
import gleeunit/should
import simplifile
import sqlode/internal/lexer
import sqlode/internal/model
import sqlode/internal/naming
import sqlode/internal/query_analyzer
import sqlode/internal/query_analyzer/context
import sqlode/internal/query_analyzer/expr_parser
import sqlode/internal/query_analyzer/token_utils
import sqlode/internal/query_ir
import sqlode/internal/query_parser
import sqlode/internal/schema_parser

pub fn main() {
  gleeunit.main()
}

pub fn infer_param_type_from_where_clause_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [get_author, list_authors] = analyzed

  get_author.params
  |> should.equal([
    model.QueryParam(
      index: 1,
      field_name: "id",
      scalar_type: model.IntType,
      nullable: False,
      is_list: False,
    ),
  ])
  list_authors.params |> should.equal([])
}

pub fn infer_insert_param_types_from_column_order_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/create_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/create_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [create_author] = analyzed

  create_author.params
  |> should.equal([
    model.QueryParam(
      index: 1,
      field_name: "name",
      scalar_type: model.StringType,
      nullable: False,
      is_list: False,
    ),
    model.QueryParam(
      index: 2,
      field_name: "bio",
      scalar_type: model.StringType,
      nullable: True,
      is_list: False,
    ),
  ])
}

pub fn infer_result_columns_for_select_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [get_author, list_authors] = analyzed

  get_author.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "id",
      scalar_type: model.IntType,
      nullable: False,
      source_table: Some("authors"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("authors"),
    )),
  ])

  list_authors.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "id",
      scalar_type: model.IntType,
      nullable: False,
      source_table: Some("authors"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("authors"),
    )),
  ])
}

pub fn infer_no_result_columns_for_exec_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/create_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/create_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [create_author] = analyzed

  create_author.result_columns |> should.equal([])
}

pub fn infer_result_columns_with_star_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql = "-- name: GetAllAuthors :many\nSELECT * FROM authors;"
  let assert Ok(queries) =
    query_parser.parse_file("star.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [get_all] = analyzed

  get_all.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "id",
      scalar_type: model.IntType,
      nullable: False,
      source_table: Some("authors"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("authors"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "bio",
      scalar_type: model.StringType,
      nullable: True,
      source_table: Some("authors"),
    )),
  ])
}

pub fn infer_result_columns_with_table_prefix_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetAuthorPrefixed :one\nSELECT authors.id, authors.name FROM authors WHERE authors.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("prefix.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [get_author] = analyzed

  get_author.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "id",
      scalar_type: model.IntType,
      nullable: False,
      source_table: Some("authors"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("authors"),
    )),
  ])
}

pub fn sqlc_arg_sets_param_name_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetByName :one\nSELECT id, name FROM authors WHERE name = sqlode.arg(author_name);"
  let assert Ok(queries) =
    query_parser.parse_file("arg.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  query.params
  |> should.equal([
    model.QueryParam(
      index: 1,
      field_name: "author_name",
      scalar_type: model.StringType,
      nullable: False,
      is_list: False,
    ),
  ])
}

pub fn sqlc_narg_sets_nullable_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: UpdateBio :exec\nUPDATE authors SET bio = sqlode.narg(new_bio) WHERE id = sqlode.arg(author_id);"
  let assert Ok(queries) =
    query_parser.parse_file("narg.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [bio_param, id_param] = query.params
  bio_param.field_name |> should.equal("new_bio")
  bio_param.nullable |> should.equal(True)
  id_param.field_name |> should.equal("author_id")
  id_param.nullable |> should.equal(False)
}

pub fn sqlc_slice_sets_is_list_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetByIds :many\nSELECT id, name FROM authors WHERE id IN (sqlode.slice(ids));"
  let assert Ok(queries) =
    query_parser.parse_file("slice.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [param] = query.params
  param.field_name |> should.equal("ids")
  param.is_list |> should.equal(True)
}

pub fn parse_enum_column_type_test() {
  let schema =
    "CREATE TYPE status AS ENUM ('active', 'inactive', 'banned');
CREATE TABLE users (
  id BIGSERIAL PRIMARY KEY,
  name TEXT NOT NULL,
  status status NOT NULL
);"

  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files([#("enum.sql", schema)], model.PostgreSQL)

  let assert [table] = catalog.tables
  let assert [_id, _name, status_col] = table.columns
  status_col.scalar_type |> should.equal(model.EnumType("status"))

  let assert [enum_def] = catalog.enums
  enum_def.name |> should.equal("status")
  enum_def.values |> should.equal(["active", "inactive", "banned"])
}

pub fn join_result_columns_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookWithAuthor :one\nSELECT books.title, authors.name FROM books JOIN authors ON books.author_id = authors.id WHERE books.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("join.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  query.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "title",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("books"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("authors"),
    )),
  ])
}

pub fn sqlc_embed_expands_table_columns_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookFull :one\nSELECT sqlode.embed(authors), books.title FROM books JOIN authors ON books.author_id = authors.id WHERE books.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("embed.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.EmbeddedResult(embed_col), model.ScalarResult(title_col)] =
    query.result_columns
  embed_col.name |> should.equal("authors")
  embed_col.table_name |> should.equal("authors")
  list.length(embed_col.columns) |> should.equal(3)
  title_col.name |> should.equal("title")
}

pub fn sqlc_embed_rewrites_sql_to_column_list_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookFull :one\nSELECT sqlode.embed(authors), books.title FROM books JOIN authors ON books.author_id = authors.id WHERE books.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("embed.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  // The literal sqlode.embed(...) macro must not leak into emitted SQL.
  string.contains(query.base.sql, "sqlode.embed(") |> should.be_false()
  // Every column of the embedded table must appear as a qualified reference.
  string.contains(query.base.sql, "authors.id") |> should.be_true()
  string.contains(query.base.sql, "authors.name") |> should.be_true()
  string.contains(query.base.sql, "authors.bio") |> should.be_true()
  // Non-embed parts of the query are preserved.
  string.contains(query.base.sql, "books.title") |> should.be_true()
}

pub fn sqlc_embed_rewrite_ignores_case_and_whitespace_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookFull :one\nSELECT Sqlode.Embed( authors ), books.title FROM books JOIN authors ON books.author_id = authors.id WHERE books.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("embed.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  string.contains(query.base.sql, "embed(") |> should.be_false()
  string.contains(query.base.sql, "authors.id") |> should.be_true()
}

pub fn sqlc_embed_rewrite_preserves_queries_without_embed_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookTitle :one\nSELECT books.title FROM books WHERE books.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("plain.sql", model.PostgreSQL, naming_ctx, sql)
  let assert [parsed] = queries
  let original_sql = parsed.base.sql

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  query.base.sql |> should.equal(original_sql)
}

pub fn returning_clause_result_columns_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: CreateAuthorReturning :one\nINSERT INTO authors (name, bio) VALUES ($1, $2) RETURNING id, name;"
  let assert Ok(queries) =
    query_parser.parse_file("ret.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  query.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "id",
      scalar_type: model.IntType,
      nullable: False,
      source_table: Some("authors"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("authors"),
    )),
  ])
}

pub fn returning_clause_with_function_expression_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: CreateAuthorCoalesce :one\nINSERT INTO authors (name, bio) VALUES ($1, $2) RETURNING id, COALESCE(bio, name) AS display;"
  let assert Ok(queries) =
    query_parser.parse_file("ret_fn.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [id_col, display_col] = query.result_columns
  id_col
  |> should.equal(
    model.ScalarResult(model.ResultColumn(
      name: "id",
      scalar_type: model.IntType,
      nullable: False,
      source_table: Some("authors"),
    )),
  )
  // COALESCE(bio, name) should resolve to StringType
  display_col
  |> should.equal(
    model.ScalarResult(model.ResultColumn(
      name: "display",
      scalar_type: model.StringType,
      nullable: False,
      source_table: None,
    )),
  )
}

pub fn cte_select_from_real_table_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetRecentAuthors :many\nWITH filtered AS (SELECT id FROM authors WHERE id > 0) SELECT authors.id, authors.name FROM authors JOIN filtered ON authors.id = filtered.id;"
  let assert Ok(queries) =
    query_parser.parse_file("cte.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  id_col.scalar_type |> should.equal(model.IntType)
  name_col.name |> should.equal("name")
}

pub fn compound_query_column_count_mismatch_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let content =
    "-- name: BadUnion :many
SELECT id, name FROM authors
UNION
SELECT id FROM authors;"

  let assert Ok(queries) =
    query_parser.parse_file("union.sql", model.PostgreSQL, naming_ctx, content)
  let assert Error(err) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let msg = context.analysis_error_to_string(err, model.PostgreSQL)
  msg |> string.contains("2") |> should.be_true()
  msg |> string.contains("1") |> should.be_true()
  msg |> string.contains("BadUnion") |> should.be_true()
}

pub fn compound_query_valid_union_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let content =
    "-- name: GoodUnion :many
SELECT id, name FROM authors
UNION ALL
SELECT id, name FROM authors;"

  let assert Ok(queries) =
    query_parser.parse_file("union.sql", model.PostgreSQL, naming_ctx, content)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  list.length(query.result_columns) |> should.equal(2)
}

pub fn compound_query_except_mismatch_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let content =
    "-- name: BadExcept :many
SELECT id, name FROM authors
EXCEPT
SELECT id, name, bio FROM authors;"

  let assert Ok(queries) =
    query_parser.parse_file("except.sql", model.PostgreSQL, naming_ctx, content)
  let assert Error(_) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
}

fn test_catalog() -> model.Catalog {
  let assert Ok(content) = simplifile.read("test/fixtures/schema.sql")
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("test/fixtures/schema.sql", content)],
      model.PostgreSQL,
    )

  catalog
}

pub fn type_cast_infers_param_type_test() {
  let naming_ctx = naming.new()
  let catalog = typecast_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/typecast_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/typecast_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )

  // GetUserByUuid: $1::int should infer IntType
  let assert [get_user, create_user] = analyzed
  let assert [param] = get_user.params
  param.scalar_type |> should.equal(model.IntType)

  // CreateUserWithUuid: $2::jsonb should infer JsonType
  let assert [_, param2] = create_user.params
  param2.scalar_type |> should.equal(model.JsonType)
}

fn typecast_catalog() -> model.Catalog {
  let assert Ok(content) = simplifile.read("test/fixtures/typecast_schema.sql")
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("test/fixtures/typecast_schema.sql", content)],
      model.PostgreSQL,
    )

  catalog
}

// Error path tests

pub fn table_not_found_error_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetMissing :many\nSELECT * FROM nonexistent WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("missing.sql", model.PostgreSQL, naming_ctx, sql)

  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  result |> should.be_error()
}

// Issue #557: a query that references a missing table while binding a
// placeholder against one of its columns must surface as `TableNotFound`,
// not as the downstream `ParameterTypeNotInferred` (whose CAST hint
// cannot fix the underlying problem).
pub fn table_not_found_takes_priority_over_parameter_type_test() {
  // The fixture catalog declares only `authors`; `bookmarks` is
  // intentionally absent so the analyzer must reach the new
  // pre-flight check rather than column-inference.
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetMissing :one\nSELECT id, name FROM bookmarks WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("missing.sql", model.PostgreSQL, naming_ctx, sql)
  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  case result {
    Error(context.TableNotFound(
      query_name: "GetMissing",
      table_name: "bookmarks",
    )) -> Nil
    Error(other) -> {
      let msg = context.analysis_error_to_string(other, model.PostgreSQL)
      panic as { "expected TableNotFound, got: " <> msg }
    }
    Ok(_) ->
      panic as "expected TableNotFound, query analyzed cleanly against missing table"
  }
}

// Issue #557: same priority for INSERT.
pub fn table_not_found_insert_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: CreateMissing :exec\nINSERT INTO bookmarks (name) VALUES ($1);"
  let assert Ok(queries) =
    query_parser.parse_file("missing.sql", model.PostgreSQL, naming_ctx, sql)
  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  case result {
    Error(context.TableNotFound(
      query_name: "CreateMissing",
      table_name: "bookmarks",
    )) -> Nil
    Error(other) -> {
      let msg = context.analysis_error_to_string(other, model.PostgreSQL)
      panic as { "expected TableNotFound, got: " <> msg }
    }
    Ok(_) -> panic as "expected TableNotFound on INSERT INTO unknown table"
  }
}

pub fn analysis_error_to_string_table_not_found_test() {
  let error = context.TableNotFound(query_name: "GetUsers", table_name: "users")
  let msg = context.analysis_error_to_string(error, model.PostgreSQL)
  string.contains(msg, "GetUsers") |> should.be_true()
  string.contains(msg, "users") |> should.be_true()
  string.contains(msg, "not found") |> should.be_true()
}

pub fn analysis_error_to_string_column_not_found_test() {
  let error =
    context.ColumnNotFound(
      query_name: "GetUser",
      table_name: "users",
      column_name: "email",
    )
  let msg = context.analysis_error_to_string(error, model.PostgreSQL)
  string.contains(msg, "GetUser") |> should.be_true()
  string.contains(msg, "email") |> should.be_true()
  string.contains(msg, "users") |> should.be_true()
}

pub fn parameter_type_not_inferred_error_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql = "-- name: Bare :many\nSELECT $1;"
  let assert Ok(queries) =
    query_parser.parse_file("bare.sql", model.PostgreSQL, naming_ctx, sql)

  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  result |> should.be_error()
}

pub fn unrecognized_cast_type_error_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: BadCast :many\nSELECT id, name FROM authors WHERE id = $1::geometry;"
  let assert Ok(queries) =
    query_parser.parse_file("badcast.sql", model.PostgreSQL, naming_ctx, sql)

  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  result |> should.be_error()
}

pub fn analysis_error_to_string_parameter_not_inferred_test() {
  let error =
    context.ParameterTypeNotInferred(query_name: "Bare", param_index: 1)
  let msg = context.analysis_error_to_string(error, model.PostgreSQL)
  string.contains(msg, "Bare") |> should.be_true()
  string.contains(msg, "$1") |> should.be_true()
}

pub fn analysis_error_to_string_unrecognized_cast_test() {
  let error =
    context.UnrecognizedCastType(
      query_name: "BadCast",
      param_index: 1,
      cast_type: "geometry",
    )
  let msg = context.analysis_error_to_string(error, model.PostgreSQL)
  string.contains(msg, "BadCast") |> should.be_true()
  string.contains(msg, "geometry") |> should.be_true()
}

// --- Engine-aware cast hint (#473) ---
//
// Pin the per-engine wording so the suggested fix in the error
// message matches the configured engine's dialect — `$N::int` for
// PostgreSQL, `CAST(? AS INTEGER)` for SQLite, `CAST(? AS SIGNED)`
// for MySQL — and the placeholder reference matches too. Following
// the suggestion as-is must produce valid SQL for the engine.

pub fn parameter_not_inferred_postgres_uses_dollar_cast_hint_test() {
  let error =
    context.ParameterTypeNotInferred(query_name: "Bare", param_index: 1)
  let msg = context.analysis_error_to_string(error, model.PostgreSQL)
  string.contains(msg, "$1") |> should.be_true()
  string.contains(msg, "$1::int") |> should.be_true()
}

pub fn parameter_not_inferred_sqlite_uses_cast_as_integer_hint_test() {
  // Headline #473 case: SQLite must NOT see `$1::int` (Postgres
  // syntax). The placeholder reference uses `?N` and the suggested
  // cast uses ANSI-shaped `CAST(? AS INTEGER)`.
  let error =
    context.ParameterTypeNotInferred(query_name: "Bare", param_index: 1)
  let msg = context.analysis_error_to_string(error, model.SQLite)
  string.contains(msg, "?1") |> should.be_true()
  string.contains(msg, "CAST(? AS INTEGER)") |> should.be_true()
  string.contains(msg, "$1") |> should.be_false()
  string.contains(msg, "::int") |> should.be_false()
}

pub fn parameter_not_inferred_mysql_uses_cast_as_signed_hint_test() {
  let error =
    context.ParameterTypeNotInferred(query_name: "Bare", param_index: 2)
  let msg = context.analysis_error_to_string(error, model.MySQL)
  string.contains(msg, "?2") |> should.be_true()
  string.contains(msg, "CAST(? AS SIGNED)") |> should.be_true()
  string.contains(msg, "$2") |> should.be_false()
  string.contains(msg, "::int") |> should.be_false()
}

pub fn unrecognized_cast_sqlite_uses_question_mark_label_test() {
  // Placeholder reference dialect must follow the engine for every
  // error variant, not just ParameterTypeNotInferred.
  let error =
    context.UnrecognizedCastType(
      query_name: "BadCast",
      param_index: 3,
      cast_type: "geometry",
    )
  let msg = context.analysis_error_to_string(error, model.SQLite)
  string.contains(msg, "?3") |> should.be_true()
  string.contains(msg, "$3") |> should.be_false()
}

pub fn parameter_type_conflict_mysql_uses_question_mark_label_test() {
  let error =
    context.ParameterTypeConflict(
      query_name: "Conflict",
      param_index: 5,
      type_a: model.IntType,
      type_b: model.StringType,
    )
  let msg = context.analysis_error_to_string(error, model.MySQL)
  string.contains(msg, "?5") |> should.be_true()
  string.contains(msg, "$5") |> should.be_false()
}

pub fn left_join_makes_right_table_nullable_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookWithAuthor :one\nSELECT books.title, authors.name FROM books LEFT JOIN authors ON books.author_id = authors.id WHERE books.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("lj.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  query.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "title",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("books"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: True,
      source_table: Some("authors"),
    )),
  ])
}

pub fn aliased_qualified_column_with_left_join_test() {
  // Regression: `authors.name AS author_name` with LEFT JOIN previously
  // failed because the catalog was looked up by the alias "author_name"
  // instead of the real column "name", then fell through to expression-
  // based inference which lost the LEFT JOIN nullability.
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookWithAuthor :one\nSELECT books.title, authors.name AS author_name FROM books LEFT JOIN authors ON books.author_id = authors.id WHERE books.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("alj.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  query.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "title",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("books"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "author_name",
      scalar_type: model.StringType,
      nullable: True,
      source_table: Some("authors"),
    )),
  ])
}

pub fn right_join_makes_left_table_nullable_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookWithAuthor :one\nSELECT books.title, authors.name FROM books RIGHT JOIN authors ON books.author_id = authors.id;"
  let assert Ok(queries) =
    query_parser.parse_file("rj.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  query.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "title",
      scalar_type: model.StringType,
      nullable: True,
      source_table: Some("books"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: False,
      source_table: Some("authors"),
    )),
  ])
}

pub fn full_join_makes_both_tables_nullable_test() {
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: GetBookWithAuthor :one\nSELECT books.title, authors.name FROM books FULL JOIN authors ON books.author_id = authors.id;"
  let assert Ok(queries) =
    query_parser.parse_file("fj.sql", model.PostgreSQL, naming_ctx, sql)

  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  query.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "title",
      scalar_type: model.StringType,
      nullable: True,
      source_table: Some("books"),
    )),
    model.ScalarResult(model.ResultColumn(
      name: "name",
      scalar_type: model.StringType,
      nullable: True,
      source_table: Some("authors"),
    )),
  ])
}

pub fn sqlite_repeated_named_placeholder_single_param_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: ReusedNamed :one
SELECT id FROM authors WHERE name = :name OR bio = :name;"

  let assert Ok(queries) =
    query_parser.parse_file("dedup.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed

  // Repeated :name should produce exactly one parameter
  list.length(query.params) |> should.equal(1)
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.scalar_type |> should.equal(model.StringType)
}

pub fn sqlite_repeated_and_distinct_placeholders_correct_index_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: MixedDedup :one
SELECT id FROM authors WHERE name = :name AND bio = :name AND id = :id;"

  let assert Ok(queries) =
    query_parser.parse_file("mixed.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed

  // :name deduped to index=1, :id gets index=2
  list.length(query.params) |> should.equal(2)
  let assert [name_param, id_param] = query.params
  name_param.index |> should.equal(1)
  name_param.scalar_type |> should.equal(model.StringType)
  id_param.index |> should.equal(2)
  id_param.scalar_type |> should.equal(model.IntType)
}

pub fn sqlite_repeated_at_placeholder_single_param_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  // Same placeholder used with columns of different types (id:Int, name:String)
  // should produce a type conflict error
  let sql =
    "-- name: ReusedAt :one
SELECT id FROM authors WHERE id = @id OR name = @id;"

  let assert Ok(queries) =
    query_parser.parse_file("at.sql", model.SQLite, naming_ctx, sql)
  let result =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert Error(context.ParameterTypeConflict(
    query_name: "ReusedAt",
    param_index: 1,
    type_a: model.IntType,
    type_b: model.StringType,
  )) = result
}

pub fn sqlite_repeated_at_placeholder_same_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  // Same placeholder used with columns of the same type should succeed
  let sql =
    "-- name: ReusedSameType :one
SELECT id FROM authors WHERE id = @id OR id > @id;"

  let assert Ok(queries) =
    query_parser.parse_file("at.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed

  list.length(query.params) |> should.equal(1)
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.scalar_type |> should.equal(model.IntType)
}

fn join_catalog() -> model.Catalog {
  let assert Ok(content) = simplifile.read("test/fixtures/join_schema.sql")
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("test/fixtures/join_schema.sql", content)],
      model.PostgreSQL,
    )

  catalog
}

// --- Expression-based column tests ---

pub fn count_expression_infers_int_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/expression_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/expression_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )

  // CountAuthors: COUNT(*) AS total → Int, not nullable
  let assert [count_query, ..] = analyzed
  let assert [
    model.ScalarResult(model.ResultColumn(
      name: "total",
      scalar_type: model.IntType,
      ..,
    )),
  ] = count_query.result_columns
}

pub fn sum_avg_expression_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/expression_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/expression_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )

  // SumAndAvg: SUM(id) AS id_sum → Int(nullable), AVG(id) AS id_avg → Float(nullable)
  let assert [_, sum_avg_query, ..] = analyzed
  let assert [
    model.ScalarResult(model.ResultColumn(
      name: "id_sum",
      scalar_type: model.IntType,
      nullable: True,
      ..,
    )),
    model.ScalarResult(model.ResultColumn(
      name: "id_avg",
      scalar_type: model.FloatType,
      nullable: True,
      ..,
    )),
  ] = sum_avg_query.result_columns
}

pub fn coalesce_expression_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/expression_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/expression_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )

  // CoalesceNullable: COALESCE(bio, 'N/A') AS bio_text → String, not nullable
  let assert [_, _, coalesce_query, ..] = analyzed
  let assert [_, model.ScalarResult(bio_col)] = coalesce_query.result_columns
  let assert model.ResultColumn(
    name: "bio_text",
    scalar_type: model.StringType,
    nullable: False,
    ..,
  ) = bio_col
}

pub fn cast_expression_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/expression_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/expression_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )

  // CastColumn: CAST(name AS TEXT) AS name_text → String
  let assert [_, _, _, cast_query, ..] = analyzed
  let assert [_, model.ScalarResult(name_col)] = cast_query.result_columns
  let assert model.ResultColumn(
    name: "name_text",
    scalar_type: model.StringType,
    ..,
  ) = name_col
}

pub fn literal_expression_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let assert Ok(content) = simplifile.read("test/fixtures/expression_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/expression_query.sql",
      model.PostgreSQL,
      naming_ctx,
      content,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )

  // LiteralSelect: 1 AS one → Int, 'hello' AS greeting → String
  let assert [_, _, _, _, literal_query] = analyzed
  let assert [model.ScalarResult(one_col), model.ScalarResult(greeting_col)] =
    literal_query.result_columns
  let assert model.ResultColumn(
    name: "one",
    scalar_type: model.IntType,
    nullable: False,
    ..,
  ) = one_col
  let assert model.ResultColumn(
    name: "greeting",
    scalar_type: model.StringType,
    nullable: False,
    ..,
  ) = greeting_col
}

// --- New expression type inference tests ---

pub fn exists_subquery_infers_bool_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: HasAuthor :one\nSELECT EXISTS(SELECT 1 FROM authors WHERE id = $1) AS present FROM authors LIMIT 1;"
  let assert Ok(queries) =
    query_parser.parse_file("exists.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "present",
    scalar_type: model.BoolType,
    nullable: False,
    ..,
  ) = col
}

pub fn boolean_comparison_infers_bool_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: IsAdult :one\nSELECT authors.id > 0 AS is_positive FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("cmp.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "is_positive",
    scalar_type: model.BoolType,
    nullable: False,
    ..,
  ) = col
}

pub fn string_concat_infers_string_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: FullName :one\nSELECT name || ' - ' || bio AS display FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("concat.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  // `bio` is nullable, and `||` is NULL when either side is.
  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "display",
    scalar_type: model.StringType,
    nullable: True,
    ..,
  ) = col
}

pub fn arithmetic_expression_infers_int_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: NextId :one\nSELECT id + 1 AS next_id FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("arith.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "next_id",
    scalar_type: model.IntType,
    nullable: False,
    ..,
  ) = col
}

pub fn lower_function_infers_string_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: LowerName :one\nSELECT lower(name) AS lower_name FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("lower.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "lower_name",
    scalar_type: model.StringType,
    nullable: False,
    ..,
  ) = col
}

pub fn length_function_infers_int_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: NameLen :one\nSELECT length(name) AS name_len FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("length.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "name_len",
    scalar_type: model.IntType,
    nullable: False,
    ..,
  ) = col
}

pub fn abs_function_resolves_inner_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: AbsVal :one\nSELECT abs(id) AS abs_id FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("abs.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "abs_id",
    scalar_type: model.IntType,
    nullable: False,
    ..,
  ) = col
}

pub fn unsupported_expression_error_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: Unknown :one\nSELECT my_custom_udf(id) AS result FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("udf.sql", model.PostgreSQL, naming_ctx, sql)

  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  result |> should.be_error()
}

pub fn not_exists_infers_bool_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: NotExists :one\nSELECT NOT EXISTS(SELECT 1 FROM authors WHERE id = 0) AS no_match FROM authors LIMIT 1;"
  let assert Ok(queries) =
    query_parser.parse_file("notexists.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "no_match",
    scalar_type: model.BoolType,
    nullable: False,
    ..,
  ) = col
}

pub fn greatest_infers_first_arg_type_nullable_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: MaxId :one\nSELECT GREATEST(id, 0) AS max_id FROM authors WHERE id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("greatest.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed

  let assert [model.ScalarResult(col)] = query.result_columns
  let assert model.ResultColumn(
    name: "max_id",
    scalar_type: model.IntType,
    nullable: True,
    ..,
  ) = col
}

pub fn unsupported_expression_error_message_test() {
  let error =
    context.UnsupportedExpression(
      query_name: "BadQuery",
      expression: "my_custom_udf(id)",
    )
  let msg = context.analysis_error_to_string(error, model.PostgreSQL)
  string.contains(msg, "unsupported expression") |> should.be_true()
  string.contains(msg, "BadQuery") |> should.be_true()
}

// --- Window function type inference ---

pub fn row_number_window_function_infers_int_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: RankedAuthors :many\nSELECT id, ROW_NUMBER() OVER (ORDER BY id) AS rank FROM authors;"
  let assert Ok(queries) =
    query_parser.parse_file("rn.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [_id, model.ScalarResult(rank_col)] = query.result_columns
  rank_col.name |> should.equal("rank")
  rank_col.scalar_type |> should.equal(model.IntType)
  rank_col.nullable |> should.equal(False)
}

pub fn percent_rank_window_function_infers_float_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: Percentiles :many\nSELECT id, PERCENT_RANK() OVER (ORDER BY id) AS pct FROM authors;"
  let assert Ok(queries) =
    query_parser.parse_file("pct.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [_id, model.ScalarResult(pct_col)] = query.result_columns
  pct_col.scalar_type |> should.equal(model.FloatType)
}

pub fn lag_window_function_infers_first_arg_type_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: PrevName :many\nSELECT id, LAG(name) OVER (ORDER BY id) AS prev_name FROM authors;"
  let assert Ok(queries) =
    query_parser.parse_file("lag.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [_id, model.ScalarResult(prev_col)] = query.result_columns
  prev_col.name |> should.equal("prev_name")
  prev_col.scalar_type |> should.equal(model.StringType)
  // lag can produce NULL when there is no preceding row
  prev_col.nullable |> should.equal(True)
}

pub fn ntile_window_function_infers_int_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: Quartile :many\nSELECT id, NTILE(4) OVER (ORDER BY id) AS q FROM authors;"
  let assert Ok(queries) =
    query_parser.parse_file("ntile.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [_id, model.ScalarResult(q_col)] = query.result_columns
  q_col.scalar_type |> should.equal(model.IntType)
}

// --- Batch 1: GROUP BY ROLLUP / CUBE / GROUPING SETS, FILTER, DISTINCT ON,
//     ANY/ALL subquery operators ---

fn analyze_one(sql: String, catalog: model.Catalog) -> model.AnalyzedQuery {
  let naming_ctx = naming.new()
  let assert Ok(queries) =
    query_parser.parse_file("b1.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  query
}

pub fn group_by_rollup_does_not_break_select_inference_test() {
  let sql =
    "-- name: AuthorsByName :many\nSELECT name, COUNT(*) AS total FROM authors GROUP BY ROLLUP(name);"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(name_col), model.ScalarResult(total_col)] =
    query.result_columns
  name_col.name |> should.equal("name")
  name_col.scalar_type |> should.equal(model.StringType)
  total_col.name |> should.equal("total")
  total_col.scalar_type |> should.equal(model.IntType)
}

pub fn group_by_cube_does_not_break_select_inference_test() {
  let sql =
    "-- name: AuthorsByCube :many\nSELECT name, COUNT(*) AS total FROM authors GROUP BY CUBE(name);"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(name_col), model.ScalarResult(total_col)] =
    query.result_columns
  name_col.scalar_type |> should.equal(model.StringType)
  total_col.scalar_type |> should.equal(model.IntType)
}

pub fn group_by_grouping_sets_does_not_break_select_inference_test() {
  let sql =
    "-- name: AuthorsByGS :many\nSELECT name, COUNT(*) AS total FROM authors GROUP BY GROUPING SETS ((name), ());"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(name_col), model.ScalarResult(total_col)] =
    query.result_columns
  name_col.scalar_type |> should.equal(model.StringType)
  total_col.scalar_type |> should.equal(model.IntType)
}

pub fn filter_clause_after_aggregate_test() {
  // SUM(...) FILTER (WHERE ...) — the FILTER clause must not break
  // result column extraction or aggregate type inference.
  let sql =
    "-- name: SumPositive :one\nSELECT SUM(id) FILTER (WHERE id > 0) AS positive FROM authors;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(col)] = query.result_columns
  col.name |> should.equal("positive")
  col.scalar_type |> should.equal(model.IntType)
}

pub fn distinct_on_skips_column_list_test() {
  // DISTINCT ON (col) prefix must not be picked up as a result column.
  let sql =
    "-- name: LatestPerName :many\nSELECT DISTINCT ON (name) id, name FROM authors ORDER BY name, id DESC;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  name_col.name |> should.equal("name")
}

pub fn any_subquery_in_where_test() {
  // `id = ANY (SELECT ...)` should not derail SELECT inference.
  let sql =
    "-- name: AuthorsAnyId :many\nSELECT id, name FROM authors WHERE id = ANY (SELECT id FROM authors);"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  name_col.name |> should.equal("name")
}

pub fn all_subquery_in_where_test() {
  let sql =
    "-- name: AuthorsAllId :many\nSELECT id, name FROM authors WHERE id > ALL (SELECT id FROM authors);"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  name_col.name |> should.equal("name")
}

// --- Batch 2: JSON / Array operator type inference ---

fn extended_catalog() -> model.Catalog {
  let assert Ok(content) = simplifile.read("test/fixtures/extended_schema.sql")
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [
        #("test/fixtures/extended_schema.sql", content),
      ],
      model.PostgreSQL,
    )
  catalog
}

pub fn json_arrow_extract_returns_json_test() {
  let sql =
    "-- name: GetMeta :one\nSELECT id, metadata->'foo' AS extracted FROM events WHERE id = $1;"
  let query = analyze_one(sql, extended_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.name |> should.equal("extracted")
  col.scalar_type |> should.equal(model.JsonType)
  col.nullable |> should.equal(True)
}

pub fn json_double_arrow_extract_returns_text_test() {
  let sql =
    "-- name: GetMetaText :one\nSELECT id, metadata->>'foo' AS extracted FROM events WHERE id = $1;"
  let query = analyze_one(sql, extended_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.StringType)
  col.nullable |> should.equal(True)
}

pub fn json_path_extract_returns_json_test() {
  let sql =
    "-- name: GetMetaPath :one\nSELECT id, metadata#>'{a,b}' AS extracted FROM events WHERE id = $1;"
  let query = analyze_one(sql, extended_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.JsonType)
}

pub fn json_path_extract_text_returns_text_test() {
  let sql =
    "-- name: GetMetaPathText :one\nSELECT id, metadata#>>'{a,b}' AS extracted FROM events WHERE id = $1;"
  let query = analyze_one(sql, extended_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.StringType)
}

pub fn json_containment_returns_bool_test() {
  let sql =
    "-- name: HasKey :one\nSELECT id, metadata @> '{}' AS contains FROM events WHERE id = $1;"
  let query = analyze_one(sql, extended_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.BoolType)
}

pub fn array_overlap_returns_bool_test() {
  let sql =
    "-- name: ArrayOverlap :one\nSELECT id, metadata && '{}' AS overlap FROM events WHERE id = $1;"
  let query = analyze_one(sql, extended_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.BoolType)
}

pub fn jsonb_key_existence_returns_bool_test() {
  let sql =
    "-- name: HasAnyKey :one\nSELECT id, metadata ?| '{a,b}' AS any_key FROM events WHERE id = $1;"
  let query = analyze_one(sql, extended_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.BoolType)
}

// --- Batch 3: UPSERT (INSERT ... ON CONFLICT ... [DO UPDATE SET ...] RETURNING) ---

pub fn upsert_with_excluded_reference_test() {
  // Pure ON CONFLICT DO UPDATE SET col = EXCLUDED.col flow.
  // Params come from VALUES only; the EXCLUDED reference is not a
  // placeholder so it must not derail param inference.
  let sql =
    "-- name: UpsertAuthor :one\nINSERT INTO authors (id, name, bio) VALUES ($1, $2, $3) ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, bio = EXCLUDED.bio RETURNING id, name, bio;"
  let query = analyze_one(sql, test_catalog())
  // Result columns from RETURNING
  let assert [
    model.ScalarResult(id_col),
    model.ScalarResult(name_col),
    model.ScalarResult(bio_col),
  ] = query.result_columns
  id_col.name |> should.equal("id")
  id_col.scalar_type |> should.equal(model.IntType)
  name_col.scalar_type |> should.equal(model.StringType)
  bio_col.scalar_type |> should.equal(model.StringType)
  // Three params, all from VALUES
  query.params
  |> should.equal([
    model.QueryParam(
      index: 1,
      field_name: "id",
      scalar_type: model.IntType,
      nullable: False,
      is_list: False,
    ),
    model.QueryParam(
      index: 2,
      field_name: "name",
      scalar_type: model.StringType,
      nullable: False,
      is_list: False,
    ),
    model.QueryParam(
      index: 3,
      field_name: "bio",
      scalar_type: model.StringType,
      nullable: True,
      is_list: False,
    ),
  ])
}

pub fn upsert_do_nothing_test() {
  // ON CONFLICT DO NOTHING — no UPDATE, just suppresses the error.
  let sql =
    "-- name: InsertOrIgnore :one\nINSERT INTO authors (id, name) VALUES ($1, $2) ON CONFLICT (id) DO NOTHING RETURNING id, name;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  name_col.name |> should.equal("name")
  query.params |> list.length |> should.equal(2)
}

pub fn upsert_with_set_placeholder_test() {
  // UPDATE SET name = $3 introduces a third placeholder beyond the
  // two in VALUES.
  let sql =
    "-- name: UpsertNameOverride :one\nINSERT INTO authors (id, name) VALUES ($1, $2) ON CONFLICT (id) DO UPDATE SET name = $3 RETURNING id, name;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  name_col.name |> should.equal("name")
  // Three placeholders end up in the param list. param_count from the
  // parser counts placeholder tokens; the SET-clause $3 must be picked
  // up here too.
  query.params |> list.length |> should.equal(3)
}

pub fn sqlite_upsert_with_excluded_test() {
  // SQLite syntax: ON CONFLICT(col) DO UPDATE SET col = excluded.col
  let naming_ctx = naming.new()
  let assert Ok(content) =
    simplifile.read("test/fixtures/sqlite_extended_schema.sql")
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files([#("schema.sql", content)], model.SQLite)
  let sql =
    "-- name: UpsertAuthorSqlite :one\nINSERT INTO authors (id, name, bio) VALUES (?1, ?2, ?3) ON CONFLICT(id) DO UPDATE SET name = excluded.name RETURNING id, name, bio;"
  let assert Ok(queries) =
    query_parser.parse_file("u.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  let assert [
    model.ScalarResult(id_col),
    model.ScalarResult(_name),
    model.ScalarResult(_bio),
  ] = query.result_columns
  id_col.name |> should.equal("id")
  query.params |> list.length |> should.equal(3)
}

// --- Batch 4: USING clause, window FRAME, UNION compound, VALUES in FROM ---

pub fn join_using_clause_test() {
  // JOIN ... USING (col) is the SQL-standard equivalent of
  // ON a.col = b.col. The column list inside USING(...) must not
  // confuse table extraction or result column resolution.
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: BookAuthors :many\nSELECT books.title, authors.name FROM books JOIN authors USING (id);"
  let assert Ok(queries) =
    query_parser.parse_file("u.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [model.ScalarResult(title), model.ScalarResult(name)] =
    query.result_columns
  title.name |> should.equal("title")
  name.name |> should.equal("name")
}

pub fn window_function_with_frame_clause_test() {
  // SUM(x) OVER (PARTITION BY y ORDER BY z ROWS BETWEEN N PRECEDING
  // AND CURRENT ROW) — frame keywords (rows, between, preceding,
  // following, current, unbounded) must not derail the analyzer.
  let sql =
    "-- name: RunningTotal :many\nSELECT id, SUM(id) OVER (ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running FROM authors;"
  let query = analyze_one(sql, test_catalog())
  let assert [_id, model.ScalarResult(running_col)] = query.result_columns
  running_col.name |> should.equal("running")
  running_col.scalar_type |> should.equal(model.IntType)
}

pub fn window_function_with_partition_and_range_test() {
  // RANGE BETWEEN ... AND ... is the alternative frame mode.
  let sql =
    "-- name: GroupedRank :many\nSELECT id, RANK() OVER (PARTITION BY name ORDER BY id RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS grp_rank FROM authors;"
  let query = analyze_one(sql, test_catalog())
  let assert [_id, model.ScalarResult(rank_col)] = query.result_columns
  rank_col.name |> should.equal("grp_rank")
  rank_col.scalar_type |> should.equal(model.IntType)
}

pub fn union_takes_types_from_first_branch_test() {
  // Compound queries (UNION / INTERSECT / EXCEPT) currently use the
  // first branch's column types. Types in subsequent branches are not
  // matched (SQL itself errors at execution time on mismatch).
  let sql =
    "-- name: AllNames :many\nSELECT name FROM authors UNION SELECT name FROM authors;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(name_col)] = query.result_columns
  name_col.name |> should.equal("name")
  name_col.scalar_type |> should.equal(model.StringType)
}

pub fn union_all_works_test() {
  let sql =
    "-- name: AllNamesAll :many\nSELECT name FROM authors UNION ALL SELECT name FROM authors;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(name_col)] = query.result_columns
  name_col.name |> should.equal("name")
}

pub fn intersect_works_test() {
  let sql =
    "-- name: SharedNames :many\nSELECT name FROM authors INTERSECT SELECT name FROM authors;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(name_col)] = query.result_columns
  name_col.name |> should.equal("name")
}

pub fn compound_column_count_mismatch_errors_test() {
  // Branches with different column counts must error out at analysis
  // time, before code generation.
  let naming_ctx = naming.new()
  let sql =
    "-- name: Bad :many\nSELECT id, name FROM authors UNION SELECT name FROM authors;"
  let assert Ok(queries) =
    query_parser.parse_file("bad.sql", model.PostgreSQL, naming_ctx, sql)
  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      test_catalog(),
      naming_ctx,
      queries,
    )
  case result {
    Error(context.CompoundColumnCountMismatch(..)) -> Nil
    _ -> panic as "expected CompoundColumnCountMismatch"
  }
}

// --- Batch 7: WITH (CTE) and WITH RECURSIVE result column inference ---

pub fn with_cte_table_lookup_test() {
  // Plain CTE: `WITH cte AS (SELECT ...) SELECT cols FROM cte`. The
  // CTE name acts as a virtual table whose columns come from the
  // CTE body's SELECT list.
  let sql =
    "-- name: ActiveAuthors :many\nWITH active AS (SELECT id, name FROM authors) SELECT id, name FROM active;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  id_col.scalar_type |> should.equal(model.IntType)
  name_col.name |> should.equal("name")
  name_col.scalar_type |> should.equal(model.StringType)
}

pub fn with_recursive_anchor_columns_test() {
  // RECURSIVE: column types come from the anchor (first) branch of
  // the UNION ALL. The recursive branch references the CTE itself.
  let sql =
    "-- name: AuthorChain :many\nWITH RECURSIVE chain AS (SELECT id, name FROM authors WHERE id = 1 UNION ALL SELECT id, name FROM authors WHERE id > 1) SELECT id, name FROM chain;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.scalar_type |> should.equal(model.IntType)
  name_col.scalar_type |> should.equal(model.StringType)
}

// --- Batch 8: LATERAL JOIN / correlated subqueries ---

pub fn lateral_join_keyword_does_not_break_test() {
  // `JOIN LATERAL (subquery)` — at minimum the LATERAL keyword and
  // the subquery must not derail outer SELECT inference. The outer
  // table's columns must still be resolved.
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: BookFirstAuthor :many\nSELECT books.title FROM books LEFT JOIN LATERAL (SELECT name FROM authors WHERE authors.id = books.author_id LIMIT 1) AS first_author ON true;"
  let assert Ok(queries) =
    query_parser.parse_file("l.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [model.ScalarResult(title_col)] = query.result_columns
  title_col.name |> should.equal("title")
}

pub fn correlated_subquery_in_select_test() {
  // Correlated scalar subquery in SELECT. The outer column reference
  // (posts.author_id) inside the subquery must not break the outer
  // analysis. Result type of the subquery is the subquery's column.
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: PostsWithAuthorName :many\nSELECT books.title, (SELECT name FROM authors WHERE authors.id = books.author_id) AS author_name FROM books;"
  let assert Ok(queries) =
    query_parser.parse_file("c.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [model.ScalarResult(title), model.ScalarResult(author_name)] =
    query.result_columns
  title.name |> should.equal("title")
  author_name.name |> should.equal("author_name")
  // Subquery results are nullable (zero rows possible).
  author_name.scalar_type |> should.equal(model.StringType)
  author_name.nullable |> should.equal(True)
}

pub fn cte_with_explicit_column_list_test() {
  // `WITH name(c1, c2) AS (...)` — the explicit column list renames
  // the CTE's columns. Types and nullability come from the body, but
  // the outer query must reference the new names.
  let sql =
    "-- name: AliasedCte :many\nWITH renamed(x, y) AS (SELECT id, name FROM authors) SELECT x, y FROM renamed;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(x_col), model.ScalarResult(y_col)] =
    query.result_columns
  x_col.name |> should.equal("x")
  x_col.scalar_type |> should.equal(model.IntType)
  y_col.name |> should.equal("y")
  y_col.scalar_type |> should.equal(model.StringType)
}

pub fn multiple_ctes_chain_test() {
  // Multiple CTEs separated by commas; later CTEs may reference
  // earlier ones.
  let sql =
    "-- name: ChainedCte :many\nWITH a AS (SELECT id, name FROM authors), b AS (SELECT id, name FROM a) SELECT id, name FROM b;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.scalar_type |> should.equal(model.IntType)
  name_col.scalar_type |> should.equal(model.StringType)
}

pub fn exists_subquery_returns_bool_test() {
  // EXISTS (SELECT ...) was already handled by the boolean pattern;
  // pin it here so the subquery extension does not regress it. We
  // include an outer FROM because result-column resolution needs a
  // primary table.
  let sql =
    "-- name: HasAuthors :one\nSELECT id, EXISTS (SELECT 1 FROM authors WHERE id = 1) AS has_any FROM authors WHERE id = 1;"
  let query = analyze_one(sql, test_catalog())
  let assert [_id, model.ScalarResult(col)] = query.result_columns
  col.name |> should.equal("has_any")
  col.scalar_type |> should.equal(model.BoolType)
}

pub fn values_in_from_infers_columns_test() {
  // `FROM (VALUES ...) AS t(id, name)` becomes a virtual table whose
  // column types come from the first row's literal types and whose
  // names come from the alias column list.
  let sql =
    "-- name: FromValues :many\nSELECT t.id, t.name FROM (VALUES (1, 'alice'), (2, 'bob')) AS t(id, name);"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  id_col.scalar_type |> should.equal(model.IntType)
  name_col.name |> should.equal("name")
  name_col.scalar_type |> should.equal(model.StringType)
}

pub fn values_in_from_infers_float_and_bool_test() {
  // Mix of numeric (with decimal), boolean, and string literals —
  // verifies the literal-to-ScalarType table handles the common cases.
  let sql =
    "-- name: FromMixedValues :many\nSELECT t.ratio, t.active, t.label FROM (VALUES (1.5, true, 'x')) AS t(ratio, active, label);"
  let query = analyze_one(sql, test_catalog())
  let assert [
    model.ScalarResult(ratio_col),
    model.ScalarResult(active_col),
    model.ScalarResult(label_col),
  ] = query.result_columns
  ratio_col.scalar_type |> should.equal(model.FloatType)
  active_col.scalar_type |> should.equal(model.BoolType)
  label_col.scalar_type |> should.equal(model.StringType)
}

pub fn cte_explicit_column_list_renames_partially_test() {
  // Fewer explicit names than body columns: only the first N get
  // renamed; the rest keep their original names. This mirrors how the
  // query would behave if the user under-specified on purpose.
  let sql =
    "-- name: PartialRename :many\nWITH t(alias_id) AS (SELECT id, name FROM authors) SELECT alias_id, name FROM t;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(alias_col), model.ScalarResult(name_col)] =
    query.result_columns
  alias_col.name |> should.equal("alias_id")
  alias_col.scalar_type |> should.equal(model.IntType)
  name_col.name |> should.equal("name")
  name_col.scalar_type |> should.equal(model.StringType)
}

pub fn correlated_subquery_outer_only_column_test() {
  // The inner SELECT has no FROM of its own, so its column reference
  // (`books.title`) must be resolved from the enclosing query's FROM
  // list. This exercises the outer-scope fallback in
  // infer_columns_from_tokens_scoped.
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: EchoTitle :many\nSELECT books.title, (SELECT books.title) AS echoed FROM books;"
  let assert Ok(queries) =
    query_parser.parse_file("e.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [model.ScalarResult(title), model.ScalarResult(echoed)] =
    query.result_columns
  title.scalar_type |> should.equal(model.StringType)
  echoed.scalar_type |> should.equal(model.StringType)
  echoed.nullable |> should.equal(True)
}

// --- #324: derived tables in FROM / JOIN ---

pub fn derived_table_in_from_body_names_test() {
  // `FROM (SELECT id, name FROM authors) AS sub` — no explicit column
  // list, so the derived table's columns come from the inner SELECT
  // and are reachable via the alias.
  let sql =
    "-- name: FromDerived :many\nSELECT sub.id, sub.name FROM (SELECT id, name FROM authors) AS sub;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col), model.ScalarResult(name_col)] =
    query.result_columns
  id_col.name |> should.equal("id")
  id_col.scalar_type |> should.equal(model.IntType)
  name_col.name |> should.equal("name")
  name_col.scalar_type |> should.equal(model.StringType)
}

pub fn derived_table_with_explicit_column_list_test() {
  // The alias column list `s(x, y)` renames the inferred columns; the
  // outer SELECT must reference the new names.
  let sql =
    "-- name: FromDerivedAliased :many\nSELECT s.x, s.y FROM (SELECT id, name FROM authors) AS s(x, y);"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(x_col), model.ScalarResult(y_col)] =
    query.result_columns
  x_col.name |> should.equal("x")
  x_col.scalar_type |> should.equal(model.IntType)
  y_col.name |> should.equal("y")
  y_col.scalar_type |> should.equal(model.StringType)
}

pub fn derived_table_in_join_test() {
  // Derived table joined onto a real table. The inner SELECT computes
  // `author_id` and an aggregated column, and the outer SELECT pulls
  // columns from both sides.
  let naming_ctx = naming.new()
  let catalog = join_catalog()
  let sql =
    "-- name: AuthorsWithPostCount :many\nSELECT authors.name, sub.total FROM authors JOIN (SELECT author_id, COUNT(*) AS total FROM books GROUP BY author_id) AS sub ON authors.id = sub.author_id;"
  let assert Ok(queries) =
    query_parser.parse_file("d.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [model.ScalarResult(name_col), model.ScalarResult(total_col)] =
    query.result_columns
  name_col.scalar_type |> should.equal(model.StringType)
  total_col.name |> should.equal("total")
  total_col.scalar_type |> should.equal(model.IntType)
}

pub fn derived_table_nested_test() {
  // `FROM (SELECT * FROM (SELECT ...) AS inner) AS outer` — the inner
  // derived table must be discovered and augmented before the outer
  // body's resolver runs.
  let sql =
    "-- name: Nested :many\nSELECT outer_alias.id FROM (SELECT inner_alias.id FROM (SELECT id, name FROM authors) AS inner_alias) AS outer_alias;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(id_col)] = query.result_columns
  id_col.scalar_type |> should.equal(model.IntType)
}

pub fn derived_table_referencing_cte_test() {
  // A derived table's body can reference a CTE defined in the same
  // query, because extract_derived_tables runs against the catalog
  // already augmented with CTE virtual tables.
  let sql =
    "-- name: DerivedOverCte :many\nWITH c AS (SELECT id, name FROM authors) SELECT d.name FROM (SELECT name FROM c) AS d;"
  let query = analyze_one(sql, test_catalog())
  let assert [model.ScalarResult(name_col)] = query.result_columns
  name_col.name |> should.equal("name")
  name_col.scalar_type |> should.equal(model.StringType)
}

pub fn mysql_on_duplicate_key_update_test() {
  // MySQL: INSERT ... ON DUPLICATE KEY UPDATE col = VALUES(col)
  // Param count should be 2 (from the INSERT VALUES); VALUES(col) on
  // the right side is a MySQL function reference, not a placeholder.
  // Use the catalog from authors-style fixture.
  let naming_ctx = naming.new()
  let catalog =
    model.Catalog(
      tables: [
        model.Table(name: "items", columns: [
          model.Column(name: "id", scalar_type: model.IntType, nullable: False),
          model.Column(
            name: "name",
            scalar_type: model.StringType,
            nullable: False,
          ),
        ]),
      ],
      enums: [],
    )
  let sql =
    "-- name: UpsertItem :exec\nINSERT INTO items (id, name) VALUES (?, ?) ON DUPLICATE KEY UPDATE name = VALUES(name);"
  let assert Ok(queries) =
    query_parser.parse_file("u.sql", model.MySQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.MySQL, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  query.params |> list.length |> should.equal(2)
}

// ------------------------------------------------------------
// Engine-aware expression parser (Issue #405)
// ------------------------------------------------------------

/// MySQL `ON DUPLICATE KEY UPDATE` is captured as first-class IR state
/// on `InsertStmt`, not silently skipped. Asserting on the assignment
/// column names confirms the clause survived parsing.
pub fn expr_parser_preserves_mysql_on_duplicate_key_update_test() {
  let sql =
    "INSERT INTO items (id, name) VALUES (?, ?) ON DUPLICATE KEY UPDATE name = VALUES(name);"
  let tokens = lexer.tokenize(sql, model.MySQL)
  let stmt = expr_parser.parse_stmt(tokens, model.MySQL)
  let assert query_ir.InsertStmt(on_duplicate_key_update: assignments, ..) =
    stmt
  assignments
  |> list.map(fn(assignment) { assignment.column })
  |> should.equal(["name"])
}

/// For non-MySQL engines the same token stream must not invent any
/// upsert assignments — the clause is simply absent from the IR so
/// downstream passes do not emit MySQL-specific code on PostgreSQL.
pub fn expr_parser_skips_on_duplicate_key_update_for_postgresql_test() {
  let sql =
    "INSERT INTO items (id, name) VALUES ($1, $2) ON DUPLICATE KEY UPDATE name = VALUES(name);"
  let tokens = lexer.tokenize(sql, model.PostgreSQL)
  let stmt = expr_parser.parse_stmt(tokens, model.PostgreSQL)
  let assert query_ir.InsertStmt(on_duplicate_key_update: assignments, ..) =
    stmt
  assignments |> should.equal([])
}

/// MySQL's `LIMIT offset, count` two-argument syntax is the reverse of
/// PostgreSQL's `LIMIT count OFFSET offset`: the first expression is
/// the offset and the second is the row limit. The parser has to notice
/// the top-level comma and populate `offset` / `limit` in that order.
pub fn expr_parser_mysql_limit_offset_count_test() {
  let sql = "SELECT id FROM items LIMIT 10, 5;"
  let tokens = lexer.tokenize(sql, model.MySQL)
  let assert query_ir.SelectStmt(core:, ..) =
    expr_parser.parse_stmt(tokens, model.MySQL)
  case core.offset {
    Some(query_ir.NumberLit(value)) -> value |> should.equal("10")
    other -> should.equal(other, Some(query_ir.NumberLit(value: "10")))
  }
  case core.limit {
    Some(query_ir.NumberLit(value)) -> value |> should.equal("5")
    other -> should.equal(other, Some(query_ir.NumberLit(value: "5")))
  }
}

/// PostgreSQL keeps its canonical `LIMIT count OFFSET offset` semantic.
/// This pins the non-MySQL branch so the MySQL swap above cannot
/// regress the default behaviour.
pub fn expr_parser_postgresql_limit_offset_test() {
  let sql = "SELECT id FROM items LIMIT 5 OFFSET 10;"
  let tokens = lexer.tokenize(sql, model.PostgreSQL)
  let assert query_ir.SelectStmt(core:, ..) =
    expr_parser.parse_stmt(tokens, model.PostgreSQL)
  case core.limit {
    Some(query_ir.NumberLit(value)) -> value |> should.equal("5")
    other -> should.equal(other, Some(query_ir.NumberLit(value: "5")))
  }
  case core.offset {
    Some(query_ir.NumberLit(value)) -> value |> should.equal("10")
    other -> should.equal(other, Some(query_ir.NumberLit(value: "10")))
  }
}

// ------------------------------------------------------------
// Branch-aware arithmetic and CASE inference tests (Issue #363)
// ------------------------------------------------------------

fn pricing_catalog() -> model.Catalog {
  model.Catalog(
    tables: [
      model.Table(name: "items", columns: [
        model.Column(name: "id", scalar_type: model.IntType, nullable: False),
        model.Column(
          name: "price",
          scalar_type: model.FloatType,
          nullable: False,
        ),
        model.Column(
          name: "discount",
          scalar_type: model.FloatType,
          nullable: True,
        ),
        model.Column(
          name: "quantity",
          scalar_type: model.IntType,
          nullable: False,
        ),
      ]),
    ],
    enums: [],
  )
}

fn analyze_single(sql: String, catalog: model.Catalog) -> model.AnalyzedQuery {
  let naming_ctx = naming.new()
  let assert Ok(queries) =
    query_parser.parse_file("t.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  query
}

pub fn arithmetic_promotes_int_to_float_test() {
  let query =
    analyze_single(
      "-- name: Total :one\nSELECT id + 1.5 AS total FROM authors WHERE id = $1;",
      test_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.FloatType)
  col.nullable |> should.be_false()
}

pub fn arithmetic_price_math_stays_float_test() {
  let query =
    analyze_single(
      "-- name: LineTotal :many\nSELECT price * quantity AS line_total FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.FloatType)
  col.nullable |> should.be_false()
}

pub fn arithmetic_propagates_nullable_operand_test() {
  let query =
    analyze_single(
      "-- name: NetPrice :many\nSELECT price - discount AS net FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.FloatType)
  col.nullable |> should.be_true()
}

pub fn arithmetic_int_operands_stay_int_test() {
  let query =
    analyze_single(
      "-- name: Doubled :many\nSELECT quantity * 2 AS doubled FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.IntType)
  col.nullable |> should.be_false()
}

pub fn case_unifies_int_and_float_branches_test() {
  let query =
    analyze_single(
      "-- name: Mixed :many
SELECT CASE WHEN id = 1 THEN 1 WHEN id = 2 THEN 2.5 ELSE 3 END AS value FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.FloatType)
  col.nullable |> should.be_false()
}

pub fn case_without_else_is_nullable_test() {
  let query =
    analyze_single(
      "-- name: Opt :many
SELECT CASE WHEN id = 1 THEN 10 END AS maybe FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.IntType)
  col.nullable |> should.be_true()
}

pub fn case_with_else_not_null_is_not_nullable_test() {
  let query =
    analyze_single(
      "-- name: Strict :many
SELECT CASE WHEN id = 1 THEN 10 ELSE 20 END AS value FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.IntType)
  col.nullable |> should.be_false()
}

pub fn case_with_null_branch_is_nullable_test() {
  let query =
    analyze_single(
      "-- name: WithNull :many
SELECT CASE WHEN id = 1 THEN NULL ELSE 42 END AS value FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.IntType)
  col.nullable |> should.be_true()
}

pub fn case_nested_inherits_unified_type_test() {
  let query =
    analyze_single(
      "-- name: Nested :many
SELECT CASE WHEN id = 1 THEN CASE WHEN quantity > 0 THEN 1.0 ELSE 2 END ELSE 3 END AS value FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.FloatType)
  col.nullable |> should.be_false()
}

pub fn case_nullable_column_branch_propagates_test() {
  let query =
    analyze_single(
      "-- name: MaybeDiscount :many
SELECT CASE WHEN id = 1 THEN discount ELSE 0.0 END AS value FROM items;",
      pricing_catalog(),
    )
  let assert [model.ScalarResult(col)] = query.result_columns
  col.scalar_type |> should.equal(model.FloatType)
  col.nullable |> should.be_true()
}

// --- Structured IR tests ---

pub fn structure_tokens_select_test() {
  let tokens =
    lexer.tokenize(
      "SELECT id, name FROM authors WHERE id = $1",
      model.PostgreSQL,
    )
  let statement = token_utils.structure_tokens(tokens)
  case statement {
    query_ir.SelectStatement(select_items:, from:, ..) -> {
      list.length(select_items) |> should.equal(2)
      list.length(from) |> should.equal(1)
    }
    _ -> should.fail()
  }
}

pub fn structure_tokens_insert_test() {
  let tokens =
    lexer.tokenize(
      "INSERT INTO authors (name, bio) VALUES ($1, $2)",
      model.PostgreSQL,
    )
  let statement = token_utils.structure_tokens(tokens)
  case statement {
    query_ir.InsertStatement(table_name:, columns:, value_groups:) -> {
      table_name |> should.equal("authors")
      list.length(columns) |> should.equal(2)
      list.length(value_groups) |> should.equal(2)
    }
    _ -> should.fail()
  }
}

pub fn structure_tokens_update_test() {
  let tokens =
    lexer.tokenize(
      "UPDATE authors SET name = $1 WHERE id = $2",
      model.PostgreSQL,
    )
  let statement = token_utils.structure_tokens(tokens)
  case statement {
    query_ir.UpdateStatement(table_name:) -> {
      table_name |> should.equal("authors")
    }
    _ -> should.fail()
  }
}

pub fn structure_tokens_delete_test() {
  let tokens =
    lexer.tokenize("DELETE FROM authors WHERE id = $1", model.PostgreSQL)
  let statement = token_utils.structure_tokens(tokens)
  case statement {
    query_ir.DeleteStatement(table_name:) -> {
      table_name |> should.equal("authors")
    }
    _ -> should.fail()
  }
}

pub fn structure_tokens_with_cte_test() {
  let tokens =
    lexer.tokenize(
      "WITH active AS (SELECT * FROM authors WHERE active = true) SELECT id FROM active",
      model.PostgreSQL,
    )
  let statement = token_utils.structure_tokens(tokens)
  case statement {
    query_ir.SelectStatement(..) -> Nil
    _ -> should.fail()
  }
}

pub fn param_type_conflict_detection_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: ConflictTest :one
SELECT id FROM authors WHERE id = $1 AND name = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("conflict.sql", model.PostgreSQL, naming_ctx, sql)
  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert Error(context.ParameterTypeConflict(
    query_name: "ConflictTest",
    param_index: 1,
    type_a: model.IntType,
    type_b: model.StringType,
  )) = result
}

pub fn ambiguous_unqualified_param_column_is_rejected_test() {
  // Regression for Issue #390. A CTE-joined query with three `id`
  // columns in scope (`memberships.id`, `active_users.id`,
  // `teams.id`) must surface an AmbiguousColumnName error for
  // `WHERE id = $1` instead of silently binding to the primary
  // table's id column.
  let naming_ctx = naming.new()
  let assert Ok(schema_content) =
    simplifile.read("test/fixtures/ambiguous_param_schema.sql")
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [
        #("test/fixtures/ambiguous_param_schema.sql", schema_content),
      ],
      model.PostgreSQL,
    )

  let assert Ok(sql) =
    simplifile.read("test/fixtures/ambiguous_param_query.sql")
  let assert Ok(queries) =
    query_parser.parse_file(
      "test/fixtures/ambiguous_param_query.sql",
      model.PostgreSQL,
      naming_ctx,
      sql,
    )

  let result =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )

  let assert Error(context.AmbiguousColumnName(
    query_name: "GetMembership",
    column_name: "id",
    matching_tables: tables,
  )) = result
  // The matching list must contain every table that exposes `id` at
  // the outermost FROM/JOIN scope. CTE-internal references do not
  // leak here thanks to the WITH-prefix strip, so we assert on the
  // three top-level tables.
  list.contains(tables, "memberships") |> should.be_true()
  list.contains(tables, "active_users") |> should.be_true()
  list.contains(tables, "teams") |> should.be_true()
}

// A table named only inside a subquery is not in scope for the outer
// select list or the outer WHERE, so an unqualified column of the outer
// table is not ambiguous with a column of the same name in the subquery.

fn authors_posts_catalog() -> model.Catalog {
  let schema =
    "CREATE TABLE authors (id INTEGER PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE posts (id INTEGER PRIMARY KEY, author_id INTEGER NOT NULL, title TEXT NOT NULL);"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files([#("schema.sql", schema)], model.SQLite)
  catalog
}

fn analyze_sqlite(
  sql: String,
) -> Result(List(model.AnalyzedQuery), context.AnalysisError) {
  let naming_ctx = naming.new()
  let assert Ok(queries) =
    query_parser.parse_file("query.sql", model.SQLite, naming_ctx, sql)
  query_analyzer.analyze_queries(
    model.SQLite,
    authors_posts_catalog(),
    naming_ctx,
    queries,
  )
}

fn result_column_names(query: model.AnalyzedQuery) -> List(String) {
  list.filter_map(query.result_columns, fn(item) {
    case item {
      model.ScalarResult(column) -> Ok(column.name)
      model.EmbeddedResult(_) -> Error(Nil)
    }
  })
}

pub fn select_list_subquery_does_not_shadow_outer_column_test() {
  let assert Ok([query]) =
    analyze_sqlite(
      "-- name: AuthorsWithPostCount :many
SELECT id, (SELECT COUNT(*) FROM posts WHERE posts.author_id = authors.id) AS post_count FROM authors;",
    )
  result_column_names(query) |> should.equal(["id", "post_count"])
  let assert [model.ScalarResult(id), _] = query.result_columns
  id.source_table |> should.equal(Some("authors"))
}

pub fn select_list_subquery_before_outer_column_test() {
  let assert Ok([query]) =
    analyze_sqlite(
      "-- name: PostCountFirst :many
SELECT (SELECT COUNT(*) FROM posts) AS post_count, id FROM authors;",
    )
  result_column_names(query) |> should.equal(["post_count", "id"])
}

pub fn outer_where_param_with_select_list_subquery_test() {
  let assert Ok([query]) =
    analyze_sqlite(
      "-- name: AuthorWithPostCount :one
SELECT id, (SELECT COUNT(*) FROM posts) AS post_count FROM authors WHERE id = ?;",
    )
  let assert [param] = query.params
  param.scalar_type |> should.equal(model.IntType)
}

pub fn outer_where_param_with_where_subquery_test() {
  let assert Ok([query]) =
    analyze_sqlite(
      "-- name: AuthorsWithPosts :many
SELECT name FROM authors WHERE id > ? AND EXISTS (SELECT 1 FROM posts WHERE posts.author_id = authors.id);",
    )
  let assert [param] = query.params
  param.scalar_type |> should.equal(model.IntType)
}

pub fn subquery_only_column_resolves_against_the_subquery_test() {
  let assert Ok([query]) =
    analyze_sqlite(
      "-- name: AuthorsByPostTitle :many
SELECT name FROM authors WHERE id IN (SELECT author_id FROM posts WHERE title = ?);",
    )
  let assert [param] = query.params
  param.scalar_type |> should.equal(model.StringType)
}

pub fn joined_tables_with_the_same_column_stay_ambiguous_test() {
  let assert Error(context.AmbiguousColumnName(column_name: "id", ..)) =
    analyze_sqlite(
      "-- name: Joined :many
SELECT id FROM authors JOIN posts ON posts.author_id = authors.id;",
    )
}

// --- IR-based equality walker tests (Issue #406) ---
//
// These queries exercise the `find_equality_matches_in_stmt` walker
// that `infer_equality_params` now prefers over the token-based
// `find_equality_patterns`. Each case is driven through the public
// `query_analyzer.analyze_queries` pipeline so the wiring is covered
// end-to-end, not just the helper in isolation.

pub fn ir_walker_infers_multiple_equality_params_in_order_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetByIdAndName :one
SELECT id, name FROM authors WHERE id = $1 AND name = $2;"
  let assert Ok(queries) =
    query_parser.parse_file("eq.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  query.params
  |> should.equal([
    model.QueryParam(
      index: 1,
      field_name: "id",
      scalar_type: model.IntType,
      nullable: False,
      is_list: False,
    ),
    model.QueryParam(
      index: 2,
      field_name: "name",
      scalar_type: model.StringType,
      nullable: False,
      is_list: False,
    ),
  ])
}

pub fn ir_walker_resolves_qualified_equality_param_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetByQualifiedId :one
SELECT id, name FROM authors AS a WHERE a.id = $1;"
  let assert Ok(queries) =
    query_parser.parse_file("qualified.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("id")
  param.scalar_type |> should.equal(model.IntType)
}

pub fn ir_walker_infers_like_predicate_param_test() {
  // `WHERE name LIKE $1` must infer $1 as the column's type via the
  // IR `LikeExpr(ColumnRef, _, Param, …)` branch. The pre-refactor
  // token scanner covered this via its `column LIKE placeholder`
  // patterns; the IR walker must match exactly.
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: SearchByName :many
SELECT id, name FROM authors WHERE name LIKE $1;"
  let assert Ok(queries) =
    query_parser.parse_file("like.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("name")
  param.scalar_type |> should.equal(model.StringType)
}

pub fn ir_walker_handles_reversed_operand_order_test() {
  // `$1 = id` binds `id` just like `id = $1` — the walker handles both
  // `Binary(_, ColumnRef, Param)` and `Binary(_, Param, ColumnRef)`.
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetByReversedId :one
SELECT id, name FROM authors WHERE $1 = id;"
  let assert Ok(queries) =
    query_parser.parse_file("reversed.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("id")
  param.scalar_type |> should.equal(model.IntType)
}

// --- IR-based IN / quantified walker tests (Issue #406) ---
//
// These queries exercise the `find_in_quantified_matches_in_stmt`
// walker that `infer_in_params` now prefers over the token-based
// `find_in_patterns` / `find_quantified_patterns`. Each case is driven
// through the public `query_analyzer.analyze_queries` pipeline so the
// wiring is covered end-to-end.

/// Pin the IR path for the IN / quantified walker tests. Without this
/// a future regression that made `expr_parser.parse_stmt` return
/// `UnstructuredStmt` would silently fall back to the token scanner,
/// letting the test still pass through the legacy path.
fn assert_ir_select(sql: String) -> Nil {
  let stmt =
    expr_parser.parse_stmt(
      lexer.tokenize(sql, model.PostgreSQL),
      model.PostgreSQL,
    )
  case stmt {
    query_ir.SelectStmt(..) -> Nil
    _ -> panic as "expected SelectStmt from expr_parser.parse_stmt"
  }
}

pub fn ir_walker_infers_single_element_in_param_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetAuthorsByIdList :many
SELECT id, name FROM authors WHERE id IN ($1);"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file("in.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("id")
  param.scalar_type |> should.equal(model.IntType)
}

pub fn ir_walker_infers_qualified_in_param_test() {
  // Qualified `a.id IN ($1)` must carry the table qualifier through
  // so the column is looked up under `authors` (aliased as `a`).
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetQualifiedAuthorsById :many
SELECT a.id, a.name FROM authors AS a WHERE a.id IN ($1);"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file(
      "in_qualified.sql",
      model.PostgreSQL,
      naming_ctx,
      sql,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("id")
  param.scalar_type |> should.equal(model.IntType)
}

pub fn ir_walker_infers_quantified_any_param_test() {
  // PostgreSQL-style `WHERE col = ANY($1)` resolves $1 via the
  // `Quantified(ColumnRef, QAny, Param)` branch of the walker.
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetAuthorsAnyId :many
SELECT id, name FROM authors WHERE id = ANY($1);"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file("any.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("id")
  // $1 is the array whose elements are compared with id.
  param.scalar_type |> should.equal(model.ArrayType(model.IntType))
}

pub fn ir_walker_infers_update_assignment_in_subquery_test() {
  // The IR walker for UPDATE must descend into each assignment's
  // value expression: `UPDATE authors SET bio = (SELECT bio FROM
  // authors WHERE id IN ($1)) WHERE id = $2`. $1 is the IN
  // placeholder inside the scalar-subquery RHS of the assignment,
  // which the previous walker (WHERE-only) would have missed.
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: UpdateBioFromId :exec
UPDATE authors SET bio = (SELECT bio FROM authors WHERE id IN ($1)) WHERE id = $2;"
  let assert Ok(queries) =
    query_parser.parse_file(
      "update_in_subquery.sql",
      model.PostgreSQL,
      naming_ctx,
      sql,
    )
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  // $1 (inner IN) and $2 (outer equality) should both bind to `id`.
  let assert [p1, p2] = query.params
  p1.index |> should.equal(1)
  p1.field_name |> should.equal("id")
  p1.scalar_type |> should.equal(model.IntType)
  p2.index |> should.equal(2)
  p2.field_name |> should.equal("id")
  p2.scalar_type |> should.equal(model.IntType)
}

pub fn ir_walker_skips_in_subquery_test() {
  // `id IN (SELECT …)` is the subquery form — the walker must not
  // emit an IN match for it (subquery inference is the subquery's
  // own job). The test merely confirms analysis still succeeds.
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetAuthorsByIdSub :many
SELECT id, name FROM authors WHERE id IN (SELECT id FROM authors WHERE name = $1);"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file("in_sub.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  // Only $1 (the inner `name = $1` equality) should surface; there's
  // no standalone single-element IN placeholder to bind.
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("name")
  param.scalar_type |> should.equal(model.StringType)
}

// ============================================================
// Issue #406: IR-driven virtual-table scope integration tests.
//
// Each of the four IR extractors (CTE / VALUES / derived / alias)
// gets a realistic query that is driven through the full
// `query_analyzer.analyze_queries` pipeline. `assert_ir_select`
// pins that `expr_parser.parse_stmt` produced a structured Stmt
// (not UnstructuredStmt), guaranteeing the IR path is exercised
// rather than the token fallback.
// ============================================================

pub fn ir_cte_virtual_table_resolves_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetCteIds :many
WITH cte AS (SELECT id FROM authors) SELECT id FROM cte;"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file("cte.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  query.result_columns
  |> should.equal([
    model.ScalarResult(model.ResultColumn(
      name: "id",
      scalar_type: model.IntType,
      nullable: False,
      source_table: Some("cte"),
    )),
  ])
}

pub fn ir_values_virtual_table_infers_param_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetValuesRows :many
SELECT n FROM (VALUES (1), (2)) AS v(n) WHERE n > $1;"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file("values.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  // Result column `n` resolves through the VALUES virtual table as IntType.
  let assert [model.ScalarResult(col)] = query.result_columns
  col.name |> should.equal("n")
  col.scalar_type |> should.equal(model.IntType)
  // The $1 placeholder compared against `n` must infer IntType too.
  let assert [param] = query.params
  param.index |> should.equal(1)
  param.field_name |> should.equal("n")
  param.scalar_type |> should.equal(model.IntType)
}

pub fn ir_derived_table_virtual_resolves_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: GetDerivedIds :many
SELECT t.id FROM (SELECT id FROM authors) AS t;"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file("derived.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  // The column resolves through the derived-table alias `t`, whose
  // columns are inferred from the subquery body.
  let assert [model.ScalarResult(col)] = query.result_columns
  col.name |> should.equal("id")
  col.scalar_type |> should.equal(model.IntType)
}

// --- BLOB / CAST(? AS <type>) inference (#477) ---
//
// SQLite uses `BLOB` for byte columns and `CAST(? AS BLOB)` as the
// dialect-native explicit-type override. The analyser must:
//
//   1. Infer parameter types from BLOB columns just like it does
//      for INTEGER / TEXT — the storage class maps cleanly to
//      sqlode's `BytesType` / runtime `Bytes`.
//   2. Treat `CAST(? AS <type>)` in a VALUES slot as a placeholder
//      that consumes a parameter position. Previously the
//      `infer_insert_params` walker only matched a bare
//      `[Placeholder]` token and silently dropped CAST-wrapped
//      placeholders, which shifted every subsequent parameter's
//      column-mapping by one and surfaced as "could not infer
//      type" on a column the user never touched.

fn blob_catalog() -> model.Catalog {
  let schema =
    "CREATE TABLE blobs (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sha256 BLOB NOT NULL UNIQUE,
      size INTEGER NOT NULL,
      mime_type TEXT NOT NULL,
      body BLOB NOT NULL
    );"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("inline_schema.sql", schema)],
      model.PostgreSQL,
    )
  catalog
}

fn analyze_blob_query(sql: String) -> model.AnalyzedQuery {
  let naming_ctx = naming.new()
  let catalog = blob_catalog()
  let assert Ok(queries) =
    query_parser.parse_file("inline.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  query
}

pub fn insert_into_blob_columns_infers_bytes_test() {
  let sql =
    "-- name: InsertBlob :exec\nINSERT INTO blobs (sha256, size, mime_type, body) VALUES (?, ?, ?, ?);"
  let query = analyze_blob_query(sql)
  let assert [sha256_param, size_param, mime_param, body_param] = query.params
  sha256_param.scalar_type |> should.equal(model.BytesType)
  size_param.scalar_type |> should.equal(model.IntType)
  mime_param.scalar_type |> should.equal(model.StringType)
  body_param.scalar_type |> should.equal(model.BytesType)
}

pub fn select_where_blob_column_infers_bytes_test() {
  let sql =
    "-- name: FindBlobBySha :one\nSELECT id, sha256, size FROM blobs WHERE sha256 = ?;"
  let query = analyze_blob_query(sql)
  let assert [sha_param] = query.params
  sha_param.scalar_type |> should.equal(model.BytesType)
}

pub fn insert_with_cast_blob_placeholder_infers_bytes_test() {
  // `CAST(? AS BLOB)` must be recognised as a placeholder slot so
  // the column-to-parameter mapping stays aligned. Before the fix
  // the CAST-wrapped slots were silently skipped, shifting every
  // subsequent column by one.
  let sql =
    "-- name: InsertBlobCast :exec\nINSERT INTO blobs (sha256, size, mime_type, body) VALUES (CAST(? AS BLOB), ?, ?, CAST(? AS BLOB));"
  let query = analyze_blob_query(sql)
  let assert [sha_param, size_param, mime_param, body_param] = query.params
  sha_param.scalar_type |> should.equal(model.BytesType)
  size_param.scalar_type |> should.equal(model.IntType)
  mime_param.scalar_type |> should.equal(model.StringType)
  body_param.scalar_type |> should.equal(model.BytesType)
}

// --- INSERT OR <conflict-action> (#478) ---
//
// SQLite's `INSERT OR REPLACE / ROLLBACK / ABORT / FAIL / IGNORE
// INTO ...` syntax must analyse identically to a plain INSERT —
// the conflict-action qualifier doesn't change column / parameter
// positions. Previously the analyser only matched the bare
// `INSERT INTO` shape and surfaced "could not infer type" for
// every parameter when the qualifier was present.

fn insert_or_action_catalog() -> model.Catalog {
  let schema =
    "CREATE TABLE tags (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      blob_id INTEGER NOT NULL,
      tag TEXT NOT NULL
    );"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("inline_schema.sql", schema)],
      model.PostgreSQL,
    )
  catalog
}

fn analyze_insert_or_query(sql: String) -> model.AnalyzedQuery {
  let naming_ctx = naming.new()
  let catalog = insert_or_action_catalog()
  let assert Ok(queries) =
    query_parser.parse_file("inline.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  query
}

pub fn insert_or_ignore_infers_params_test() {
  let sql =
    "-- name: InsertTag :exec\nINSERT OR IGNORE INTO tags (blob_id, tag) VALUES (?, ?);"
  let query = analyze_insert_or_query(sql)
  let assert [blob_id_param, tag_param] = query.params
  blob_id_param.scalar_type |> should.equal(model.IntType)
  tag_param.scalar_type |> should.equal(model.StringType)
}

pub fn insert_or_replace_infers_params_test() {
  let sql =
    "-- name: ReplaceTag :exec\nINSERT OR REPLACE INTO tags (blob_id, tag) VALUES (?, ?);"
  let query = analyze_insert_or_query(sql)
  let assert [blob_id_param, tag_param] = query.params
  blob_id_param.scalar_type |> should.equal(model.IntType)
  tag_param.scalar_type |> should.equal(model.StringType)
}

pub fn insert_or_abort_infers_params_test() {
  let sql =
    "-- name: AbortTag :exec\nINSERT OR ABORT INTO tags (blob_id, tag) VALUES (?, ?);"
  let query = analyze_insert_or_query(sql)
  let assert [blob_id_param, tag_param] = query.params
  blob_id_param.scalar_type |> should.equal(model.IntType)
  tag_param.scalar_type |> should.equal(model.StringType)
}

pub fn insert_or_fail_infers_params_test() {
  let sql =
    "-- name: FailTag :exec\nINSERT OR FAIL INTO tags (blob_id, tag) VALUES (?, ?);"
  let query = analyze_insert_or_query(sql)
  let assert [blob_id_param, tag_param] = query.params
  blob_id_param.scalar_type |> should.equal(model.IntType)
  tag_param.scalar_type |> should.equal(model.StringType)
}

pub fn insert_or_rollback_infers_params_test() {
  let sql =
    "-- name: RollbackTag :exec\nINSERT OR ROLLBACK INTO tags (blob_id, tag) VALUES (?, ?);"
  let query = analyze_insert_or_query(sql)
  let assert [blob_id_param, tag_param] = query.params
  blob_id_param.scalar_type |> should.equal(model.IntType)
  tag_param.scalar_type |> should.equal(model.StringType)
}

// --- Column named `type` (#479) ---
//
// `type` is not a SQL reserved keyword in any of the three engines
// sqlode supports, so a SELECT that returns a column literally
// named `type` must analyse cleanly. Previously the lexer reserved
// `type` as a Keyword token, which the column inferencer could not
// recognise as a column reference and surfaced as
// `unsupported expression "type"`.

pub fn column_named_type_resolves_in_select_test() {
  let naming_ctx = naming.new()
  let schema =
    "CREATE TABLE blobs (
      id INTEGER PRIMARY KEY,
      size INTEGER NOT NULL,
      type TEXT NOT NULL,
      created_at TEXT NOT NULL
    );"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("inline_schema.sql", schema)],
      model.PostgreSQL,
    )

  let sql =
    "-- name: GetBlobById :one\nSELECT id, size, type, created_at FROM blobs WHERE id = ?;"
  let assert Ok(queries) =
    query_parser.parse_file("inline_query.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)

  let assert [query] = analyzed
  // The column literally named `type` must surface as a result
  // column with scalar type String (TEXT NOT NULL).
  let type_col_present =
    list.any(query.result_columns, fn(item) {
      case item {
        model.ScalarResult(col) ->
          col.name == "type" && col.scalar_type == model.StringType
        model.EmbeddedResult(_) -> False
      }
    })
  type_col_present |> should.be_true()
}

pub fn column_named_type_in_create_table_parses_test() {
  // Schema parser must accept `type` as a column name in
  // CREATE TABLE — the type-name slot is populated by `TEXT`,
  // `type` is just the identifier in column position.
  let schema =
    "CREATE TABLE blobs (id INTEGER PRIMARY KEY, type TEXT NOT NULL);"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("inline_schema.sql", schema)],
      model.PostgreSQL,
    )

  let assert [table] = catalog.tables
  table.name |> should.equal("blobs")
  let assert [_id, type_col] = table.columns
  type_col.name |> should.equal("type")
}

pub fn create_type_enum_still_parses_test() {
  // Regression guard: removing `type` from the keyword list must
  // NOT break PostgreSQL's `CREATE TYPE name AS ENUM (...)`. The
  // schema parser uses a case-insensitive Ident match for the
  // `TYPE` slot.
  let schema = "CREATE TYPE status AS ENUM ('active', 'inactive');"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("inline_schema.sql", schema)],
      model.PostgreSQL,
    )

  let assert [enum_def] = catalog.enums
  enum_def.name |> should.equal("status")
  enum_def.values |> should.equal(["active", "inactive"])
}

pub fn ir_table_alias_resolves_qualified_column_test() {
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql = "-- name: GetAliasedIds :many\nSELECT a.id FROM authors AS a;"
  assert_ir_select(sql)
  let assert Ok(queries) =
    query_parser.parse_file("alias.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  // `a.id` must resolve via the `authors AS a` alias back to `authors`.
  let assert [model.ScalarResult(col)] = query.result_columns
  col.name |> should.equal("id")
  col.scalar_type |> should.equal(model.IntType)
}

// ============================================================
// Issue #501: CAST in UPDATE SET clause type inference
// ============================================================

pub fn update_set_cast_param_infers_type_from_column_pg_test() {
  // Form 3: SET col = CAST(param AS TYPE) — column-based inference
  // should work through CAST wrapper (PostgreSQL).
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: SetName :exec\nUPDATE authors SET name = CAST($1 AS TEXT) WHERE id = $2;"
  let assert Ok(queries) =
    query_parser.parse_file("cast_set.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [name_param, id_param] = query.params
  name_param.scalar_type |> should.equal(model.StringType)
  id_param.scalar_type |> should.equal(model.IntType)
}

pub fn update_set_cast_param_infers_type_from_column_sqlite_test() {
  // Form 3: SET col = CAST(param AS TYPE) — column-based inference
  // should work through CAST wrapper (SQLite).
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: SetName :exec\nUPDATE authors SET name = CAST(sqlode.arg(new_name) AS TEXT) WHERE id = sqlode.arg(author_id);"
  let assert Ok(queries) =
    query_parser.parse_file("cast_set.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  let assert [name_param, id_param] = query.params
  name_param.scalar_type |> should.equal(model.StringType)
  id_param.scalar_type |> should.equal(model.IntType)
}

pub fn update_set_arithmetic_cast_infers_type_pg_test() {
  // Form 2: SET col = col + CAST(param AS TYPE) — the CAST provides
  // the type when column-based inference cannot (PostgreSQL).
  let naming_ctx = naming.new()
  let catalog = test_catalog()
  let sql =
    "-- name: IncrementId :exec\nUPDATE authors SET id = id + CAST($1 AS INTEGER) WHERE id = $2;"
  let assert Ok(queries) =
    query_parser.parse_file("arith_cast.sql", model.PostgreSQL, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(
      model.PostgreSQL,
      catalog,
      naming_ctx,
      queries,
    )
  let assert [query] = analyzed
  let assert [delta_param, id_param] = query.params
  delta_param.scalar_type |> should.equal(model.IntType)
  id_param.scalar_type |> should.equal(model.IntType)
}

// ============================================================
// Issue #512: nullable column in `WHERE col = ?` / `UPDATE SET col = ?`
// emits a non-nullable parameter.
// ============================================================

fn nullable_post_catalog() -> model.Catalog {
  model.Catalog(enums: [], tables: [
    model.Table(name: "posts", columns: [
      model.Column(name: "id", scalar_type: model.StringType, nullable: False),
      model.Column(
        name: "parent_id",
        scalar_type: model.StringType,
        nullable: True,
      ),
      model.Column(
        name: "tombstone_reason",
        scalar_type: model.StringType,
        nullable: True,
      ),
      model.Column(
        name: "created_at",
        scalar_type: model.IntType,
        nullable: False,
      ),
    ]),
  ])
}

/// `WHERE parent_id = ?` against a nullable column is documented in
/// the issue: `=` against `NULL` never matches by SQL semantics, so a
/// `None` argument is unreachable. The generated parameter must drop
/// the `Option` wrapper.
pub fn where_eq_against_nullable_column_emits_non_null_param_test() {
  let naming_ctx = naming.new()
  let catalog = nullable_post_catalog()
  let sql =
    "-- name: ListReplies :many\nSELECT id FROM posts WHERE parent_id = ? AND tombstone_reason IS NULL ORDER BY created_at ASC;"
  let assert Ok(queries) =
    query_parser.parse_file("repro.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  let assert [parent_id_param] = query.params

  parent_id_param.scalar_type |> should.equal(model.StringType)
  // Issue #512: WHERE col = ? cannot meaningfully take None.
  parent_id_param.nullable |> should.equal(False)
}

/// `UPDATE … SET col = ?` against a nullable column is the second
/// reproduction in the issue. The caller is supplying the new value;
/// clearing to NULL is expressed as a literal `SET col = NULL`, not
/// as a parameter.
pub fn update_set_against_nullable_column_emits_non_null_param_test() {
  let naming_ctx = naming.new()
  let catalog = nullable_post_catalog()
  let sql =
    "-- name: TombstonePost :exec\nUPDATE posts SET tombstone_reason = ? WHERE id = ? AND tombstone_reason IS NULL;"
  let assert Ok(queries) =
    query_parser.parse_file("tombstone.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  let assert [reason_param, id_param] = query.params

  reason_param.scalar_type |> should.equal(model.StringType)
  // Issue #512: SET col = ? on a nullable column drops Option.
  reason_param.nullable |> should.equal(False)

  // The id param targets a non-nullable column already; behaviour
  // unchanged.
  id_param.scalar_type |> should.equal(model.StringType)
  id_param.nullable |> should.equal(False)
}

/// INSERT VALUES (?, ?) sites still respect column nullability — a
/// caller supplying values to a nullable column may legitimately want
/// `None` to write NULL on the wire. The fix is targeted at
/// comparison-style sites only.
pub fn insert_values_into_nullable_column_keeps_option_wrapper_test() {
  let naming_ctx = naming.new()
  let catalog = nullable_post_catalog()
  let sql =
    "-- name: CreateReply :exec\nINSERT INTO posts (id, parent_id, created_at) VALUES (?, ?, ?);"
  let assert Ok(queries) =
    query_parser.parse_file("create.sql", model.SQLite, naming_ctx, sql)
  let assert Ok(analyzed) =
    query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
  let assert [query] = analyzed
  let assert [id_param, parent_id_param, created_at_param] = query.params

  id_param.nullable |> should.equal(False)
  // INSERT VALUES into a nullable column still surfaces Option(_).
  parent_id_param.nullable |> should.equal(True)
  created_at_param.nullable |> should.equal(False)
}

// ------------------------------------------------------------
// A bare `?` takes its query-wide position
// ------------------------------------------------------------

pub fn bare_placeholder_takes_query_wide_position_test() {
  // A bare `?` after a placeholder that no comparison pattern covers
  // (a CAST argument, a sqlode.slice) is still the next parameter. The
  // comparison scan used to count only the placeholders it matched, so
  // the second `?` below was read as parameter 1.
  [
    #(
      model.MySQL,
      "-- name: Q :many\nSELECT id FROM authors WHERE name = CONCAT(CAST(? AS CHAR), 'x') AND id = ?;",
      [#("param1", model.StringType), #("id", model.IntType)],
    ),
    #(
      model.SQLite,
      "-- name: Q :many\nSELECT id FROM authors WHERE name = CAST(? AS TEXT) || 'x' AND id = ?;",
      [#("param1", model.StringType), #("id", model.IntType)],
    ),
    #(
      model.MySQL,
      "-- name: Q :many\nSELECT id FROM authors WHERE id IN (sqlode.slice(ids)) AND name <> ?;",
      [#("ids", model.IntType), #("name", model.StringType)],
    ),
    #(
      model.SQLite,
      "-- name: Q :many\nSELECT id FROM authors WHERE id IN (sqlode.slice(ids)) AND name <> ?;",
      [#("ids", model.IntType), #("name", model.StringType)],
    ),
  ]
  |> list.each(fn(entry) {
    let #(engine, sql, expected) = entry
    let naming_ctx = naming.new()
    let assert Ok(queries) =
      query_parser.parse_file("q.sql", engine, naming_ctx, sql)
    let assert Ok([query]) =
      query_analyzer.analyze_queries(
        engine,
        test_catalog(),
        naming_ctx,
        queries,
      )
    query.params
    |> list.map(fn(param) { #(param.field_name, param.scalar_type) })
    |> should.equal(expected)
  })
}

// ------------------------------------------------------------
// Outer joins through a table alias
// ------------------------------------------------------------

pub fn outer_join_through_alias_keeps_nullability_test() {
  // A column of the outer side of a join is nullable whether it is
  // referenced by table name, unqualified, or through an alias. Only the
  // table name after JOIN used to be recorded, so `a.name` below came out
  // as a non-nullable String and the generated decoder failed on NULL.
  [
    #(
      "SELECT b.title, a.name FROM books b LEFT JOIN authors a ON b.author_id = a.id;",
      [#("title", False), #("name", True)],
    ),
    #(
      "SELECT b.title, a.name FROM books AS b LEFT JOIN authors AS a ON b.author_id = a.id;",
      [#("title", False), #("name", True)],
    ),
    #(
      "SELECT b.title, a.name FROM books b LEFT OUTER JOIN authors a ON b.author_id = a.id;",
      [#("title", False), #("name", True)],
    ),
    #(
      "SELECT b.title, a.name AS author_name FROM books b LEFT JOIN authors a ON b.author_id = a.id;",
      [#("title", False), #("author_name", True)],
    ),
    #(
      "SELECT b.title, a.name FROM books b FULL JOIN authors a ON b.author_id = a.id;",
      [#("title", True), #("name", True)],
    ),
  ]
  |> list.each(fn(entry) {
    let #(select, expected) = entry
    let naming_ctx = naming.new()
    let assert Ok(queries) =
      query_parser.parse_file(
        "oj.sql",
        model.PostgreSQL,
        naming_ctx,
        "-- name: Q :many\n" <> select,
      )
    let assert Ok([query]) =
      query_analyzer.analyze_queries(
        model.PostgreSQL,
        join_catalog(),
        naming_ctx,
        queries,
      )
    query.result_columns
    |> list.map(fn(item) {
      let assert model.ScalarResult(column) = item
      #(column.name, column.nullable)
    })
    |> should.equal(expected)
  })
}

// ------------------------------------------------------------
// A select column missing from the schema
// ------------------------------------------------------------

pub fn missing_select_column_reports_column_not_found_test() {
  // After a column is renamed or dropped in the schema, the queries that
  // still select it must say so, whichever way the column is written and
  // even when its name is also an SQL keyword (`name`, `status`, `value`).
  // The unqualified keyword form used to report `unsupported expression
  // "name", cannot infer result type. Use CAST ...`, which points at the
  // wrong fix.
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [
        #(
          "renamed.sql",
          "CREATE TABLE authors (id INTEGER PRIMARY KEY, full_name TEXT NOT NULL, bio2 TEXT);",
        ),
      ],
      model.PostgreSQL,
    )
  [
    #("SELECT id, name FROM authors;", "name"),
    #("SELECT a.id, a.name FROM authors a;", "name"),
    #("SELECT authors.id, authors.name FROM authors;", "name"),
    #("SELECT id, bio FROM authors;", "bio"),
    #("SELECT a.id, a.bio FROM authors a;", "bio"),
    #("SELECT id, name FROM authors WHERE id = ?;", "name"),
    #("SELECT id, bio FROM authors WHERE id = ?;", "bio"),
    #("SELECT a.id, a.name FROM authors a WHERE a.id = ?;", "name"),
  ]
  |> list.each(fn(entry) {
    let #(select, column) = entry
    let naming_ctx = naming.new()
    let assert Ok(queries) =
      query_parser.parse_file(
        "missing.sql",
        model.SQLite,
        naming_ctx,
        "-- name: Q :many\n" <> select,
      )
    let assert Error(error) =
      query_analyzer.analyze_queries(model.SQLite, catalog, naming_ctx, queries)
    let message = context.analysis_error_to_string(error, model.SQLite)
    string.contains(message, "column \"" <> column <> "\" not found")
    |> should.be_true()
    string.contains(message, "CAST") |> should.be_false()
  })
}

// ------------------------------------------------------------
// The right side of ANY / ALL / SOME is an array
// ------------------------------------------------------------

pub fn quantified_placeholder_is_an_array_test() {
  // `col = ANY($1)` compares col with each element of the array $1, so
  // $1 is a list of col's type. It used to be typed as col's scalar
  // type, and pog rejected the call at runtime with
  // UnexpectedArgumentType("_int4", ...). `col IN ($1)` binds one value
  // and stays scalar.
  [
    #(
      "SELECT id FROM authors WHERE id = ANY($1);",
      model.ArrayType(model.IntType),
    ),
    #(
      "SELECT id FROM authors WHERE name = ANY($1);",
      model.ArrayType(model.StringType),
    ),
    #(
      "SELECT id FROM authors WHERE id <> ALL($1);",
      model.ArrayType(model.IntType),
    ),
    #(
      "SELECT id FROM authors WHERE id = SOME($1);",
      model.ArrayType(model.IntType),
    ),
    #(
      "SELECT id FROM authors WHERE id = ANY($1::bigint[]);",
      model.ArrayType(model.IntType),
    ),
    #("DELETE FROM authors WHERE id = ANY($1);", model.ArrayType(model.IntType)),
    #("SELECT id FROM authors WHERE id IN ($1);", model.IntType),
  ]
  |> list.each(fn(entry) {
    let #(select, expected) = entry
    let naming_ctx = naming.new()
    let assert Ok(queries) =
      query_parser.parse_file(
        "any.sql",
        model.PostgreSQL,
        naming_ctx,
        "-- name: Q :many\n" <> select,
      )
    let assert Ok([query]) =
      query_analyzer.analyze_queries(
        model.PostgreSQL,
        test_catalog(),
        naming_ctx,
        queries,
      )
    let assert [param] = query.params
    #(select, param.scalar_type) |> should.equal(#(select, expected))
  })
}

pub fn placeholder_in_arithmetic_with_numeric_column_test() {
  // In `visits + $1` the database resolves $1 to the type of the numeric
  // operand. A non-numeric column (`created_at + $1` takes an interval)
  // leaves the parameter uninferred, so the existing cast hint applies.
  let schema =
    "CREATE TABLE accounts (
      id BIGSERIAL PRIMARY KEY,
      visits INTEGER NOT NULL,
      score DOUBLE PRECISION,
      balance NUMERIC(10, 2) NOT NULL,
      created_at TIMESTAMP NOT NULL
    );
    CREATE TABLE counters (name TEXT PRIMARY KEY, n INTEGER NOT NULL);"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("inline_schema.sql", schema)],
      model.PostgreSQL,
    )
  [
    #(
      model.PostgreSQL,
      "INSERT INTO counters (name, n) VALUES ($1, 1) ON CONFLICT (name) DO UPDATE SET n = counters.n + $2;",
      Ok([model.StringType, model.IntType]),
    ),
    #(
      model.SQLite,
      "INSERT INTO counters (name, n) VALUES (?, 1) ON CONFLICT (name) DO UPDATE SET n = n + ?;",
      Ok([model.StringType, model.IntType]),
    ),
    #(
      model.MySQL,
      "INSERT INTO counters (name, n) VALUES (?, 1) ON DUPLICATE KEY UPDATE n = n + ?;",
      Ok([model.StringType, model.IntType]),
    ),
    #(
      model.PostgreSQL,
      "SELECT id FROM accounts WHERE visits + $1 > 3;",
      Ok([model.IntType]),
    ),
    #(
      model.PostgreSQL,
      "SELECT id FROM accounts a WHERE $1 * a.score < 10;",
      Ok([model.FloatType]),
    ),
    #(
      model.PostgreSQL,
      "SELECT id FROM accounts WHERE balance - $1 >= 0;",
      Ok([model.FloatType]),
    ),
    #(
      model.PostgreSQL,
      "UPDATE accounts SET visits = visits + $1 WHERE id = $2;",
      Ok([model.IntType, model.IntType]),
    ),
    #(
      model.PostgreSQL,
      "SELECT id, visits * $1 AS weighted FROM accounts;",
      Ok([model.IntType]),
    ),
    #(
      model.SQLite,
      "UPDATE accounts SET visits = visits + ? WHERE id = ?;",
      Ok([model.IntType, model.IntType]),
    ),
    #(
      model.PostgreSQL,
      "SELECT id FROM accounts WHERE created_at + $1 > now();",
      Error(Nil),
    ),
  ]
  |> list.each(fn(entry) {
    let #(engine, sql, expected) = entry
    let naming_ctx = naming.new()
    let assert Ok(queries) =
      query_parser.parse_file(
        "arith.sql",
        engine,
        naming_ctx,
        "-- name: Q :many\n" <> sql,
      )
    let actual =
      query_analyzer.analyze_queries(engine, catalog, naming_ctx, queries)
      |> result.map(fn(analyzed) {
        let assert [query] = analyzed
        list.map(query.params, fn(p) { p.scalar_type })
      })
      |> result.replace_error(Nil)
    #(sql, actual) |> should.equal(#(sql, expected))
  })
}

pub fn placeholder_quantified_over_array_column_is_an_element_test() {
  // `$1 = ANY(tags)` asks whether the array column contains $1, so $1
  // has the element type of the column.
  let schema =
    "CREATE TABLE posts (
      id BIGSERIAL PRIMARY KEY,
      tags TEXT[] NOT NULL,
      scores INTEGER[]
    );"
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("inline_schema.sql", schema)],
      model.PostgreSQL,
    )
  [
    #("SELECT id FROM posts WHERE $1 = ANY(tags);", model.StringType),
    #("SELECT id FROM posts WHERE $1 = ANY(posts.tags);", model.StringType),
    #("SELECT id FROM posts p WHERE $1 = ANY(p.scores);", model.IntType),
    #("SELECT id FROM posts WHERE $1 <> ALL(scores);", model.IntType),
    #("SELECT id FROM posts WHERE $1::text = SOME(tags);", model.StringType),
    #("DELETE FROM posts WHERE $1 = ANY(tags);", model.StringType),
  ]
  |> list.each(fn(entry) {
    let #(select, expected) = entry
    let naming_ctx = naming.new()
    let assert Ok(queries) =
      query_parser.parse_file(
        "any.sql",
        model.PostgreSQL,
        naming_ctx,
        "-- name: Q :many\n" <> select,
      )
    let assert Ok([query]) =
      query_analyzer.analyze_queries(
        model.PostgreSQL,
        catalog,
        naming_ctx,
        queries,
      )
    let assert [param] = query.params
    #(select, param.scalar_type, param.nullable)
    |> should.equal(#(select, expected, False))
  })
}

// Every placeholder of a literal IN list takes the column's type, as a
// single placeholder always did.

fn in_list_param_types(
  engine: model.Engine,
  sql: String,
) -> List(model.ScalarType) {
  let naming_ctx = naming.new()
  let assert Ok(queries) =
    query_parser.parse_file("in_list.sql", engine, naming_ctx, sql)
  let assert Ok([query]) =
    query_analyzer.analyze_queries(engine, test_catalog(), naming_ctx, queries)
  list.map(query.params, fn(param) { param.scalar_type })
}

pub fn in_list_with_several_placeholders_takes_the_column_type_test() {
  in_list_param_types(
    model.SQLite,
    "-- name: AuthorsByIds :many
SELECT name FROM authors WHERE id IN (?, ?, ?);",
  )
  |> should.equal([model.IntType, model.IntType, model.IntType])
}

pub fn not_in_list_with_several_placeholders_takes_the_column_type_test() {
  in_list_param_types(
    model.PostgreSQL,
    "-- name: AuthorsExcept :many
SELECT name FROM authors WHERE id NOT IN ($1, $2) AND name = $3;",
  )
  |> should.equal([model.IntType, model.IntType, model.StringType])
}

pub fn in_list_mixing_literals_and_placeholders_test() {
  in_list_param_types(
    model.PostgreSQL,
    "-- name: AuthorsByName :many
SELECT id FROM authors WHERE name IN ('admin', $1, $2::text);",
  )
  |> should.equal([model.StringType, model.StringType])
}

// --- Result types follow the expression, not the alias ---

fn analyze_with_schema(engine: model.Engine, schema: String, sql: String) {
  let naming_ctx = naming.new()
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files([#("schema.sql", schema)], engine)
  let assert Ok(queries) =
    query_parser.parse_file("query.sql", engine, naming_ctx, sql)
  query_analyzer.analyze_queries(engine, catalog, naming_ctx, queries)
}

const books_schema =
  "CREATE TABLE authors (id BIGINT PRIMARY KEY, name TEXT NOT NULL, bio TEXT);
CREATE TABLE books (id BIGINT PRIMARY KEY, author_id BIGINT NOT NULL, title TEXT NOT NULL, price NUMERIC);"

fn result_types(
  engine: model.Engine,
  sql: String,
) -> List(#(String, model.ScalarType, Bool)) {
  let assert Ok([query]) = analyze_with_schema(engine, books_schema, sql)
  list.map(query.result_columns, fn(item) {
    let assert model.ScalarResult(column) = item
    #(column.name, column.scalar_type, column.nullable)
  })
}

fn param_types(engine: model.Engine, sql: String) -> List(model.ScalarType) {
  let assert Ok([query]) = analyze_with_schema(engine, books_schema, sql)
  list.map(query.params, fn(param) { param.scalar_type })
}

pub fn alias_named_like_a_column_takes_the_expression_type_test() {
  // `bio AS name` is the nullable bio, not the NOT NULL name column, and
  // `length(name) AS id` is an Int because of length, not because of id.
  result_types(
    model.PostgreSQL,
    "-- name: Shadow :many\nSELECT bio AS name, upper(name) AS id, a.bio AS title FROM authors a;",
  )
  |> should.equal([
    #("name", model.StringType, True),
    #("id", model.StringType, False),
    #("title", model.StringType, True),
  ])
}

pub fn unaliased_expression_takes_the_expression_type_test() {
  // `length(name)` used to be typed as the `name` column it mentions.
  result_types(
    model.SQLite,
    "-- name: Lengths :many\nSELECT length(name), max(id) FROM authors;",
  )
  |> list.map(fn(column) { #(column.1, column.2) })
  |> should.equal([#(model.IntType, False), #(model.IntType, True)])
}

pub fn null_propagates_through_operators_and_functions_test() {
  result_types(
    model.PostgreSQL,
    "-- name: Nulls :many\nSELECT name || bio AS a, name || '-' AS b, upper(bio) AS c, length(bio) AS d, bio = 'x' AS e, name = 'x' AS f, bio LIKE 'x%' AS g, CAST(id AS TEXT) AS h, CAST(bio AS TEXT) AS i FROM authors;",
  )
  |> list.map(fn(column) { #(column.0, column.2) })
  |> should.equal([
    #("a", True),
    #("b", False),
    #("c", True),
    #("d", True),
    #("e", True),
    #("f", False),
    #("g", True),
    #("h", False),
    #("i", True),
  ])
}

pub fn ifnull_is_not_null_with_a_non_null_fallback_test() {
  result_types(
    model.SQLite,
    "-- name: Fallback :many\nSELECT IFNULL(bio, 'none') AS a, IFNULL(bio, bio) AS b FROM authors;",
  )
  |> list.map(fn(column) { #(column.0, column.2) })
  |> should.equal([#("a", False), #("b", True)])
}

pub fn between_distinct_from_escape_and_filter_infer_params_test() {
  param_types(
    model.PostgreSQL,
    "-- name: Ranges :many\nSELECT id FROM books WHERE price BETWEEN $1 AND $2 AND title IS DISTINCT FROM $3 AND title LIKE $4 ESCAPE '!';",
  )
  |> should.equal([
    model.FloatType,
    model.FloatType,
    model.StringType,
    model.StringType,
  ])
  param_types(
    model.SQLite,
    "-- name: Escape :many\nSELECT id FROM authors WHERE name LIKE ? ESCAPE '\\';",
  )
  |> should.equal([model.StringType])
  param_types(
    model.PostgreSQL,
    "-- name: Filtered :one\nSELECT count(*) FILTER (WHERE price > $1) AS c FROM books;",
  )
  |> should.equal([model.FloatType])
}

pub fn distinct_on_reads_the_columns_after_it_test() {
  result_types(
    model.PostgreSQL,
    "-- name: Latest :many\nSELECT DISTINCT ON (author_id) author_id, title FROM books ORDER BY author_id, id DESC;",
  )
  |> should.equal([
    #("author_id", model.IntType, False),
    #("title", model.StringType, False),
  ])
}

pub fn postgresql_jsonb_question_mark_is_an_operator_test() {
  let assert Ok([query]) =
    analyze_with_schema(
      model.PostgreSQL,
      "CREATE TABLE docs (id BIGINT PRIMARY KEY, meta JSONB);",
      "-- name: Admins :many\nSELECT id, meta ? 'admin' AS is_admin FROM docs WHERE meta ? 'admin' AND id = $1;",
    )
  list.map(query.params, fn(param) { param.scalar_type })
  |> should.equal([model.IntType])
  string.contains(query.base.sql, "meta ? 'admin'") |> should.be_true
}

pub fn casts_keep_the_operand_nullability_inside_expressions_test() {
  // A cast of a NOT NULL column stays NOT NULL inside `||` and
  // comparisons, and a cast parameter can be NULL.
  result_types(
    model.PostgreSQL,
    "-- name: Casts :many\nSELECT id::text || '-' AS a, upper(CAST(id AS TEXT)) AS b, id::text = 'x' AS c, CAST(bio AS TEXT) || '' AS d FROM authors;",
  )
  |> list.map(fn(column) { #(column.0, column.2) })
  |> should.equal([#("a", False), #("b", False), #("c", False), #("d", True)])
  result_types(
    model.PostgreSQL,
    "-- name: Echo :one\nSELECT $1::int AS echo FROM authors WHERE id = $2;",
  )
  |> list.map(fn(column) { #(column.0, column.2) })
  |> should.equal([#("echo", True)])
}

pub fn ifnull_keeps_the_first_argument_type_test() {
  // IFNULL used to be typed from its first argument when the fallback
  // has another type, and must keep generating.
  result_types(
    model.SQLite,
    "-- name: Seen :many\nSELECT IFNULL(id, 'n/a') AS a FROM authors;",
  )
  |> should.equal([#("a", model.IntType, False)])
}

pub fn between_walks_a_bound_that_is_not_a_parameter_test() {
  param_types(
    model.PostgreSQL,
    "-- name: Upto :many\nSELECT id FROM books WHERE price BETWEEN $1 AND (SELECT max(price) FROM books WHERE author_id = $2);",
  )
  |> should.equal([model.FloatType, model.IntType])
}

pub fn uppercase_left_join_alias_keeps_its_nullability_test() {
  result_types(
    model.PostgreSQL,
    "-- name: Titles :many\nSELECT B.title FROM authors a LEFT JOIN books B ON B.author_id = a.id;",
  )
  |> should.equal([#("title", model.StringType, True)])
}

const items_schema =
  "CREATE TABLE items (id INT NOT NULL, name TEXT, label TEXT NOT NULL, price FLOAT NOT NULL, amount FLOAT, meta JSON NOT NULL);"

/// The type and nullability of `SELECT <expression> FROM items`.
fn expression_type(
  engine: model.Engine,
  expression: String,
) -> Result(#(model.ScalarType, Bool), context.AnalysisError) {
  let sql = "-- name: Q :many\nSELECT " <> expression <> " AS x FROM items;"
  use queries <- result.map(analyze_with_schema(engine, items_schema, sql))
  let assert [query] = queries
  let assert [model.ScalarResult(column)] = query.result_columns
  #(column.scalar_type, column.nullable)
}

fn assert_expression_types(
  engine: model.Engine,
  cases: List(#(String, model.ScalarType, Bool)),
) -> Nil {
  use #(expression, scalar_type, nullable) <- list.each(cases)
  #(expression, expression_type(engine, expression))
  |> should.equal(#(expression, Ok(#(scalar_type, nullable))))
}

/// `COLLATE` is not in the expression grammar, so these items are typed
/// from their tokens instead of the parsed expression.
pub fn function_types_without_a_parsed_expression_test() {
  assert_expression_types(model.SQLite, [
    #("count(*) COLLATE nocase", model.IntType, False),
    #("sum(price) COLLATE nocase", model.FloatType, True),
    #("sum(1) COLLATE nocase", model.IntType, True),
    #("avg(price) COLLATE nocase", model.FloatType, True),
    #("rank() COLLATE nocase", model.IntType, False),
    #("percent_rank() COLLATE nocase", model.FloatType, False),
    #("lag(price) COLLATE nocase", model.FloatType, True),
    #("nullif(price, 0) COLLATE nocase", model.FloatType, True),
    #("coalesce(price, 0) COLLATE nocase", model.FloatType, False),
    #("coalesce(lower(name), 'x') COLLATE nocase", model.StringType, False),
    #("abs(price) COLLATE nocase", model.FloatType, False),
    #("lower(name) COLLATE nocase", model.StringType, True),
    #("lower('X') COLLATE nocase", model.StringType, False),
    #("replace(label, 'a', 'b') COLLATE nocase", model.StringType, False),
    #("cast(id AS TEXT) COLLATE nocase", model.StringType, True),
    #("exists(SELECT 1) COLLATE nocase", model.BoolType, False),
    #("localtimestamp", model.DateTimeType, False),
  ])
}

pub fn operator_types_without_a_parsed_expression_test() {
  assert_expression_types(model.SQLite, [
    #("id > 1 COLLATE nocase", model.BoolType, False),
    #("label || 'x' COLLATE nocase", model.StringType, False),
    #("meta -> 'a' COLLATE nocase", model.JsonType, True),
    #("meta ->> 'a' COLLATE nocase", model.StringType, True),
    #("label LIKE 'a' COLLATE nocase", model.BoolType, False),
    #("label IN ('a') COLLATE nocase", model.BoolType, False),
    #("label IS NULL COLLATE nocase", model.BoolType, False),
    #("label BETWEEN 'a' AND 'b' COLLATE nocase", model.BoolType, False),
  ])
  // No operator and no known function: the keyword alone says nothing.
  expression_type(model.SQLite, "unknown_fn(price) COLLATE nocase")
  |> should.be_error
}

/// An unknown function inside an argument keeps the parsed expression
/// from being typed, while the first argument of `coalesce` types it.
pub fn arithmetic_types_without_a_parsed_expression_test() {
  assert_expression_types(model.SQLite, [
    #("2 + coalesce(id, unknown_fn(1))", model.IntType, False),
    #("1.5 + coalesce(id, unknown_fn(1))", model.FloatType, False),
    #("1.5 - coalesce(id, unknown_fn(1))", model.FloatType, False),
    #("1.5 * coalesce(id, unknown_fn(1))", model.FloatType, False),
    #("1.5 / coalesce(id, unknown_fn(1))", model.FloatType, False),
    #("amount + coalesce(id, unknown_fn(1))", model.FloatType, True),
    #("(1.5 + id) * coalesce(id, unknown_fn(1))", model.FloatType, False),
    #(
      "id + (1 - 2) * coalesce(id, unknown_fn(1)) / 1.5",
      model.FloatType,
      False,
    ),
    #(
      "CASE WHEN id = 1 THEN coalesce(price, unknown_fn(1)) ELSE 2 END",
      model.FloatType,
      False,
    ),
    #(
      "CASE WHEN (id = 1) THEN coalesce(price, unknown_fn(1)) END",
      model.FloatType,
      True,
    ),
    #(
      "CASE WHEN id = 1 THEN CASE WHEN id = 2 THEN 1 ELSE 2 END ELSE coalesce(id, unknown_fn(1)) END",
      model.IntType,
      False,
    ),
  ])
}

pub fn parsed_expression_types_test() {
  assert_expression_types(model.PostgreSQL, [
    #("ARRAY[1]", model.ArrayType(model.IntType), False),
    #("random()", model.FloatType, False),
    #("abs(unknown_fn(1))", model.FloatType, False),
    #("unknown_fn(id) OVER (ORDER BY id)", model.IntType, False),
    #("CASE WHEN id = 1 THEN 'a' ELSE 'b' END", model.StringType, False),
    #("1e5", model.FloatType, False),
    #("ifnull(amount, price)", model.FloatType, False),
    #("ifnull(amount, NULL)", model.FloatType, True),
    #("name || label", model.StringType, True),
    #("label || label", model.StringType, False),
    #("(SELECT 1)", model.IntType, True),
  ])
  expression_type(model.PostgreSQL, "CASE WHEN id = 1 THEN 'a' ELSE 1 END")
  |> should.be_error
}

pub fn values_literals_keep_their_nullability_test() {
  let assert Ok([query]) =
    analyze_with_schema(
      model.PostgreSQL,
      items_schema,
      "-- name: Q :many
SELECT * FROM (VALUES (1, -2, +1.5, 'a', TRUE, NULL)) AS v(a, b, c, d, e, f);",
    )
  query.result_columns
  |> list.map(fn(item) {
    let assert model.ScalarResult(column) = item
    #(column.scalar_type, column.nullable)
  })
  |> should.equal([
    #(model.IntType, False),
    #(model.IntType, False),
    #(model.FloatType, False),
    #(model.StringType, False),
    #(model.BoolType, False),
    #(model.StringType, True),
  ])
}

/// The parentheses of the first branch must not hide the `UNION`.
pub fn compound_mismatch_after_a_function_call_test() {
  analyze_with_schema(
    model.PostgreSQL,
    items_schema,
    "-- name: Q :many\nSELECT max(id) FROM items UNION SELECT 1, 2;",
  )
  |> should.equal(
    Error(context.CompoundColumnCountMismatch(
      query_name: "Q",
      first_count: 1,
      branch_count: 2,
    )),
  )
}

/// Only `sqlode.embed(...)` is the macro: another function of that name
/// is an expression.
pub fn embed_of_another_schema_is_not_the_macro_test() {
  let error =
    analyze_with_schema(
      model.PostgreSQL,
      items_schema,
      "-- name: Q :many\nSELECT other.embed(id) FROM items;",
    )
  let assert Error(context.UnsupportedExpression(query_name: "Q", ..)) = error
  Nil
}

pub fn upsert_operators_type_their_placeholder_test() {
  use operator <- list.each(["+", "-", "*", "/", "%"])
  param_types_in(model.PostgreSQL, "-- name: Q :exec
INSERT INTO items (id, label, price, meta) VALUES (1, 'a', 1.5, '{}')
ON CONFLICT (id) DO UPDATE SET price = items.price " <> operator <> " $1;")
  |> should.equal([model.FloatType])
}

pub fn insert_select_like_types_its_placeholder_test() {
  use operator <- list.each(["LIKE", "ILIKE", "=", "<"])
  param_types_in(model.PostgreSQL, "-- name: Q :exec
INSERT INTO items (label) SELECT name FROM items WHERE label " <> operator <> " $1;")
  |> should.equal([model.StringType])
}

fn param_types_in(engine: model.Engine, sql: String) -> List(model.ScalarType) {
  let assert Ok([query]) = analyze_with_schema(engine, items_schema, sql)
  list.map(query.params, fn(param) { param.scalar_type })
}

// ------------------------------------------------------------
// Flags of the parsed statement
// ------------------------------------------------------------

fn parse(sql: String) -> query_ir.Stmt {
  lexer.tokenize(sql, model.PostgreSQL)
  |> expr_parser.parse_stmt(model.PostgreSQL)
}

pub fn select_quantifier_is_parsed_test() {
  use #(quantifier, expected) <- list.each([
    #("", False),
    #("ALL", False),
    #("DISTINCT", True),
    #("DISTINCT ON (id)", True),
  ])
  let assert query_ir.SelectStmt(core:, ..) =
    parse("SELECT " <> quantifier <> " id FROM items")
  core.distinct |> should.equal(expected)
  core.select_items
  |> should.equal([
    query_ir.ExprItem(query_ir.ColumnRef(table: None, name: "id"), alias: None),
  ])
}

pub fn recursive_with_marks_its_ctes_test() {
  let recursive = fn(sql) {
    let assert query_ir.SelectStmt(ctes:, ..) = parse(sql)
    list.map(ctes, fn(cte) { cte.recursive })
  }
  recursive("WITH a AS (SELECT 1), b AS (SELECT 2) SELECT * FROM a, b")
  |> should.equal([False, False])
  recursive("WITH RECURSIVE a AS (SELECT 1) SELECT * FROM a")
  |> should.equal([True])
}

pub fn predicates_keep_their_negation_test() {
  let negated = fn(predicate) {
    let assert query_ir.SelectStmt(core:, ..) =
      parse("SELECT id FROM items WHERE " <> predicate)
    case core.where_ {
      Some(query_ir.IsCheck(negated:, ..))
      | Some(query_ir.InExpr(negated:, ..))
      | Some(query_ir.Between(negated:, ..))
      | Some(query_ir.LikeExpr(negated:, ..))
      | Some(query_ir.Exists(negated:, ..)) -> Ok(negated)
      other -> Error(other)
    }
  }
  list.each(
    [
      #("name IS", " NULL"),
      #("name IS", " TRUE"),
      #("name IS", " FALSE"),
      #("name IS", " UNKNOWN"),
      #("name IS", " DISTINCT FROM label"),
    ],
    fn(predicate) {
      negated(predicate.0 <> predicate.1) |> should.equal(Ok(False))
      negated(predicate.0 <> " NOT" <> predicate.1) |> should.equal(Ok(True))
    },
  )
  list.each(
    ["IN (1, 2)", "BETWEEN 1 AND 2", "LIKE 'a'", "ILIKE 'a'"],
    fn(predicate) {
      negated("name " <> predicate) |> should.equal(Ok(False))
      negated("name NOT " <> predicate) |> should.equal(Ok(True))
    },
  )
  negated("EXISTS (SELECT 1)") |> should.equal(Ok(False))
}

pub fn order_keys_and_set_operators_are_parsed_test() {
  let keys = fn(order) {
    let assert query_ir.SelectStmt(core:, ..) =
      parse("SELECT id FROM items ORDER BY " <> order)
    list.map(core.order_by, fn(key) { #(key.descending, key.nulls) })
  }
  keys("id, id ASC, id DESC NULLS LAST, id NULLS FIRST")
  |> should.equal([
    #(False, None),
    #(False, None),
    #(True, Some(query_ir.NullsLast)),
    #(False, Some(query_ir.NullsFirst)),
  ])
  use #(operator, kind, all) <- list.each([
    #("UNION", query_ir.Union, False),
    #("UNION ALL", query_ir.Union, True),
    #("INTERSECT", query_ir.Intersect, False),
    #("EXCEPT", query_ir.Except, False),
  ])
  let assert query_ir.SelectStmt(core:, ..) =
    parse("SELECT 1 " <> operator <> " SELECT 2")
  let assert Some(set_op) = core.set_op
  #(set_op.kind, set_op.all) |> should.equal(#(kind, all))
}

pub fn joins_are_parsed_test() {
  use #(join, kind, lateral) <- list.each([
    #("JOIN b", query_ir.InnerJoin, False),
    #("INNER JOIN b", query_ir.InnerJoin, False),
    #("CROSS JOIN b", query_ir.CrossJoin, False),
    #("LEFT JOIN b", query_ir.LeftJoin, False),
    #("LEFT OUTER JOIN b", query_ir.LeftJoin, False),
    #("RIGHT JOIN b", query_ir.RightJoin, False),
    #("RIGHT OUTER JOIN b", query_ir.RightJoin, False),
    #("FULL JOIN b", query_ir.FullJoin, False),
    #("FULL OUTER JOIN b", query_ir.FullJoin, False),
    #("JOIN LATERAL (SELECT 1) b", query_ir.InnerJoin, True),
    #("LEFT JOIN LATERAL (SELECT 1) b", query_ir.LeftJoin, True),
    #("LEFT OUTER JOIN LATERAL (SELECT 1) b", query_ir.LeftJoin, True),
  ])
  let assert query_ir.SelectStmt(core:, ..) = parse("SELECT 1 FROM a " <> join)
  let assert [from] = core.from
  let assert query_ir.FromJoin(kind: actual_kind, lateral: actual_lateral, ..) =
    from
  #(join, actual_kind, actual_lateral) |> should.equal(#(join, kind, lateral))
}

pub fn structure_tokens_reads_every_join_test() {
  use qualifier <- list.each([
    "", "INNER", "CROSS", "LEFT", "RIGHT", "FULL", "NATURAL", "LEFT OUTER",
    "RIGHT OUTER", "FULL OUTER", "NATURAL INNER", "NATURAL CROSS",
    "NATURAL LEFT", "NATURAL RIGHT", "NATURAL FULL", "NATURAL LEFT OUTER",
  ])
  let joins = fn(rest) {
    let assert query_ir.SelectStatement(joins:, ..) =
      token_utils.structure_tokens(lexer.tokenize(
        "SELECT 1 FROM a " <> qualifier <> " JOIN b" <> rest,
        model.PostgreSQL,
      ))
    joins
  }
  joins(" ON a.id = b.id WHERE a.id = 1")
  |> should.equal([query_ir.JoinClause(table_name: "b", alias: None)])
  joins(" x ON a.id = x.id JOIN c ON c.id = x.id")
  |> should.equal([
    query_ir.JoinClause(table_name: "b", alias: Some("x")),
    query_ir.JoinClause(table_name: "c", alias: None),
  ])
}

/// The type and nullability of the only result column of `select` over
/// `t`, whose columns `key` and `action` are named like SQL keywords.
fn result_type(
  select: String,
) -> Result(#(model.ScalarType, Bool), context.AnalysisError) {
  let naming_ctx = naming.new()
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [
        #(
          "s.sql",
          "CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, key INTEGER NOT NULL, action REAL);",
        ),
      ],
      model.PostgreSQL,
    )
  let assert Ok(queries) =
    query_parser.parse_file(
      "q.sql",
      model.PostgreSQL,
      naming_ctx,
      "-- name: Q :many\n" <> select <> " FROM t;",
    )
  use analyzed <- result.map(query_analyzer.analyze_queries(
    model.PostgreSQL,
    catalog,
    naming_ctx,
    queries,
  ))
  let assert [
    model.AnalyzedQuery(
      result_columns: [
        model.ScalarResult(model.ResultColumn(scalar_type:, nullable:, ..)),
      ],
      ..,
    ),
  ] = analyzed
  #(scalar_type, nullable)
}

// `generate` never returned for these: an operand that starts with a sign
// was split into itself and inferred again.
pub fn sign_before_untypable_operand_is_rejected_test() {
  use #(expression, reported) <- list.each([
    #("-my_fn(id)", "my_fn(id)"),
    #("+my_fn(id)", "my_fn(id)"),
    #("- - my_fn(id)", "my_fn(id)"),
    #("-(my_fn(id))", "(my_fn(id))"),
    #("-app.my_fn(id)", "app.my_fn(id)"),
    #("-my_fn(id) + 1", "my_fn(id)"),
    #("2 - -my_fn(id)", "my_fn(id)"),
    #("coalesce(-my_fn(id), 0)", "my_fn(id)"),
    #("CASE WHEN id = 1 THEN -my_fn(id) ELSE 2 END", "my_fn(id)"),
    #("-id::mytype", "id :: mytype"),
    #("-NULL", "- null"),
    #("id % -my_fn(id)", "id % - my_fn(id)"),
    #("id & -id", "id & - id"),
    #("ARRAY[-my_fn(id)]", "array[- my_fn(id) ]"),
  ])
  #(expression, result_type("SELECT " <> expression <> " AS x"))
  |> should.equal(#(
    expression,
    Error(context.UnsupportedExpression(query_name: "Q", expression: reported)),
  ))
}

pub fn sign_before_missing_column_reports_the_column_test() {
  result_type("SELECT -missing AS x")
  |> should.equal(
    Error(context.ColumnNotFound(
      query_name: "Q",
      table_name: "t",
      column_name: "missing",
    )),
  )
}

// A column named like a keyword is an operand of the arithmetic, so the
// sign after it is not a prefix.
pub fn arithmetic_on_keyword_named_column_test() {
  use #(expression, scalar_type, nullable) <- list.each([
    #("key + 1", model.IntType, False),
    #("key - 1", model.IntType, False),
    #("key * 2", model.IntType, False),
    #("1 - key", model.IntType, False),
    #("-key", model.IntType, False),
    #("+ -key", model.IntType, False),
    #("t.key - 1", model.IntType, False),
    #("-t.key", model.IntType, False),
    #("action - 1", model.FloatType, True),
    #("key - -action", model.FloatType, True),
    #("NULL - key", model.IntType, True),
    #("max(action)", model.FloatType, True),
    #("pg_catalog.max(action)", model.FloatType, True),
  ])
  #(expression, result_type("SELECT " <> expression <> " AS x"))
  |> should.equal(#(expression, Ok(#(scalar_type, nullable))))
}

/// The parameters and result columns of `sql` over `t`.
fn analyze_over_t(
  sql: String,
) -> Result(
  #(List(#(String, model.ScalarType)), List(#(model.ScalarType, Bool))),
  context.AnalysisError,
) {
  let naming_ctx = naming.new()
  let assert Ok(#(catalog, _)) =
    schema_parser.parse_files(
      [#("s.sql", "CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT);")],
      model.PostgreSQL,
    )
  let assert Ok(queries) =
    query_parser.parse_file(
      "q.sql",
      model.PostgreSQL,
      naming_ctx,
      "-- name: Q :many\n" <> sql <> ";",
    )
  use analyzed <- result.map(query_analyzer.analyze_queries(
    model.PostgreSQL,
    catalog,
    naming_ctx,
    queries,
  ))
  let assert [query] = analyzed
  #(
    list.map(query.params, fn(p) { #(p.field_name, p.scalar_type) }),
    list.filter_map(query.result_columns, fn(item) {
      case item {
        model.ScalarResult(column) -> Ok(#(column.scalar_type, column.nullable))
        model.EmbeddedResult(..) -> Error(Nil)
      }
    }),
  )
}

// The arguments of a schema-qualified call used to run on to the end of
// the expression, so whatever followed the call was lost.
pub fn schema_qualified_call_ends_at_its_parenthesis_test() {
  let parse = fn(sql) {
    expr_parser.parse_expr(
      lexer.tokenize(sql, model.PostgreSQL),
      model.PostgreSQL,
    )
  }
  let assert query_ir.Binary(
    op: "=",
    left: query_ir.Func(schema: Some("app"), name: "f", args:, ..),
    right: query_ir.NumberLit(value: "1"),
  ) = parse("app.f(id, name) = 1")
  args
  |> should.equal([
    query_ir.FuncArg(query_ir.ColumnRef(None, "id")),
    query_ir.FuncArg(query_ir.ColumnRef(None, "name")),
  ])
  let assert query_ir.Func(schema: Some("app"), args: [], ..) = parse("app.f()")
  let assert query_ir.Func(
    schema: Some("app"),
    distinct: True,
    filter: Some(_),
    over: Some(_),
    ..,
  ) = parse("app.f(DISTINCT id) FILTER (WHERE id = 1) OVER (ORDER BY id)")
  let assert query_ir.Func(schema: None, ..) = parse("f(id)")
  use quoted <- list.each([
    "\"app\".f(id)",
    "app.\"f\"(id)",
    "\"App\".\"F\"(id)",
  ])
  let assert query_ir.Func(schema: Some("app"), name: "f", args: [_], ..) =
    parse(quoted)
}

pub fn schema_qualified_call_in_result_column_test() {
  use #(expression, scalar_type, nullable) <- list.each([
    #("pg_catalog.length(name) || 'a'", model.StringType, True),
    #("pg_catalog.length(name) + 1", model.IntType, True),
    #("pg_catalog.count(*) > 1", model.BoolType, False),
    #("pg_catalog.length(name) IS NULL", model.BoolType, False),
    #("pg_catalog.max(id)::text", model.StringType, True),
    #("pg_catalog.length(name)", model.IntType, True),
    #("\"pg_catalog\".length(name)", model.IntType, True),
    #("pg_catalog.count(*) FILTER (WHERE id = 1)", model.IntType, False),
    #("pg_catalog.row_number() OVER (ORDER BY id)", model.IntType, False),
  ])
  #(expression, analyze_over_t("SELECT " <> expression <> " AS x FROM t"))
  |> should.equal(#(expression, Ok(#([], [#(scalar_type, nullable)]))))
}

// A parameter compared with a schema-qualified call over one column got
// the column's type, whatever the function returns.
pub fn parameter_compared_with_schema_qualified_call_test() {
  use #(predicate, params) <- list.each([
    #("pg_catalog.lower(name) = $1", [#("name", model.StringType)]),
    #("$1 = pg_catalog.lower(name)", [#("name", model.StringType)]),
    #("pg_catalog.length(name) = $1", [#("name", model.IntType)]),
    #("pg_catalog.length(name) > $1 AND id = $2", [
      #("name", model.IntType),
      #("id", model.IntType),
    ]),
    #("pg_catalog.length(name) IN ($1, $2)", [
      #("name", model.IntType),
      #("name", model.IntType),
    ]),
    #("pg_catalog.length(name) BETWEEN $1 AND $2", [
      #("name", model.IntType),
      #("name", model.IntType),
    ]),
    #("pg_catalog.length(name) = ANY($1)", [
      #("name", model.ArrayType(model.IntType)),
    ]),
    #("pg_catalog.length(name) + $1 > 3", [#("name", model.IntType)]),
    #("pg_catalog.lower(name) LIKE $1", [#("name", model.StringType)]),
    #("pg_catalog.to_date(name) = $1", [#("name", model.DateType)]),
    #("pg_catalog.abs(id) = $1", [#("id", model.IntType)]),
    // What app.slug returns is not known, so the column's type stays.
    #("app.slug(name) = $1", [#("name", model.StringType)]),
    #("app.slug(t.name) = $1 OR id = $2", [
      #("name", model.StringType),
      #("id", model.IntType),
    ]),
    #("pg_catalog.count(*) FILTER (WHERE id = $1) = 0", [#("id", model.IntType)]),
  ])
  let analyzed =
    analyze_over_t("SELECT id FROM t WHERE " <> predicate)
    |> result.map(fn(pair) { pair.0 })
  #(predicate, analyzed) |> should.equal(#(predicate, Ok(params)))
}
