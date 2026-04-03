-- =============================================================================
-- ruby/007_bots.sql — Bot spawner schema (SPAWN-C)
-- =============================================================================
-- Tables used by the fks_bot_spawner service and the Bot Manager WebUI.
-- Records bot configurations, launch history, and runtime outcomes.
--
-- Must run against ruby_db.
-- Run after: 006_memories.sql
-- Status: PENDING — apply when fks_bot_spawner service is ready (SPAWN-A)
-- =============================================================================

\set fks_data_db `echo "${POSTGRES_DATA_DB:-ruby_db}"`
\set fks_user    `echo "${POSTGRES_USER:-fks_user}"`

\connect :fks_data_db

-- ---------------------------------------------------------------------------
-- bot_configs — defines a deployable bot: asset selection, module pipeline,
-- resource limits, account mapping. Source of truth for the spawner.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bot_configs (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name          TEXT        NOT NULL,
    -- Full YAML config as text (human-readable, version-controlled)
    config_yaml   TEXT        NOT NULL,
    -- Parsed JSON for fast server-side reads without YAML parsing overhead
    config_json   JSONB       NOT NULL,
    -- 'sim' = paper trading | 'live' = real capital
    mode          TEXT        NOT NULL CHECK (mode IN ('sim', 'live')),
    -- Template this config was cloned from (null = created from scratch)
    template_name TEXT,
    -- Soft-delete: set active=false rather than deleting referenced configs
    is_active     BOOLEAN     NOT NULL DEFAULT true,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- bot_runs — one row per container lifecycle (start → stop/fail/remove).
-- Multiple runs can reference the same bot_config.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bot_runs (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    -- Config snapshot reference (SET NULL on delete — run history preserved)
    bot_config_id   UUID REFERENCES bot_configs(id) ON DELETE SET NULL,
    -- Docker container ID assigned by the spawner
    container_id    TEXT,
    -- Lifecycle status
    status          TEXT        NOT NULL CHECK (status IN (
                        'starting', 'running', 'stopped', 'failed', 'removed'
                    )),
    started_at      TIMESTAMPTZ,
    stopped_at      TIMESTAMPTZ,
    -- Computed hold time (NULL until stopped)
    runtime_secs    INTEGER GENERATED ALWAYS AS (
                        EXTRACT(EPOCH FROM (stopped_at - started_at))::INTEGER
                    ) STORED,
    -- Final P&L when the run ended (populated by spawner on container exit)
    pnl_final       NUMERIC,
    -- Counters updated periodically by Prometheus SD metrics
    signal_count    INTEGER     NOT NULL DEFAULT 0,
    trade_count     INTEGER     NOT NULL DEFAULT 0,
    -- Last known CPU / memory snapshot (for the Bot Manager resource panel)
    last_cpu_pct    NUMERIC,
    last_mem_mb     NUMERIC,
    last_heartbeat  TIMESTAMPTZ
);

-- ---------------------------------------------------------------------------
-- Indexes
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_bot_configs_mode     ON bot_configs(mode);
CREATE INDEX IF NOT EXISTS idx_bot_configs_active   ON bot_configs(is_active);
CREATE INDEX IF NOT EXISTS idx_bot_runs_config      ON bot_runs(bot_config_id);
CREATE INDEX IF NOT EXISTS idx_bot_runs_status      ON bot_runs(status);
CREATE INDEX IF NOT EXISTS idx_bot_runs_started     ON bot_runs(started_at DESC);

-- Privileges
GRANT ALL PRIVILEGES ON ALL TABLES    IN SCHEMA public TO :fks_user;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO :fks_user;
