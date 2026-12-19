-- A confirmed goal contribution must move funds between two distinct accounts.
alter table public.finflow_goal_contributions
  drop constraint if exists finflow_goal_contributions_distinct_accounts;
alter table public.finflow_goal_contributions
  add constraint finflow_goal_contributions_distinct_accounts
  check (to_account_id is null or to_account_id <> from_account_id);
