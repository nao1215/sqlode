import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import sqlode/internal/codegen/builder
import sqlode/internal/model
import sqlode/internal/naming
import sqlode/internal/type_mapping

pub fn has_slices(params: List(model.QueryParam)) -> Bool {
  list.any(params, fn(p) { p.is_list })
}

pub fn queries_have_slices(queries: List(model.AnalyzedQuery)) -> Bool {
  list.any(queries, fn(query) { has_slices(query.params) })
}

/// Wrap the base decoder for `EnumType` and `SetType` columns so the
/// decoded value reaches the consuming record as the generated sum
/// type (or list of sum-type values for SET) rather than the raw
/// wire string. `fallback` is the decoder to use for every other
/// scalar type (adapter-specific in the caller — e.g. pog's
/// `decode.bool` vs sqlight's int-to-bool adapter).
fn render_enum_or_set_decoder(
  scalar_type: model.ScalarType,
  fallback: fn(model.ScalarType) -> String,
) -> String {
  case scalar_type {
    // `decode.failure` requires a placeholder of the target type for
    // type inference — it is never returned to callers. For ENUMs we
    // call the generated `<name>_default()` helper; for SETs `[]` is
    // a natural empty fallback. The error message includes the
    // actual received value so schema-drift mismatches are diagnosable.
    model.EnumType(enum_name) ->
      "decode.then(decode.string, fn(s) { case models."
      <> type_mapping.enum_from_string_fn(enum_name)
      <> "(s) { Ok(v) -> decode.success(v) Error(_) -> decode.failure(models."
      <> type_mapping.enum_default_fn(enum_name)
      <> "(), \"known "
      <> enum_name
      <> " variant, got '\" <> s <> \"'\") } })"
    model.SetType(set_name) ->
      "decode.then(decode.string, fn(s) { case models."
      <> type_mapping.set_from_string_fn(set_name)
      <> "(s) { Ok(v) -> decode.success(v) Error(_) -> decode.failure([], \"known "
      <> set_name
      <> " set value, got '\" <> s <> \"'\") } })"
    _ -> fallback(scalar_type)
  }
}

/// Render a param / record field's Gleam type for generated modules
/// that are NOT `models.gleam` itself (currently `params.gleam` and
/// `queries.gleam`). They reach the generated `EnumType` / `SetType`
/// definitions and rich-scalar aliases / wrappers through a plain
/// `import db/models`, so every external reference must be qualified
/// with `models.` — the bare names only work inside `models.gleam`
/// where the types are declared. `ArrayType` recurses so arrays of
/// enum / set / rich scalars stay qualified.
fn qualified_field_type(
  scalar_type: model.ScalarType,
  type_mapping_mode: model.TypeMapping,
) -> String {
  case scalar_type {
    model.EnumType(_) ->
      "models."
      <> type_mapping.scalar_type_to_gleam_type(scalar_type, type_mapping_mode)
    model.SetType(name) ->
      "List(models." <> type_mapping.set_value_type_name(name) <> ")"
    model.ArrayType(element) ->
      "List(" <> qualified_field_type(element, type_mapping_mode) <> ")"
    _ ->
      case needs_models_prefix_for_rich_type(scalar_type, type_mapping_mode) {
        True ->
          "models."
          <> type_mapping.scalar_type_to_gleam_type(
            scalar_type,
            type_mapping_mode,
          )
        False ->
          type_mapping.scalar_type_to_gleam_type(scalar_type, type_mapping_mode)
      }
  }
}

/// Rich scalars (`UUID` / `TIMESTAMP` / `DATE` / ...) only acquire a
/// distinct Gleam type under `rich` / `strong` mapping — the string
/// mapping keeps them as plain `String`. Under either rich mapping
/// mode, the resulting type (an alias or a wrapper) lives in
/// `models.gleam` and must be qualified when referenced from
/// `params.gleam` / `queries.gleam`.
fn needs_models_prefix_for_rich_type(
  scalar_type: model.ScalarType,
  type_mapping_mode: model.TypeMapping,
) -> Bool {
  case type_mapping_mode {
    model.RichMapping | model.StrongMapping ->
      type_mapping.is_rich_type(scalar_type)
    model.StringMapping -> False
  }
}

/// The Gleam type of a parameter: `List(..)` for a slice, `Option(..)`
/// when it is nullable.
pub fn param_type(
  param: model.QueryParam,
  type_mapping: model.TypeMapping,
) -> String {
  let base = qualified_field_type(param.scalar_type, type_mapping)
  case param.is_list, param.nullable {
    True, _ -> "List(" <> base <> ")"
    False, nullable -> option_type(base, nullable)
  }
}

/// `gleam_type`, wrapped in `Option(..)` when the value is nullable.
pub fn option_type(gleam_type: String, nullable: Bool) -> String {
  case nullable {
    True -> "Option(" <> gleam_type <> ")"
    False -> gleam_type
  }
}

/// Whether the query returns rows with at least one column.
pub fn has_result_columns(query: model.AnalyzedQuery) -> Bool {
  model.is_result_command(query.base.command)
  && !list.is_empty(query.result_columns)
}

/// Whether any column the query returns, or any column of an embedded
/// table, is nullable.
pub fn has_nullable_result(query: model.AnalyzedQuery) -> Bool {
  list.any(query.result_columns, fn(item) {
    case item {
      model.ScalarResult(column) -> column.nullable
      model.EmbeddedResult(embedded) ->
        list.any(embedded.columns, fn(column) { column.nullable })
    }
  })
}

/// Whether a parameter of any query has a type that is declared in
/// `models.gleam`: an enum, a set, or a type that `rich` and `strong`
/// mapping name.
pub fn params_need_models(
  queries: List(model.AnalyzedQuery),
  type_mapping: model.TypeMapping,
) -> Bool {
  param_scalar_types(queries)
  |> list.any(fn(scalar_type) {
    is_enum_or_set(scalar_type)
    || needs_models_prefix_for_rich_type(scalar_type, type_mapping)
  })
}

fn is_enum_or_set(scalar_type: model.ScalarType) -> Bool {
  case scalar_type {
    model.EnumType(_) | model.SetType(_) -> True
    _ -> False
  }
}

/// Import statements for the module-qualified custom types a generated
/// module uses, one per module: Gleam rejects a second import of the
/// same module. `named` are the types the module spells, which need
/// `{type ..}`; `decoded` are the types whose `decode` hook it calls
/// through the module.
pub fn custom_type_imports(
  named named: List(model.ScalarType),
  decoded decoded: List(model.ScalarType),
) -> List(String) {
  let types =
    list.filter_map(named, fn(scalar_type) {
      case scalar_type {
        model.CustomType(name:, module: option.Some(module), ..) ->
          Ok(#(module, name))
        _ -> Error(Nil)
      }
    })
    |> list.unique
  let hook_modules =
    list.filter_map(decoded, fn(scalar_type) {
      case scalar_type {
        model.CustomType(module: option.Some(module), codec: option.Some(_), ..) ->
          Ok(module)
        _ -> Error(Nil)
      }
    })
  list.map(types, fn(entry) { entry.0 })
  |> list.append(hook_modules)
  |> list.unique
  |> list.sort(string.compare)
  |> list.map(fn(module) {
    let names =
      list.key_filter(types, module)
      |> list.sort(string.compare)
      |> list.map(string.append("type ", _))
      |> string.join(", ")
    case names {
      "" -> "import " <> module
      _ -> "import " <> module <> ".{" <> names <> "}"
    }
  })
}

/// The type a module has to declare or import to spell `scalar_type`:
/// the element of an array, and any other type itself.
fn element_type(scalar_type: model.ScalarType) -> model.ScalarType {
  case scalar_type {
    model.ArrayType(element) -> element_type(element)
    _ -> scalar_type
  }
}

/// Collect the scalar types of the query result columns. An array counts
/// as its element type, here and in the two functions below.
pub fn result_scalar_types(
  queries: List(model.AnalyzedQuery),
) -> List(model.ScalarType) {
  list.flat_map(queries, fn(query) {
    list.flat_map(query.result_columns, fn(col) {
      case col {
        model.ScalarResult(model.ResultColumn(scalar_type:, ..)) -> [
          element_type(scalar_type),
        ]
        model.EmbeddedResult(model.EmbeddedColumn(columns:, ..)) ->
          list.map(columns, fn(c) { element_type(c.scalar_type) })
      }
    })
  })
}

/// Collect all scalar types from query params.
pub fn param_scalar_types(
  queries: List(model.AnalyzedQuery),
) -> List(model.ScalarType) {
  list.flat_map(queries, fn(query) {
    list.map(query.params, fn(p) { element_type(p.scalar_type) })
  })
}

/// Collect all scalar types from catalog tables.
pub fn catalog_scalar_types(catalog: model.Catalog) -> List(model.ScalarType) {
  list.flat_map(catalog.tables, fn(table) {
    list.map(table.columns, fn(col) { element_type(col.scalar_type) })
  })
}

pub fn escape_string(input: String) -> String {
  input
  |> string.replace("\\", "\\\\")
  |> string.replace("\"", "\\\"")
  |> string.replace("\n", "\\n")
  |> string.replace("\r", "\\r")
  |> string.replace("\t", "\\t")
}

/// Derive the Gleam module path from the output directory.
/// Strips the "src/" prefix so imports match the actual file location.
/// e.g. "src/db" -> "db", "/abs/path/src/db" -> "db"
pub fn out_to_module_path(out: String) -> String {
  case string.starts_with(out, "src/") {
    True -> string.drop_start(out, 4)
    False ->
      string.split(out, "/src/")
      |> list.last
      |> result.unwrap(out)
  }
}

/// Import path used by generated modules for the sqlode runtime. When
/// `gleam.vendor_runtime` is enabled, the runtime source is written
/// into `<out>/runtime.gleam` and the generated code points at that
/// local copy (e.g. `db/runtime`). Otherwise the shared
/// `sqlode/runtime` dependency is used.
pub fn runtime_import_path(gleam: model.GleamOutput) -> String {
  case gleam.vendor_runtime {
    True -> out_to_module_path(gleam.out) <> "/runtime"
    False -> "sqlode/runtime"
  }
}

/// Render a single-constructor Gleam type declaration.
///
/// gleam_type("UserId", "Int") →
///   "pub type UserId {
///      UserId(Int)
///    }"
pub fn gleam_type(name: String, body: String) -> String {
  builder.concat([
    builder.line("pub type " <> name <> " {"),
    builder.line("  " <> name <> "(" <> body <> ")"),
    builder.line("}"),
  ])
  |> builder.render
}

/// Render a Gleam function declaration as a single string.
///
/// gleam_fn("double", "x: Int", "Int", "x * 2") →
///   "pub fn double(x: Int) -> Int {
///      x * 2
///    }"
pub fn gleam_fn(
  name: String,
  params: String,
  return_type: String,
  body: String,
) -> String {
  builder.concat([
    builder.line(
      "pub fn " <> name <> "(" <> params <> ") -> " <> return_type <> " {",
    ),
    builder.line("  " <> body),
    builder.line("}"),
  ])
  |> builder.render
}

/// The call site for a user's codec hook. A type with a module prefix
/// (`myapp/types.UserId`) is imported as `import myapp/types.{type UserId}`,
/// which binds the last segment as the module alias, so the call is
/// `types.<fn_name>`. Without a module the user makes the function
/// reachable, so the bare name is emitted.
pub fn qualified_hook_call(
  module: option.Option(String),
  fn_name: String,
) -> String {
  case module {
    option.Some(module_path) ->
      case list.last(string.split(module_path, "/")) {
        Ok(alias) -> alias <> "." <> fn_name
        Error(Nil) -> fn_name
      }
    option.None -> fn_name
  }
}

/// The body of a row decoder: one `use <field> <- decode.field(i, ..)`
/// line per column, in column order, a `let` building each embedded
/// table record, and the labelled fields to pass to the row
/// constructor. `primitive` is the engine's decoder for a scalar type
/// and `indent` the indentation of the generated lines.
pub fn render_row_decoder_body(
  naming_ctx: naming.NamingContext,
  columns: List(model.ResultItem),
  primitive: fn(model.ScalarType) -> String,
  type_mapping: model.TypeMapping,
  emit_exact_table_names: Bool,
  indent: String,
) -> #(List(String), String) {
  let field_line = fn(name, index, scalar_type, nullable) {
    let decoder = render_base_decoder(scalar_type, primitive, type_mapping)
    indent
    <> "use "
    <> naming.to_snake_case(naming_ctx, name)
    <> " <- decode.field("
    <> int.to_string(index)
    <> ", "
    <> case nullable {
      True -> "decode.optional(" <> decoder <> ")"
      False -> decoder
    }
    <> ")"
  }
  let labels = fn(names) {
    names
    |> list.map(fn(name) { naming.to_snake_case(naming_ctx, name) <> ":" })
    |> string.join(", ")
  }
  let #(_, lines) =
    list.fold(columns, #(0, []), fn(acc, column) {
      let #(index, lines) = acc
      case column {
        model.ScalarResult(model.ResultColumn(
          name:,
          scalar_type:,
          nullable:,
          ..,
        )) -> #(index + 1, [
          field_line(name, index, scalar_type, nullable),
          ..lines
        ])
        model.EmbeddedResult(model.EmbeddedColumn(name:, table_name:, columns:)) -> {
          let lines =
            list.index_fold(columns, lines, fn(lines, column, offset) {
              [
                field_line(
                  column.name,
                  index + offset,
                  column.scalar_type,
                  column.nullable,
                ),
                ..lines
              ]
            })
          let record =
            indent
            <> "let "
            <> naming.to_snake_case(naming_ctx, name)
            <> " = models."
            <> naming.table_type_name(
              naming_ctx,
              table_name,
              emit_exact_table_names,
            )
            <> "("
            <> labels(list.map(columns, fn(c) { c.name }))
            <> ")"
          #(index + list.length(columns), [record, ..lines])
        }
      }
    })
  let fields =
    columns
    |> list.map(fn(column) {
      case column {
        model.ScalarResult(model.ResultColumn(name:, ..)) -> name
        model.EmbeddedResult(model.EmbeddedColumn(name:, ..)) -> name
      }
    })
    |> labels
  #(list.reverse(lines), fields)
}

/// The decoder of one column before `decode.optional`. Enums and sets
/// decode to the generated type, a custom type with codec hooks maps
/// the primitive through its `decode` hook, and under strong mapping a
/// rich type is wrapped in its `models` constructor. The elements of an
/// array decode in the same way.
fn render_base_decoder(
  scalar_type: model.ScalarType,
  primitive: fn(model.ScalarType) -> String,
  type_mapping: model.TypeMapping,
) -> String {
  case scalar_type {
    model.EnumType(_) | model.SetType(_) ->
      render_enum_or_set_decoder(scalar_type, primitive)
    model.ArrayType(element) ->
      "decode.list("
      <> render_base_decoder(element, primitive, type_mapping)
      <> ")"
    model.CustomType(module:, codec: option.Some(hooks), ..) ->
      "decode.map("
      <> primitive(scalar_type)
      <> ", "
      <> qualified_hook_call(module, hooks.decode)
      <> ")"
    _ ->
      case
        type_mapping == model.StrongMapping
        && type_mapping.is_rich_type(scalar_type)
      {
        True ->
          "decode.map("
          <> primitive(scalar_type)
          <> ", models."
          <> type_mapping.scalar_type_to_gleam_type(
            scalar_type,
            model.StrongMapping,
          )
          <> ")"
        False -> primitive(scalar_type)
      }
  }
}
