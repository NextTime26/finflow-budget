-- FinFlow v9: personal category libraries inside a family workspace.
-- Categories are personal UI preferences; they must never overwrite another member's choices.

create table if not exists public.finflow_member_categories (
  household_id uuid not null references public.finflow_households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  categories jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (household_id,user_id),
  constraint finflow_member_categories_array check (jsonb_typeof(categories)='array')
);

alter table public.finflow_member_categories enable row level security;

revoke all on public.finflow_member_categories from anon;
revoke all on public.finflow_member_categories from authenticated;
grant select,insert,update on public.finflow_member_categories to authenticated;

drop policy if exists "Members can read own FinFlow categories" on public.finflow_member_categories;
create policy "Members can read own FinFlow categories"
on public.finflow_member_categories
for select to authenticated
using (
  user_id=(select auth.uid())
  and exists (
    select 1
    from public.finflow_household_members m
    where m.household_id=finflow_member_categories.household_id
      and m.user_id=(select auth.uid())
      and coalesce((m.permissions->>'view')::boolean,false)
  )
);

drop policy if exists "Members can insert own FinFlow categories" on public.finflow_member_categories;
create policy "Members can insert own FinFlow categories"
on public.finflow_member_categories
for insert to authenticated
with check (
  user_id=(select auth.uid())
  and exists (
    select 1
    from public.finflow_household_members m
    where m.household_id=finflow_member_categories.household_id
      and m.user_id=(select auth.uid())
      and coalesce((m.permissions->>'view')::boolean,false)
  )
);

drop policy if exists "Members can update own FinFlow categories" on public.finflow_member_categories;
create policy "Members can update own FinFlow categories"
on public.finflow_member_categories
for update to authenticated
using (
  user_id=(select auth.uid())
  and exists (
    select 1
    from public.finflow_household_members m
    where m.household_id=finflow_member_categories.household_id
      and m.user_id=(select auth.uid())
      and coalesce((m.permissions->>'view')::boolean,false)
  )
)
with check (
  user_id=(select auth.uid())
  and exists (
    select 1
    from public.finflow_household_members m
    where m.household_id=finflow_member_categories.household_id
      and m.user_id=(select auth.uid())
      and coalesce((m.permissions->>'view')::boolean,false)
  )
);

comment on table public.finflow_member_categories is
'Per-member category icon/name/colour preferences for FinFlow family workspaces. RLS restricts each row to its owner.';
