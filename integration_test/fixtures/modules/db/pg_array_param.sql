-- name: DeleteByRefs :exec
DELETE FROM people WHERE ref = ANY($1);
