import gleam/string
import gleeunit/should
import simplifile
import sqlode/internal/capabilities

/// The tracked capability manifest must equal what the module renders
/// right now. Any drift means either the code's supported set changed
/// without the doc catching up, or the doc was edited by hand. Refresh
/// `doc/capabilities.md` by copy-pasting the rendered output (see the
/// hint the test prints on failure).
pub fn manifest_matches_tracked_file_test() {
  let tracked = case simplifile.read("doc/capabilities.md") {
    Ok(content) -> content
    Error(_) -> ""
  }

  let rendered = capabilities.manifest_markdown()

  case tracked == rendered {
    True -> Nil
    False -> {
      let message =
        "doc/capabilities.md is out of sync with src/sqlode/internal/capabilities.gleam.
Regenerate the file with:
  just regen-capabilities
or copy the expected output below verbatim:
--- expected ---
"
        <> rendered
        <> "--- end expected ---"
      should.equal(message, "")
    }
  }
}

/// Guard against accidentally dropping a supported capability: a section
/// with no entries renders as `(none)`, and every category sqlode ships
/// has at least one. If a category is genuinely empty (e.g. the macro
/// list after a sweeping rename), update this test alongside the change.
pub fn supported_categories_are_not_empty_test() {
  capabilities.manifest_markdown()
  |> string.contains("(none)")
  |> should.be_false
}

/// The Markdown manifest must at least name every category it
/// advertises. Catches structural regressions (e.g. deleting a
/// section in `manifest_markdown`) without re-asserting the exact
/// output — that part is what the snapshot test covers.
pub fn manifest_lists_every_section_test() {
  let md = capabilities.manifest_markdown()
  should.be_true(string.contains(md, "## Engines"))
  should.be_true(string.contains(md, "## Runtimes"))
  should.be_true(string.contains(md, "## Type mappings"))
  should.be_true(string.contains(md, "## Query annotations"))
  should.be_true(string.contains(md, "### Fully supported"))
  should.be_true(string.contains(
    md,
    "### Parsed but rejected at generation time",
  ))
  should.be_true(string.contains(md, "## Macros"))
  should.be_true(string.contains(md, "## Placeholder styles"))
}
