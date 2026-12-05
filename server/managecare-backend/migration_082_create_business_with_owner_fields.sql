-- Migration 082: accept the full business payload used by owner registration.
-- Drop the older three-argument overload so calls with defaulted named
-- arguments resolve to one unambiguous function.
DROP FUNCTION IF EXISTS public.create_business_with_owner(TEXT, TEXT);
DROP FUNCTION IF EXISTS public.create_business_with_owner(TEXT, TEXT, UUID);

CREATE OR REPLACE FUNCTION public.create_business_with_owner(
  p_name TEXT,
  p_business_type TEXT,
  p_owner_id UUID DEFAULT NULL,
  p_business_id UUID DEFAULT NULL,
  p_address TEXT DEFAULT NULL,
  p_phone TEXT DEFAULT NULL,
  p_email TEXT DEFAULT NULL,
  p_currency TEXT DEFAULT 'NGN',
  p_logo_url TEXT DEFAULT NULL,
  p_subscription_tier TEXT DEFAULT NULL,
  p_subscription_plan TEXT DEFAULT NULL,
  p_subscription_start_date TIMESTAMPTZ DEFAULT NULL,
  p_subscription_end_date TIMESTAMPTZ DEFAULT NULL,
  p_is_subscription_active BOOLEAN DEFAULT NULL
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_business_id UUID;
  v_owner_id UUID;
BEGIN
  v_owner_id := COALESCE(p_owner_id, auth.uid());
  IF v_owner_id IS NULL THEN
    RAISE EXCEPTION 'owner_id is required';
  END IF;
  IF auth.uid() IS NOT NULL AND v_owner_id <> auth.uid() THEN
    RAISE EXCEPTION 'owner_id must match the authenticated user';
  END IF;

  INSERT INTO businesses (
    id, name, business_type, owner_id, address, phone, email, currency,
    logo_url, subscription_tier, subscription_plan,
    subscription_start_date, subscription_end_date,
    is_subscription_active, is_active
  ) VALUES (
    COALESCE(p_business_id, gen_random_uuid()), p_name, p_business_type,
    v_owner_id, p_address, p_phone, p_email, COALESCE(p_currency, 'NGN'),
    p_logo_url, p_subscription_tier, p_subscription_plan,
    p_subscription_start_date, p_subscription_end_date,
    COALESCE(p_is_subscription_active, false), true
  )
  RETURNING id INTO v_business_id;

  INSERT INTO business_members (user_id, business_id, role, is_owner, is_active)
  VALUES (v_owner_id, v_business_id, 'owner', true, true);

  RETURN v_business_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.create_business_with_owner(
  TEXT, TEXT, UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT,
  TIMESTAMPTZ, TIMESTAMPTZ, BOOLEAN
) TO authenticated;
