-- name: ListNotes :many
SELECT id, body FROM notes WHERE id > ?;
