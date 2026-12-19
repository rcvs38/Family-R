-- Supabase family_r project schema
-- ============================================
-- RLS POLICIES: only members of the same family can read/write family_items and walkie_messages
-- ============================================

-- 1. family_members: maps each authenticated user (by auth user id) to one or more family codes
CREATE TABLE family_members (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  family_code TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('owner', 'member')),
  joined_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
  UNIQUE (user_id, family_code)
);

-- 2. family_items: one row per registered item belonging to a family code
CREATE TABLE family_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_code TEXT NOT NULL,
  name TEXT NOT NULL,
  category INTEGER NOT NULL,
  subtitle TEXT,
  status TEXT NOT NULL DEFAULT 'Çevrimiçi',
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  battery INTEGER NOT NULL DEFAULT 100,
  rtsp_or_phone TEXT,
  extra_info TEXT,
  guard_mode BOOLEAN NOT NULL DEFAULT false,
  speed_limit INTEGER NOT NULL DEFAULT 130,
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- 3. walkie_messages: voice messages shared within a family
CREATE TABLE walkie_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_code TEXT NOT NULL,
  sender_id TEXT,
  sender_name TEXT NOT NULL,
  target_id TEXT,
  audio_base64 TEXT,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- 4. sos_alerts: emergency alerts shared within a family
CREATE TABLE sos_alerts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_code TEXT NOT NULL,
  sender_id TEXT,
  sender_name TEXT NOT NULL,
  note TEXT,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- ============================================
-- Row Level Security (RLS)
-- ============================================

ALTER TABLE family_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE family_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE walkie_messages ENABLE ROW LEVEL SECURITY;

-- family_members: each user can read their own memberships; they can insert their own memberships
CREATE POLICY fm_select_own ON family_members FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY fm_insert_own ON family_members FOR INSERT WITH CHECK (auth.uid() = user_id);

-- helper: whether current user belongs to given family_code
CREATE OR REPLACE FUNCTION is_family_member(code TEXT)
RETURNS BOOLEAN AS $$
  SELECT EXISTS (
    SELECT 1 FROM family_members fm WHERE fm.user_id = auth.uid() AND fm.family_code = code
  );
$$ LANGUAGE sql STABLE;

-- family_items: only same-family members can read or write
CREATE POLICY fi_read_write ON family_items
  FOR SELECT, INSERT, UPDATE, DELETE
  USING (is_family_member(family_code))
  WITH CHECK (is_family_member(family_code));

-- walkie_messages: only same-family members can read or write
CREATE POLICY wm_read_write ON walkie_messages
  FOR SELECT, INSERT, UPDATE, DELETE
  USING (is_family_member(family_code))
  WITH CHECK (is_family_member(family_code));

-- walkie_messages insert: sender must be a family member too
CREATE POLICY wm_insert_member ON walkie_messages
  FOR INSERT WITH CHECK (
    EXISTS (SELECT 1 FROM family_members fm WHERE fm.user_id = auth.uid() AND fm.family_code = walkie_messages.family_code)
  );
