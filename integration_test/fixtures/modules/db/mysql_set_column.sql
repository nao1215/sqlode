-- name: ListTags :many
SELECT tags FROM posts WHERE id > ?;
