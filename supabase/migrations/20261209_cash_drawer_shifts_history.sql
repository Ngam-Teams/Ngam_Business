-- ==============================================================================
-- ORDER: CASH DRAWER SHIFTS & Z-REPORT HISTORY
-- Tarikh : 2026-12-09
-- Fail   : 20261209_cash_drawer_shifts_history.sql
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.cash_drawer_shifts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id UUID NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  shift_ref TEXT NOT NULL,
  shift_name TEXT NOT NULL DEFAULT 'Syif Harian',
  daily_sequence INTEGER NOT NULL DEFAULT 1,
  shift_date DATE NOT NULL DEFAULT CURRENT_DATE,
  cashier_name TEXT NOT NULL DEFAULT 'Juruwang',
  cashier_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,

  opened_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at TIMESTAMPTZ,
  status TEXT NOT NULL DEFAULT 'closed' CHECK (status IN ('open', 'closed')),

  opening_float NUMERIC(12, 2) NOT NULL DEFAULT 0,
  cash_sales NUMERIC(12, 2) NOT NULL DEFAULT 0,
  qr_sales NUMERIC(12, 2) NOT NULL DEFAULT 0,
  card_sales NUMERIC(12, 2) NOT NULL DEFAULT 0,
  total_revenue NUMERIC(12, 2) NOT NULL DEFAULT 0,

  petty_cash_in NUMERIC(12, 2) NOT NULL DEFAULT 0,
  petty_cash_out NUMERIC(12, 2) NOT NULL DEFAULT 0,
  expected_cash NUMERIC(12, 2) NOT NULL DEFAULT 0,
  counted_cash NUMERIC(12, 2) NOT NULL DEFAULT 0,
  discrepancy NUMERIC(12, 2) NOT NULL DEFAULT 0,

  petty_cash_entries JSONB NOT NULL DEFAULT '[]'::jsonb,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  UNIQUE (business_id, shift_ref)
);

CREATE INDEX IF NOT EXISTS idx_cash_drawer_shifts_biz_date
  ON public.cash_drawer_shifts (business_id, shift_date DESC, opened_at DESC);

ALTER TABLE public.cash_drawer_shifts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "cash_drawer_shifts_biz_access" ON public.cash_drawer_shifts;
CREATE POLICY "cash_drawer_shifts_biz_access"
  ON public.cash_drawer_shifts
  FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM public.businesses b
      WHERE b.id = cash_drawer_shifts.business_id
        AND b.owner_user_id = auth.uid()
    )
    OR EXISTS (
      SELECT 1 FROM public.team_members tm
      WHERE tm.business_id = cash_drawer_shifts.business_id
        AND tm.user_id = auth.uid()
        AND COALESCE(tm.status, 'active') <> 'inactive'
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.businesses b
      WHERE b.id = cash_drawer_shifts.business_id
        AND b.owner_user_id = auth.uid()
    )
    OR EXISTS (
      SELECT 1 FROM public.team_members tm
      WHERE tm.business_id = cash_drawer_shifts.business_id
        AND tm.user_id = auth.uid()
        AND COALESCE(tm.status, 'active') <> 'inactive'
    )
  );
