-- name: SetMood :exec
UPDATE people SET mood = $1 WHERE id = $2;
