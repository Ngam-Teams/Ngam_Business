-- ==============================================================================
-- USER & AUTH: UNIQUE PROFILE PHONE & STAFF DUPLICATE GUARD
-- Tarikh : 2026-12-31
-- Fail   : 20261231_unique_profile_phone_and_staff_guard.sql
-- ==============================================================================

-- 1. Immutable phone normalizer (Malaysia-aware) so +6012-3456789, 60123456789,
--    and 012 345 6789 all resolve to the same canonical digits '60123456789'.
--    Empty / 'N/A' / short values (<8 digits) return NULL so they never collide.
CREATE OR REPLACE FUNCTION public.normalize_my_phone(p_phone text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
PARALLEL SAFE
SET search_path = public
AS $$
DECLARE
  v_digits text;
BEGIN
  IF p_phone IS NULL THEN
    RETURN NULL;
  END IF;

  v_digits := regexp_replace(p_phone, '[^0-9]', '', 'g');

  IF length(v_digits) < 8 THEN
    RETURN NULL;
  END IF;

  IF v_digits LIKE '0060%' THEN
    v_digits := substr(v_digits, 3);
  ELSIF v_digits LIKE '0%' THEN
    v_digits := '6' || v_digits;
  END IF;

  RETURN v_digits;
END;
$$;

-- 2. Unique phone per user account (public.users):
--    - Same user_id across Ngam, Ngam Business & Ngam Teams shares 1 row (allowed).
--    - Two different user accounts cannot claim the same phone number.
--    - businesses.business_phone is intentionally NOT unique (owners may use personal
--      phone or share a hotline across branches).
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_unique_normalized_phone
  ON public.users (public.normalize_my_phone(user_phone))
  WHERE public.normalize_my_phone(user_phone) IS NOT NULL;

-- 3. Prevent duplicate active/pending staff phone numbers within the same business:
CREATE UNIQUE INDEX IF NOT EXISTS idx_team_members_unique_business_phone
  ON public.team_members (business_id, public.normalize_my_phone(phone))
  WHERE coalesce(status, '') <> 'terminated'
    AND public.normalize_my_phone(phone) IS NOT NULL;
