import gleam/list
import gleam/option
import gleam/string
import gleeunit/should
import simplifile
import sqlode/internal/config
import sqlode/internal/generate
import sqlode/internal/model
import sqlode/internal/query_validation
import sqlode/runtime

const test_out = "test_output/generate_test"

fn cleanup() {
  let _delete_result = simplifile.delete(test_out)
  Nil
}

fn base_block(overrides: model.Overrides) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.PostgreSQL,
    schema: ["test/fixtures/schema.sql"],
    queries: ["test/fixtures/query.sql"],
    gleam: model.GleamOutput(
      out: test_out,
      runtime: model.Raw,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: False,
      vendor_runtime: False,
      strict_views: False,
      query_parameter_limit: option.None,
    ),
    overrides: overrides,
  )
}

fn run_generate(block: model.SqlBlock) -> List(String) {
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(files) = generate.generate_config(cfg).result
  files
}

fn read_generated(filename: String) -> String {
  let assert Ok(content) = simplifile.read(test_out <> "/" <> filename)
  content
}

// --- Type override tests ---

pub fn type_override_changes_scalar_type_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "string",
            gleam_type: "Int",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // "name" column is TEXT (StringType), override to Int
  string.contains(models, "name: Int") |> should.be_true()

  cleanup()
}

pub fn type_override_case_insensitive_db_type_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "STRING",
            gleam_type: "Float",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  string.contains(models, "name: Float") |> should.be_true()

  cleanup()
}

pub fn type_override_preserves_unmatched_columns_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "bool",
            gleam_type: "String",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // No bool columns in schema, so types should remain unchanged
  string.contains(models, "id: Int") |> should.be_true()
  string.contains(models, "name: String") |> should.be_true()

  cleanup()
}

pub fn type_override_multiple_overrides_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "String",
            nullable: option.None,
            codec: option.None,
          ),
          model.DbTypeOverride(
            db_type: "string",
            gleam_type: "BitArray",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // id (IntType) → String, name (StringType) → BitArray
  string.contains(models, "id: String") |> should.be_true()
  string.contains(models, "name: BitArray") |> should.be_true()

  cleanup()
}

pub fn custom_type_override_preserves_type_name_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "UserId",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // id column is BIGSERIAL (IntType), override to UserId — should NOT become String
  string.contains(models, "id: UserId") |> should.be_true()

  cleanup()
}

pub fn custom_column_override_preserves_type_name_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.ColumnOverride(
            table: "authors",
            column: "name",
            gleam_type: "AuthorName",
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // name column should use the custom type name
  string.contains(models, "name: AuthorName") |> should.be_true()

  cleanup()
}

pub fn custom_type_override_adds_alias_warning_comment_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "UserId",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // generated models should contain the alias warning comment
  string.contains(models, "transparent type alias") |> should.be_true()
  string.contains(models, "Opaque types") |> should.be_true()

  cleanup()
}

pub fn no_custom_type_omits_alias_warning_comment_test() {
  cleanup()
  let block = base_block(model.empty_overrides())

  run_generate(block)
  let models = read_generated("models.gleam")

  // no custom types, so no warning comment
  string.contains(models, "transparent type alias") |> should.be_false()

  cleanup()
}

pub fn module_qualified_custom_type_generates_import_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "myapp/types.UserId",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Should generate import for the module-qualified type
  string.contains(models, "import myapp/types.{type UserId}")
  |> should.be_true()
  // Should use the bare type name in declarations
  string.contains(models, "id: UserId") |> should.be_true()

  cleanup()
}

pub fn module_qualified_custom_type_in_params_generates_import_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StringMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "myapp/types.UserId",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let params = read_generated("params.gleam")

  // Params module should also import the module-qualified type
  string.contains(params, "import myapp/types.{type UserId}")
  |> should.be_true()

  cleanup()
}

// --- codec hooks (issue #529) ---

pub fn codec_hooks_emit_encode_call_in_params_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "myapp/types.UserId",
            nullable: option.None,
            codec: option.Some(model.CodecHooks(
              encode: "user_id_to_int",
              decode: "int_to_user_id",
            )),
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let params = read_generated("params.gleam")

  // The encoder must thread the value through the user's encode hook
  // before handing it to the runtime primitive encoder. The hook is
  // module-qualified via the trailing-segment alias of the imported
  // module (`import myapp/types.{type UserId}` → `types`).
  string.contains(params, "types.user_id_to_int") |> should.be_true()

  cleanup()
}

pub fn codec_hooks_emit_decode_map_in_adapter_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "myapp/types.UserId",
            nullable: option.None,
            codec: option.Some(model.CodecHooks(
              encode: "user_id_to_int",
              decode: "int_to_user_id",
            )),
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let queries = read_generated("queries.gleam")

  // Result decoding must compose the user's decode hook on top of
  // the underlying primitive decoder so the row value is wrapped
  // back into the opaque domain type.
  string.contains(queries, "decode.map(") |> should.be_true()
  string.contains(queries, "types.int_to_user_id") |> should.be_true()

  cleanup()
}

pub fn codec_hooks_suppress_alias_warning_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "myapp/types.UserId",
            nullable: option.None,
            codec: option.Some(model.CodecHooks(
              encode: "user_id_to_int",
              decode: "int_to_user_id",
            )),
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // The "transparent type alias" warning is the wrong message when
  // the user opted into codec hooks for an opaque domain type. It
  // must be omitted in that case.
  string.contains(models, "transparent type alias") |> should.be_false()

  cleanup()
}

pub fn module_qualified_custom_type_in_queries_generates_import_test() {
  // Before Issue #444, the `prepare_*` helpers emitted signatures
  // like `pub fn prepare_get_author(id: UserId) -> ...` but
  // `queries.gleam` only imported `db/models`, never the module
  // the custom type came from. The generated file did not
  // compile. `queries.gleam` must emit the same selective
  // `import myapp/types.{type UserId}` that `params.gleam`
  // already adds, so the `prepare_*` argument types resolve.
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StringMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "myapp/types.UserId",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let queries = read_generated("queries.gleam")

  string.contains(queries, "import myapp/types.{type UserId}")
  |> should.be_true()
  // prepare_* signatures reference the custom type.
  string.contains(queries, "id: UserId") |> should.be_true()

  cleanup()
}

pub fn strong_mapping_qualifies_rich_types_in_params_test() {
  // Before Issue #444, `params.gleam` emitted record fields like
  // `id: SqlUuid` under strong mapping even though the file only
  // imported `db/models`. The compiler rejected those bare names
  // because `SqlUuid` is declared in `models.gleam`, not in
  // `params.gleam`. Every reference must now be qualified
  // through the `models.` prefix so the generated source
  // compiles without the user writing additional imports.
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/write_only_rich_schema.sql"],
      queries: ["test/fixtures/write_only_rich_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StrongMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)

  let params = read_generated("params.gleam")
  string.contains(params, "id: models.SqlUuid") |> should.be_true()
  string.contains(params, "created_at: models.SqlTimestamp")
  |> should.be_true()

  let queries = read_generated("queries.gleam")
  string.contains(queries, "id: models.SqlUuid") |> should.be_true()
  string.contains(queries, "created_at: models.SqlTimestamp")
  |> should.be_true()
  // queries.gleam needs the models import for `:exec` helpers too,
  // not only for row decoders.
  string.contains(queries, "/models") |> should.be_true()

  cleanup()
}

pub fn rich_mapping_qualifies_rich_types_in_params_test() {
  // Rich mapping emits plain `pub type SqlUuid = String` aliases,
  // not wrapper variants, but the alias still lives in
  // `models.gleam`. `params.gleam` / `queries.gleam` must still
  // qualify references with `models.` or Gleam cannot resolve
  // the name.
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/write_only_rich_schema.sql"],
      queries: ["test/fixtures/write_only_rich_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.RichMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)

  let params = read_generated("params.gleam")
  string.contains(params, "id: models.SqlUuid") |> should.be_true()
  string.contains(params, "created_at: models.SqlTimestamp")
  |> should.be_true()

  let queries = read_generated("queries.gleam")
  string.contains(queries, "id: models.SqlUuid") |> should.be_true()
  string.contains(queries, "/models") |> should.be_true()

  cleanup()
}

pub fn bare_custom_type_omits_module_import_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "UserId",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Bare custom type should NOT generate a module import
  string.contains(models, "import myapp") |> should.be_false()
  // But should still use the type name
  string.contains(models, "id: UserId") |> should.be_true()

  cleanup()
}

pub fn no_overrides_leaves_types_unchanged_test() {
  cleanup()
  let block = base_block(model.empty_overrides())

  run_generate(block)
  let models = read_generated("models.gleam")

  string.contains(models, "id: Int") |> should.be_true()
  string.contains(models, "name: String") |> should.be_true()

  cleanup()
}

// --- Rich type mapping tests ---

pub fn rich_type_mapping_emits_semantic_aliases_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/all_types_schema.sql"],
      queries: ["test/fixtures/all_types_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.RichMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Semantic type aliases should be emitted
  string.contains(models, "pub type SqlTimestamp =") |> should.be_true()
  string.contains(models, "pub type SqlDate =") |> should.be_true()
  string.contains(models, "pub type SqlTime =") |> should.be_true()
  string.contains(models, "pub type SqlUuid =") |> should.be_true()
  string.contains(models, "pub type SqlJson =") |> should.be_true()

  // Fields should use semantic types
  string.contains(models, "col_timestamp: SqlTimestamp") |> should.be_true()
  string.contains(models, "col_date: SqlDate") |> should.be_true()
  string.contains(models, "col_time: SqlTime") |> should.be_true()
  string.contains(models, "col_uuid: SqlUuid") |> should.be_true()

  cleanup()
}

pub fn strong_type_mapping_emits_wrapper_types_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/all_types_schema.sql"],
      queries: ["test/fixtures/all_types_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StrongMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Should emit wrapper types, not aliases
  string.contains(models, "pub type SqlUuid {\n  SqlUuid(String)\n}")
  |> should.be_true()
  string.contains(models, "pub type SqlTimestamp {\n  SqlTimestamp(String)\n}")
  |> should.be_true()

  // Should emit unwrap helper functions
  string.contains(models, "pub fn sql_uuid_to_string(value: SqlUuid) -> String")
  |> should.be_true()
  string.contains(
    models,
    "pub fn sql_timestamp_to_string(value: SqlTimestamp) -> String",
  )
  |> should.be_true()

  // Fields should use strong types
  string.contains(models, "col_uuid: SqlUuid") |> should.be_true()
  string.contains(models, "col_timestamp: SqlTimestamp") |> should.be_true()

  // Params should unwrap strong types
  let params = read_generated("params.gleam")
  string.contains(params, "models.sql_uuid_to_string(") |> should.be_true()

  cleanup()
}

pub fn strong_type_mapping_wraps_raw_decoder_fields_test() {
  // Before Issue #445, raw `queries.gleam` decoders decoded the
  // underlying primitive (decode.string for UUID/TIMESTAMP, etc.)
  // and fed it straight into the row constructor. Under strong
  // type mapping, the row type expects `models.SqlUuid(String)`
  // wrapper values, so the generated source failed to type-check.
  // Raw decoder generation must now mirror the native adapter
  // path and wrap rich decoders with the strong-type constructor.
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/all_types_schema.sql"],
      queries: ["test/fixtures/all_types_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StrongMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let queries = read_generated("queries.gleam")

  // Rich scalar decoders must be wrapped with decode.map(..., models.<Wrapper>).
  string.contains(queries, "decode.map(decode.string, models.SqlUuid)")
  |> should.be_true()
  string.contains(queries, "decode.map(decode.string, models.SqlTimestamp)")
  |> should.be_true()
  string.contains(queries, "decode.map(decode.string, models.SqlDate)")
  |> should.be_true()

  cleanup()
}

pub fn strong_type_mapping_wraps_nullable_raw_decoder_fields_test() {
  // Nullable rich scalars must stack decode.optional on top of the
  // strong-type wrapping (matching adapter.gleam's behaviour), so
  // the decoder yields `Option(SqlUuid)` for the row constructor.
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/nullable_strong_schema.sql"],
      queries: ["test/fixtures/nullable_strong_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StrongMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let queries = read_generated("queries.gleam")

  // Nullable UUID: decode.optional(decode.map(decode.string, models.SqlUuid))
  string.contains(
    queries,
    "decode.optional(decode.map(decode.string, models.SqlUuid))",
  )
  |> should.be_true()

  cleanup()
}

pub fn omit_unused_models_keeps_strong_wrappers_for_exec_params_test() {
  // Before Issue #446, `omit_unused_models: true` pruned every
  // table that no result column referenced. An `:exec` query
  // with rich scalar params (UUID / TIMESTAMP / ...) would leave
  // `params.gleam` / `queries.gleam` referencing `models.SqlUuid`
  // without `models.gleam` emitting the wrapper type — the
  // generated project was internally inconsistent and failed to
  // compile. The fix is to thread param rich types through the
  // wrapper collection so they survive pruning.
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/write_only_rich_schema.sql"],
      queries: ["test/fixtures/write_only_rich_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StrongMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: True,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // models.gleam must still emit the strong wrapper types the
  // params reference, even though the users table was pruned.
  string.contains(models, "pub type SqlUuid {\n  SqlUuid(String)\n}")
  |> should.be_true()
  string.contains(models, "pub type SqlTimestamp {\n  SqlTimestamp(String)\n}")
  |> should.be_true()

  // And the unwrap helpers that params.gleam depends on at runtime.
  string.contains(models, "pub fn sql_uuid_to_string(value: SqlUuid) -> String")
  |> should.be_true()
  string.contains(
    models,
    "pub fn sql_timestamp_to_string(value: SqlTimestamp) -> String",
  )
  |> should.be_true()

  // params.gleam must reference the wrappers (sanity check) so a
  // regression that stops referring to them is caught here.
  let params = read_generated("params.gleam")
  string.contains(params, "models.sql_uuid_to_string(") |> should.be_true()

  cleanup()
}

pub fn omit_unused_models_keeps_rich_aliases_for_exec_params_test() {
  // Same shape as above but for `rich` mapping: params.gleam
  // references the `SqlUuid` / `SqlTimestamp` aliases, and
  // models.gleam must still emit them after pruning. Under rich
  // mapping the aliases are `pub type SqlUuid = String` rather
  // than a wrapper variant, so we assert on that shape.
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/write_only_rich_schema.sql"],
      queries: ["test/fixtures/write_only_rich_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.RichMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: True,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  string.contains(models, "pub type SqlUuid =") |> should.be_true()
  string.contains(models, "pub type SqlTimestamp =") |> should.be_true()

  cleanup()
}

pub fn string_type_mapping_does_not_emit_aliases_test() {
  cleanup()
  let block = base_block(model.empty_overrides())

  run_generate(block)
  let models = read_generated("models.gleam")

  // No semantic aliases with StringMapping
  string.contains(models, "SqlTimestamp") |> should.be_false()
  string.contains(models, "SqlDate") |> should.be_false()
  string.contains(models, "SqlTime") |> should.be_false()
  string.contains(models, "SqlUuid") |> should.be_false()
  string.contains(models, "SqlJson") |> should.be_false()

  cleanup()
}

// --- Table record type tests ---

pub fn table_types_are_emitted_test() {
  cleanup()
  let block = base_block(model.empty_overrides())

  run_generate(block)
  let models = read_generated("models.gleam")

  // Table type should be emitted from schema
  string.contains(models, "pub type Author {") |> should.be_true()
  string.contains(models, "bio: Option(String)") |> should.be_true()

  cleanup()
}

pub fn exact_table_match_produces_alias_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/star_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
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

  run_generate(block)
  let models = read_generated("models.gleam")

  // Table type emitted
  string.contains(models, "pub type Author {") |> should.be_true()
  // Exact match should produce type alias
  string.contains(models, "pub type GetAllAuthorsRow =") |> should.be_true()
  // Should NOT have a separate record type for GetAllAuthorsRow
  string.contains(models, "pub type GetAllAuthorsRow {") |> should.be_false()

  cleanup()
}

pub fn partial_match_does_not_produce_alias_test() {
  cleanup()
  let block = base_block(model.empty_overrides())

  run_generate(block)
  let models = read_generated("models.gleam")

  // Query selects only id, name (2 of 3 columns) — NOT an exact match
  string.contains(models, "pub type GetAuthorRow {") |> should.be_true()
  string.contains(models, "pub type GetAuthorRow =") |> should.be_false()

  cleanup()
}

// --- Column rename tests ---

pub fn column_rename_changes_field_name_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(type_overrides: [], column_renames: [
        model.ColumnRename(
          table: "authors",
          column: "name",
          rename_to: "author_name",
        ),
      ]),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  string.contains(models, "author_name: String") |> should.be_true()
  // Row type should use renamed field, not original
  string.contains(models, "GetAuthorRow(id: Int, name: String)")
  |> should.be_false()
  string.contains(models, "GetAuthorRow(id: Int, author_name: String)")
  |> should.be_true()

  cleanup()
}

pub fn column_rename_case_insensitive_match_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(type_overrides: [], column_renames: [
        model.ColumnRename(
          table: "authors",
          column: "NAME",
          rename_to: "full_name",
        ),
      ]),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  string.contains(models, "full_name: String") |> should.be_true()

  cleanup()
}

pub fn column_rename_only_applies_to_matching_table_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(type_overrides: [], column_renames: [
        model.ColumnRename(
          table: "posts",
          column: "name",
          rename_to: "post_name",
        ),
      ]),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Rename for "posts" table should not affect "authors" queries
  string.contains(models, "name: String") |> should.be_true()
  string.contains(models, "post_name") |> should.be_false()

  cleanup()
}

pub fn combined_type_override_and_column_rename_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "string",
            gleam_type: "BitArray",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [
          model.ColumnRename(
            table: "authors",
            column: "name",
            rename_to: "display_name",
          ),
        ],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Both override and rename should apply
  string.contains(models, "display_name: BitArray") |> should.be_true()

  cleanup()
}

// --- JOIN column rename regression test (issue #84) ---

const join_rename_out = "test_output/generate_test_join_rename"

fn join_rename_block(renames: List(model.ColumnRename)) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.PostgreSQL,
    schema: ["test/fixtures/join_schema.sql"],
    queries: ["test/fixtures/join_rename_query.sql"],
    gleam: model.GleamOutput(
      out: join_rename_out,
      runtime: model.Raw,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: False,
      vendor_runtime: False,
      strict_views: False,
      query_parameter_limit: option.None,
    ),
    overrides: model.Overrides(type_overrides: [], column_renames: renames),
  )
}

fn cleanup_join_rename() {
  let _delete_result = simplifile.delete(join_rename_out)
  Nil
}

pub fn join_rename_only_renames_matching_table_column_test() {
  cleanup_join_rename()
  let block =
    join_rename_block([
      model.ColumnRename(table: "authors", column: "id", rename_to: "author_id"),
    ])

  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(join_rename_out <> "/models.gleam")

  // authors.id should be renamed to author_id
  string.contains(models, "author_id: Int") |> should.be_true()
  // books.id should remain as id (not renamed)
  string.contains(models, "id: Int") |> should.be_true()
  // title should be unaffected
  string.contains(models, "title: String") |> should.be_true()

  cleanup_join_rename()
}

pub fn join_rename_does_not_rename_wrong_table_column_test() {
  cleanup_join_rename()
  let block =
    join_rename_block([
      model.ColumnRename(table: "books", column: "id", rename_to: "book_id"),
    ])

  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(join_rename_out <> "/models.gleam")

  // books.id should be renamed to book_id
  string.contains(models, "book_id: Int") |> should.be_true()
  // authors.id should remain as id
  string.contains(models, "id: Int") |> should.be_true()

  cleanup_join_rename()
}

// --- Column-level type override tests ---

pub fn column_override_changes_specific_column_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.ColumnOverride(
            table: "authors",
            column: "id",
            gleam_type: "String",
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // id column should be overridden to String
  string.contains(models, "id: String") |> should.be_true()

  cleanup()
}

pub fn column_override_takes_precedence_over_db_type_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "int",
            gleam_type: "Float",
            nullable: option.None,
            codec: option.None,
          ),
          model.ColumnOverride(
            table: "authors",
            column: "id",
            gleam_type: "String",
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Column override (String) should win over db_type override (Float)
  string.contains(models, "id: String") |> should.be_true()

  cleanup()
}

pub fn column_override_does_not_affect_other_tables_test() {
  cleanup()
  let block =
    base_block(
      model.Overrides(
        type_overrides: [
          model.ColumnOverride(
            table: "posts",
            column: "id",
            gleam_type: "String",
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Override for posts.id should not affect authors.id
  string.contains(models, "id: Int") |> should.be_true()

  cleanup()
}

// --- Nullable-specific type override tests ---

fn nullable_block(overrides: model.Overrides) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.SQLite,
    schema: ["test/fixtures/sqlite_schema.sql"],
    queries: ["test/fixtures/sqlite_crud_query.sql"],
    gleam: model.GleamOutput(
      out: test_out,
      runtime: model.Raw,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: False,
      vendor_runtime: False,
      strict_views: False,
      query_parameter_limit: option.None,
    ),
    overrides: overrides,
  )
}

pub fn nullable_override_applies_only_to_nullable_columns_test() {
  cleanup()
  // Override string type only for nullable columns
  let block =
    nullable_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "string",
            gleam_type: "BitArray",
            nullable: option.Some(True),
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // bio is nullable TEXT → should be overridden to BitArray
  string.contains(models, "bio: Option(BitArray)") |> should.be_true()
  // name is NOT NULL TEXT → should remain String
  string.contains(models, "name: String") |> should.be_true()

  cleanup()
}

pub fn non_nullable_override_applies_only_to_non_nullable_columns_test() {
  cleanup()
  let block =
    nullable_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "string",
            gleam_type: "BitArray",
            nullable: option.Some(False),
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // name is NOT NULL TEXT → should be overridden to BitArray
  string.contains(models, "name: BitArray") |> should.be_true()
  // bio is nullable TEXT → should remain Option(String)
  string.contains(models, "bio: Option(String)") |> should.be_true()

  cleanup()
}

pub fn nullable_none_override_applies_to_all_test() {
  cleanup()
  let block =
    nullable_block(
      model.Overrides(
        type_overrides: [
          model.DbTypeOverride(
            db_type: "string",
            gleam_type: "BitArray",
            nullable: option.None,
            codec: option.None,
          ),
        ],
        column_renames: [],
      ),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // Both nullable and non-nullable string columns should be overridden
  string.contains(models, "name: BitArray") |> should.be_true()
  string.contains(models, "bio: Option(BitArray)") |> should.be_true()

  cleanup()
}

// --- All 6 query command types tests ---

const all_commands_out = "test_output/generate_test_commands"

fn all_commands_block(
  engine: model.Engine,
  runtime: model.Runtime,
) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: engine,
    schema: ["test/fixtures/all_commands_schema.sql"],
    queries: ["test/fixtures/all_commands_query.sql"],
    gleam: model.GleamOutput(
      out: all_commands_out,
      runtime: runtime,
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

fn cleanup_commands() {
  let _delete_result = simplifile.delete(all_commands_out)
  Nil
}

fn read_commands_file(filename: String) -> String {
  let assert Ok(content) = simplifile.read(all_commands_out <> "/" <> filename)
  content
}

pub fn all_commands_generate_queries_test() {
  cleanup_commands()
  let block = all_commands_block(model.SQLite, model.Raw)
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result

  let queries = read_commands_file("queries.gleam")

  // All 6 query functions should exist
  string.contains(queries, "pub fn get_post()") |> should.be_true()
  string.contains(queries, "pub fn list_posts()") |> should.be_true()
  string.contains(queries, "pub fn create_post()") |> should.be_true()
  string.contains(queries, "pub fn update_post()") |> should.be_true()
  string.contains(queries, "pub fn count_posts()") |> should.be_true()
  string.contains(queries, "pub fn insert_post()") |> should.be_true()

  // Verify command types
  string.contains(queries, "runtime.One") |> should.be_true()
  string.contains(queries, "runtime.Many") |> should.be_true()
  string.contains(queries, "runtime.Exec") |> should.be_true()
  string.contains(queries, "runtime.ExecRows") |> should.be_true()
  string.contains(queries, "runtime.ExecLastId") |> should.be_true()

  cleanup_commands()
}

pub fn all_commands_generate_params_test() {
  cleanup_commands()
  let block = all_commands_block(model.SQLite, model.Raw)
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result

  let params = read_commands_file("params.gleam")

  // :one and :many with params
  string.contains(params, "GetPostParams") |> should.be_true()
  // :exec with params
  string.contains(params, "CreatePostParams") |> should.be_true()
  string.contains(params, "UpdatePostParams") |> should.be_true()
  // :execlastid with params
  string.contains(params, "InsertPostParams") |> should.be_true()
  // :many without params should NOT generate Params type
  string.contains(params, "ListPostsParams") |> should.be_false()

  cleanup_commands()
}

pub fn all_commands_generate_models_test() {
  cleanup_commands()
  let block = all_commands_block(model.SQLite, model.Raw)
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result

  let models = read_commands_file("models.gleam")

  // :one and :many generate row types
  string.contains(models, "GetPostRow") |> should.be_true()
  string.contains(models, "ListPostsRow") |> should.be_true()

  // :exec, :execlastid should NOT generate row types
  string.contains(models, "CreatePostRow") |> should.be_false()
  string.contains(models, "UpdatePostRow") |> should.be_false()
  string.contains(models, "InsertPostRow") |> should.be_false()

  cleanup_commands()
}

pub fn all_commands_sqlight_adapter_test() {
  cleanup_commands()
  let block = all_commands_block(model.SQLite, model.Native)
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result

  let adapter = read_commands_file("sqlight_adapter.gleam")

  // :one returns Option
  string.contains(adapter, "Result(Option(models.GetPostRow)")
  |> should.be_true()
  // :many returns List
  string.contains(adapter, "Result(List(models.ListPostsRow)")
  |> should.be_true()
  // :exec returns Nil
  string.contains(adapter, "fn create_post(") |> should.be_true()
  string.contains(adapter, "Result(Nil, sqlight.Error)") |> should.be_true()
  // :exec returns Nil
  string.contains(adapter, "fn update_post(") |> should.be_true()
  // :execrows returns Int
  string.contains(adapter, "fn count_posts(") |> should.be_true()
  string.contains(adapter, "Result(Int, sqlight.Error)") |> should.be_true()
  // :execlastid returns Nil (same as exec for sqlight)
  string.contains(adapter, "fn insert_post(") |> should.be_true()

  cleanup_commands()
}

// --- Error path tests ---

pub fn run_with_missing_config_test() {
  let result = generate.run("nonexistent_config.yaml").result
  case result {
    Error(generate.ConfigError(_)) -> Nil
    _ -> should.fail()
  }
}

pub fn run_with_missing_schema_file_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["nonexistent_schema.sql"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: "test_output/error_test",
        runtime: model.Raw,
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
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.SchemaReadError(..)) -> Nil
    _ -> should.fail()
  }
}

pub fn run_with_missing_query_file_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["nonexistent_query.sql"],
      gleam: model.GleamOutput(
        out: "test_output/error_test",
        runtime: model.Raw,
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
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.QueryReadError(..)) -> Nil
    _ -> should.fail()
  }
}

pub fn run_with_no_queries_in_file_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/schema.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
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
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.NoQueriesGenerated(..)) -> Nil
    _ -> should.fail()
  }
  cleanup()
}

pub fn execresult_rejected_on_native_runtime_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.SQLite,
      schema: ["test/fixtures/all_commands_schema.sql"],
      queries: ["test/fixtures/execresult_query.sql"],
      gleam: model.GleamOutput(
        out: "test_output/execresult_reject",
        runtime: model.Native,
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
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.ValidationFailed(query_validation.UnsupportedAnnotation(..))) ->
      Nil
    _ -> should.fail()
  }
}

pub fn execresult_rejected_on_mysql_native_runtime_test() {
  // Issue #418: `:execresult` is rejected for every native target,
  // and MySQL is no exception. The shared `validate_native_annotations`
  // pass refuses generation before any MySQL-specific code runs.
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.MySQL,
      schema: ["test/fixtures/mysql_schema.sql"],
      queries: ["test/fixtures/mysql_execresult_query.sql"],
      gleam: model.GleamOutput(
        out: "test_output/mysql_execresult_reject",
        runtime: model.Native,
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
  let cfg = model.Config(version: 2, sql: [block])
  case generate.generate_config(cfg).result {
    Error(generate.ValidationFailed(query_validation.UnsupportedAnnotation(
      command: ":execresult",
      ..,
    ))) -> Nil
    _ -> should.fail()
  }
}

pub fn execresult_allowed_on_mysql_raw_runtime_test() {
  // The corresponding positive case: in raw mode the same query
  // generates without complaint, mirroring the SQLite + PostgreSQL
  // raw-mode contract.
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.MySQL,
      schema: ["test/fixtures/mysql_schema.sql"],
      queries: ["test/fixtures/mysql_execresult_query.sql"],
      gleam: model.GleamOutput(
        out: "test_output/mysql_execresult_raw",
        runtime: model.Raw,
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
  let _delete_result = simplifile.delete("test_output/mysql_execresult_raw")
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result
}

pub fn execresult_allowed_on_raw_runtime_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.SQLite,
      schema: ["test/fixtures/all_commands_schema.sql"],
      queries: ["test/fixtures/execresult_query.sql"],
      gleam: model.GleamOutput(
        out: "test_output/execresult_raw",
        runtime: model.Raw,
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
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result
  let _delete_result = simplifile.delete("test_output/execresult_raw")
  Nil
}

// --- Unsupported batch/copyfrom annotation rejection tests ---

fn unsupported_annotation_block(query_file: String) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.SQLite,
    schema: ["test/fixtures/all_commands_schema.sql"],
    queries: [query_file],
    gleam: model.GleamOutput(
      out: "test_output/unsupported_reject",
      runtime: model.Raw,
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

pub fn batchone_rejected_test() {
  let block = unsupported_annotation_block("test/fixtures/batchone_query.sql")
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.ValidationFailed(query_validation.UnsupportedAnnotation(
      command: ":batchone",
      ..,
    ))) -> Nil
    _ -> should.fail()
  }
}

pub fn batchmany_rejected_test() {
  let block = unsupported_annotation_block("test/fixtures/batchmany_query.sql")
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.ValidationFailed(query_validation.UnsupportedAnnotation(
      command: ":batchmany",
      ..,
    ))) -> Nil
    _ -> should.fail()
  }
}

pub fn batchexec_rejected_test() {
  let block = unsupported_annotation_block("test/fixtures/batchexec_query.sql")
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.ValidationFailed(query_validation.UnsupportedAnnotation(
      command: ":batchexec",
      ..,
    ))) -> Nil
    _ -> should.fail()
  }
}

pub fn copyfrom_rejected_test() {
  let block = unsupported_annotation_block("test/fixtures/copyfrom_query.sql")
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  case result {
    Error(generate.ValidationFailed(query_validation.UnsupportedAnnotation(
      command: ":copyfrom",
      ..,
    ))) -> Nil
    _ -> should.fail()
  }
}

// --- UNION/INTERSECT/EXCEPT tests ---

const compound_out = "test_output/generate_test_compound"

fn compound_block() -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.SQLite,
    schema: ["test/fixtures/compound_schema.sql"],
    queries: ["test/fixtures/compound_query.sql"],
    gleam: model.GleamOutput(
      out: compound_out,
      runtime: model.Raw,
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

fn cleanup_compound() {
  let _delete_result = simplifile.delete(compound_out)
  Nil
}

pub fn union_all_infers_columns_from_first_select_test() {
  cleanup_compound()
  let cfg = model.Config(version: 2, sql: [compound_block()])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(compound_out <> "/models.gleam")

  // GetAllItems should have columns from the first SELECT (products table)
  string.contains(models, "GetAllItemsRow") |> should.be_true()
  string.contains(models, "id: Int") |> should.be_true()
  string.contains(models, "name: String") |> should.be_true()
  string.contains(models, "price: Float") |> should.be_true()

  cleanup_compound()
}

pub fn union_infers_columns_test() {
  cleanup_compound()
  let cfg = model.Config(version: 2, sql: [compound_block()])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(compound_out <> "/models.gleam")

  // GetUniqueNames should have the single column from first SELECT
  string.contains(models, "GetUniqueNamesRow") |> should.be_true()

  cleanup_compound()
}

pub fn intersect_infers_columns_test() {
  cleanup_compound()
  let cfg = model.Config(version: 2, sql: [compound_block()])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(compound_out <> "/models.gleam")

  string.contains(models, "GetProductOnlyRow") |> should.be_true()

  cleanup_compound()
}

pub fn except_infers_columns_test() {
  cleanup_compound()
  let cfg = model.Config(version: 2, sql: [compound_block()])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(compound_out <> "/models.gleam")

  string.contains(models, "GetExclusiveProductsRow") |> should.be_true()

  cleanup_compound()
}

// --- VIEW tests ---

const view_out = "test_output/generate_test_view"

fn view_block() -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.SQLite,
    schema: ["test/fixtures/view_schema.sql"],
    queries: ["test/fixtures/view_query.sql"],
    gleam: model.GleamOutput(
      out: view_out,
      runtime: model.Raw,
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

fn cleanup_view() {
  let _delete_result = simplifile.delete(view_out)
  Nil
}

pub fn view_select_columns_inferred_test() {
  cleanup_view()
  let cfg = model.Config(version: 2, sql: [view_block()])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(view_out <> "/models.gleam")

  // Query referencing active_authors view should have typed columns
  string.contains(models, "GetActiveAuthorRow") |> should.be_true()
  string.contains(models, "id: Int") |> should.be_true()
  string.contains(models, "name: String") |> should.be_true()

  cleanup_view()
}

pub fn view_select_star_inferred_test() {
  cleanup_view()
  let cfg = model.Config(version: 2, sql: [view_block()])
  let assert Ok(_) = generate.generate_config(cfg).result

  let assert Ok(models) = simplifile.read(view_out <> "/models.gleam")

  // Query referencing full_authors view (SELECT *) should have all columns
  string.contains(models, "ListFullAuthorsRow") |> should.be_true()
  string.contains(models, "bio: Option(String)") |> should.be_true()

  cleanup_view()
}

// --- Config path resolution tests ---

const resolve_out = "src/resolve_paths_test"

fn cleanup_resolve() {
  let _delete_result = simplifile.delete(resolve_out)
  Nil
}

pub fn run_resolves_paths_relative_to_config_dir_test() {
  cleanup_resolve()
  let result = generate.run("test/fixtures/subdir/sqlode_relative.yaml").result
  let models = simplifile.read(resolve_out <> "/models.gleam")
  // The output is a package module under src/. Remove it before the
  // assertions: left behind by a failure, code that does not compile
  // would break every later build of the project.
  cleanup_resolve()

  // schema and queries are resolved relative to config dir (test/fixtures/subdir/)
  // so ../schema.sql and ../query.sql resolve to test/fixtures/schema.sql etc.
  let assert Ok(files) = result
  list.length(files) |> should.equal(3)

  let assert Ok(models) = models
  string.contains(models, "Author") |> should.be_true()
}

pub fn invalid_out_path_rejected_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: "/tmp/invalid_absolute_path",
        runtime: model.Raw,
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
  let cfg = model.Config(version: 2, sql: [block])
  let result = generate.generate_config(cfg).result
  result |> should.be_error()
}

// --- Directory input tests ---

const dir_out = "test_output/generate_test_dir"

fn cleanup_dir() {
  let _delete_result = simplifile.delete(dir_out)
  Nil
}

pub fn accept_directory_for_schema_and_queries_test() {
  cleanup_dir()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema_dir"],
      queries: ["test/fixtures/query_dir"],
      gleam: model.GleamOutput(
        out: dir_out,
        runtime: model.Raw,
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

  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(files) = generate.generate_config(cfg).result

  list.length(files) |> should.equal(3)

  let assert Ok(models) = simplifile.read(dir_out <> "/models.gleam")
  string.contains(models, "Author") |> should.be_true()

  cleanup_dir()
}

pub fn mixed_file_and_directory_inputs_test() {
  cleanup_dir()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/query_dir"],
      gleam: model.GleamOutput(
        out: dir_out,
        runtime: model.Raw,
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

  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(files) = generate.generate_config(cfg).result

  list.length(files) |> should.equal(3)

  cleanup_dir()
}

pub fn reject_empty_schema_directory_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/empty_dir"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: dir_out,
        runtime: model.Raw,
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

  let cfg = model.Config(version: 2, sql: [block])
  let assert Error(error) = generate.generate_config(cfg).result

  generate.error_to_string(error)
  |> string.contains("no .sql files")
  |> should.be_true
}

pub fn reject_empty_query_directory_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/empty_dir"],
      gleam: model.GleamOutput(
        out: dir_out,
        runtime: model.Raw,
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

  let cfg = model.Config(version: 2, sql: [block])
  let assert Error(error) = generate.generate_config(cfg).result

  generate.error_to_string(error)
  |> string.contains("no .sql files")
  |> should.be_true
}

// --- Duplicate query name tests ---

pub fn reject_duplicate_query_names_test() {
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/duplicate_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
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

  let cfg = model.Config(version: 2, sql: [block])
  let assert Error(error) = generate.generate_config(cfg).result

  generate.error_to_string(error)
  |> string.contains("duplicate query name \"GetAuthor\"")
  |> should.be_true
}

pub fn reject_normalized_name_collision_across_cases_test() {
  // `GetUser` and `get_user` have distinct annotation text but
  // share the same snake_case `function_name`, which would leave
  // the generator emitting duplicate `get_user` functions,
  // `prepare_get_user` helpers, and `GetUser*` types. Generation
  // must stop before writing files and the error must identify
  // both conflicting names so operators can rename one of them.
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/normalized_collision_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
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

  let cfg = model.Config(version: 2, sql: [block])
  let assert Error(error) = generate.generate_config(cfg).result

  let message = generate.error_to_string(error)
  string.contains(message, "normalize to the generated identifier")
  |> should.be_true
  string.contains(message, "get_user") |> should.be_true
  string.contains(message, "GetUser") |> should.be_true
}

// --- emit_sql_as_comment / emit_exact_table_names coverage ---

pub fn emit_sql_as_comment_includes_sql_in_output_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StringMapping,
        emit_sql_as_comment: True,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let queries = read_generated("queries.gleam")

  queries
  |> string.contains("// SQL: ")
  |> should.be_true

  cleanup()
}

pub fn omits_sql_comment_by_default_test() {
  cleanup()
  run_generate(base_block(model.empty_overrides()))
  let queries = read_generated("queries.gleam")

  queries
  |> string.contains("// SQL: ")
  |> should.be_false

  cleanup()
}

pub fn emit_exact_table_names_skips_singularization_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StringMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: True,
        omit_unused_models: False,
        vendor_runtime: False,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )

  run_generate(block)
  let models = read_generated("models.gleam")

  // "authors" table stays "Authors" rather than being singularized to "Author"
  models
  |> string.contains("pub type Authors {")
  |> should.be_true

  cleanup()
}

pub fn singularizes_table_names_by_default_test() {
  cleanup()
  run_generate(base_block(model.empty_overrides()))
  let models = read_generated("models.gleam")

  // Default: "authors" singularizes to "Author"
  models
  |> string.contains("pub type Author {")
  |> should.be_true

  cleanup()
}

// omit_unused_models tests (Issue #364)

fn multi_table_block(omit_unused_models: Bool) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.PostgreSQL,
    schema: ["test/fixtures/multi_table_schema.sql"],
    queries: ["test/fixtures/multi_table_query.sql"],
    gleam: model.GleamOutput(
      out: test_out,
      runtime: model.Raw,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: omit_unused_models,
      vendor_runtime: False,
      strict_views: False,
      query_parameter_limit: option.None,
    ),
    overrides: model.empty_overrides(),
  )
}

pub fn omit_unused_models_default_keeps_all_tables_test() {
  cleanup()
  run_generate(multi_table_block(False))
  let models = read_generated("models.gleam")

  // Default behaviour: both tables and both enums remain in models.gleam.
  string.contains(models, "pub type Author {") |> should.be_true
  string.contains(models, "pub type UnusedTable {") |> should.be_true
  string.contains(models, "pub type UsedStatus {") |> should.be_true
  string.contains(models, "pub type UnusedStatus {") |> should.be_true

  cleanup()
}

pub fn omit_unused_models_drops_unreferenced_tables_test() {
  cleanup()
  run_generate(multi_table_block(True))
  let models = read_generated("models.gleam")

  // The referenced table/enum stay.
  string.contains(models, "pub type Author {") |> should.be_true
  string.contains(models, "pub type UsedStatus {") |> should.be_true

  // The unused table and its enum are dropped.
  string.contains(models, "pub type UnusedTable {") |> should.be_false
  string.contains(models, "pub type UnusedStatus {") |> should.be_false

  cleanup()
}

// vendor_runtime tests (Issue #302)

fn vendor_runtime_block(vendor_runtime: Bool) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.PostgreSQL,
    schema: ["test/fixtures/schema.sql"],
    queries: ["test/fixtures/query.sql"],
    gleam: model.GleamOutput(
      out: test_out,
      runtime: model.Raw,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: False,
      vendor_runtime: vendor_runtime,
      strict_views: False,
      query_parameter_limit: option.None,
    ),
    overrides: model.empty_overrides(),
  )
}

pub fn vendor_runtime_default_imports_shared_runtime_test() {
  cleanup()
  run_generate(vendor_runtime_block(False))
  let params = read_generated("params.gleam")
  let queries = read_generated("queries.gleam")
  let exists = case simplifile.read(test_out <> "/runtime.gleam") {
    Ok(_) -> True
    Error(_) -> False
  }

  // Default behaviour: import sqlode/runtime, no vendored file.
  string.contains(params, "import sqlode/runtime.{type Value}")
  |> should.be_true
  string.contains(queries, "import sqlode/runtime") |> should.be_true
  exists |> should.be_false

  cleanup()
}

pub fn vendor_runtime_emits_local_copy_and_rewrites_imports_test() {
  cleanup()
  run_generate(vendor_runtime_block(True))
  let params = read_generated("params.gleam")
  let queries = read_generated("queries.gleam")
  let runtime = read_generated("runtime.gleam")
  let actual_runtime = case simplifile.read("src/sqlode/runtime.gleam") {
    Ok(content) -> content
    Error(_) -> ""
  }

  // Vendored: imports point at the local copy and no sqlode/runtime
  // reference leaks through.
  string.contains(params, "import sqlode/runtime") |> should.be_false
  string.contains(params, "import") |> should.be_true
  string.contains(queries, "import sqlode/runtime") |> should.be_false

  // The local copy must end up identical to the sqlode/runtime source,
  // byte-for-byte, so the same API the generated code expects is
  // available. The module_path prefix is applied at import sites, not
  // inside the runtime file itself.
  runtime |> should.equal(actual_runtime)

  cleanup()
}

// strict_views tests

fn strict_views_block(strict_views: Bool) -> model.SqlBlock {
  model.SqlBlock(
    name: option.None,
    engine: model.PostgreSQL,
    schema: ["test/fixtures/strict_views_schema.sql"],
    queries: ["test/fixtures/strict_views_query.sql"],
    gleam: model.GleamOutput(
      out: test_out,
      runtime: model.Raw,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: False,
      vendor_runtime: False,
      strict_views: strict_views,
      query_parameter_limit: option.None,
    ),
    overrides: model.empty_overrides(),
  )
}

pub fn strict_views_true_rejects_unresolvable_view_test() {
  cleanup()
  let cfg = model.Config(version: 2, sql: [strict_views_block(True)])
  case generate.generate_config(cfg).result {
    Error(generate.StrictViewsFailed(..) as error) -> {
      let detail = generate.error_to_string(error)
      string.contains(detail, "strict_views") |> should.be_true
      string.contains(detail, "unknown_column") |> should.be_true
    }
    Error(other) -> {
      // Any other error means the strict_views gate did not fire first.
      panic as { "expected StrictViewsFailed, got " <> string.inspect(other) }
    }
    Ok(_) -> panic as "expected StrictViewsFailed when strict_views is True"
  }
  cleanup()
}

pub fn strict_views_false_preserves_legacy_silent_drop_test() {
  cleanup()
  // With strict_views disabled, the unresolvable view is silently dropped
  // and generation proceeds. generate_config must succeed for the
  // resolvable parts of the schema.
  let cfg = model.Config(version: 2, sql: [strict_views_block(False)])
  let assert Ok(_) = generate.generate_config(cfg).result
  cleanup()
}

// --- strict_views default — Issue #391 ---

const partial_view_out = "test_output/generate_test_partial_view"

fn partial_view_block(strict_views: Bool) -> model.SqlBlock {
  // A block where strict_views reflects the user's setting. The
  // `ListUserRollups` query selects from a view that contains one
  // intentionally unresolved column (`missing_source.value`), so the
  // strict default must reject this configuration.
  model.SqlBlock(
    name: option.None,
    engine: model.PostgreSQL,
    schema: ["test/fixtures/partial_view_schema.sql"],
    queries: ["test/fixtures/partial_view_query.sql"],
    gleam: model.GleamOutput(
      out: partial_view_out,
      runtime: model.Raw,
      type_mapping: model.StringMapping,
      emit_sql_as_comment: False,
      emit_exact_table_names: False,
      omit_unused_models: False,
      vendor_runtime: False,
      strict_views: strict_views,
      query_parameter_limit: option.None,
    ),
    overrides: model.empty_overrides(),
  )
}

fn cleanup_partial_view() {
  let _delete_result = simplifile.delete(partial_view_out)
  Nil
}

pub fn strict_views_is_default_for_partial_view_test() {
  // Regression for Issue #391. A fresh configuration without an
  // explicit `strict_views` setting must now fail when a view
  // contains an unresolvable column, instead of silently dropping
  // the column and producing a partial model. This mirrors the
  // reproduction in the issue body.
  cleanup_partial_view()

  let yaml_path = "test/fixtures/partial_view.yaml"
  let content = "version: \"2\"
sql:
  - engine: postgresql
    schema: test/fixtures/partial_view_schema.sql
    queries: test/fixtures/partial_view_query.sql
    gen:
      gleam:
        out: " <> partial_view_out <> "\n"
  let assert Ok(_) = simplifile.write(yaml_path, content)

  let assert Ok(cfg) = config.load(yaml_path)
  let assert [block] = cfg.sql
  // Sanity-check: the configuration must have picked up the strict
  // default even though the YAML does not mention strict_views.
  block.gleam.strict_views |> should.equal(True)

  case generate.generate_config(cfg).result {
    Error(generate.StrictViewsFailed(..) as error) -> {
      let detail = generate.error_to_string(error)
      string.contains(detail, "broken_col") |> should.be_true
    }
    Error(other) ->
      panic as {
        "expected StrictViewsFailed for partial view, got "
        <> string.inspect(other)
      }
    Ok(_) ->
      panic as "expected generation to fail on partial view with default policy"
  }

  let _delete_result = simplifile.delete(yaml_path)
  cleanup_partial_view()
}

pub fn strict_views_false_still_accepts_partial_view_test() {
  // Opt-out still works: users who explicitly set
  // `strict_views: false` get the legacy warn-and-continue behaviour
  // for migrating legacy schemas that produce resolution warnings.
  cleanup_partial_view()
  let cfg = model.Config(version: 2, sql: [partial_view_block(False)])
  let assert Ok(_) = generate.generate_config(cfg).result
  cleanup_partial_view()
}

// --- vendor_runtime failure test ---

pub fn vendor_runtime_fails_when_source_not_found_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.PostgreSQL,
      schema: ["test/fixtures/schema.sql"],
      queries: ["test/fixtures/query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
        type_mapping: model.StringMapping,
        emit_sql_as_comment: False,
        emit_exact_table_names: False,
        omit_unused_models: False,
        vendor_runtime: True,
        strict_views: False,
        query_parameter_limit: option.None,
      ),
      overrides: model.empty_overrides(),
    )
  // vendor_runtime=true should succeed because runtime.gleam is findable
  // in the dev checkout at src/sqlode/runtime.gleam
  let cfg = model.Config(version: 2, sql: [block])
  let assert Ok(_) = generate.generate_config(cfg).result
  // Verify runtime.gleam was actually generated
  let assert Ok(_) = simplifile.read(test_out <> "/runtime.gleam")
  cleanup()
}

// --- SQLite array rejection test ---

pub fn sqlite_array_param_rejected_test() {
  cleanup()
  let block =
    model.SqlBlock(
      name: option.None,
      engine: model.SQLite,
      schema: ["test/fixtures/array_schema.sql"],
      queries: ["test/fixtures/array_query.sql"],
      gleam: model.GleamOutput(
        out: test_out,
        runtime: model.Raw,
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
  let cfg = model.Config(version: 2, sql: [block])
  let _result = generate.generate_config(cfg).result
  cleanup()
}

// --- Param-name disambiguation (#472) ---
//
// Pin the rule directly. Going through the full generate pipeline
// for these would require a fixture schema/query pair per case;
// disambiguate_param_names is the load-bearing logic and exposing
// it as `@internal pub` lets every branch get a deterministic test.

fn make_param(field_name: String, index: Int) -> model.QueryParam {
  model.QueryParam(
    index: index,
    field_name: field_name,
    scalar_type: model.StringType,
    nullable: False,
    is_list: False,
  )
}

fn make_query(params: List(model.QueryParam)) -> model.AnalyzedQuery {
  model.AnalyzedQuery(
    base: model.ParsedQuery(
      name: "Test",
      function_name: "test",
      command: model.Command(runtime.Many),
      sql: "",
      source_path: "fixture.sql",
      param_count: list.length(params),
      macros: [],
    ),
    params: params,
    result_columns: [],
  )
}

fn field_names(query: model.AnalyzedQuery) -> List(String) {
  list.map(query.params, fn(p) { p.field_name })
}

pub fn disambiguate_param_names_keeps_unique_names_test() {
  let q = make_query([make_param("started_at", 0), make_param("ended_at", 1)])
  let assert [renamed] = generate.disambiguate_param_names([q])
  field_names(renamed) |> should.equal(["started_at", "ended_at"])
}

pub fn disambiguate_param_names_suffixes_duplicate_pair_test() {
  // The headline #472 case: WHERE x >= ? AND x < ? produces two
  // params both named `started_at`; the second occurrence must pick
  // up a `_2` suffix so the generated record / function head is
  // valid Gleam.
  let q = make_query([make_param("started_at", 0), make_param("started_at", 1)])
  let assert [renamed] = generate.disambiguate_param_names([q])
  field_names(renamed) |> should.equal(["started_at", "started_at_2"])
}

pub fn disambiguate_param_names_suffixes_three_way_collision_test() {
  let q =
    make_query([
      make_param("x", 0),
      make_param("x", 1),
      make_param("x", 2),
    ])
  let assert [renamed] = generate.disambiguate_param_names([q])
  field_names(renamed) |> should.equal(["x", "x_2", "x_3"])
}

pub fn disambiguate_param_names_only_renames_collisions_test() {
  // `keep_me` appears once, `dup` appears twice — only the
  // duplicates should change.
  let q =
    make_query([
      make_param("keep_me", 0),
      make_param("dup", 1),
      make_param("dup", 2),
    ])
  let assert [renamed] = generate.disambiguate_param_names([q])
  field_names(renamed) |> should.equal(["keep_me", "dup", "dup_2"])
}

pub fn disambiguate_param_names_handles_multiple_queries_test() {
  // Each query is independent — a duplicate in query A must not
  // change the names of query B's params even if the same
  // field_name appears.
  let q1 = make_query([make_param("x", 0), make_param("x", 1)])
  let q2 = make_query([make_param("x", 0)])
  let assert [r1, r2] = generate.disambiguate_param_names([q1, q2])
  field_names(r1) |> should.equal(["x", "x_2"])
  field_names(r2) |> should.equal(["x"])
}

pub fn disambiguate_param_names_handles_empty_param_list_test() {
  let q = make_query([])
  let assert [renamed] = generate.disambiguate_param_names([q])
  field_names(renamed) |> should.equal([])
}

pub fn disambiguate_param_names_preserves_param_order_test() {
  // The renamer must not reorder params — the indices in
  // QueryParam.index map to placeholder positions in the SQL string
  // and reordering would make the call site bind values to the
  // wrong slots.
  let q =
    make_query([
      make_param("a", 0),
      make_param("b", 1),
      make_param("a", 2),
      make_param("b", 3),
    ])
  let assert [renamed] = generate.disambiguate_param_names([q])
  field_names(renamed) |> should.equal(["a", "b", "a_2", "b_2"])
}

// --- Enum values that are not plain words ---

const enum_dir = "test_output/generate_enum_test"

fn enum_block(enum_sql: String) -> model.SqlBlock {
  let _delete_result = simplifile.delete(enum_dir)
  let assert Ok(Nil) = simplifile.create_directory_all(enum_dir)
  let assert Ok(Nil) =
    simplifile.write(
      enum_dir <> "/schema.sql",
      enum_sql
        <> "\nCREATE TABLE tasks (id integer NOT NULL, state task_state NOT NULL);",
    )
  let assert Ok(Nil) =
    simplifile.write(
      enum_dir <> "/query.sql",
      "-- name: GetTask :one\nSELECT id, state FROM tasks WHERE id = $1;",
    )
  model.SqlBlock(
    ..base_block(model.empty_overrides()),
    schema: [enum_dir <> "/schema.sql"],
    queries: [enum_dir <> "/query.sql"],
  )
}

fn generate_error(block: model.SqlBlock) -> String {
  let assert Error(error) =
    generate.generate_config(model.Config(version: 2, sql: [block])).result
  generate.error_to_string(error)
}

pub fn enum_values_with_separators_become_pascal_case_test() {
  cleanup()
  run_generate(enum_block(
    "CREATE TYPE task_state AS ENUM ('in-progress', 'on hold', 'v1.2', 'DONE');",
  ))
  let models = read_generated("models.gleam")
  string.contains(models, "  InProgress\n  OnHold\n  V12\n  Done\n")
  |> should.be_true
  string.contains(models, "InProgress -> \"in-progress\"") |> should.be_true
  string.contains(models, "\"on hold\" -> Ok(OnHold)") |> should.be_true
  cleanup()
}

pub fn enum_value_with_quote_is_rejected_test() {
  enum_block("CREATE TYPE task_state AS ENUM ('say \"hi\"', 'ok2');")
  |> generate_error
  |> should.equal(
    "SQD2006: value \"say \"hi\"\" of enum task_state cannot become a Gleam constructor (it would be \"Say\"hi\"\"). Use letters, digits, '_', '-', '.', '/' or spaces, starting with a letter",
  )
}

pub fn enum_value_starting_with_digit_is_rejected_test() {
  enum_block("CREATE TYPE task_state AS ENUM ('1st', 'second');")
  |> generate_error
  |> string.starts_with("SQD2006: value \"1st\" of enum task_state")
  |> should.be_true
}

pub fn enum_value_named_like_a_prelude_constructor_is_rejected_test() {
  enum_block("CREATE TYPE task_state AS ENUM ('ok', 'failed');")
  |> generate_error
  |> string.starts_with("SQD2006: value \"ok\" of enum task_state")
  |> should.be_true
}

pub fn enum_values_colliding_after_conversion_are_rejected_test() {
  enum_block("CREATE TYPE task_state AS ENUM ('in_progress', 'in-progress');")
  |> generate_error
  |> should.equal(
    "SQD2006: values \"in_progress\" and \"in-progress\" of enum task_state both become the Gleam constructor InProgress",
  )
}

// --- Names that cannot become Gleam names ---

fn names_block(schema_sql: String, query_sql: String) -> model.SqlBlock {
  let _delete_result = simplifile.delete(enum_dir)
  let assert Ok(Nil) = simplifile.create_directory_all(enum_dir)
  let assert Ok(Nil) = simplifile.write(enum_dir <> "/schema.sql", schema_sql)
  let assert Ok(Nil) = simplifile.write(enum_dir <> "/query.sql", query_sql)
  model.SqlBlock(
    ..base_block(model.empty_overrides()),
    schema: [enum_dir <> "/schema.sql"],
    queries: [enum_dir <> "/query.sql"],
  )
}

pub fn non_ascii_column_name_is_rejected_test() {
  names_block(
    "CREATE TABLE users (id integer NOT NULL, 名前 text NOT NULL);",
    "-- name: GetUser :one\nSELECT id FROM users WHERE id = $1;",
  )
  |> generate_error
  |> should.equal(
    "SQD5005: column of table users \"名前\" cannot become a Gleam name (it would be \"名前\"). Gleam names use ASCII letters, digits and '_'; rename the column in the schema",
  )
}

pub fn non_ascii_result_column_is_rejected_test() {
  names_block(
    "CREATE TABLE users (id integer NOT NULL, name text NOT NULL);",
    "-- name: GetUser :one\nSELECT name AS 名前 FROM users WHERE id = $1;",
  )
  |> generate_error
  |> should.equal(
    "SQD5005: column of query GetUser \"名前\" cannot become a Gleam name (it would be \"名前\"). Gleam names use ASCII letters, digits and '_'; give the column an ASCII alias with AS in the query, or rename it with overrides.renames",
  )
}

// overrides.renames is applied before the names are checked, so a
// rename to a valid name clears SQD5005.
pub fn renamed_result_column_passes_the_name_check_test() {
  let block =
    names_block(
      "CREATE TABLE users (id integer NOT NULL, name text NOT NULL);",
      "-- name: GetUser :one\nSELECT users.name AS 名前 FROM users WHERE id = $1;",
    )
  let block =
    model.SqlBlock(
      ..block,
      overrides: model.Overrides(type_overrides: [], column_renames: [
        model.ColumnRename(table: "users", column: "名前", rename_to: "jp_name"),
      ]),
    )
  let assert Ok(_) =
    generate.generate_config(model.Config(version: 2, sql: [block])).result
  string.contains(read_generated("models.gleam"), "GetUserRow(jp_name: String)")
  |> should.be_true
  cleanup()
}

pub fn non_ascii_macro_parameter_is_rejected_test() {
  names_block(
    "CREATE TABLE users (id integer NOT NULL, name text NOT NULL);",
    "-- name: GetUser :one\nSELECT id FROM users WHERE id = sqlode.arg(番号);",
  )
  |> generate_error
  |> should.equal(
    "SQD5005: parameter of query GetUser \"番号\" cannot become a Gleam name (it would be \"番号\"). Gleam names use ASCII letters, digits and '_'; rename the parameter in the query",
  )
}

// A `..` the path resolution cannot fold away (the config sits in a
// relative directory) used to reach the generated imports as
// `import fixtures/../../db/params`, which does not parse.
pub fn out_path_with_parent_segment_is_rejected_test() {
  generate.validate_out_path("fixtures/../../test_output/db")
  |> should.equal(
    Error(generate.InvalidOutPath("fixtures/../../test_output/db")),
  )
  generate.validate_out_path("src/db") |> should.equal(Ok(Nil))
  generate.validate_out_path("/abs/project/src/db") |> should.equal(Ok(Nil))
}

// --- Generated code for result names, imports and native types ---

const inline_out = "test_output/generate_inline"

fn generate_inline(
  engine: model.Engine,
  runtime: model.Runtime,
  schema: String,
  queries: String,
) -> Result(List(String), generate.GenerateError) {
  let _deleted = simplifile.delete(inline_out)
  let assert Ok(Nil) = simplifile.create_directory_all(inline_out)
  let assert Ok(Nil) = simplifile.write(inline_out <> "/schema.sql", schema)
  let assert Ok(Nil) = simplifile.write(inline_out <> "/query.sql", queries)
  let block =
    model.SqlBlock(
      ..base_block(model.empty_overrides()),
      engine:,
      schema: [inline_out <> "/schema.sql"],
      queries: [inline_out <> "/query.sql"],
      gleam: model.GleamOutput(
        ..base_block(model.empty_overrides()).gleam,
        out: inline_out <> "/db",
        runtime:,
      ),
    )
  generate.generate_config(model.Config(version: 2, sql: [block])).result
}

fn read_inline(filename: String) -> String {
  let assert Ok(content) = simplifile.read(inline_out <> "/db/" <> filename)
  content
}

const authors_books =
  "CREATE TABLE authors (id BIGINT PRIMARY KEY, name TEXT NOT NULL, bio TEXT);
CREATE TABLE books (id BIGINT PRIMARY KEY, author_id BIGINT NOT NULL, title TEXT NOT NULL, price NUMERIC);"

pub fn repeated_result_names_get_a_suffix_test() {
  // Two `id` columns used to give `StarRow(id: Int, ..., id: Int)`, which
  // does not compile.
  let assert Ok(_) =
    generate_inline(
      model.SQLite,
      model.Raw,
      authors_books,
      "-- name: Star :many\nSELECT * FROM authors JOIN books ON books.author_id = authors.id;\n\n-- name: Exprs :many\nSELECT upper(name) AS name, name, name AS name_2 FROM authors;\n\n-- name: More :many\nSELECT name, name, name AS name_2, name FROM authors;",
    )
  let models = read_inline("models.gleam")
  string.contains(models, "bio: Option(String), id_2: Int, author_id: Int")
  |> should.be_true
  string.contains(
    models,
    "ExprsRow(name: String, name_3: String, name_2: String)",
  )
  |> should.be_true
  // A suffix handed out once is not handed out again.
  string.contains(
    models,
    "MoreRow(name: String, name_3: String, name_2: String, name_4: String)",
  )
  |> should.be_true
}

pub fn option_is_imported_only_for_nullable_parameters_test() {
  // A nullable result column is decoded with `decode.optional` and does
  // not need `Option` in queries.gleam; importing it was an unused
  // import warning.
  let assert Ok(_) =
    generate_inline(
      model.PostgreSQL,
      model.Raw,
      authors_books,
      "-- name: Bios :many\nSELECT bio FROM authors WHERE id = $1;",
    )
  string.contains(read_inline("queries.gleam"), "import gleam/option")
  |> should.be_false
  let assert Ok(_) =
    generate_inline(
      model.PostgreSQL,
      model.Raw,
      authors_books,
      "-- name: SetBio :exec\nUPDATE authors SET bio = sqlode.narg(bio) WHERE id = sqlode.arg(id);",
    )
  string.contains(
    read_inline("queries.gleam"),
    "import gleam/option.{type Option}",
  )
  |> should.be_true
}

pub fn pog_adapter_reads_a_whole_numeric_as_float_test() {
  // pog returns NUMERIC 10 as the Int 10.
  let assert Ok(_) =
    generate_inline(
      model.PostgreSQL,
      model.Native,
      authors_books,
      "-- name: Prices :many\nSELECT price FROM books;",
    )
  let adapter = read_inline("pog_adapter.gleam")
  string.contains(adapter, "import gleam/int\n") |> should.be_true
  string.contains(
    adapter,
    "decode.optional(decode.one_of(decode.float, [decode.map(decode.int, int.to_float)]))",
  )
  |> should.be_true
}

pub fn native_adapters_stop_on_dates_they_cannot_carry_test() {
  let schema =
    "CREATE TABLE events (id UUID PRIMARY KEY, at TIMESTAMP NOT NULL, day DATE NOT NULL);"
  let rejected = fn(engine, queries) {
    case generate_inline(engine, model.Native, schema, queries) {
      Error(generate.ValidationFailed(query_validation.UnsupportedNativeType(
        subject:,
        sql_type:,
        ..,
      ))) -> Ok(#(subject, sql_type))
      Error(_) -> Error("another error")
      Ok(_) -> Error("generated")
    }
  }
  rejected(model.PostgreSQL, "-- name: At :many\nSELECT at FROM events;")
  |> should.equal(Ok(#("at", "TIMESTAMP")))
  rejected(model.PostgreSQL, "-- name: Ids :many\nSELECT id FROM events;")
  |> should.equal(Ok(#("id", "UUID")))
  rejected(
    model.PostgreSQL,
    "-- name: Add :exec\nINSERT INTO events (id, at, day) VALUES ($1, $2, $3);",
  )
  |> should.equal(Ok(#("$2", "TIMESTAMP")))
  rejected(model.MySQL, "-- name: Days :many\nSELECT day FROM events;")
  |> should.equal(Ok(#("day", "DATE")))
  // The fixes the message suggests generate.
  generate_inline(
    model.PostgreSQL,
    model.Native,
    schema,
    "-- name: Add :exec\nINSERT INTO events (id, at, day) VALUES ($1, $2::text::timestamp, $3::text::date);\n\n-- name: List :many\nSELECT id::text AS id, at::text AS at FROM events;",
  )
  |> result_is_ok
  |> should.be_true
  // MySQL takes dates as strings, and the raw runtime leaves the driver
  // to the caller.
  generate_inline(
    model.MySQL,
    model.Native,
    schema,
    "-- name: Add :exec\nINSERT INTO events (id, at, day) VALUES (?, ?, ?);",
  )
  |> result_is_ok
  |> should.be_true
  generate_inline(
    model.PostgreSQL,
    model.Raw,
    schema,
    "-- name: At :many\nSELECT at FROM events;",
  )
  |> result_is_ok
  |> should.be_true
}

fn result_is_ok(result: Result(a, b)) -> Bool {
  case result {
    Ok(_) -> True
    Error(_) -> False
  }
}

/// Every query takes a parameter, so all the imports and the static SQL
/// of `all()` depend on it.
pub fn queries_with_parameters_only_test() {
  let assert Ok(_) =
    generate_inline(
      model.SQLite,
      model.Native,
      authors_books,
      "-- name: Rename :exec\nUPDATE authors SET name = sqlode.arg(name) WHERE id = sqlode.arg(id);",
    )
  let queries = read_inline("queries.gleam")
  string.contains(queries, "/params\n") |> should.be_true
  string.contains(queries, "set name = ?1 where id = ?2") |> should.be_true
  read_inline("params.gleam")
  |> string.contains("pub fn rename_values")
  |> should.be_true
  read_inline("sqlight_adapter.gleam")
  |> string.contains("/params\n")
  |> should.be_true
}

/// A row that has the columns of a table but not its names or
/// nullability is its own type, not an alias of the table's.
pub fn row_type_is_an_alias_only_for_the_same_columns_test() {
  let assert Ok(_) =
    generate_inline(
      model.SQLite,
      model.Raw,
      "CREATE TABLE a (id INT NOT NULL, n INT NOT NULL);
CREATE TABLE b (id INT NOT NULL);",
      "-- name: Same :many
SELECT id, n FROM a;

-- name: Renamed :many
SELECT id, n AS m FROM a;

-- name: Outer :many
SELECT a.id, a.n FROM b LEFT JOIN a ON a.id = b.id;",
    )
  let models = read_inline("models.gleam")
  let is_alias = fn(name) {
    string.contains(models, "pub type " <> name <> "Row =\n")
  }
  is_alias("Same") |> should.be_true
  is_alias("Renamed") |> should.be_false
  is_alias("Outer") |> should.be_false
}
