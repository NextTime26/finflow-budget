-- Allow authenticated family owners to rename their own household.
-- Row-level security still restricts updates to the household owner.
grant update on table public.finflow_households to authenticated;
