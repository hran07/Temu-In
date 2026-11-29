-- =====================================================================
-- TEMU.IN - CAMPUS LOST & FOUND
-- DATABASE SCHEMA: SUPABASE / POSTGRESQL
-- Fresh database installation
-- =====================================================================
-- =====================================================================
-- 1. ENUM TYPES
-- =====================================================================
CREATE TYPE item_status AS ENUM (
    'pending',
    'lost',
    'found',
    'claimed',
    'expired',
    'rejected'
);
CREATE TYPE report_type AS ENUM ('found', 'lost');
-- =====================================================================
-- 2. ADMINS
-- =====================================================================
CREATE TABLE admins (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    phone TEXT,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL DEFAULT 'Admin' CHECK (role = 'Admin'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- =====================================================================
-- 3. DUMMY USERS
-- =====================================================================
CREATE TABLE dummy_users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL,
    nim TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL DEFAULT 'Student' CHECK (role = 'Student'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- =====================================================================
-- 4. ITEMS
-- =====================================================================
CREATE SEQUENCE items_seq;
CREATE TABLE items (
    id TEXT PRIMARY KEY DEFAULT (
        'TM-' || TO_CHAR(NOW(), 'YY') || TO_CHAR(NEXTVAL('items_seq'), 'FM000')
    ),
    status item_status NOT NULL DEFAULT 'pending',
    -- Original report category; does not change.
    report_type report_type NOT NULL,
    item_name TEXT NOT NULL,
    description TEXT,
    -- Maximum 3 item photos.
    photo_urls TEXT [] NOT NULL DEFAULT '{}',
    location TEXT,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Reporter information.
    reporter_name TEXT,
    reporter_phone TEXT,
    -- Student who lost the item.
    owner_id BIGINT REFERENCES dummy_users(id) ON DELETE RESTRICT,
    -- Student who found the item.
    -- NULL when reported directly to staff.
    finder_id BIGINT REFERENCES dummy_users(id) ON DELETE RESTRICT,
    -- Admin who entered the report directly.
    created_by_admin_id BIGINT REFERENCES admins(id) ON DELETE RESTRICT,
    published_at TIMESTAMPTZ,
    -- Reason for rejection or removal.
    rejection_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT max_three_item_photos CHECK (CARDINALITY(photo_urls) <= 3),
    -- Student reports require contact information.
    CONSTRAINT student_report_requires_phone CHECK (
        created_by_admin_id IS NOT NULL
        OR reporter_phone IS NOT NULL
    ),
    -- Lost report needs an owner unless entered by admin.
    CONSTRAINT lost_report_requires_owner CHECK (
        report_type <> 'lost'
        OR owner_id IS NOT NULL
        OR created_by_admin_id IS NOT NULL
    ),
    -- Found report needs a finder unless entered by admin.
    CONSTRAINT found_report_requires_finder CHECK (
        report_type <> 'found'
        OR finder_id IS NOT NULL
        OR created_by_admin_id IS NOT NULL
    ),
    CONSTRAINT owner_only_for_lost CHECK (
        owner_id IS NULL
        OR report_type = 'lost'
    ),
    CONSTRAINT finder_only_for_found CHECK (
        finder_id IS NULL
        OR report_type = 'found'
    )
);
CREATE INDEX items_status_idx ON items(status);
CREATE INDEX items_owner_idx ON items(owner_id);
CREATE INDEX items_finder_idx ON items(finder_id);
CREATE INDEX items_created_at_idx ON items(created_at DESC);
-- =====================================================================
-- 5. HANDOVERS
-- =====================================================================
CREATE TABLE handovers (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    item_id TEXT NOT NULL UNIQUE REFERENCES items(id) ON DELETE RESTRICT,
    claimant_name TEXT NOT NULL,
    claimant_nim TEXT NOT NULL,
    claimant_phone TEXT NOT NULL,
    -- Maximum 1 optional KTM/KTP photo.
    -- Separate from item photo_urls.
    id_photo_url TEXT,
    admin_id BIGINT NOT NULL REFERENCES admins(id) ON DELETE RESTRICT,
    handed_over_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- =====================================================================
-- 6. STATUS LOGS
-- =====================================================================
CREATE TABLE status_logs (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    item_id TEXT NOT NULL REFERENCES items(id) ON DELETE RESTRICT,
    old_status item_status,
    new_status item_status NOT NULL,
    -- NULL for student creation and automatic system changes.
    admin_id BIGINT REFERENCES admins(id) ON DELETE RESTRICT,
    change_reason TEXT,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX status_logs_item_idx ON status_logs(item_id);
CREATE INDEX status_logs_changed_at_idx ON status_logs(changed_at DESC);
-- =====================================================================
-- 7. TRIGGERS
-- =====================================================================
-- 7A. Automatically update timestamps.
CREATE OR REPLACE FUNCTION items_before_write() RETURNS TRIGGER LANGUAGE plpgsql AS $$ BEGIN NEW.updated_at := NOW();
IF NEW.status IN ('found', 'lost')
AND NEW.published_at IS NULL THEN NEW.published_at := NOW();
END IF;
RETURN NEW;
END;
$$;
CREATE TRIGGER items_before_write_trg BEFORE
INSERT
    OR
UPDATE ON items FOR EACH ROW EXECUTE FUNCTION items_before_write();
-- 7B. Automatically create the initial status log.
CREATE OR REPLACE FUNCTION items_after_insert() RETURNS TRIGGER LANGUAGE plpgsql AS $$ BEGIN
INSERT INTO status_logs (
        item_id,
        old_status,
        new_status,
        admin_id
    )
VALUES (
        NEW.id,
        NULL,
        NEW.status,
        NEW.created_by_admin_id
    );
RETURN NEW;
END;
$$;
CREATE TRIGGER items_after_insert_trg
AFTER
INSERT ON items FOR EACH ROW EXECUTE FUNCTION items_after_insert();
-- =====================================================================
-- 8. WORKFLOW FUNCTIONS
-- =====================================================================
-- 8A. PUBLISH ITEM
-- pending -> found / lost
CREATE OR REPLACE FUNCTION publish_item(p_item_id TEXT, p_admin_id BIGINT) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_status item_status;
v_type report_type;
v_new item_status;
BEGIN
SELECT status,
    report_type INTO v_status,
    v_type
FROM items
WHERE id = p_item_id FOR
UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found',
p_item_id;
END IF;
IF v_status <> 'pending' THEN RAISE EXCEPTION 'Only pending items can be published';
END IF;
v_new := CASE
    WHEN v_type = 'found' THEN 'found'::item_status
    ELSE 'lost'::item_status
END;
UPDATE items
SET status = v_new
WHERE id = p_item_id;
INSERT INTO status_logs (
        item_id,
        old_status,
        new_status,
        admin_id
    )
VALUES (
        p_item_id,
        v_status,
        v_new,
        p_admin_id
    );
END;
$$;
-- 8B. REJECT PENDING REPORT
-- pending -> rejected
-- The report remains visible to its owner.
CREATE OR REPLACE FUNCTION reject_item(
        p_item_id TEXT,
        p_admin_id BIGINT,
        p_reason TEXT
    ) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_status item_status;
v_reason TEXT;
BEGIN v_reason := NULLIF(TRIM(p_reason), '');
SELECT status INTO v_status
FROM items
WHERE id = p_item_id FOR
UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found',
p_item_id;
END IF;
IF v_status <> 'pending' THEN RAISE EXCEPTION 'Only pending items can be rejected';
END IF;
UPDATE items
SET status = 'rejected',
    rejection_reason = v_reason
WHERE id = p_item_id;
INSERT INTO status_logs (
        item_id,
        old_status,
        new_status,
        admin_id,
        change_reason
    )
VALUES (
        p_item_id,
        v_status,
        'rejected',
        p_admin_id,
        v_reason
    );
END;
$$;
-- 8C. REMOVE ITEM FROM DASHBOARD
-- found / lost -> rejected
-- Reason is mandatory.
CREATE OR REPLACE FUNCTION remove_item(
        p_item_id TEXT,
        p_admin_id BIGINT,
        p_reason TEXT
    ) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_status item_status;
v_reason TEXT;
BEGIN v_reason := NULLIF(TRIM(p_reason), '');
IF v_reason IS NULL THEN RAISE EXCEPTION 'Removal reason is required';
END IF;
SELECT status INTO v_status
FROM items
WHERE id = p_item_id FOR
UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found',
p_item_id;
END IF;
IF v_status NOT IN ('found', 'lost') THEN RAISE EXCEPTION 'Only found/lost items can be removed';
END IF;
UPDATE items
SET status = 'rejected',
    rejection_reason = v_reason
WHERE id = p_item_id;
INSERT INTO status_logs (
        item_id,
        old_status,
        new_status,
        admin_id,
        change_reason
    )
VALUES (
        p_item_id,
        v_status,
        'rejected',
        p_admin_id,
        v_reason
    );
END;
$$;
-- 8D. MARK ITEM FOUND
-- lost -> found
CREATE OR REPLACE FUNCTION mark_item_found(p_item_id TEXT, p_admin_id BIGINT) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_status item_status;
BEGIN
SELECT status INTO v_status
FROM items
WHERE id = p_item_id FOR
UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found',
p_item_id;
END IF;
IF v_status <> 'lost' THEN RAISE EXCEPTION 'Only lost items can be changed to found';
END IF;
UPDATE items
SET status = 'found'
WHERE id = p_item_id;
INSERT INTO status_logs (
        item_id,
        old_status,
        new_status,
        admin_id
    )
VALUES (
        p_item_id,
        v_status,
        'found',
        p_admin_id
    );
END;
$$;
-- 8E. MARK ITEM LOST
-- found -> lost
CREATE OR REPLACE FUNCTION mark_item_lost(p_item_id TEXT, p_admin_id BIGINT) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_status item_status;
BEGIN
SELECT status INTO v_status
FROM items
WHERE id = p_item_id FOR
UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found',
p_item_id;
END IF;
IF v_status <> 'found' THEN RAISE EXCEPTION 'Only found items can be changed to lost';
END IF;
UPDATE items
SET status = 'lost'
WHERE id = p_item_id;
INSERT INTO status_logs (
        item_id,
        old_status,
        new_status,
        admin_id
    )
VALUES (
        p_item_id,
        v_status,
        'lost',
        p_admin_id
    );
END;
$$;
-- 8F. CLAIM ITEM / HANDOVER
-- found -> claimed
-- Lost items cannot be claimed directly.
CREATE OR REPLACE FUNCTION claim_item(
        p_item_id TEXT,
        p_claimant_name TEXT,
        p_claimant_nim TEXT,
        p_claimant_phone TEXT,
        p_id_photo_url TEXT,
        p_admin_id BIGINT
    ) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_status item_status;
BEGIN IF NULLIF(TRIM(p_claimant_name), '') IS NULL THEN RAISE EXCEPTION 'Claimant name is required';
END IF;
IF NULLIF(TRIM(p_claimant_nim), '') IS NULL THEN RAISE EXCEPTION 'Claimant NIM is required';
END IF;
IF NULLIF(TRIM(p_claimant_phone), '') IS NULL THEN RAISE EXCEPTION 'Claimant phone is required';
END IF;
SELECT status INTO v_status
FROM items
WHERE id = p_item_id FOR
UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found',
p_item_id;
END IF;
IF v_status <> 'found' THEN RAISE EXCEPTION 'Only found items can be claimed';
END IF;
INSERT INTO handovers (
        item_id,
        claimant_name,
        claimant_nim,
        claimant_phone,
        id_photo_url,
        admin_id
    )
VALUES (
        p_item_id,
        TRIM(p_claimant_name),
        TRIM(p_claimant_nim),
        TRIM(p_claimant_phone),
        p_id_photo_url,
        p_admin_id
    );
UPDATE items
SET status = 'claimed'
WHERE id = p_item_id;
INSERT INTO status_logs (
        item_id,
        old_status,
        new_status,
        admin_id
    )
VALUES (
        p_item_id,
        v_status,
        'claimed',
        p_admin_id
    );
END;
$$;
-- 8G. ADMIN CREATES REPORT DIRECTLY
-- Supports both found and lost.
-- No pending verification.
-- The initial status log is created by the trigger.
CREATE OR REPLACE FUNCTION admin_create_item(
        p_report_type report_type,
        p_item_name TEXT,
        p_description TEXT,
        p_photo_urls TEXT [],
        p_location TEXT,
        p_occurred_at TIMESTAMPTZ,
        p_owner_id BIGINT,
        p_finder_id BIGINT,
        p_reporter_name TEXT,
        p_reporter_phone TEXT,
        p_admin_id BIGINT
    ) RETURNS TEXT LANGUAGE plpgsql AS $$
DECLARE v_id TEXT;
v_initial_status item_status;
BEGIN IF p_report_type IS NULL THEN RAISE EXCEPTION 'Report type is required';
END IF;
IF NULLIF(TRIM(p_item_name), '') IS NULL THEN RAISE EXCEPTION 'Item name is required';
END IF;
IF p_report_type = 'lost'
AND p_finder_id IS NOT NULL THEN RAISE EXCEPTION 'Lost reports cannot have finder_id';
END IF;
IF p_report_type = 'found'
AND p_owner_id IS NOT NULL THEN RAISE EXCEPTION 'Found reports cannot have owner_id';
END IF;
IF COALESCE(CARDINALITY(p_photo_urls), 0) > 3 THEN RAISE EXCEPTION 'Maximum 3 item photos are allowed';
END IF;
v_initial_status := CASE
    WHEN p_report_type = 'found' THEN 'found'::item_status
    ELSE 'lost'::item_status
END;
INSERT INTO items (
        status,
        report_type,
        item_name,
        description,
        photo_urls,
        location,
        occurred_at,
        owner_id,
        finder_id,
        reporter_name,
        reporter_phone,
        created_by_admin_id
    )
VALUES (
        v_initial_status,
        p_report_type,
        TRIM(p_item_name),
        p_description,
        COALESCE(p_photo_urls, '{}'),
        p_location,
        COALESCE(p_occurred_at, NOW()),
        p_owner_id,
        p_finder_id,
        p_reporter_name,
        p_reporter_phone,
        p_admin_id
    )
RETURNING id INTO v_id;
RETURN v_id;
END;
$$;
-- 8H. AUTOMATIC EXPIRATION
-- BOTH found and lost pending reports expire after 7 days.
CREATE OR REPLACE FUNCTION expire_pending_reports() RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE v_count INTEGER;
BEGIN WITH expired_rows AS (
    UPDATE items
    SET status = 'expired'
    WHERE status = 'pending'
        AND created_at < NOW() - INTERVAL '7 days'
    RETURNING id
),
logged AS (
    INSERT INTO status_logs (
            item_id,
            old_status,
            new_status,
            admin_id,
            change_reason
        )
    SELECT id,
        'pending',
        'expired',
        NULL,
        'Tidak diproses dalam 7 hari'
    FROM expired_rows
    RETURNING 1
)
SELECT COUNT(*) INTO v_count
FROM logged;
RETURN v_count;
END;
$$;
-- Schedule once daily with pg_cron if available.
-- Alternative: call through node-cron in backend.
--
-- CREATE EXTENSION IF NOT EXISTS pg_cron;
--
-- SELECT cron.schedule(
--     'expire-pending-reports',
--     '0 1 * * *',
--     'SELECT expire_pending_reports()'
-- );
-- =====================================================================
-- 9. VIEWS
-- =====================================================================
-- 9A. PUBLIC DASHBOARD
-- Only published items. No reporter identity.
CREATE VIEW dashboard_items AS
SELECT id,
    status,
    report_type,
    item_name,
    description,
    photo_urls,
    location,
    occurred_at,
    published_at
FROM items
WHERE status IN ('found', 'lost');
-- 9B. ADMIN ITEMS
-- Backend filters:
-- Dashboard Admin: found/lost
-- Kelola Laporan: pending
CREATE VIEW admin_items AS
SELECT i.id,
    i.status,
    i.report_type,
    i.item_name,
    i.description,
    i.photo_urls,
    i.location,
    i.occurred_at,
    i.published_at,
    i.created_at,
    i.updated_at,
    COALESCE(i.reporter_name, u.name, 'Petugas') AS reporter_name,
    COALESCE(u.nim, '-') AS reporter_nim,
    COALESCE(i.reporter_phone, '-') AS reporter_phone,
    i.owner_id,
    i.finder_id,
    i.created_by_admin_id,
    i.rejection_reason
FROM items i
    LEFT JOIN dummy_users u ON u.id = COALESCE(i.owner_id, i.finder_id);
-- 9C. USER REPORTS
-- Includes pending, found, lost, claimed, rejected, expired.
-- Backend MUST filter by logged-in dummy_users.id.
-- Also exposes the latest status change reason.
CREATE VIEW user_reports AS
SELECT i.id,
    i.status,
    i.report_type,
    i.item_name,
    i.description,
    i.photo_urls,
    i.location,
    i.occurred_at,
    i.published_at,
    i.created_at,
    i.updated_at,
    i.owner_id,
    i.finder_id,
    i.rejection_reason,
    latest_log.change_reason AS latest_status_reason,
    latest_log.changed_at AS latest_status_changed_at
FROM items i
    LEFT JOIN LATERAL (
        SELECT l.change_reason,
            l.changed_at
        FROM status_logs l
        WHERE l.item_id = i.id
        ORDER BY l.changed_at DESC,
            l.id DESC
        LIMIT 1
    ) latest_log ON TRUE
WHERE i.owner_id IS NOT NULL
    OR i.finder_id IS NOT NULL;
-- 9D. CLAIMED ITEMS
-- Identity and item description are separate.
CREATE VIEW admin_claimed_items AS
SELECT i.id,
    i.item_name,
    i.description,
    i.photo_urls,
    h.claimant_name,
    h.claimant_nim,
    h.claimant_phone,
    h.id_photo_url,
    h.handed_over_at,
    a.name AS admin_name
FROM handovers h
    JOIN items i ON i.id = h.item_id
    JOIN admins a ON a.id = h.admin_id;
-- 9E. STATUS LOGS
-- Includes rejected and expired items.
CREATE VIEW admin_status_logs AS
SELECT l.id,
    l.item_id,
    i.item_name,
    i.report_type,
    l.old_status,
    l.new_status,
    l.admin_id,
    CASE
        WHEN l.admin_id IS NOT NULL THEN a.name
        WHEN l.old_status IS NULL THEN 'Pengguna'
        ELSE 'Sistem'
    END AS changed_by,
    l.change_reason,
    l.changed_at
FROM status_logs l
    JOIN items i ON i.id = l.item_id
    LEFT JOIN admins a ON a.id = l.admin_id;
-- =====================================================================
-- 10. SECURITY AND PRIVILEGES
-- =====================================================================
-- Application authentication uses custom JWT.
-- No Supabase Auth / auth.uid().
ALTER TABLE admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE dummy_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE items ENABLE ROW LEVEL SECURITY;
ALTER TABLE handovers ENABLE ROW LEVEL SECURITY;
ALTER TABLE status_logs ENABLE ROW LEVEL SECURITY;
-- No direct table access for frontend roles.
REVOKE ALL ON admins,
dummy_users,
items,
handovers,
status_logs
FROM PUBLIC,
    anon,
    authenticated;
-- Backend service_role access.
GRANT ALL ON admins,
    dummy_users,
    items,
    handovers,
    status_logs TO service_role;
GRANT USAGE,
    SELECT ON ALL SEQUENCES IN SCHEMA public TO service_role;
-- Views are backend-only.
REVOKE ALL ON dashboard_items,
admin_items,
user_reports,
admin_claimed_items,
admin_status_logs
FROM PUBLIC,
    anon,
    authenticated;
GRANT SELECT ON dashboard_items,
    admin_items,
    user_reports,
    admin_claimed_items,
    admin_status_logs TO service_role;
-- Restrict function execution.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public
FROM PUBLIC,
    anon,
    authenticated;
GRANT EXECUTE ON FUNCTION publish_item(TEXT, BIGINT) TO service_role;
GRANT EXECUTE ON FUNCTION reject_item(TEXT, BIGINT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION remove_item(TEXT, BIGINT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION mark_item_found(TEXT, BIGINT) TO service_role;
GRANT EXECUTE ON FUNCTION mark_item_lost(TEXT, BIGINT) TO service_role;
GRANT EXECUTE ON FUNCTION claim_item(TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT) TO service_role;
GRANT EXECUTE ON FUNCTION admin_create_item(
        report_type,
        TEXT,
        TEXT,
        TEXT [],
        TEXT,
        TIMESTAMPTZ,
        BIGINT,
        BIGINT,
        TEXT,
        TEXT,
        BIGINT
    ) TO service_role;
GRANT EXECUTE ON FUNCTION expire_pending_reports() TO service_role;
-- =====================================================================
-- 11. OPTIONAL SAMPLE DATA
-- =====================================================================
-- CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
-- INSERT INTO admins (
--     username, name, phone, password_hash
-- )
-- VALUES (
--     'admin1',
--     'Officer One',
--     '081234567890',
--     extensions.crypt('admin123', extensions.gen_salt('bf'))
-- );
-- INSERT INTO dummy_users (
--     name, nim, password_hash
-- )
-- VALUES
-- (
--     'Budi Santoso',
--     '202110001',
--     extensions.crypt('123456', extensions.gen_salt('bf'))
-- ),
-- (
--     'Siti Aminah',
--     '202110002',
--     extensions.crypt('123456', extensions.gen_salt('bf'))
-- );
-- =====================================================================
-- END OF TEMU.IN DATABASE SCHEMA
-- =====================================================================