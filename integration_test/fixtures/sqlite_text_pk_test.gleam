//// A table keyed by a UUID stored as TEXT, with a `CHECK (... IN (...))`
//// column, read and written through the generated SQLite adapter.

import db/models
import db/params
import db/sqlight_adapter
import gleam/option.{None, Some}
import gleeunit
import sqlight

pub fn main() {
  gleeunit.main()
}

const id_a = "6f1c2d3e-0000-4000-8000-00000000000a"

const id_b = "6f1c2d3e-0000-4000-8000-00000000000b"

fn open() -> sqlight.Connection {
  let assert Ok(db) = sqlight.open(":memory:")
  let assert Ok(_) =
    sqlight.exec(
      "CREATE TABLE tasks (
        id UUID PRIMARY KEY,
        title TEXT NOT NULL,
        state TEXT NOT NULL CHECK (state IN ('todo', 'progress', 'done'))
      );",
      db,
    )
  let assert Ok(_) =
    sqlight_adapter.create_task(
      db,
      params.CreateTaskParams(id: id_a, title: "write", state: "todo"),
    )
  let assert Ok(_) =
    sqlight_adapter.create_task(
      db,
      params.CreateTaskParams(id: id_b, title: "read", state: "done"),
    )
  db
}

pub fn get_task_returns_the_row_for_a_text_key_test() {
  let db = open()
  // The row types of `SELECT *` queries are aliases of the table's model.
  let expected: models.GetTaskRow =
    models.Task(id: id_a, title: "write", state: "todo")
  let assert Ok(Some(task)) =
    sqlight_adapter.get_task(db, params.GetTaskParams(id: id_a))
  assert task == expected
}

pub fn get_task_returns_none_for_an_unknown_key_test() {
  let db = open()
  let assert Ok(None) =
    sqlight_adapter.get_task(
      db,
      params.GetTaskParams(id: "00000000-0000-4000-8000-000000000000"),
    )
}

pub fn all_task_lists_rows_in_query_order_test() {
  let db = open()
  let assert Ok(tasks) = sqlight_adapter.all_task(db)
  let expected: List(models.AllTaskRow) = [
    models.Task(id: id_b, title: "read", state: "done"),
    models.Task(id: id_a, title: "write", state: "todo"),
  ]
  assert tasks == expected
}

pub fn update_binds_set_arguments_before_where_arguments_test() {
  let db = open()
  // `state` comes first in the record because it comes first in the SQL.
  let assert Ok(_) =
    sqlight_adapter.update_task_state(
      db,
      params.UpdateTaskStateParams(state: "progress", id: id_a),
    )
  let assert Ok(Some(task)) =
    sqlight_adapter.get_task(db, params.GetTaskParams(id: id_a))
  assert task.state == "progress"
  let assert Ok(Some(other)) =
    sqlight_adapter.get_task(db, params.GetTaskParams(id: id_b))
  assert other.state == "done"
}

pub fn check_constraint_rejects_a_value_outside_the_list_test() {
  let db = open()
  let assert Error(_) =
    sqlight_adapter.update_task_state(
      db,
      params.UpdateTaskStateParams(state: "archived", id: id_a),
    )
}

pub fn delete_task_removes_the_row_test() {
  let db = open()
  let assert Ok(_) =
    sqlight_adapter.delete_task(db, params.DeleteTaskParams(id: id_a))
  let assert Ok(None) =
    sqlight_adapter.get_task(db, params.GetTaskParams(id: id_a))
}
