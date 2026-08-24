-- moonsql migration/script demo
CREATE TABLE demo_users (id INTEGER, name TEXT, score REAL);

INSERT INTO demo_users VALUES
  (1, 'Ada', 9.5),
  (2, 'Grace; Hopper', 10),
  (3, 'Linus', 8);

-- Semicolons inside comments do not split statements;
SELECT id, name FROM demo_users
WHERE score >= 9
ORDER BY id;
