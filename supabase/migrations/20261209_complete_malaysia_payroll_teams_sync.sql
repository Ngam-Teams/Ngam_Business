-- ==============================================================================
-- SECURITY PATCH: COMPLETE MALAYSIA PAYROLL, STAFF PAYSLIPS & NGAM TEAMS SYNC
-- Tarikh : 2026-12-09
-- Fail   : 20261209_complete_malaysia_payroll_teams_sync.sql
-- ==============================================================================

-- 1. Upgrade staff_payroll_settings with full Malaysia statutory & bank fields
CREATE TABLE IF NOT EXISTS public.staff_payroll_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id UUID NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  staff_id UUID NOT NULL REFERENCES public.team_members(id) ON DELETE CASCADE,
  base_salary NUMERIC(12, 2) NOT NULL DEFAULT 0,
  service_commission_rate NUMERIC(6, 2) NOT NULL DEFAULT 0,
  product_commission_rate NUMERIC(6, 2) NOT NULL DEFAULT 0,
  epf_enabled BOOLEAN NOT NULL DEFAULT false,
  socso_enabled BOOLEAN NOT NULL DEFAULT false,
  eis_enabled BOOLEAN NOT NULL DEFAULT false,
  bank_name TEXT,
  bank_account_number TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (business_id, staff_id)
);

ALTER TABLE public.staff_payroll_settings
  ADD COLUMN IF NOT EXISTS employment_type TEXT NOT NULL DEFAULT 'full_time',
  ADD COLUMN IF NOT EXISTS citizenship TEXT NOT NULL DEFAULT 'malaysian',
  ADD COLUMN IF NOT EXISTS age_group TEXT NOT NULL DEFAULT 'under_60',
  ADD COLUMN IF NOT EXISTS fixed_allowance NUMERIC(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS hourly_ot_rate NUMERIC(10, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS epf_employee_rate NUMERIC(5, 2) NOT NULL DEFAULT 11.0,
  ADD COLUMN IF NOT EXISTS pcb_enabled BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS pcb_monthly_override NUMERIC(10, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS hrdf_enabled BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS marital_status TEXT NOT NULL DEFAULT 'single',
  ADD COLUMN IF NOT EXISTS children_count INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS epf_number TEXT,
  ADD COLUMN IF NOT EXISTS socso_number TEXT,
  ADD COLUMN IF NOT EXISTS tax_number TEXT,
  ADD COLUMN IF NOT EXISTS bank_account_holder TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- 2. Upgrade monthly_payrolls with employer totals, audit timestamps & period uniqueness
CREATE TABLE IF NOT EXISTS public.monthly_payrolls (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id UUID NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  month INTEGER NOT NULL CHECK (month BETWEEN 1 AND 12),
  year INTEGER NOT NULL CHECK (year BETWEEN 2020 AND 2100),
  total_amount NUMERIC(12, 2) NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'draft',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.monthly_payrolls
  ADD COLUMN IF NOT EXISTS total_gross NUMERIC(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS total_deductions NUMERIC(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS total_net NUMERIC(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS total_employer_statutory NUMERIC(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS staff_count INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS approved_by UUID,
  ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS paid_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS payment_reference TEXT,
  ADD COLUMN IF NOT EXISTS notes TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

CREATE UNIQUE INDEX IF NOT EXISTS idx_monthly_payrolls_biz_period
  ON public.monthly_payrolls (business_id, year, month);

-- 3. Create per-staff immutable payslips table (bridges Ngam Business -> Ngam Teams safely)
CREATE TABLE IF NOT EXISTS public.staff_payslips (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payslip_ref TEXT NOT NULL,
  business_id UUID NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  payroll_id UUID REFERENCES public.monthly_payrolls(id) ON DELETE SET NULL,
  staff_id UUID NOT NULL REFERENCES public.team_members(id) ON DELETE CASCADE,
  user_id UUID,
  staff_name TEXT NOT NULL DEFAULT 'Staff',
  staff_code TEXT NOT NULL DEFAULT 'STF-001',
  designation TEXT NOT NULL DEFAULT 'Staff',
  year INTEGER NOT NULL CHECK (year BETWEEN 2020 AND 2100),
  month INTEGER NOT NULL CHECK (month BETWEEN 1 AND 12),

  -- Earnings
  base_salary NUMERIC(12, 2) NOT NULL DEFAULT 0,
  fixed_allowance NUMERIC(12, 2) NOT NULL DEFAULT 0,
  service_commission NUMERIC(12, 2) NOT NULL DEFAULT 0,
  product_commission NUMERIC(12, 2) NOT NULL DEFAULT 0,
  overtime_hours NUMERIC(8, 2) NOT NULL DEFAULT 0,
  overtime_pay NUMERIC(12, 2) NOT NULL DEFAULT 0,
  claims_reimbursement NUMERIC(12, 2) NOT NULL DEFAULT 0,
  tips_share NUMERIC(12, 2) NOT NULL DEFAULT 0,
  bonus_or_allowance NUMERIC(12, 2) NOT NULL DEFAULT 0,
  gross_pay NUMERIC(12, 2) NOT NULL DEFAULT 0,

  -- Attendance & Leave
  working_days_present INTEGER NOT NULL DEFAULT 0,
  unpaid_leave_days NUMERIC(6, 2) NOT NULL DEFAULT 0,
  unpaid_leave_deduction NUMERIC(12, 2) NOT NULL DEFAULT 0,

  -- Employee Deductions (Malaysia Statutory + Others)
  epf_employee NUMERIC(12, 2) NOT NULL DEFAULT 0,
  socso_employee NUMERIC(12, 2) NOT NULL DEFAULT 0,
  eis_employee NUMERIC(12, 2) NOT NULL DEFAULT 0,
  pcb_tax NUMERIC(12, 2) NOT NULL DEFAULT 0,
  penalty_or_deduction NUMERIC(12, 2) NOT NULL DEFAULT 0,
  total_deductions NUMERIC(12, 2) NOT NULL DEFAULT 0,

  -- Employer Statutory Contributions
  epf_employer NUMERIC(12, 2) NOT NULL DEFAULT 0,
  socso_employer NUMERIC(12, 2) NOT NULL DEFAULT 0,
  eis_employer NUMERIC(12, 2) NOT NULL DEFAULT 0,
  hrdf_employer NUMERIC(12, 2) NOT NULL DEFAULT 0,
  employer_total_cost NUMERIC(12, 2) NOT NULL DEFAULT 0,

  -- Final Payout & Bank Snapshot
  net_pay NUMERIC(12, 2) NOT NULL DEFAULT 0,
  bank_name TEXT,
  bank_account_masked TEXT,
  epf_number TEXT,
  socso_number TEXT,
  tax_number TEXT,

  -- Lifecycle & Staff Acknowledgment
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'approved', 'paid')),
  payment_reference TEXT,
  approved_at TIMESTAMPTZ,
  paid_at TIMESTAMPTZ,
  acknowledged_at TIMESTAMPTZ,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  UNIQUE (business_id, staff_id, year, month)
);

CREATE INDEX IF NOT EXISTS idx_staff_payslips_biz_period
  ON public.staff_payslips (business_id, year DESC, month DESC);

CREATE INDEX IF NOT EXISTS idx_staff_payslips_user_status
  ON public.staff_payslips (user_id, status, year DESC, month DESC);

CREATE INDEX IF NOT EXISTS idx_staff_payslips_staff_id
  ON public.staff_payslips (staff_id, year DESC, month DESC);

-- 4. Helper function: checks if current user is business owner or active admin/manager
CREATE OR REPLACE FUNCTION public.is_business_payroll_manager(p_business_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.businesses b
    WHERE b.id = p_business_id AND b.owner_user_id = auth.uid()
  )
  OR EXISTS (
    SELECT 1 FROM public.team_members tm
    WHERE tm.business_id = p_business_id
      AND tm.user_id = auth.uid()
      AND tm.status = 'active'
      AND lower(COALESCE(tm.role, '')) IN ('owner', 'admin', 'manager', 'hr')
  );
$$;

-- 5. Enable strict Row Level Security (RLS) on all payroll tables
ALTER TABLE public.staff_payroll_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.monthly_payrolls ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_payslips ENABLE ROW LEVEL SECURITY;

-- 5a. staff_payroll_settings policies
DROP POLICY IF EXISTS "payroll_settings_manager_all" ON public.staff_payroll_settings;
CREATE POLICY "payroll_settings_manager_all"
  ON public.staff_payroll_settings
  FOR ALL
  TO authenticated
  USING (public.is_business_payroll_manager(business_id))
  WITH CHECK (public.is_business_payroll_manager(business_id));

DROP POLICY IF EXISTS "payroll_settings_staff_select_own" ON public.staff_payroll_settings;
CREATE POLICY "payroll_settings_staff_select_own"
  ON public.staff_payroll_settings
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.team_members tm
      WHERE tm.id = staff_payroll_settings.staff_id
        AND tm.user_id = auth.uid()
        AND tm.status != 'inactive'
    )
  );

-- 5b. monthly_payrolls policies (MANAGERS ONLY — staff never see company-wide totals!)
DROP POLICY IF EXISTS "monthly_payrolls_manager_all" ON public.monthly_payrolls;
CREATE POLICY "monthly_payrolls_manager_all"
  ON public.monthly_payrolls
  FOR ALL
  TO authenticated
  USING (public.is_business_payroll_manager(business_id))
  WITH CHECK (public.is_business_payroll_manager(business_id));

-- 5c. staff_payslips policies
DROP POLICY IF EXISTS "staff_payslips_manager_all" ON public.staff_payslips;
CREATE POLICY "staff_payslips_manager_all"
  ON public.staff_payslips
  FOR ALL
  TO authenticated
  USING (public.is_business_payroll_manager(business_id))
  WITH CHECK (public.is_business_payroll_manager(business_id));

DROP POLICY IF EXISTS "staff_payslips_staff_select_own_published" ON public.staff_payslips;
CREATE POLICY "staff_payslips_staff_select_own_published"
  ON public.staff_payslips
  FOR SELECT
  TO authenticated
  USING (
    status IN ('approved', 'paid')
    AND (
      user_id = auth.uid()
      OR EXISTS (
        SELECT 1 FROM public.team_members tm
        WHERE tm.id = staff_payslips.staff_id
          AND tm.user_id = auth.uid()
          AND tm.status != 'inactive'
      )
    )
  );

-- 6. Secure RPC: Staff acknowledges receipt of their own published payslip in Ngam Teams
CREATE OR REPLACE FUNCTION public.acknowledge_my_payslip(p_payslip_id UUID)
RETURNS TIMESTAMPTZ
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_now TIMESTAMPTZ := now();
  v_updated UUID;
BEGIN
  UPDATE public.staff_payslips sp
  SET acknowledged_at = COALESCE(sp.acknowledged_at, v_now),
      updated_at = v_now
  WHERE sp.id = p_payslip_id
    AND sp.status IN ('approved', 'paid')
    AND (
      sp.user_id = auth.uid()
      OR EXISTS (
        SELECT 1 FROM public.team_members tm
        WHERE tm.id = sp.staff_id
          AND tm.user_id = auth.uid()
          AND tm.status != 'inactive'
      )
    )
  RETURNING sp.id INTO v_updated;

  IF v_updated IS NULL THEN
    RAISE EXCEPTION 'Payslip not found or access denied';
  END IF;

  RETURN v_now;
END;
$$;

GRANT EXECUTE ON FUNCTION public.acknowledge_my_payslip(UUID) TO authenticated;
