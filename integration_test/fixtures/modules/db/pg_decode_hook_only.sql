-- name: NicknamesByName :many
SELECT id, nickname FROM people WHERE name = $1;
