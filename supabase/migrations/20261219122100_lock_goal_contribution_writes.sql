-- Goal contributions must be submitted through the validated request RPC.
revoke insert on table public.finflow_goal_contributions from authenticated;
drop policy if exists goal_contributions_self_insert on public.finflow_goal_contributions;
