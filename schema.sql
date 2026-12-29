-- =====================================================================
-- schema.sql : warehouse gempa bumi (Supabase PostgreSQL)
-- Jalankan di Supabase > SQL Editor. Aman dijalankan ulang: tabel yang
-- sudah ada tidak dihapus (tetapi perubahan kolom juga tidak diterapkan).
--
-- Semua waktu disimpan sebagai TIMESTAMPTZ dan ditafsirkan dalam UTC.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Audit: satu baris per eksekusi pipeline
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS pipeline_runs (
    run_id                  UUID PRIMARY KEY,
    window_start_utc        TIMESTAMPTZ NOT NULL,
    window_end_utc          TIMESTAMPTZ NOT NULL,   -- tidak termasuk: [start, end)
    raw_count               INTEGER CHECK (raw_count >= 0),
    clean_count             INTEGER CHECK (clean_count >= 0),
    rejected_count          INTEGER CHECK (rejected_count >= 0),
    execution_duration_sec  DOUBLE PRECISION CHECK (execution_duration_sec >= 0),
    status                  TEXT NOT NULL
                            CHECK (status IN ('RUNNING', 'SUCCESS', 'FAILED')),
    error_message           TEXT,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (window_end_utc > window_start_utc),
    -- Run yang sukses harus seimbang: raw = clean + rejected
    CHECK (
        status <> 'SUCCESS'
        OR (raw_count IS NOT NULL AND clean_count IS NOT NULL
            AND rejected_count IS NOT NULL
            AND raw_count = clean_count + rejected_count)
    )
);

-- ---------------------------------------------------------------------
-- 2. Fact table: satu baris per event yang lolos quality gate
--    event_id (id dari USGS) menjadi kunci UPSERT.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS events (
    event_id            TEXT PRIMARY KEY CHECK (btrim(event_id) <> ''),
    event_time_utc      TIMESTAMPTZ NOT NULL,
    updated_at_utc      TIMESTAMPTZ,

    -- Nilai negatif sah: magnitudo < 0 = gempa sangat kecil,
    -- kedalaman < 0 = sumber di atas permukaan laut.
    -- Rentang di bawah hanya menolak nilai yang mustahil.
    magnitude           DOUBLE PRECISION NOT NULL
        CONSTRAINT events_magnitude_check CHECK (magnitude BETWEEN -3 AND 10),
    magnitude_type      TEXT,
    depth_km            DOUBLE PRECISION NOT NULL
        CONSTRAINT events_depth_km_check CHECK (depth_km BETWEEN -10 AND 1000),
    latitude            DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude           DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),

    place               TEXT,
    region              TEXT NOT NULL DEFAULT 'Unknown',
    event_type          TEXT,
    review_status       TEXT,
    alert_level         TEXT,              -- NULL = USGS tidak menerbitkan alert
    tsunami_flag        BOOLEAN NOT NULL DEFAULT FALSE,
    significance        INTEGER,
    felt_reports        INTEGER,
    url                 TEXT,

    -- Hasil feature engineering PySpark
    magnitude_category  TEXT NOT NULL
        CHECK (magnitude_category IN ('Minor', 'Light', 'Moderate', 'Strong')),
    depth_category      TEXT NOT NULL
        CHECK (depth_category IN ('Shallow', 'Intermediate', 'Deep')),
    event_date_utc      DATE NOT NULL,
    event_hour_utc      SMALLINT NOT NULL CHECK (event_hour_utc BETWEEN 0 AND 23),
    day_of_week         SMALLINT NOT NULL CHECK (day_of_week BETWEEN 1 AND 7), -- ISO: 1=Senin

    last_run_id         UUID REFERENCES pipeline_runs (run_id),
    loaded_at           TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Menangkap pergeseran zona waktu saat loading
    CHECK (event_date_utc = (event_time_utc AT TIME ZONE 'UTC')::date),
    CHECK (event_hour_utc = EXTRACT(HOUR FROM event_time_utc AT TIME ZONE 'UTC')),
    CHECK (day_of_week = EXTRACT(ISODOW FROM event_time_utc AT TIME ZONE 'UTC'))
);

-- Untuk database yang telanjur memakai versi lama (CHECK >= 0):
-- CREATE TABLE IF NOT EXISTS tidak mengubah tabel yang sudah ada.
ALTER TABLE events
    DROP CONSTRAINT IF EXISTS events_magnitude_check,
    DROP CONSTRAINT IF EXISTS events_depth_km_check;
ALTER TABLE events
    ADD CONSTRAINT events_magnitude_check CHECK (magnitude BETWEEN -3 AND 10),
    ADD CONSTRAINT events_depth_km_check CHECK (depth_km BETWEEN -10 AND 1000);

CREATE INDEX IF NOT EXISTS idx_events_time      ON events (event_time_utc);
CREATE INDEX IF NOT EXISTS idx_events_region    ON events (region, event_time_utc);
CREATE INDEX IF NOT EXISTS idx_events_magnitude ON events (magnitude);

-- ---------------------------------------------------------------------
-- 3. Quarantine: record yang ditolak beserta alasannya, per run
--    event_id boleh NULL karena "ID kosong" adalah salah satu alasan.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS quarantined_events (
    quarantine_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id             UUID NOT NULL REFERENCES pipeline_runs (run_id) ON DELETE CASCADE,
    event_id           TEXT,
    rejection_reasons  TEXT[] NOT NULL CHECK (cardinality(rejection_reasons) > 0),
    raw_record         JSONB NOT NULL,
    quarantined_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_quarantine_run ON quarantined_events (run_id);

-- ---------------------------------------------------------------------
-- 4. Summary tables, semuanya per tanggal UTC agar bisa difilter tanggal.
--    Setelah UPSERT events, hitung ulang dari tabel events untuk tanggal
--    yang terdampak (DELETE lalu INSERT dalam satu transaksi). UPSERT saja
--    meninggalkan baris basi bila revisi USGS memindahkan kategori event.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS summary_magnitude_daily (
    event_date_utc      DATE NOT NULL,
    magnitude_category  TEXT NOT NULL,
    event_count         INTEGER NOT NULL CHECK (event_count >= 0),
    avg_magnitude       DOUBLE PRECISION,
    max_magnitude       DOUBLE PRECISION,
    PRIMARY KEY (event_date_utc, magnitude_category)
);

CREATE TABLE IF NOT EXISTS summary_depth_daily (
    event_date_utc  DATE NOT NULL,
    depth_category  TEXT NOT NULL,
    event_count     INTEGER NOT NULL CHECK (event_count >= 0),
    avg_depth_km    DOUBLE PRECISION,
    avg_magnitude   DOUBLE PRECISION,
    PRIMARY KEY (event_date_utc, depth_category)
);

CREATE TABLE IF NOT EXISTS summary_hourly (
    event_date_utc  DATE NOT NULL,
    event_hour_utc  SMALLINT NOT NULL CHECK (event_hour_utc BETWEEN 0 AND 23),
    event_count     INTEGER NOT NULL CHECK (event_count >= 0),
    avg_magnitude   DOUBLE PRECISION,
    max_magnitude   DOUBLE PRECISION,
    PRIMARY KEY (event_date_utc, event_hour_utc)
);

CREATE TABLE IF NOT EXISTS summary_region_daily (
    event_date_utc    DATE NOT NULL,
    region            TEXT NOT NULL,
    event_count       INTEGER NOT NULL CHECK (event_count >= 0),
    avg_magnitude     DOUBLE PRECISION,
    max_magnitude     DOUBLE PRECISION,
    avg_depth_km      DOUBLE PRECISION,
    tsunami_count     INTEGER NOT NULL DEFAULT 0 CHECK (tsunami_count >= 0),
    PRIMARY KEY (event_date_utc, region)
);

-- ---------------------------------------------------------------------
-- 5. Keamanan: RLS aktif tanpa policy, sehingga API publik Supabase
--    (anon key) tidak bisa membaca/menulis. Koneksi lewat Session Pooler
--    sebagai role postgres (pemilik tabel) tetap bisa.
-- ---------------------------------------------------------------------
ALTER TABLE pipeline_runs            ENABLE ROW LEVEL SECURITY;
ALTER TABLE events                   ENABLE ROW LEVEL SECURITY;
ALTER TABLE quarantined_events       ENABLE ROW LEVEL SECURITY;
ALTER TABLE summary_magnitude_daily  ENABLE ROW LEVEL SECURITY;
ALTER TABLE summary_depth_daily      ENABLE ROW LEVEL SECURITY;
ALTER TABLE summary_hourly           ENABLE ROW LEVEL SECURITY;
ALTER TABLE summary_region_daily     ENABLE ROW LEVEL SECURITY;

COMMIT;
