CREATE TYPE mood AS ENUM ('happy', 'sad');
CREATE TABLE people (
  id INTEGER PRIMARY KEY,
  ref UUID NOT NULL,
  mood mood NOT NULL,
  name TEXT,
  nickname TEXT NOT NULL,
  logs JSON[] NOT NULL
);
