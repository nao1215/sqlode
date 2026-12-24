-- name: ListByMoods :many
SELECT id FROM people WHERE mood = ANY($1);
