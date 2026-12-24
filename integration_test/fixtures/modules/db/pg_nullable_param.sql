-- name: AddName :execrows
INSERT INTO people (id, name) VALUES ($1, $2);
