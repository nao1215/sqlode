-- name: GetTask :one
SELECT * FROM tasks WHERE id = sqlode.arg(id);

-- name: AllTask :many
SELECT * FROM tasks ORDER BY title;

-- name: CreateTask :exec
INSERT INTO tasks (id, title, state) VALUES (sqlode.arg(id), sqlode.arg(title), sqlode.arg(state));

-- name: UpdateTaskState :exec
UPDATE tasks SET state = sqlode.arg(state) WHERE id = sqlode.arg(id);

-- name: DeleteTask :exec
DELETE FROM tasks WHERE id = sqlode.arg(id);
