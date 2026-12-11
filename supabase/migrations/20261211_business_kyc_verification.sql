-- ==============================================================================
-- SECURITY PATCH: BUSINESS KYC VERIFICATION (SSM / IC) WITH PRIVATE DOCUMENT STORAGE
-- Tarikh : 2026-12-11
-- Fail   : 20261211_business_kyc_verification.sql
-- ==============================================================================
-- Ciri keselamatan:
--  * Dokumen disimpan dalam bucket PERIBADI `kyc-documents` (public = false).
--  * Pemilik hanya boleh muat naik / lihat fail dalam folder `<auth.uid()>/...`.
--  * Super admin boleh lihat SEMUA fail (melalui signed URL jangka pendek).
--  * Pemilik TIDAK boleh ubah status / semakan sendiri (dikuatkuasakan trigger).
--  * Pelanggan hanya nampak `businesses.kyc_status` (lencana), tiada data peribadi.
-- ==============================================================================

-- 1. HELPER: IS SUPER ADMIN -----------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = auth.uid() AND ur.role = 'super_admin'
  );
$$;

-- 2. TABLE ----------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.business_kyc (
  business_id       UUID PRIMARY KEY REFERENCES public.businesses(id) ON DELETE CASCADE,
  owner_user_id     UUID NOT NULL,
  entity_type       TEXT NOT NULL CHECK (entity_type IN ('individual', 'ssm')),
  owner_full_name   TEXT NOT NULL,
  ic_number         TEXT NOT NULL,
  ssm_number        TEXT,
  ic_front_path     TEXT,
  ic_back_path      TEXT,
  selfie_path       TEXT,
  ssm_cert_path     TEXT,
  status            TEXT NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending', 'verified', 'rejected')),
  reject_reason     TEXT,
  reviewed_by       UUID,
  reviewed_at       TIMESTAMPTZ,
  submitted_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT kyc_ssm_requires_number CHECK (entity_type <> 'ssm' OR COALESCE(ssm_number, '') <> '')
);

CREATE INDEX IF NOT EXISTS idx_business_kyc_status ON public.business_kyc(status);

ALTER TABLE public.businesses
  ADD COLUMN IF NOT EXISTS kyc_status TEXT NOT NULL DEFAULT 'unverified'
  CHECK (kyc_status IN ('unverified', 'pending', 'verified', 'rejected'));

-- 3. RLS ------------------------------------------------------------------------
ALTER TABLE public.business_kyc ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "kyc owner select" ON public.business_kyc;
DROP POLICY IF EXISTS "kyc owner insert" ON public.business_kyc;
DROP POLICY IF EXISTS "kyc owner update" ON public.business_kyc;
DROP POLICY IF EXISTS "kyc super admin all" ON public.business_kyc;

CREATE POLICY "kyc owner select" ON public.business_kyc FOR SELECT TO authenticated
  USING (owner_user_id = auth.uid());

CREATE POLICY "kyc owner insert" ON public.business_kyc FOR INSERT TO authenticated
  WITH CHECK (
    owner_user_id = auth.uid()
    AND EXISTS (SELECT 1 FROM public.businesses b WHERE b.id = business_id AND b.owner_user_id = auth.uid())
  );

-- Pemilik hanya boleh kemaskini selagi belum disahkan (pending / rejected)
CREATE POLICY "kyc owner update" ON public.business_kyc FOR UPDATE TO authenticated
  USING (owner_user_id = auth.uid() AND status IN ('pending', 'rejected'))
  WITH CHECK (owner_user_id = auth.uid());

CREATE POLICY "kyc super admin all" ON public.business_kyc FOR ALL TO authenticated
  USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- 4. TRIGGER: PEMILIK TIDAK BOLEH SELF-APPROVE -----------------------------------
CREATE OR REPLACE FUNCTION public.business_kyc_guard()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF NOT public.is_super_admin() THEN
    NEW.owner_user_id := COALESCE(OLD.owner_user_id, auth.uid());
    NEW.status        := 'pending';
    NEW.reject_reason := NULL;
    NEW.reviewed_by   := NULL;
    NEW.reviewed_at   := NULL;
  ELSE
    IF NEW.status IN ('verified', 'rejected') THEN
      NEW.reviewed_by := auth.uid();
      NEW.reviewed_at := now();
    END IF;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_business_kyc_guard ON public.business_kyc;
CREATE TRIGGER trg_business_kyc_guard
  BEFORE INSERT OR UPDATE ON public.business_kyc
  FOR EACH ROW EXECUTE FUNCTION public.business_kyc_guard();

-- 5. TRIGGER: SYNC LENCANA KE businesses.kyc_status ------------------------------
CREATE OR REPLACE FUNCTION public.business_kyc_sync_status()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  UPDATE public.businesses SET kyc_status = NEW.status WHERE id = NEW.business_id;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_business_kyc_sync ON public.business_kyc;
CREATE TRIGGER trg_business_kyc_sync
  AFTER INSERT OR UPDATE OF status ON public.business_kyc
  FOR EACH ROW EXECUTE FUNCTION public.business_kyc_sync_status();

-- Halang pemilik ubah kyc_status terus pada jadual businesses
CREATE OR REPLACE FUNCTION public.businesses_protect_kyc_status()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF NEW.kyc_status IS DISTINCT FROM OLD.kyc_status
     AND NOT public.is_super_admin()
     AND pg_trigger_depth() <= 1 THEN
    NEW.kyc_status := OLD.kyc_status;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_businesses_protect_kyc ON public.businesses;
CREATE TRIGGER trg_businesses_protect_kyc
  BEFORE UPDATE ON public.businesses
  FOR EACH ROW EXECUTE FUNCTION public.businesses_protect_kyc_status();

-- 6. PRIVATE STORAGE BUCKET -----------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('kyc-documents', 'kyc-documents', false, 8388608,
        ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
ON CONFLICT (id) DO UPDATE
  SET public = false,
      file_size_limit = 8388608,
      allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf'];

DROP POLICY IF EXISTS "kyc docs owner insert" ON storage.objects;
DROP POLICY IF EXISTS "kyc docs owner select" ON storage.objects;
DROP POLICY IF EXISTS "kyc docs super admin all" ON storage.objects;

CREATE POLICY "kyc docs owner insert" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'kyc-documents' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "kyc docs owner select" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'kyc-documents' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "kyc docs super admin all" ON storage.objects FOR ALL TO authenticated
  USING (bucket_id = 'kyc-documents' AND public.is_super_admin())
  WITH CHECK (bucket_id = 'kyc-documents' AND public.is_super_admin());
-- Tiada polisi UPDATE/DELETE untuk pemilik: fail tidak boleh diganti senyap selepas dihantar.
-- Muat naik semula menggunakan nama fail baharu (timestamp).
