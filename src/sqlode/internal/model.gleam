import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/string
import sqlode/runtime

pub type Engine {
  PostgreSQL
  MySQL
  SQLite
}

pub fn parse_engine(value: String) -> Result(Engine, String) {
  case value {
    "postgresql" -> Ok(PostgreSQL)
    "mysql" -> Ok(MySQL)
    "sqlite" -> Ok(SQLite)
    _ -> Error("must be one of: postgresql, mysql, sqlite")
  }
}

pub fn engine_to_string(engine: Engine) -> String {
  case engine {
    PostgreSQL -> "postgresql"
    MySQL -> "mysql"
    SQLite -> "sqlite"
  }
}

pub type Runtime {
  Raw
  Native
}

pub type TypeMapping {
  StringMapping
  RichMapping
  StrongMapping
}

pub fn parse_type_mapping(value: String) -> Result(TypeMapping, String) {
  case value {
    "string" -> Ok(StringMapping)
    "rich" -> Ok(RichMapping)
    "strong" -> Ok(StrongMapping)
    _ -> Error("must be one of: string, rich, strong")
  }
}

pub fn type_mapping_to_string(mapping: TypeMapping) -> String {
  case mapping {
    StringMapping -> "string"
    RichMapping -> "rich"
    StrongMapping -> "strong"
  }
}

pub fn parse_runtime(value: String) -> Result(Runtime, String) {
  case value {
    "raw" -> Ok(Raw)
    "based" ->
      Error("\"based\" is not yet supported; use \"raw\" or \"native\" instead")
    "native" -> Ok(Native)
    _ -> Error("must be one of: raw, native")
  }
}

pub fn runtime_to_string(runtime: Runtime) -> String {
  case runtime {
    Raw -> "raw"
    Native -> "native"
  }
}

/// Pair of user-provided codec function names that bridge the
/// underlying primitive value and the user's `gleam_type`. Unqualified
/// names are resolved relative to the module of the declared
/// `gleam_type` — e.g. for `gleam_type: "myapp/types.UserId"` and
/// `encode: "user_id_to_int"`, the generated code calls
/// `types.user_id_to_int(value)` (the trailing-segment module alias
/// produced by the existing `import myapp/types.{type UserId}`).
///
/// `encode` is called on the user's value before handing it to the
/// runtime parameter encoder. `decode` is composed under
/// `decode.map(...)` after the underlying primitive decoder.
///
/// Both fields are required; `parse_overrides` rejects entries that
/// specify only one half. The pair makes opaque domain types
/// (`pub opaque type UserId { UserId(Int) }`) usable from generated
/// code without relaxing their wrapper invariant.
pub type CodecHooks {
  CodecHooks(encode: String, decode: String)
}

pub type TypeOverride {
  DbTypeOverride(
    db_type: String,
    gleam_type: String,
    nullable: Option(Bool),
    /// `Some` when the user opted into the encode/decode hook path
    /// (i.e. the gleam_type is opaque or otherwise needs explicit
    /// codec functions). `None` keeps the existing transparent-alias
    /// behaviour.
    codec: Option(CodecHooks),
  )
  ColumnOverride(
    table: String,
    column: String,
    gleam_type: String,
    /// See `DbTypeOverride.codec`.
    codec: Option(CodecHooks),
  )
}

pub type ColumnRename {
  ColumnRename(table: String, column: String, rename_to: String)
}

pub type Overrides {
  Overrides(
    type_overrides: List(TypeOverride),
    column_renames: List(ColumnRename),
  )
}

pub fn empty_overrides() -> Overrides {
  Overrides(type_overrides: [], column_renames: [])
}

pub type GleamOutput {
  GleamOutput(
    out: String,
    runtime: Runtime,
    type_mapping: TypeMapping,
    emit_sql_as_comment: Bool,
    emit_exact_table_names: Bool,
    /// When True, the generated `models.gleam` includes only tables and
    /// enums that are referenced by at least one generated query
    /// (directly via `source_table`, `embed`, or via enum types on used
    /// tables / query columns / query params). Defaults to False to
    /// preserve the existing full-catalog output.
    omit_unused_models: Bool,
    /// When True, emit a copy of `sqlode/runtime` into the output
    /// directory as `runtime.gleam` and rewrite the generated module
    /// imports to point at the local copy. The target project no
    /// longer needs `sqlode` as a runtime dependency. Defaults to
    /// False so the shared-runtime path stays the default.
    vendor_runtime: Bool,
    /// When True, any schema warning from view resolution
    /// (unresolvable view columns, dropped views) is promoted to a
    /// fatal error. Defaults to True — a partially resolved view is
    /// almost always a schema/config mismatch, and letting it reach
    /// codegen produces a model that is silently out of sync with
    /// the real database. Set to False explicitly to restore the
    /// legacy warn-and-continue behaviour for legacy schemas.
    strict_views: Bool,
    /// When `Some(n)`, `sqlode verify` rejects any analysed query
    /// whose inferred parameter count exceeds `n`. `None` disables
    /// the check. Named after the sqlc setting of the same name so
    /// migrating users can port the config directly.
    query_parameter_limit: option.Option(Int),
  )
}

pub type SqlBlock {
  SqlBlock(
    name: Option(String),
    engine: Engine,
    schema: List(String),
    queries: List(String),
    gleam: GleamOutput,
    overrides: Overrides,
  )
}

pub type Config {
  Config(version: Int, sql: List(SqlBlock))
}

/// The placeholder style the generated code passes to the runtime.
pub fn placeholder_style(engine: Engine) -> runtime.PlaceholderStyle {
  case engine {
    PostgreSQL -> runtime.DollarNumbered
    MySQL -> runtime.QuestionPositional
    SQLite -> runtime.QuestionNumbered
  }
}

/// The constructor name of a placeholder style in generated code.
pub fn placeholder_style_name(style: runtime.PlaceholderStyle) -> String {
  case style {
    runtime.DollarNumbered -> "DollarNumbered"
    runtime.QuestionNumbered -> "QuestionNumbered"
    runtime.QuestionPositional -> "QuestionPositional"
  }
}

/// The `:command` written after `-- name: Query`. The batch and copy
/// forms come from sqlc: the parser reads them so generation can stop
/// with an error that names the annotation to use instead.
pub type Annotation {
  Command(runtime.QueryCommand)
  BatchOne
  BatchMany
  BatchExec
  CopyFrom
}

/// Every query annotation, in the order the docs and errors list them.
pub fn annotations() -> List(Annotation) {
  [
    Command(runtime.One),
    Command(runtime.Many),
    Command(runtime.Exec),
    Command(runtime.ExecResult),
    Command(runtime.ExecRows),
    Command(runtime.ExecLastId),
    BatchOne,
    BatchMany,
    BatchExec,
    CopyFrom,
  ]
}

/// The annotation as written after `-- name: Query`.
pub fn annotation_text(annotation: Annotation) -> String {
  case annotation {
    Command(runtime.One) -> ":one"
    Command(runtime.Many) -> ":many"
    Command(runtime.Exec) -> ":exec"
    Command(runtime.ExecResult) -> ":execresult"
    Command(runtime.ExecRows) -> ":execrows"
    Command(runtime.ExecLastId) -> ":execlastid"
    BatchOne -> ":batchone"
    BatchMany -> ":batchmany"
    BatchExec -> ":batchexec"
    CopyFrom -> ":copyfrom"
  }
}

/// The command generated code uses, or `Error(Nil)` for an annotation
/// that generation does not support.
pub fn generated_command(
  annotation: Annotation,
) -> Result(runtime.QueryCommand, Nil) {
  case annotation {
    Command(command) -> Ok(command)
    BatchOne | BatchMany | BatchExec | CopyFrom -> Error(Nil)
  }
}

/// The supported command to suggest in place of an unsupported
/// annotation, or `Error(Nil)` when the annotation is supported.
pub fn unsupported_command_alternative(
  annotation: Annotation,
) -> Result(runtime.QueryCommand, Nil) {
  case annotation {
    Command(_) -> Error(Nil)
    BatchOne -> Ok(runtime.One)
    BatchMany -> Ok(runtime.Many)
    BatchExec | CopyFrom -> Ok(runtime.Exec)
  }
}

/// Whether the query returns rows.
pub fn is_result_command(annotation: Annotation) -> Bool {
  case annotation {
    Command(runtime.One) | Command(runtime.Many) | BatchOne | BatchMany -> True
    Command(runtime.Exec)
    | Command(runtime.ExecResult)
    | Command(runtime.ExecRows)
    | Command(runtime.ExecLastId)
    | BatchExec
    | CopyFrom -> False
  }
}

pub fn parse_annotation(value: String) -> Result(Annotation, String) {
  list.find(annotations(), fn(annotation) {
    annotation_text(annotation) == value
  })
  |> result.replace_error(
    "must be one of: "
    <> string.join(list.map(annotations(), annotation_text), ", "),
  )
}

/// The `runtime.QueryCommand` variant name generated code refers to.
pub fn query_command_to_string(command: runtime.QueryCommand) -> String {
  case command {
    runtime.One -> "One"
    runtime.Many -> "Many"
    runtime.Exec -> "Exec"
    runtime.ExecResult -> "ExecResult"
    runtime.ExecRows -> "ExecRows"
    runtime.ExecLastId -> "ExecLastId"
  }
}

pub type Macro {
  MacroArg(index: Int, name: String)
  MacroNarg(index: Int, name: String)
  MacroSlice(index: Int, name: String)
}

pub type ParsedQuery {
  ParsedQuery(
    name: String,
    function_name: String,
    command: Annotation,
    sql: String,
    source_path: String,
    param_count: Int,
    macros: List(Macro),
  )
}

pub type ScalarType {
  IntType
  FloatType
  BoolType
  StringType
  BytesType
  DateTimeType
  DateType
  TimeType
  UuidType
  JsonType
  /// Lossless exact-numeric column (MySQL `DECIMAL(p,s)` / `NUMERIC(p,s)`).
  /// Surfaces as `String` in generated Gleam code so the precision and
  /// scale chosen at the schema level survive a round-trip without
  /// silently collapsing into a `Float`.
  DecimalType
  EnumType(name: String)
  /// MySQL `SET('a','b',...)` column. `name` references the synthetic
  /// `EnumDef` (with `kind: MySqlSet`) that lists the legal values.
  /// Codegen emits a value type plus `*_set_to_string` /
  /// `*_set_from_string` helpers so the column appears as a list of
  /// the value type rather than an opaque string.
  SetType(name: String)
  CustomType(
    name: String,
    module: option.Option(String),
    underlying: ScalarType,
    /// `Some` when the override that produced this `CustomType`
    /// declared explicit `encode` / `decode` codec hooks, as an opaque
    /// domain type needs. When `Some`, `codegen/params.gleam`
    /// pipes the user value through `encode` before the underlying
    /// runtime encoder, and `codegen/adapter.gleam` composes the
    /// decoder under `decode.map(_, decode)`. When `None`, codegen
    /// keeps the legacy transparent-alias path: the underlying
    /// primitive's encoder/decoder is called directly on the value,
    /// which only compiles when the user defined the type as a
    /// `pub type Name = Underlying` alias.
    codec: option.Option(CodecHooks),
  )
  ArrayType(element: ScalarType)
}

pub type EnumKind {
  /// PostgreSQL `CREATE TYPE name AS ENUM (...)` — declared as a
  /// standalone type in the catalog. Codegen emits a Gleam sum type
  /// plus `*_to_string` / `*_from_string` helpers.
  PostgresEnum
  /// MySQL inline `ENUM(...)` on a column. Synthesized at parse time
  /// with a name of `<table>_<column>`. Codegen treats this
  /// identically to `PostgresEnum` (sum type + helpers) — the column
  /// is typed as `EnumType(synthetic_name)`.
  MySqlEnum
  /// MySQL inline `SET(...)` on a column. Values are preserved in the
  /// catalog for future native SET support, but the column itself is
  /// typed as `StringType` (documented fallback). Codegen skips
  /// emission so there is no unreferenced sum type in the output.
  MySqlSet
}

pub type EnumDef {
  EnumDef(name: String, values: List(String), kind: EnumKind)
}

/// Parse a SQL type name into a ScalarType by normalizing the type token
/// (lowercasing, stripping modifiers and array markers, collapsing whitespace)
/// and matching the base name against a fixed table of built-ins.
///
/// Used by both schema parsing (CREATE TABLE column types) and query analysis
/// (PostgreSQL type casts like `$1::int`). Returns Error(Nil) for unrecognized
/// types so callers can surface the original text in a precise diagnostic
/// instead of guessing.
pub fn parse_sql_type(type_text: String) -> Result(ScalarType, Nil) {
  let normalized = normalize_type_text(type_text)
  case classify_normalized_base(normalized.base) {
    Ok(element_type) ->
      case normalized.is_array {
        True -> Ok(ArrayType(element_type))
        False -> Ok(element_type)
      }
    Error(Nil) -> Error(Nil)
  }
}

/// Engine-aware variant of `parse_sql_type`. Used when the column type
/// classification depends on more than the first keyword:
///
///   * MySQL `TINYINT(1)` (and only the (1) variant) is a Boolean by
///     convention; bare `TINYINT` and `TINYINT(N>1)` stay `Int`.
///   * MySQL `UNSIGNED` / `SIGNED` suffixes are noise — strip them
///     before classification so `BIGINT UNSIGNED` still resolves to
///     `Int`.
///   * MySQL `DECIMAL(p,s)` / `NUMERIC(p,s)` / `DEC(p,s)` resolve to
///     `DecimalType` (lossless `String`) instead of being silently
///     collapsed to `Float` like for other engines.
pub fn parse_sql_type_for_engine(
  type_text: String,
  engine: Engine,
) -> Result(ScalarType, Nil) {
  case engine {
    MySQL ->
      case classify_mysql_type_text(type_text) {
        Ok(t) -> Ok(t)
        Error(Nil) -> parse_sql_type(type_text)
      }
    PostgreSQL | SQLite -> parse_sql_type(type_text)
  }
}

fn classify_mysql_type_text(type_text: String) -> Result(ScalarType, Nil) {
  let lowered =
    type_text
    |> string.lowercase
    |> string.trim
  let stripped = strip_mysql_signedness(lowered)
  case detect_tinyint_one(stripped) {
    True -> Ok(BoolType)
    False ->
      case is_mysql_decimal_text(stripped) {
        True -> Ok(DecimalType)
        False -> parse_sql_type(stripped)
      }
  }
}

fn strip_mysql_signedness(text: String) -> String {
  text
  |> string.replace(" unsigned zerofill", "")
  |> string.replace(" zerofill unsigned", "")
  |> string.replace(" unsigned", "")
  |> string.replace(" signed", "")
  |> string.replace(" zerofill", "")
  |> string.trim
}

fn detect_tinyint_one(text: String) -> Bool {
  case string.split_once(text, "(") {
    Ok(#(head, rest)) ->
      case string.trim(head) == "tinyint", string.split_once(rest, ")") {
        True, Ok(#(arg, _)) -> string.trim(arg) == "1"
        _, _ -> False
      }
    Error(Nil) -> False
  }
}

fn is_mysql_decimal_text(text: String) -> Bool {
  let base = case string.split_once(text, "(") {
    Ok(#(head, _)) -> string.trim(head)
    Error(Nil) -> string.trim(text)
  }
  base == "decimal" || base == "numeric" || base == "dec" || base == "fixed"
}

/// Classify by exact compound name first (e.g. "timestamp with time zone"),
/// then fall back to the first whitespace-separated token so trailing
/// garbage from unsupported column clauses (GENERATED, PARTITION BY) does
/// not block recognition of the primary type keyword.
fn classify_normalized_base(base: String) -> Result(ScalarType, Nil) {
  case classify_builtin_type(base) {
    Ok(t) -> Ok(t)
    Error(Nil) ->
      case string.split_once(base, " ") {
        Ok(#(first_word, _)) -> classify_builtin_type(first_word)
        Error(Nil) -> Error(Nil)
      }
  }
}

type NormalizedType {
  NormalizedType(base: String, is_array: Bool)
}

fn normalize_type_text(type_text: String) -> NormalizedType {
  let lowered =
    type_text
    |> string.lowercase
    |> string.trim
  let #(without_array, is_array) = strip_array_suffix(lowered, False)
  let without_modifier = strip_modifier(without_array)
  let base =
    without_modifier
    |> collapse_whitespace
    |> string.trim
  NormalizedType(base:, is_array:)
}

fn strip_array_suffix(text: String, seen: Bool) -> #(String, Bool) {
  let trimmed = string.trim_end(text)
  case string.ends_with(trimmed, "[]") {
    True -> strip_array_suffix(string.drop_end(trimmed, 2), True)
    False ->
      case string.ends_with(trimmed, " array") {
        True -> strip_array_suffix(string.drop_end(trimmed, 6), True)
        False -> #(trimmed, seen)
      }
  }
}

fn strip_modifier(text: String) -> String {
  // Drop from the first "(" or ")" so both modifiers like "numeric(10,2)"
  // and trailing fragments from surrounding SQL (e.g. a PARTITION BY
  // clause that leaked into the column's type tokens) are discarded
  // before classification.
  let after_open = case string.split_once(text, "(") {
    Ok(#(head, _)) -> head
    Error(Nil) -> text
  }
  case string.split_once(after_open, ")") {
    Ok(#(head, _)) -> head
    Error(Nil) -> after_open
  }
}

fn collapse_whitespace(text: String) -> String {
  text
  |> string.split(" ")
  |> list.filter(fn(part) { part != "" })
  |> string.join(" ")
}

fn classify_builtin_type(base: String) -> Result(ScalarType, Nil) {
  case base {
    "int"
    | "int2"
    | "int4"
    | "int8"
    | "integer"
    | "smallint"
    | "bigint"
    | "mediumint"
    | "tinyint"
    | "serial"
    | "serial2"
    | "serial4"
    | "serial8"
    | "smallserial"
    | "bigserial"
    | "year" -> Ok(IntType)

    "float"
    | "float4"
    | "float8"
    | "real"
    | "double"
    | "double precision"
    | "numeric"
    | "decimal"
    | "dec"
    | "money"
    | "smallmoney" -> Ok(FloatType)

    "bool" | "boolean" -> Ok(BoolType)

    "bytea"
    | "blob"
    | "longblob"
    | "mediumblob"
    | "tinyblob"
    | "binary"
    | "varbinary" -> Ok(BytesType)

    "uuid" | "uniqueidentifier" -> Ok(UuidType)

    "json" | "jsonb" -> Ok(JsonType)

    "timestamp"
    | "timestamptz"
    | "timestamp with time zone"
    | "timestamp without time zone"
    | "datetime"
    | "datetime2" -> Ok(DateTimeType)

    "date" -> Ok(DateType)

    "time"
    | "timetz"
    | "time with time zone"
    | "time without time zone"
    | "interval" -> Ok(TimeType)

    "text"
    | "char"
    | "character"
    | "character varying"
    | "varchar"
    | "bpchar"
    | "nchar"
    | "nvarchar"
    | // NATIONAL CHAR, NATIONAL VARCHAR and NATIONAL CHARACTER VARYING.
      "national"
    | "clob"
    | "nclob"
    | "longtext"
    | "mediumtext"
    | "tinytext"
    | "string"
    | "name"
    | "citext"
    | "inet"
    | "cidr"
    | "macaddr"
    | "macaddr8"
    | "tsvector"
    | "tsquery"
    | "point"
    | "line"
    | "lseg"
    | "box"
    | "path"
    | "polygon"
    | "circle"
    | "xml"
    | "bit"
    | "bit varying"
    | "varbit" -> Ok(StringType)

    _ -> Error(Nil)
  }
}

pub type Column {
  Column(name: String, scalar_type: ScalarType, nullable: Bool)
}

pub type Table {
  Table(name: String, columns: List(Column))
}

pub type Catalog {
  Catalog(tables: List(Table), enums: List(EnumDef))
}

pub type QueryParam {
  QueryParam(
    index: Int,
    field_name: String,
    scalar_type: ScalarType,
    nullable: Bool,
    is_list: Bool,
  )
}

pub type ResultColumn {
  ResultColumn(
    name: String,
    scalar_type: ScalarType,
    nullable: Bool,
    source_table: Option(String),
  )
}

pub type EmbeddedColumn {
  EmbeddedColumn(name: String, table_name: String, columns: List(Column))
}

pub type ResultItem {
  ScalarResult(ResultColumn)
  EmbeddedResult(EmbeddedColumn)
}

pub type AnalyzedQuery {
  AnalyzedQuery(
    base: ParsedQuery,
    params: List(QueryParam),
    result_columns: List(ResultItem),
  )
}
