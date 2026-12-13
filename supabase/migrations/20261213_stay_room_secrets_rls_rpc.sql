-- ==============================================================================
-- SECURITY PATCH: ISOLATE STAY ROOM CHECKIN SECRETS WITH RLS & RPC
-- Tarikh : 2026-12-13
-- Fail   : 20261213_stay_room_secrets_rls_rpc.sql
-- ==============================================================================
-- Tujuan:
--  * Asingkan PIN pintu, kod lockbox & kata laluan Wi-Fi daripada
--    `business_settings.operating_hours` (yang boleh dibaca awam oleh PWA).
--  * Simpan dalam jadual `stay_room_secrets` dengan RLS ketat (pemilik &
--    super_admin sahaja).
--  * Pelanggan hanya boleh dapat PIN melalui RPC `get_booking_checkin_secrets`
--    selepas tempahan disahkan & masuk tetingkap masa daftar masuk.
-- ==============================================================================

-- 1. JADUAL RAHSIA BILIK / CHECK-IN --------------------------------------------
CREATE TABLE IF NOT EXISTS public.stay_room_secrets (
  business_id     UUID PRIMARY KEY REFERENCES public.businesses(id) ON DELETE CASCADE,
  checkin_secrets JSONB NOT NULL DEFAULT '{}'::jsonb,
  room_secrets    JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.stay_room_secrets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "stay secrets owner all" ON public.stay_room_secrets;
DROP POLICY IF EXISTS "stay secrets super admin all" ON public.stay_room_secrets;

CREATE POLICY "stay secrets owner all"
  ON public.stay_room_secrets
  FOR ALL TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.businesses b
      WHERE b.id = stay_room_secrets.business_id
        AND b.owner_user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.businesses b
      WHERE b.id = stay_room_secrets.business_id
        AND b.owner_user_id = auth.uid()
    )
  );

CREATE POLICY "stay secrets super admin all"
  ON public.stay_room_secrets
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- 2. MIGRASI DATA SEDIA ADA & BERSIHKAN business_settings ----------------------
DO $$
DECLARE
  rec RECORD;
  cc JSONB;
  rooms JSONB;
  r JSONB;
  u JSONB;
  cleaned_rooms JSONB;
  cleaned_units JSONB;
  r_secrets JSONB;
  u_secrets JSONB;
  c_secrets JSONB;
  rid TEXT;
  uno TEXT;
BEGIN
  FOR rec IN
    SELECT business_id, operating_hours
    FROM public.business_settings
    WHERE operating_hours IS NOT NULL
      AND (operating_hours ? 'checkin_config' OR operating_hours ? 'rooms')
  LOOP
    cc := COALESCE(rec.operating_hours->'checkin_config', '{}'::jsonb);
    c_secrets := jsonb_strip_nulls(jsonb_build_object(
      'access_code', cc->>'access_code',
      'lockbox_code', cc->>'lockbox_code',
      'lockbox_location', cc->>'lockbox_location',
      'wifi_password', cc->>'wifi_password',
      'unlock_before_minutes', COALESCE((cc->>'unlock_before_minutes')::int, 120)
    ));

    r_secrets := '{}'::jsonb;
    cleaned_rooms := '[]'::jsonb;
    rooms := COALESCE(rec.operating_hours->'rooms', '[]'::jsonb);

    IF jsonb_typeof(rooms) = 'array' THEN
      FOR r IN SELECT * FROM jsonb_array_elements(rooms)
      LOOP
        rid := COALESCE(NULLIF(r->>'id', ''), r->>'name');
        u_secrets := '{}'::jsonb;
        cleaned_units := '[]'::jsonb;

        IF jsonb_typeof(r->'unit_list') = 'array' THEN
          FOR u IN SELECT * FROM jsonb_array_elements(r->'unit_list')
          LOOP
            uno := COALESCE(u->>'unit_no', '');
            IF uno <> '' AND (u ? 'pin' OR u ? 'lockbox_code' OR u ? 'lockbox_location') THEN
              u_secrets := u_secrets || jsonb_build_object(
                uno,
                jsonb_strip_nulls(jsonb_build_object(
                  'pin', u->>'pin',
                  'lockbox_code', u->>'lockbox_code',
                  'lockbox_location', u->>'lockbox_location'
                ))
              );
            END IF;
            cleaned_units := cleaned_units || jsonb_build_array(
              u - 'pin' - 'lockbox_code' - 'lockbox_location'
            );
          END LOOP;
        END IF;

        IF rid IS NOT NULL AND rid <> '' AND (
          r ? 'pin' OR r ? 'lockbox_code' OR r ? 'lockbox_location' OR u_secrets <> '{}'::jsonb
        ) THEN
          r_secrets := r_secrets || jsonb_build_object(
            rid,
            jsonb_strip_nulls(jsonb_build_object(
              'pin', r->>'pin',
              'lockbox_code', r->>'lockbox_code',
              'lockbox_location', r->>'lockbox_location',
              'units', CASE WHEN u_secrets <> '{}'::jsonb THEN u_secrets ELSE NULL END
            ))
          );
        END IF;

        cleaned_rooms := cleaned_rooms || jsonb_build_array(
          (r - 'pin' - 'lockbox_code' - 'lockbox_location')
          || CASE WHEN jsonb_typeof(r->'unit_list') = 'array'
                  THEN jsonb_build_object('unit_list', cleaned_units)
                  ELSE '{}'::jsonb END
        );
      END LOOP;
    END IF;

    IF c_secrets <> '{}'::jsonb OR r_secrets <> '{}'::jsonb THEN
      INSERT INTO public.stay_room_secrets (business_id, checkin_secrets, room_secrets, updated_at)
      VALUES (rec.business_id, c_secrets, r_secrets, now())
      ON CONFLICT (business_id) DO UPDATE
        SET checkin_secrets = stay_room_secrets.checkin_secrets || EXCLUDED.checkin_secrets,
            room_secrets = stay_room_secrets.room_secrets || EXCLUDED.room_secrets,
            updated_at = now();
    END IF;

    UPDATE public.business_settings
    SET operating_hours = operating_hours
      || CASE WHEN operating_hours ? 'checkin_config'
              THEN jsonb_build_object('checkin_config', cc - 'access_code' - 'lockbox_code' - 'lockbox_location' - 'wifi_password')
              ELSE '{}'::jsonb END
      || CASE WHEN jsonb_typeof(rooms) = 'array'
              THEN jsonb_build_object('rooms', cleaned_rooms)
              ELSE '{}'::jsonb END
    WHERE business_id = rec.business_id;
  END LOOP;
END $$;

-- 3. RPC SELAMAT: PELANGGAN DAPAT PIN HANYA BILA SAH & MASUK MASA --------------
CREATE OR REPLACE FUNCTION public.get_booking_checkin_secrets(p_booking_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_booking RECORD;
  v_secrets RECORD;
  v_is_owner BOOLEAN := false;
  v_unlock_mins INT := 120;
  v_checkin_ts TIMESTAMP;
  v_now_my TIMESTAMP := (now() AT TIME ZONE 'Asia/Kuala_Lumpur');
  v_room_id TEXT;
  v_room_sec JSONB;
  v_meta JSONB;
  v_paid BOOLEAN;
BEGIN
  SELECT b.*, biz.owner_user_id
  INTO v_booking
  FROM public.bookings b
  JOIN public.businesses biz ON biz.id = b.business_id
  WHERE b.id = p_booking_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('unlocked', false, 'reason', 'not_found');
  END IF;

  v_is_owner := (v_booking.owner_user_id = auth.uid()) OR public.is_super_admin();

  IF NOT v_is_owner AND v_booking.customer_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('unlocked', false, 'reason', 'forbidden');
  END IF;

  v_meta := COALESCE(v_booking.booking_metadata, '{}'::jsonb);
  v_paid := lower(COALESCE(v_meta->>'payment_status', '')) = 'paid';

  IF NOT v_is_owner AND v_booking.status NOT IN ('confirmed', 'completed') AND NOT v_paid THEN
    RETURN jsonb_build_object('unlocked', false, 'reason', 'not_confirmed');
  END IF;

  SELECT * INTO v_secrets
  FROM public.stay_room_secrets
  WHERE business_id = v_booking.business_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('unlocked', false, 'reason', 'no_secrets');
  END IF;

  v_unlock_mins := COALESCE((v_secrets.checkin_secrets->>'unlock_before_minutes')::int, 120);

  -- Kira masa daftar masuk (waktu Malaysia)
  BEGIN
    v_checkin_ts := (v_booking.booking_date::text || ' ' || COALESCE(NULLIF(substring(v_booking.booking_time from '^\d{1,2}:\d{2}'), ''), '15:00'))::timestamp;
  EXCEPTION WHEN OTHERS THEN
    v_checkin_ts := (v_booking.booking_date::text || ' 15:00')::timestamp;
  END;

  IF NOT v_is_owner AND v_now_my < (v_checkin_ts - make_interval(mins => v_unlock_mins)) THEN
    RETURN jsonb_build_object(
      'unlocked', false,
      'reason', 'too_early',
      'unlock_at', (v_checkin_ts - make_interval(mins => v_unlock_mins))
    );
  END IF;

  v_room_id := COALESCE(NULLIF(v_meta->>'room_id', ''), NULLIF(v_booking.staff_id::text, ''), '');
  v_room_sec := COALESCE(v_secrets.room_secrets->v_room_id, '{}'::jsonb);

  RETURN jsonb_build_object(
    'unlocked', true,
    'access_code', COALESCE(NULLIF(v_meta->>'checkin_access_code', ''), v_room_sec->>'pin', v_secrets.checkin_secrets->>'access_code'),
    'lockbox_code', COALESCE(v_room_sec->>'lockbox_code', v_secrets.checkin_secrets->>'lockbox_code'),
    'lockbox_location', COALESCE(v_room_sec->>'lockbox_location', v_secrets.checkin_secrets->>'lockbox_location'),
    'wifi_password', v_secrets.checkin_secrets->>'wifi_password',
    'unit_secrets', COALESCE(v_room_sec->'units', '{}'::jsonb)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_booking_checkin_secrets(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_booking_checkin_secrets(UUID) TO authenticated;
