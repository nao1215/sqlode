import gleam/list
import gleam/option
import gleam/string
import gleeunit
import gleeunit/should
import metamon
import metamon/generator
import sqlode/internal/lexer.{
  BackslashEscapes, BitPrefix, Comma, Dot, EscapePrefix, HexPrefix, Ident,
  Keyword, LParen, NationalPrefix, NoPrefix, NumberLit, Operator, Placeholder,
  QuoteDoubling, QuotedIdent, RParen, Semicolon, Star, StringLit, UnicodePrefix,
}
import sqlode/internal/model

pub fn main() {
  gleeunit.main()
}

// --- Basic token tests ---

pub fn simple_select_test() {
  lexer.tokenize("SELECT id, name FROM authors;", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Ident("id"),
    Comma,
    Ident("name"),
    Keyword("from"),
    Ident("authors"),
    Semicolon,
  ])
}

pub fn select_star_test() {
  lexer.tokenize("SELECT * FROM users", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Star,
    Keyword("from"),
    Ident("users"),
  ])
}

pub fn create_table_test() {
  lexer.tokenize(
    "CREATE TABLE authors (id BIGSERIAL PRIMARY KEY, name TEXT NOT NULL);",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("create"),
    Keyword("table"),
    Ident("authors"),
    LParen,
    Ident("id"),
    Keyword("bigserial"),
    Keyword("primary"),
    Keyword("key"),
    Comma,
    Ident("name"),
    Ident("TEXT"),
    Keyword("not"),
    Keyword("null"),
    RParen,
    Semicolon,
  ])
}

// --- String literal tests ---

pub fn string_literal_test() {
  lexer.tokenize("SELECT 'hello world'", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hello world", NoPrefix, QuoteDoubling),
  ])
}

pub fn escaped_single_quote_test() {
  lexer.tokenize("SELECT 'it''s'", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("it's", NoPrefix, QuoteDoubling),
  ])
}

pub fn dollar_quoted_string_postgresql_test() {
  lexer.tokenize("SELECT $$hello 'world' -- not comment$$", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hello 'world' -- not comment", NoPrefix, QuoteDoubling),
  ])
}

pub fn tagged_dollar_quoted_string_postgresql_test() {
  lexer.tokenize("SELECT $tag$hello $1 world$tag$, id", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hello $1 world", NoPrefix, QuoteDoubling),
    Comma,
    Ident("id"),
  ])
}

pub fn nested_dollar_quoted_tags_postgresql_test() {
  lexer.tokenize(
    "SELECT $outer$contains $$inner$$ text$outer$",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("select"),
    StringLit("contains $$inner$$ text", NoPrefix, QuoteDoubling),
  ])
}

// --- Comment tests ---

pub fn line_comment_stripped_test() {
  lexer.tokenize(
    "SELECT id -- this is a comment\nFROM authors",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("select"),
    Ident("id"),
    Keyword("from"),
    Ident("authors"),
  ])
}

pub fn block_comment_stripped_test() {
  lexer.tokenize("SELECT /* comment */ id FROM authors", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Ident("id"),
    Keyword("from"),
    Ident("authors"),
  ])
}

pub fn nested_block_comment_test() {
  lexer.tokenize(
    "SELECT /* outer /* inner */ still outer */ id FROM authors",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("select"),
    Ident("id"),
    Keyword("from"),
    Ident("authors"),
  ])
}

pub fn mysql_hash_comment_test() {
  lexer.tokenize("SELECT id # comment\nFROM users", model.MySQL)
  |> should.equal([
    Keyword("select"),
    Ident("id"),
    Keyword("from"),
    Ident("users"),
  ])
}

// --- Quoted identifier tests ---

pub fn double_quoted_identifier_postgresql_test() {
  lexer.tokenize("SELECT \"user\" FROM \"my table\"", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    QuotedIdent("user"),
    Keyword("from"),
    QuotedIdent("my table"),
  ])
}

pub fn backtick_identifier_mysql_test() {
  lexer.tokenize("SELECT `order` FROM `my table`", model.MySQL)
  |> should.equal([
    Keyword("select"),
    QuotedIdent("order"),
    Keyword("from"),
    QuotedIdent("my table"),
  ])
}

pub fn bracket_identifier_sqlite_test() {
  lexer.tokenize("SELECT [order] FROM [my table]", model.SQLite)
  |> should.equal([
    Keyword("select"),
    QuotedIdent("order"),
    Keyword("from"),
    QuotedIdent("my table"),
  ])
}

pub fn double_quoted_identifier_with_escaped_quote_postgresql_test() {
  lexer.tokenize("SELECT \"foo\"\"bar\"", model.PostgreSQL)
  |> should.equal([Keyword("select"), QuotedIdent("foo\"bar")])
}

pub fn double_quoted_identifier_with_escaped_quote_sqlite_test() {
  lexer.tokenize("SELECT \"foo\"\"bar\"", model.SQLite)
  |> should.equal([Keyword("select"), QuotedIdent("foo\"bar")])
}

pub fn backtick_identifier_with_escaped_backtick_mysql_test() {
  lexer.tokenize("SELECT `foo``bar`", model.MySQL)
  |> should.equal([Keyword("select"), QuotedIdent("foo`bar")])
}

pub fn mysql_double_quoted_string_with_escaped_quote_test() {
  lexer.tokenize("SELECT \"hi\"\"there\"", model.MySQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hi\"there", NoPrefix, BackslashEscapes),
  ])
}

// Bracket identifiers in SQLite have no escape mechanism for ];
// the first ] closes the identifier and any trailing ] is parsed separately.
pub fn bracket_identifier_no_escape_sqlite_test() {
  let tokens = lexer.tokenize("SELECT [a]]b]", model.SQLite)
  case tokens {
    [Keyword("select"), QuotedIdent("a"), ..] -> Nil
    _ -> panic as "bracket identifier should terminate at first ]"
  }
}

pub fn rollup_cube_sets_are_keywords_test() {
  lexer.tokenize("GROUP BY ROLLUP, CUBE, GROUPING SETS", model.PostgreSQL)
  |> should.equal([
    Keyword("group"),
    Keyword("by"),
    Keyword("rollup"),
    Comma,
    Keyword("cube"),
    Comma,
    Ident("GROUPING"),
    Keyword("sets"),
  ])
}

// --- JSON / Array operator tokenization (PostgreSQL) ---

pub fn json_arrow_extract_operators_test() {
  lexer.tokenize("data->'a' #> '{b,c}' #>> '{d}'", model.PostgreSQL)
  |> should.equal([
    Ident("data"),
    Operator("->"),
    StringLit("a", NoPrefix, QuoteDoubling),
    Operator("#>"),
    StringLit("{b,c}", NoPrefix, QuoteDoubling),
    Operator("#>>"),
    StringLit("{d}", NoPrefix, QuoteDoubling),
  ])
}

pub fn json_containment_operators_test() {
  lexer.tokenize("a @> b AND c <@ d", model.PostgreSQL)
  |> should.equal([
    Ident("a"),
    Operator("@>"),
    Ident("b"),
    Keyword("and"),
    Ident("c"),
    Operator("<@"),
    Ident("d"),
  ])
}

pub fn jsonb_key_existence_operators_test() {
  lexer.tokenize("a ?| b AND c ?& d", model.PostgreSQL)
  |> should.equal([
    Ident("a"),
    Operator("?|"),
    Ident("b"),
    Keyword("and"),
    Ident("c"),
    Operator("?&"),
    Ident("d"),
  ])
}

pub fn array_overlap_operator_test() {
  lexer.tokenize("a && b", model.PostgreSQL)
  |> should.equal([Ident("a"), Operator("&&"), Ident("b")])
}

// `?` alone must still tokenize as a SQLite/MySQL placeholder when no
// `|` or `&` follows.
pub fn bare_question_mark_still_placeholder_test() {
  lexer.tokenize("WHERE id = ?", model.SQLite)
  |> should.equal([
    Keyword("where"),
    Ident("id"),
    Operator("="),
    Placeholder("?"),
  ])
}

// --- Prefixed string literals: E'..', U&'..', B'..', X'..', N'..' ---

pub fn pg_escape_string_literal_test() {
  lexer.tokenize("SELECT E'hello'", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hello", EscapePrefix, BackslashEscapes),
  ])
}

pub fn pg_escape_string_lowercase_e_test() {
  lexer.tokenize("SELECT e'hello'", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hello", EscapePrefix, BackslashEscapes),
  ])
}

pub fn bit_string_literal_test() {
  lexer.tokenize("SELECT B'1010'", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("1010", BitPrefix, QuoteDoubling),
  ])
}

pub fn hex_string_literal_test() {
  lexer.tokenize("SELECT X'ff'", model.PostgreSQL)
  |> should.equal([Keyword("select"), StringLit("ff", HexPrefix, QuoteDoubling)])
}

pub fn unicode_string_literal_test() {
  lexer.tokenize("SELECT U&'\\0061'", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("\\0061", UnicodePrefix, QuoteDoubling),
  ])
}

pub fn national_string_literal_test() {
  // SQL standard N'...' for national character strings.
  lexer.tokenize("SELECT N'hello'", model.MySQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hello", NationalPrefix, BackslashEscapes),
  ])
}

// `Email` (Ident starting with E) must still tokenize as Ident, not as
// an E-prefixed string.
pub fn ident_starting_with_e_is_still_ident_test() {
  lexer.tokenize("SELECT Email FROM users", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Ident("Email"),
    Keyword("from"),
    Ident("users"),
  ])
}

pub fn mysql_hex_literal_0x_test() {
  lexer.tokenize("SELECT 0xFF", model.MySQL)
  |> should.equal([Keyword("select"), NumberLit("0xFF")])
}

pub fn mysql_hex_literal_lowercase_0x_test() {
  lexer.tokenize("SELECT 0xabc", model.MySQL)
  |> should.equal([Keyword("select"), NumberLit("0xabc")])
}

// 0 followed by a non-hex char is still a regular number followed by
// whatever (here, a comma).
pub fn zero_alone_is_number_test() {
  lexer.tokenize("SELECT 0, 1", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    NumberLit("0"),
    Comma,
    NumberLit("1"),
  ])
}

// --- Placeholder tests ---

pub fn postgresql_placeholder_test() {
  lexer.tokenize("WHERE id = $1 AND name = $2", model.PostgreSQL)
  |> should.equal([
    Keyword("where"),
    Ident("id"),
    Operator("="),
    Placeholder("$1"),
    Keyword("and"),
    Ident("name"),
    Operator("="),
    Placeholder("$2"),
  ])
}

pub fn mysql_placeholder_test() {
  lexer.tokenize("WHERE id = ?", model.MySQL)
  |> should.equal([
    Keyword("where"),
    Ident("id"),
    Operator("="),
    Placeholder("?"),
  ])
}

pub fn sqlite_named_placeholder_test() {
  lexer.tokenize("WHERE id = :user_id AND name = @name", model.SQLite)
  |> should.equal([
    Keyword("where"),
    Ident("id"),
    Operator("="),
    Placeholder(":user_id"),
    Keyword("and"),
    Ident("name"),
    Operator("="),
    Placeholder("@name"),
  ])
}

pub fn sqlite_numbered_placeholder_test() {
  lexer.tokenize("WHERE id = ?1", model.SQLite)
  |> should.equal([
    Keyword("where"),
    Ident("id"),
    Operator("="),
    Placeholder("?1"),
  ])
}

// --- Operator tests ---

pub fn postgresql_typecast_test() {
  lexer.tokenize("$1::int", model.PostgreSQL)
  |> should.equal([Placeholder("$1"), Operator("::"), Ident("int")])
}

pub fn comparison_operators_test() {
  lexer.tokenize("a >= b AND c <> d", model.PostgreSQL)
  |> should.equal([
    Ident("a"),
    Operator(">="),
    Ident("b"),
    Keyword("and"),
    Ident("c"),
    Operator("<>"),
    Ident("d"),
  ])
}

pub fn json_operators_test() {
  lexer.tokenize("data->>'key'", model.PostgreSQL)
  |> should.equal([
    Ident("data"),
    Operator("->>"),
    StringLit("key", NoPrefix, QuoteDoubling),
  ])
}

// --- Number tests ---

pub fn integer_literal_test() {
  lexer.tokenize("SELECT 42", model.PostgreSQL)
  |> should.equal([Keyword("select"), NumberLit("42")])
}

pub fn float_literal_test() {
  lexer.tokenize("SELECT 3.14", model.PostgreSQL)
  |> should.equal([Keyword("select"), NumberLit("3.14")])
}

// --- Schema-qualified identifier tests ---

pub fn schema_qualified_table_test() {
  lexer.tokenize("SELECT * FROM public.users", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Star,
    Keyword("from"),
    Ident("public"),
    Dot,
    Ident("users"),
  ])
}

// --- Complex SQL tests ---

pub fn semicolon_in_string_literal_test() {
  lexer.tokenize("INSERT INTO t VALUES ('a;b;c')", model.PostgreSQL)
  |> should.equal([
    Keyword("insert"),
    Keyword("into"),
    Ident("t"),
    Keyword("values"),
    LParen,
    StringLit("a;b;c", NoPrefix, QuoteDoubling),
    RParen,
  ])
}

pub fn comment_in_create_table_test() {
  lexer.tokenize(
    "CREATE TABLE t (\n  id INT, -- primary key\n  name TEXT\n);",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("create"),
    Keyword("table"),
    Ident("t"),
    LParen,
    Ident("id"),
    Ident("INT"),
    Comma,
    Ident("name"),
    Ident("TEXT"),
    RParen,
    Semicolon,
  ])
}

pub fn subquery_tokens_test() {
  lexer.tokenize(
    "SELECT * FROM (SELECT id FROM users) AS sub",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("select"),
    Star,
    Keyword("from"),
    LParen,
    Keyword("select"),
    Ident("id"),
    Keyword("from"),
    Ident("users"),
    RParen,
    Keyword("as"),
    Ident("sub"),
  ])
}

pub fn create_temporary_table_test() {
  lexer.tokenize("CREATE TEMPORARY TABLE tmp (id INT)", model.PostgreSQL)
  |> should.equal([
    Keyword("create"),
    Keyword("temporary"),
    Keyword("table"),
    Ident("tmp"),
    LParen,
    Ident("id"),
    Ident("INT"),
    RParen,
  ])
}

pub fn enum_with_escaped_quotes_test() {
  // `type` is no longer reserved as a keyword (#479) so it lexes as
  // a case-preserving Ident — `CREATE TYPE` (uppercase) tokenises
  // as `Keyword("create"), Ident("TYPE")`. Schema parsing handles
  // the case insensitivity downstream.
  lexer.tokenize(
    "CREATE TYPE status AS ENUM ('it''s', 'ok');",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("create"),
    Ident("TYPE"),
    Ident("status"),
    Keyword("as"),
    Keyword("enum"),
    LParen,
    StringLit("it's", NoPrefix, QuoteDoubling),
    Comma,
    StringLit("ok", NoPrefix, QuoteDoubling),
    RParen,
    Semicolon,
  ])
}

pub fn mysql_double_quote_as_string_test() {
  lexer.tokenize("SELECT \"hello\"", model.MySQL)
  |> should.equal([
    Keyword("select"),
    StringLit("hello", NoPrefix, BackslashEscapes),
  ])
}

pub fn table_alias_tokens_test() {
  lexer.tokenize("SELECT u.name FROM users u", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Ident("u"),
    Dot,
    Ident("name"),
    Keyword("from"),
    Ident("users"),
    Ident("u"),
  ])
}

// --- Malformed input robustness ---
// These tests verify the lexer does not panic on malformed SQL. Exact
// tokenization of invalid input is not specified; we only require that
// tokenize returns a list without crashing.

pub fn empty_input_test() {
  lexer.tokenize("", model.PostgreSQL) |> should.equal([])
}

pub fn whitespace_only_input_test() {
  lexer.tokenize("   \n\t  ", model.PostgreSQL) |> should.equal([])
}

pub fn unterminated_string_literal_does_not_panic_test() {
  let tokens = lexer.tokenize("SELECT 'unclosed", model.PostgreSQL)
  tokens |> list.is_empty |> should.be_false
}

pub fn unterminated_block_comment_does_not_panic_test() {
  let tokens = lexer.tokenize("SELECT 1 /* no end", model.PostgreSQL)
  tokens |> list.is_empty |> should.be_false
}

pub fn unterminated_dollar_quoted_string_does_not_panic_test() {
  let tokens = lexer.tokenize("SELECT $$no end", model.PostgreSQL)
  tokens |> list.is_empty |> should.be_false
}

pub fn only_operators_input_does_not_panic_test() {
  let tokens = lexer.tokenize("= > < <= >= <>", model.PostgreSQL)
  tokens |> list.is_empty |> should.be_false
}

// --- Issue #513: keyword case consistency ---

/// `INSERT OR IGNORE / ABORT / FAIL` previously rendered as `insert
/// or IGNORE / ABORT / FAIL` because `IGNORE` / `ABORT` / `FAIL`
/// were not in the keyword list and survived as preserved-case
/// `Ident`s while their `INSERT` / `OR` / `INTO` siblings lowercased
/// via the `Keyword` token path. They are now keywords and lowercase
/// uniformly with the rest of the rendered SQL.
pub fn insert_or_ignore_renders_consistently_lowercased_test() {
  let opts =
    lexer.TokenRenderOptions(
      uppercase_keywords: False,
      preserve_quotes: True,
      engine: option.None,
    )
  let rendered =
    "INSERT OR IGNORE INTO post_tags (post_id, tag) VALUES (?, ?)"
    |> lexer.tokenize(model.SQLite)
    |> lexer.tokens_to_string(opts)
  rendered
  |> should.equal("insert or ignore into post_tags(post_id, tag) values(?, ?)")
}

pub fn insert_or_abort_renders_consistently_lowercased_test() {
  let opts =
    lexer.TokenRenderOptions(
      uppercase_keywords: False,
      preserve_quotes: True,
      engine: option.None,
    )
  let rendered =
    "INSERT OR ABORT INTO t VALUES (1)"
    |> lexer.tokenize(model.SQLite)
    |> lexer.tokens_to_string(opts)
  rendered |> should.equal("insert or abort into t values(1)")
}

pub fn insert_or_fail_renders_consistently_lowercased_test() {
  let opts =
    lexer.TokenRenderOptions(
      uppercase_keywords: False,
      preserve_quotes: True,
      engine: option.None,
    )
  let rendered =
    "INSERT OR FAIL INTO t VALUES (1)"
    |> lexer.tokenize(model.SQLite)
    |> lexer.tokens_to_string(opts)
  rendered |> should.equal("insert or fail into t values(1)")
}

// --- Round trip: tokens written back by tokens_to_string lex the same ---

/// Pieces that may appear inside a string literal. The tricky ones are
/// quotes, backslashes and text that looks like a placeholder.
fn string_body_piece(
  engine: model.Engine,
  prefix: String,
) -> generator.Generator(String) {
  let plain = ["a", "Z", " ", "\"", "`", "$1", "?", ":n", "--", "/*"]
  let escaped = case engine, prefix {
    model.MySQL, _ | _, "E" -> ["\\'", "\\\\", "\\n", "\\\"", "''"]
    _, _ -> ["''", "\\"]
  }
  generator.element_of(list.append(plain, escaped))
}

fn string_literal(engine: model.Engine) -> generator.Generator(String) {
  let prefixes = case engine {
    model.PostgreSQL -> ["", "E", "e", "N", "U&"]
    model.MySQL -> ["", "N"]
    model.SQLite -> [""]
  }
  use prefix <- generator.bind(generator.element_of(prefixes))
  use pieces <- generator.map(generator.list_of(
    string_body_piece(engine, string.uppercase(prefix)),
    length: generator.range(from: 0, to: 5),
  ))
  prefix <> "'" <> string.concat(pieces) <> "'"
}

fn quoted_identifier(engine: model.Engine) -> generator.Generator(String) {
  let #(open, close, pieces) = case engine {
    model.MySQL -> #("`", "`", ["a", "``", "\"", " ", "'"])
    _ -> #("\"", "\"", ["a", "\"\"", "`", " ", "'"])
  }
  use parts <- generator.map(generator.list_of(
    generator.element_of(pieces),
    length: generator.range(from: 1, to: 4),
  ))
  open <> string.concat(parts) <> close
}

fn sql_fragment(engine: model.Engine) -> generator.Generator(String) {
  let placeholder = case engine {
    model.PostgreSQL -> "$1"
    model.MySQL -> "?"
    model.SQLite -> "?1"
  }
  generator.one_of([
    string_literal(engine),
    quoted_identifier(engine),
    generator.element_of([
      "SELECT", "id", "=", placeholder, ",", "(", ")", "AND", "X'ff'", "42",
    ]),
  ])
}

fn assert_round_trip(engine: model.Engine) -> Nil {
  metamon.forall(
    generator.list_of(
      sql_fragment(engine),
      length: generator.range(from: 1, to: 8),
    ),
    fn(fragments) {
      let tokens = lexer.tokenize(string.join(fragments, " "), engine)
      let written =
        lexer.tokens_to_string(
          tokens,
          lexer.TokenRenderOptions(
            uppercase_keywords: False,
            preserve_quotes: True,
            engine: option.Some(engine),
          ),
        )
      assert lexer.tokenize(written, engine) == tokens
    },
  )
}

pub fn tokens_round_trip_postgresql_test() {
  assert_round_trip(model.PostgreSQL)
}

pub fn tokens_round_trip_mysql_test() {
  assert_round_trip(model.MySQL)
}

pub fn tokens_round_trip_sqlite_test() {
  assert_round_trip(model.SQLite)
}

pub fn mysql_backslash_escapes_are_kept_in_value_test() {
  lexer.tokenize("SELECT 'it\\'s', ?", model.MySQL)
  |> should.equal([
    Keyword("select"),
    StringLit("it\\'s", NoPrefix, BackslashEscapes),
    Comma,
    Placeholder("?"),
  ])
}

pub fn postgresql_escape_string_backslash_quote_test() {
  lexer.tokenize("SELECT E'a\\'b', $1", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    StringLit("a\\'b", EscapePrefix, BackslashEscapes),
    Comma,
    Placeholder("$1"),
  ])
}

// Letters outside ASCII are part of an identifier, not operator
// fragments that split the word.
pub fn non_ascii_identifiers_are_one_token_test() {
  lexer.tokenize("SELECT naïve, 名前 FROM t", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Ident("naïve"),
    Comma,
    Ident("名前"),
    Keyword("from"),
    Ident("t"),
  ])
}

// On Erlang `string.to_graphemes` keeps "\r\n" as one grapheme, so a
// CRLF file used to lex its line endings as operators, and a line
// comment ending in CRLF swallowed the rest of the input.
pub fn crlf_line_endings_are_whitespace_test() {
  lexer.tokenize("SELECT a\r\nFROM t -- note\r\nWHERE x", model.PostgreSQL)
  |> should.equal(lexer.tokenize(
    "SELECT a\nFROM t -- note\nWHERE x",
    model.PostgreSQL,
  ))
}

pub fn mysql_hash_comment_ends_at_crlf_test() {
  lexer.tokenize("SELECT a # note\r\nFROM t", model.MySQL)
  |> should.equal([Keyword("select"), Ident("a"), Keyword("from"), Ident("t")])
}

// Only letters and marks outside ASCII join an identifier. Unicode
// spaces and a byte order mark separate tokens, and punctuation such
// as a fullwidth comma does not stick to the word before it.
pub fn unicode_spaces_and_bom_are_whitespace_test() {
  lexer.tokenize(
    "\u{FEFF}SELECT\u{00A0}a,\u{3000}b\u{2003}FROM t",
    model.PostgreSQL,
  )
  |> should.equal([
    Keyword("select"),
    Ident("a"),
    Comma,
    Ident("b"),
    Keyword("from"),
    Ident("t"),
  ])
}

pub fn non_ascii_punctuation_does_not_join_identifiers_test() {
  lexer.tokenize("SELECT 名前，年齢 FROM t", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Ident("名前"),
    Operator("，"),
    Ident("年齢"),
    Keyword("from"),
    Ident("t"),
  ])
  lexer.tokenize("SELECT café, x«y»", model.PostgreSQL)
  |> should.equal([
    Keyword("select"),
    Ident("café"),
    Comma,
    Ident("x"),
    Operator("«"),
    Ident("y"),
    Operator("»"),
  ])
}

// --- Comments and `?` by engine ---

pub fn block_comments_nest_only_in_postgresql_test() {
  // SQLite and MySQL end a block comment at the first `*/`.
  let sql = "SELECT id FROM t /* a /* b */ WHERE id = ?"
  let expected = [
    Keyword("select"),
    Ident("id"),
    Keyword("from"),
    Ident("t"),
    Keyword("where"),
    Ident("id"),
    Operator("="),
    Placeholder("?"),
  ]
  lexer.tokenize(sql, model.SQLite) |> should.equal(expected)
  lexer.tokenize(sql, model.MySQL) |> should.equal(expected)
  lexer.tokenize("SELECT id /* a /* b */ c */ FROM t", model.PostgreSQL)
  |> should.equal([Keyword("select"), Ident("id"), Keyword("from"), Ident("t")])
}

pub fn mysql_double_dash_needs_a_space_to_start_a_comment_test() {
  lexer.tokenize("SELECT 1--1", model.MySQL)
  |> should.equal([
    Keyword("select"),
    NumberLit("1"),
    Operator("-"),
    Operator("-"),
    NumberLit("1"),
  ])
  lexer.tokenize("SELECT 1 -- note\n, 2", model.MySQL)
  |> should.equal([Keyword("select"), NumberLit("1"), Comma, NumberLit("2")])
  lexer.tokenize("SELECT 1--1", model.SQLite)
  |> should.equal([Keyword("select"), NumberLit("1")])
}

pub fn postgresql_question_mark_after_an_operand_is_an_operator_test() {
  lexer.tokenize("meta ? 'k' AND (x) ? 'y'", model.PostgreSQL)
  |> should.equal([
    Ident("meta"),
    Operator("?"),
    StringLit("k", NoPrefix, QuoteDoubling),
    Keyword("and"),
    LParen,
    Ident("x"),
    RParen,
    Operator("?"),
    StringLit("y", NoPrefix, QuoteDoubling),
  ])
  // A `?` where a value goes stays a placeholder, so the parser can
  // report that PostgreSQL wants `$1`.
  lexer.tokenize("id = ?", model.PostgreSQL)
  |> should.equal([Ident("id"), Operator("="), Placeholder("?")])
}

pub fn tokenize_hex_literal_keeps_every_digit_test() {
  lexer.tokenize("0x09afAF, 0X1", model.SQLite)
  |> should.equal([
    lexer.NumberLit("0x09afAF"),
    lexer.Comma,
    lexer.NumberLit("0X1"),
  ])
}
