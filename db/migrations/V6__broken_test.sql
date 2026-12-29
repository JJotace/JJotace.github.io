-- Test for 2.6: this migration must fail in the PR pipeline.
ALTER TABLE cards ADD COLUMN ci_note text;
ALTER TABLE no_such_table ADD COLUMN x int;
