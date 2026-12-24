-- name: SetTags :exec
UPDATE posts SET tags = ? WHERE id = ?;
