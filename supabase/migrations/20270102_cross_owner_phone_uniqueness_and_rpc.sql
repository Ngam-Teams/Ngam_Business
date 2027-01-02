-- ==============================================================================
-- USER & AUTH: CROSS-OWNER PHONE UNIQUENESS & AVAILABILITY RPC
-- Tarikh : 2027-01-02
-- Fail   : 20270102_cross_owner_phone_uniqueness_and_rpc.sql
-- ==============================================================================

-- 1. Expression index on businesses.business_phone for fast normalized lookups
CREATE INDEX IF NOT EXISTS idx_businesses_normalized_phone
  ON public.businesses (public.normalize_my_phone(business_phone))
  WHERE public.normalize_my_phone(business_phone) IS NOT NULL;

-- 2. Trigger on public.businesses:
--    - Same owner_user_id MAY reuse their own phone across Ngam, Ngam Business & branches.
--    - A DIFFERENT owner_user_id CANNOT claim a phone already used by another owner's
--      business or another user's profile.
CREATE OR REPLACE FUNCTION public.enforce_business_phone_owner_unique()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_norm text;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.business_phone IS NOT DISTINCT FROM OLD.business_phone THEN
    RETURN NEW;
  END IF;

  v_norm := public.normalize_my_phone(NEW.business_phone);
  IF v_norm IS NULL THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.businesses b
    WHERE b.id IS DISTINCT FROM NEW.id
      AND b.owner_user_id IS DISTINCT FROM NEW.owner_user_id
      AND public.normalize_my_phone(b.business_phone) = v_norm
  ) THEN
    RAISE EXCEPTION 'PHONE_ALREADY_IN_USE'
      USING ERRCODE = '23505', CONSTRAINT = 'idx_businesses_unique_owner_phone';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.users u
    WHERE u.id IS DISTINCT FROM NEW.owner_user_id
      AND public.normalize_my_phone(u.user_phone) = v_norm
  ) THEN
    RAISE EXCEPTION 'PHONE_ALREADY_IN_USE'
      USING ERRCODE = '23505', CONSTRAINT = 'idx_businesses_unique_owner_phone';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_business_phone_owner_unique ON public.businesses;
CREATE TRIGGER trg_enforce_business_phone_owner_unique
  BEFORE INSERT OR UPDATE OF business_phone ON public.businesses
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_business_phone_owner_unique();

-- 3. Trigger on public.users:
--    - Same-table uniqueness is already guarded by idx_users_unique_normalized_phone.
--    - Also block claiming a phone already registered to another owner's business.
CREATE OR REPLACE FUNCTION public.enforce_user_phone_cross_table_unique()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_norm text;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.user_phone IS NOT DISTINCT FROM OLD.user_phone THEN
    RETURN NEW;
  END IF;

  v_norm := public.normalize_my_phone(NEW.user_phone);
  IF v_norm IS NULL THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.businesses b
    WHERE b.owner_user_id IS DISTINCT FROM NEW.id
      AND public.normalize_my_phone(b.business_phone) = v_norm
  ) THEN
    RAISE EXCEPTION 'PHONE_ALREADY_IN_USE'
      USING ERRCODE = '23505', CONSTRAINT = 'idx_users_unique_normalized_phone';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_user_phone_cross_table_unique ON public.users;
CREATE TRIGGER trg_enforce_user_phone_cross_table_unique
  BEFORE INSERT OR UPDATE OF user_phone ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_user_phone_cross_table_unique();

-- 4. Authenticated RPC to check whether a phone number is available for the
--    current user (allows reusing own phone, blocks numbers owned by other users).
CREATE OR REPLACE FUNCTION public.is_phone_available(
  p_phone text,
  p_exclude_business_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text := public.normalize_my_phone(p_phone);
BEGIN
  IF v_norm IS NULL THEN
    RETURN false;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.users u
    WHERE public.normalize_my_phone(u.user_phone) = v_norm
      AND (v_uid IS NULL OR u.id <> v_uid)
  ) THEN
    RETURN false;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.businesses b
    WHERE public.normalize_my_phone(b.business_phone) = v_norm
      AND (v_uid IS NULL OR b.owner_user_id IS DISTINCT FROM v_uid)
      AND (p_exclude_business_id IS NULL OR b.id <> p_exclude_business_id)
  ) THEN
    RETURN false;
  END IF;

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.is_phone_available(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_phone_available(text, uuid) TO authenticated;
