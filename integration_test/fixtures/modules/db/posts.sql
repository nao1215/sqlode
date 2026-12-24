CREATE TABLE posts (
  id INTEGER PRIMARY KEY,
  tags SET('red', 'green') NOT NULL,
  state ENUM('on') NOT NULL
);
CREATE TABLE unused (id INTEGER PRIMARY KEY, flags SET('p', 'q') NOT NULL);
ALTER TABLE posts MODIFY state ENUM('on', 'off') NOT NULL;
