ALTER TABLE rooms ADD COLUMN snapshot jsonb, ADD COLUMN revision bigint NOT NULL DEFAULT 0, ADD COLUMN moved_at timestamptz NOT NULL DEFAULT now();
