-- name: ListNicknames :many
SELECT id, nickname FROM people WHERE nickname = $1;
