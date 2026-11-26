-- Схема даних платформи «Сусід» (PostgreSQL 16). Відповідає підрозділу 2.4 docs/2_design.md.
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS citext;

CREATE TYPE user_role AS ENUM ('customer', 'master', 'moderator');
CREATE TYPE verification_status AS ENUM ('unverified', 'pending', 'verified', 'rejected');
CREATE TYPE document_status AS ENUM ('pending', 'approved', 'rejected');
CREATE TYPE order_status AS ENUM ('created', 'accepted', 'rejected', 'cancelled', 'in_progress', 'completed', 'confirmed', 'disputed');
CREATE TYPE review_status AS ENUM ('published', 'hidden');
CREATE TYPE complaint_reason AS ENUM ('spam', 'fake', 'abuse', 'other');
CREATE TYPE queue_kind AS ENUM ('suspicious_review', 'complaint');
CREATE TYPE queue_status AS ENUM ('open', 'resolved');
CREATE TYPE moderation_action AS ENUM ('keep', 'hide_review', 'block_author');

CREATE TABLE districts (
  id   SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name VARCHAR(100) NOT NULL UNIQUE,
  city VARCHAR(100) NOT NULL
);
CREATE TABLE categories (
  id   SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  slug VARCHAR(64) NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9_]+$'),
  name VARCHAR(100) NOT NULL
);
CREATE TABLE users (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email             CITEXT,
  password_hash     TEXT,
  telegram_id       BIGINT,
  phone_e164        VARCHAR(16) CHECK (phone_e164 ~ '^\+[1-9][0-9]{7,14}$'),
  phone_verified_at TIMESTAMPTZ,
  role              user_role NOT NULL,
  display_name      VARCHAR(100) NOT NULL,
  district_id       SMALLINT NOT NULL REFERENCES districts (id),
  is_blocked        BOOLEAN NOT NULL DEFAULT FALSE,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at        TIMESTAMPTZ,
  version           INTEGER NOT NULL DEFAULT 1,
  CONSTRAINT ck_users_identity CHECK (email IS NOT NULL OR telegram_id IS NOT NULL)
);
CREATE UNIQUE INDEX uq_users_email ON users (email) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX uq_users_telegram ON users (telegram_id) WHERE telegram_id IS NOT NULL;
CREATE INDEX ix_users_district ON users (district_id);

CREATE TABLE refresh_tokens (
  jti        UUID PRIMARY KEY,
  user_id    UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  session_id UUID NOT NULL,
  issued_at  TIMESTAMPTZ NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  used_at    TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ,
  CHECK (expires_at > issued_at)
);
CREATE INDEX ix_refresh_user_session ON refresh_tokens (user_id, session_id);

CREATE TABLE master_profiles (
  user_id             UUID PRIMARY KEY REFERENCES users (id),
  bio                 VARCHAR(2000),
  verification_status verification_status NOT NULL DEFAULT 'unverified',
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  version             INTEGER NOT NULL DEFAULT 1
);
CREATE TABLE master_services (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  master_id   UUID NOT NULL REFERENCES master_profiles (user_id),
  category_id SMALLINT NOT NULL REFERENCES categories (id),
  title       VARCHAR(120) NOT NULL,
  description VARCHAR(2000),
  price_from  NUMERIC(10,2) CHECK (price_from >= 0),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at  TIMESTAMPTZ
);
CREATE INDEX gin_services_trgm ON master_services
  USING gin ((title || ' ' || coalesce(description, '')) gin_trgm_ops) WHERE deleted_at IS NULL;
CREATE INDEX ix_services_category ON master_services (category_id, master_id) WHERE deleted_at IS NULL;

CREATE TABLE master_districts (
  master_id   UUID NOT NULL REFERENCES master_profiles (user_id) ON DELETE CASCADE,
  district_id SMALLINT NOT NULL REFERENCES districts (id),
  PRIMARY KEY (master_id, district_id)
);
CREATE INDEX ix_master_districts_district ON master_districts (district_id, master_id);

CREATE TABLE portfolio_items (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  master_id   UUID NOT NULL REFERENCES master_profiles (user_id),
  storage_key VARCHAR(255) NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at  TIMESTAMPTZ
);
CREATE TABLE verification_documents (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  master_id   UUID NOT NULL REFERENCES master_profiles (user_id),
  storage_key VARCHAR(255) NOT NULL,
  status      document_status NOT NULL DEFAULT 'pending',
  reviewed_by UUID REFERENCES users (id),
  reviewed_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((status = 'pending') = (reviewed_at IS NULL))
);

CREATE TABLE order_transitions (
  from_status order_status NOT NULL,
  to_status   order_status NOT NULL,
  actor_role  user_role NOT NULL,
  PRIMARY KEY (from_status, to_status, actor_role)
);
INSERT INTO order_transitions VALUES
  ('created', 'accepted', 'master'),
  ('created', 'rejected', 'master'),
  ('created', 'cancelled', 'customer'),
  ('accepted', 'in_progress', 'master'),
  ('in_progress', 'completed', 'master'),
  ('completed', 'confirmed', 'customer'),
  ('completed', 'disputed', 'customer'),
  ('disputed', 'confirmed', 'moderator'),
  ('disputed', 'cancelled', 'moderator');

CREATE TABLE orders (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id  UUID NOT NULL REFERENCES users (id),
  master_id    UUID NOT NULL REFERENCES master_profiles (user_id),
  category_id  SMALLINT NOT NULL REFERENCES categories (id),
  district_id  SMALLINT NOT NULL REFERENCES districts (id),
  description  VARCHAR(2000) NOT NULL CHECK (char_length(description) >= 10),
  status       order_status NOT NULL DEFAULT 'created',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at TIMESTAMPTZ,
  version      INTEGER NOT NULL DEFAULT 1,
  CHECK (master_id <> customer_id),
  CONSTRAINT uq_orders_review_anchor UNIQUE (id, status, customer_id, master_id)
);
CREATE INDEX ix_orders_customer ON orders (customer_id, created_at DESC);
CREATE INDEX ix_orders_master ON orders (master_id, status, created_at DESC);

CREATE TABLE order_status_history (
  id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id    UUID NOT NULL REFERENCES orders (id),
  from_status order_status,
  to_status   order_status NOT NULL,
  actor_id    UUID NOT NULL REFERENCES users (id),
  actor_role  user_role NOT NULL,
  comment     VARCHAR(500),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT fk_history_transition FOREIGN KEY (from_status, to_status, actor_role)
    REFERENCES order_transitions (from_status, to_status, actor_role)
);
CREATE INDEX ix_history_order ON order_status_history (order_id, id);

CREATE TABLE order_attachments (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id      UUID NOT NULL REFERENCES orders (id),
  storage_key   VARCHAR(255) NOT NULL,
  mime_type     VARCHAR(32) NOT NULL CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp')),
  size_bytes    INTEGER NOT NULL CHECK (size_bytes BETWEEN 1 AND 10485760),
  exif_stripped BOOLEAN NOT NULL DEFAULT FALSE CHECK (exif_stripped),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at    TIMESTAMPTZ,
  deleted_at    TIMESTAMPTZ
);
CREATE INDEX ix_attachments_order ON order_attachments (order_id);
CREATE INDEX ix_attachments_expiry ON order_attachments (expires_at)
  WHERE deleted_at IS NULL AND expires_at IS NOT NULL;

CREATE TABLE photo_diagnostics (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  attachment_id   UUID NOT NULL UNIQUE REFERENCES order_attachments (id),
  predicted_class VARCHAR(64) NOT NULL,
  confidence      REAL NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  materials       JSONB NOT NULL DEFAULT '[]',
  model_version   VARCHAR(64) NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE diagnostic_corrections (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  diagnostic_id       UUID NOT NULL REFERENCES photo_diagnostics (id),
  master_id           UUID NOT NULL REFERENCES master_profiles (user_id),
  corrected_class     VARCHAR(64) NOT NULL,
  corrected_materials JSONB,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE reviews (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id     UUID NOT NULL,
  order_status order_status NOT NULL DEFAULT 'confirmed' CHECK (order_status = 'confirmed'),
  author_id    UUID NOT NULL,
  master_id    UUID NOT NULL,
  score        SMALLINT NOT NULL CHECK (score BETWEEN 1 AND 5),
  body         VARCHAR(2000),
  status       review_status NOT NULL DEFAULT 'published',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  version      INTEGER NOT NULL DEFAULT 1,
  CONSTRAINT uq_reviews_order UNIQUE (order_id),
  CONSTRAINT fk_reviews_confirmed_order
    FOREIGN KEY (order_id, order_status, author_id, master_id)
    REFERENCES orders (id, status, customer_id, master_id)
    ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX ix_reviews_master_published ON reviews (master_id, created_at DESC) WHERE status = 'published';
CREATE INDEX ix_reviews_author_time ON reviews (author_id, created_at DESC);
CREATE INDEX ix_reviews_pair ON reviews (author_id, master_id);

CREATE TABLE review_analysis (
  review_id       UUID PRIMARY KEY REFERENCES reviews (id) ON DELETE CASCADE,
  burst_24h_count SMALLINT NOT NULL CHECK (burst_24h_count >= 0),
  is_mutual       BOOLEAN NOT NULL,
  cluster_coeff   REAL NOT NULL CHECK (cluster_coeff BETWEEN 0 AND 1),
  max_cosine      REAL NOT NULL CHECK (max_cosine BETWEEN 0 AND 1),
  suspicion_score REAL NOT NULL CHECK (suspicion_score BETWEEN 0 AND 1),
  model_version   VARCHAR(64) NOT NULL,
  analyzed_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE review_embeddings (
  review_id     UUID PRIMARY KEY REFERENCES reviews (id) ON DELETE CASCADE,
  vector        REAL[] NOT NULL CHECK (array_length(vector, 1) = 384),
  model_version VARCHAR(64) NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE review_complaints (
  id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  review_id      UUID NOT NULL REFERENCES reviews (id),
  complainant_id UUID NOT NULL REFERENCES users (id),
  reason         complaint_reason NOT NULL,
  comment        VARCHAR(500),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_complaint_once UNIQUE (review_id, complainant_id)
);
CREATE TABLE moderation_queue (
  id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind         queue_kind NOT NULL,
  review_id    UUID REFERENCES reviews (id),
  complaint_id BIGINT REFERENCES review_complaints (id),
  status       queue_status NOT NULL DEFAULT 'open',
  resolution   moderation_action,
  resolved_by  UUID REFERENCES users (id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at  TIMESTAMPTZ,
  CONSTRAINT ck_queue_source CHECK (
    (kind = 'suspicious_review' AND review_id IS NOT NULL AND complaint_id IS NULL) OR
    (kind = 'complaint' AND complaint_id IS NOT NULL AND review_id IS NULL)),
  CONSTRAINT ck_queue_resolution CHECK (
    (status = 'open' AND resolution IS NULL AND resolved_at IS NULL) OR
    (status = 'resolved' AND resolution IS NOT NULL AND resolved_by IS NOT NULL AND resolved_at IS NOT NULL))
);
CREATE INDEX ix_queue_open ON moderation_queue (created_at) WHERE status = 'open';
CREATE UNIQUE INDEX uq_queue_open_review ON moderation_queue (review_id)
  WHERE kind = 'suspicious_review' AND status = 'open';
CREATE UNIQUE INDEX uq_queue_complaint ON moderation_queue (complaint_id) WHERE complaint_id IS NOT NULL;

CREATE TABLE rating_snapshots (
  master_id             UUID PRIMARY KEY REFERENCES master_profiles (user_id),
  rating                NUMERIC(4,3) NOT NULL CHECK (rating BETWEEN 0 AND 5),
  mean_score            NUMERIC(4,3) NOT NULL CHECK (mean_score BETWEEN 0 AND 5),
  smoothed_rating       NUMERIC(4,3) NOT NULL CHECK (smoothed_rating BETWEEN 0 AND 5),
  district_weight_share NUMERIC(4,3) NOT NULL CHECK (district_weight_share BETWEEN 0 AND 1),
  decay_factor_mean     NUMERIC(4,3) NOT NULL CHECK (decay_factor_mean BETWEEN 0 AND 1),
  verification_bonus    NUMERIC(4,3) NOT NULL CHECK (verification_bonus >= 0),
  penalty               NUMERIC(4,3) NOT NULL CHECK (penalty >= 0),
  review_count          INTEGER NOT NULL CHECK (review_count >= 0),
  source_event_id       UUID,
  computed_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_rating_desc ON rating_snapshots (rating DESC, master_id);

CREATE TABLE moderator_audit_log (
  id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  moderator_id UUID NOT NULL REFERENCES users (id),
  action       VARCHAR(64) NOT NULL,
  object_type  VARCHAR(32) NOT NULL,
  object_id    VARCHAR(64) NOT NULL,
  details      JSONB,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_audit_moderator ON moderator_audit_log (moderator_id, created_at DESC);

CREATE TABLE outbox (
  id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_id       UUID NOT NULL DEFAULT gen_random_uuid(),
  aggregate_type VARCHAR(32) NOT NULL,
  aggregate_id   UUID NOT NULL,
  event_type     VARCHAR(64) NOT NULL,
  payload        JSONB NOT NULL,
  hmac_sha256    CHAR(64) NOT NULL,
  attempts       SMALLINT NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  published_at   TIMESTAMPTZ,
  processed_at   TIMESTAMPTZ,
  CONSTRAINT uq_outbox_event UNIQUE (event_id)
);
CREATE INDEX ix_outbox_pending ON outbox (id) WHERE processed_at IS NULL;
CREATE INDEX brin_outbox_created ON outbox USING brin (created_at);

CREATE TABLE processed_events (
  event_id     UUID NOT NULL,
  consumer     VARCHAR(64) NOT NULL,
  processed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (event_id, consumer)
);
CREATE TABLE dead_letter (
  id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_id    UUID NOT NULL REFERENCES outbox (event_id),
  consumer    VARCHAR(64) NOT NULL,
  payload     JSONB NOT NULL,
  error_text  TEXT NOT NULL,
  attempts    SMALLINT NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at TIMESTAMPTZ
);
CREATE INDEX ix_dead_unresolved ON dead_letter (created_at) WHERE resolved_at IS NULL;

CREATE FUNCTION set_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_users_updated BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_master_profiles_updated BEFORE UPDATE ON master_profiles FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_master_services_updated BEFORE UPDATE ON master_services FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_orders_updated BEFORE UPDATE ON orders FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_reviews_updated BEFORE UPDATE ON reviews FOR EACH ROW EXECUTE FUNCTION set_updated_at();
