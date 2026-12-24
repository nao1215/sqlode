-- name: ListLogs :many
SELECT logs FROM people WHERE id > $1;
