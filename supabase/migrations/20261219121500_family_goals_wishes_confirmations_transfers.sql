-- Family collaboration: personal/shared savings goals, gift wishlist,
-- contribution confirmations, family transfers and private wish photos.
-- Requires the existing FinFlow family tables and finflow_is_member(uuid).

create table if not exists public.finflow_family_goals (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.finflow_households(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 100),
  target_amount numeric(14,2) not null check (target_amount > 0),
  saved_amount numeric(14,2) not null default 0 check (saved_amount >= 0),
  currency text not null default 'RUB',
  target_date date,
  is_shared boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists finflow_family_goals_household_created
  on public.finflow_family_goals(household_id, created_at desc);
alter table public.finflow_family_goals enable row level security;
revoke all on public.finflow_family_goals from anon, authenticated;
grant select, insert, update, delete on public.finflow_family_goals to authenticated;
drop policy if exists family_goals_member_read on public.finflow_family_goals;
create policy family_goals_member_read on public.finflow_family_goals
  for select to authenticated using (public.finflow_is_member(household_id));
drop policy if exists family_goals_owner_insert on public.finflow_family_goals;
create policy family_goals_owner_insert on public.finflow_family_goals
  for insert to authenticated with check (owner_id=auth.uid() and public.finflow_is_member(household_id));
drop policy if exists family_goals_owner_update on public.finflow_family_goals;
create policy family_goals_owner_update on public.finflow_family_goals
  for update to authenticated using (owner_id=auth.uid() and public.finflow_is_member(household_id))
  with check (owner_id=auth.uid() and public.finflow_is_member(household_id));
drop policy if exists family_goals_owner_delete on public.finflow_family_goals;
create policy family_goals_owner_delete on public.finflow_family_goals
  for delete to authenticated using (owner_id=auth.uid() and public.finflow_is_member(household_id));

create table if not exists public.finflow_goal_participants (
  goal_id uuid not null references public.finflow_family_goals(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key(goal_id,user_id)
);
alter table public.finflow_goal_participants enable row level security;
revoke all on public.finflow_goal_participants from anon, authenticated;
grant select on public.finflow_goal_participants to authenticated;
drop policy if exists goal_participants_member_read on public.finflow_goal_participants;
create policy goal_participants_member_read on public.finflow_goal_participants
  for select to authenticated using (
    exists(select 1 from public.finflow_family_goals g
      where g.id=goal_id and public.finflow_is_member(g.household_id))
  );

create table if not exists public.finflow_goal_contributions (
  id uuid primary key default gen_random_uuid(),
  goal_id uuid not null references public.finflow_family_goals(id) on delete cascade,
  contributor_id uuid not null references auth.users(id) on delete cascade,
  from_account_id text not null,
  to_account_id text,
  amount numeric(14,2) not null check (amount > 0),
  note text not null default '',
  status text not null default 'pending' check (status in ('pending','confirmed','rejected')),
  confirmed_by uuid references auth.users(id),
  expense_transaction_id uuid,
  income_transaction_id uuid,
  created_at timestamptz not null default now(),
  confirmed_at timestamptz
);
create index if not exists finflow_goal_contributions_goal_created
  on public.finflow_goal_contributions(goal_id, created_at desc);
alter table public.finflow_goal_contributions enable row level security;
revoke all on public.finflow_goal_contributions from anon, authenticated;
grant select, insert on public.finflow_goal_contributions to authenticated;
drop policy if exists goal_contributions_member_read on public.finflow_goal_contributions;
create policy goal_contributions_member_read on public.finflow_goal_contributions
  for select to authenticated using (
    exists(select 1 from public.finflow_family_goals g
      where g.id=goal_id and public.finflow_is_member(g.household_id))
  );
drop policy if exists goal_contributions_self_insert on public.finflow_goal_contributions;
create policy goal_contributions_self_insert on public.finflow_goal_contributions
  for insert to authenticated with check (
    contributor_id=auth.uid() and status='pending' and
    exists(select 1 from public.finflow_family_goals g where g.id=goal_id
      and public.finflow_is_member(g.household_id)
      and (g.owner_id=auth.uid() or g.is_shared))
  );

create table if not exists public.finflow_family_wishes (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.finflow_households(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  name text not null check(char_length(trim(name)) between 1 and 120),
  estimated_cost numeric(14,2),
  product_url text not null default '',
  photo_path text not null default '',
  note text not null default '',
  created_at timestamptz not null default now()
);
alter table public.finflow_family_wishes enable row level security;
revoke all on public.finflow_family_wishes from anon, authenticated;
grant select, insert, update, delete on public.finflow_family_wishes to authenticated;
drop policy if exists family_wishes_member_read on public.finflow_family_wishes;
create policy family_wishes_member_read on public.finflow_family_wishes
  for select to authenticated using(public.finflow_is_member(household_id));
drop policy if exists family_wishes_owner_insert on public.finflow_family_wishes;
create policy family_wishes_owner_insert on public.finflow_family_wishes
  for insert to authenticated with check(owner_id=auth.uid() and public.finflow_is_member(household_id));
drop policy if exists family_wishes_owner_update on public.finflow_family_wishes;
create policy family_wishes_owner_update on public.finflow_family_wishes
  for update to authenticated using(owner_id=auth.uid() and public.finflow_is_member(household_id))
  with check(owner_id=auth.uid() and public.finflow_is_member(household_id));
drop policy if exists family_wishes_owner_delete on public.finflow_family_wishes;
create policy family_wishes_owner_delete on public.finflow_family_wishes
  for delete to authenticated using(owner_id=auth.uid() and public.finflow_is_member(household_id));

create table if not exists public.finflow_family_transfers (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.finflow_households(id) on delete cascade,
  sender_id uuid not null references auth.users(id),
  recipient_id uuid not null references auth.users(id),
  from_account_id text not null,
  to_account_id text not null,
  amount numeric(14,2) not null check(amount>0),
  note text not null default '',
  created_at timestamptz not null default now(),
  check(sender_id<>recipient_id),
  check(from_account_id<>to_account_id)
);
alter table public.finflow_family_transfers enable row level security;
revoke all on public.finflow_family_transfers from anon, authenticated;
grant select on public.finflow_family_transfers to authenticated;
drop policy if exists family_transfers_member_read on public.finflow_family_transfers;
create policy family_transfers_member_read on public.finflow_family_transfers
  for select to authenticated using(
    public.finflow_is_member(household_id) and (sender_id=auth.uid() or recipient_id=auth.uid())
  );

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('family-wishes','family-wishes',false,2097152,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=false,file_size_limit=2097152,
  allowed_mime_types=array['image/jpeg','image/png','image/webp'];
drop policy if exists family_wishes_photo_read on storage.objects;
create policy family_wishes_photo_read on storage.objects for select to authenticated using(
 bucket_id='family-wishes' and exists(
   select 1 from public.finflow_household_members m
   where m.household_id=split_part(name,'/',1)::uuid and m.user_id=auth.uid()
 )
);
drop policy if exists family_wishes_photo_insert on storage.objects;
create policy family_wishes_photo_insert on storage.objects for insert to authenticated with check(
 bucket_id='family-wishes' and split_part(name,'/',2)=auth.uid()::text and exists(
   select 1 from public.finflow_household_members m
   where m.household_id=split_part(name,'/',1)::uuid and m.user_id=auth.uid()
 )
);
drop policy if exists family_wishes_photo_delete on storage.objects;
create policy family_wishes_photo_delete on storage.objects for delete to authenticated using(
 bucket_id='family-wishes' and split_part(name,'/',2)=auth.uid()::text and exists(
   select 1 from public.finflow_household_members m
   where m.household_id=split_part(name,'/',1)::uuid and m.user_id=auth.uid()
 )
);

alter table public.finflow_family_tasks
  add column if not exists credited_account_id text,
  add column if not exists paid_at timestamptz;
alter table public.finflow_family_tasks drop constraint if exists finflow_family_tasks_status_check;
alter table public.finflow_family_tasks add constraint finflow_family_tasks_status_check
  check(status in ('open','completed','approved','paid'));
