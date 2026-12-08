-- Table for the failover probe (2.2/2.3). Each row is one confirmed write.
CREATE TABLE IF NOT EXISTS failover_probe (
    seq        integer PRIMARY KEY,
    written_at timestamptz NOT NULL DEFAULT now()
);
