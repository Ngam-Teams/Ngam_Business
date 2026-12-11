-- ==============================================================================
-- SECURITY PATCH: KYC CONSENT (PDPA), INDUSTRY LICENCE & SUPER ADMIN ACCESS TO COMPLIANCE
-- Tarikh : 2026-12-11
-- Fail   : 20261211_kyc_consent_licence_admin_access.sql
-- ==============================================================================

-- 1. PERSETUJUAN PDPA & LESEN INDUSTRI
ALTER TABLE public.business_kyc ADD COLUMN IF NOT EXISTS consent_at TIMESTAMPTZ;
ALTER TABLE public.business_kyc ADD COLUMN IF NOT EXISTS licence_no TEXT;

-- 2. SUPER ADMIN BOLEH BACA business_compliance (untuk semakan nama akaun bank)
DROP POLICY IF EXISTS "super admin read compliance" ON public.business_compliance;
CREATE POLICY "super admin read compliance" ON public.business_compliance
  FOR SELECT TO authenticated USING (public.is_super_admin());

-- 3. HELPER PELAYAN: LAYAK PAYOUT HANYA JIKA KYC DISAHKAN
--    Gunakan fungsi ini dalam mana-mana RPC / policy / edge function payout.
CREATE OR REPLACE FUNCTION public.can_request_payout(p_business_id UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.businesses b
    WHERE b.id = p_business_id
      AND b.kyc_status = 'verified'
      AND (b.owner_user_id = auth.uid() OR public.is_super_admin())
  );
$$;
