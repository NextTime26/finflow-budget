-- Initial schema. Review and run only in a fresh Supabase project.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  preferred_currency text not null default 'RUB',
  theme text not null default 'system' check (theme in ('light','dark','system')),
  created_at timestamptz not null default now()
);

create table if not exists public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.household_members (
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','member','viewer')),
  joined_at timestamptz not null default now(),
  primary key (household_id, user_id)
);

create table if not exists public.accounts (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete cascade,
  name text not null,
  currency text not null default 'RUB',
  opening_balance numeric(16,2) not null default 0,
  account_type text not null default 'cash',
  archived boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete cascade,
  name text not null,
  icon text not null default '✨',
  color text not null default '#927df5',
  transaction_type text not null check (transaction_type in ('income','expense')),
  is_system boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete cascade,
  account_id uuid not null references public.accounts(id) on delete restrict,
  category_id uuid references public.categories(id) on delete set null,
  title text not null,
  amount numeric(16,2) not null check (amount > 0),
  currency text not null default 'RUB',
  transaction_type text not null check (transaction_type in ('income','expense','transfer')),
  occurred_at date not null default current_date,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.budgets (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete cascade,
  category_id uuid references public.categories(id) on delete cascade,
  name text not null,
  amount numeric(16,2) not null check (amount > 0),
  currency text not null default 'RUB',
  period text not null default 'monthly' check (period in ('weekly','monthly','yearly')),
  starts_on date not null default current_date,
  created_at timestamptz not null default now()
);

create table if not exists public.financial_goals (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete cascade,
  name text not null,
  target_amount numeric(16,2) not null check (target_amount > 0),
  current_amount numeric(16,2) not null default 0 check (current_amount >= 0),
  currency text not null default 'RUB',
  target_date date,
  created_at timestamptz not null default now()
);

create table if not exists public.debts (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete cascade,
  name text not null,
  principal numeric(16,2) not null check (principal >= 0),
  balance numeric(16,2) not null check (balance >= 0),
  annual_rate numeric(7,4) not null default 0 check (annual_rate >= 0),
  minimum_payment numeric(16,2) not null default 0,
  due_day int check (due_day between 1 and 31),
  created_at timestamptz not null default now()
);

create table if not exists public.debt_payments (
  id uuid primary key default gen_random_uuid(),
  debt_id uuid not null references public.debts(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(16,2) not null check (amount > 0),
  paid_at date not null default current_date,
  note text
);

create table if not exists public.recurring_rules (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  account_id uuid not null references public.accounts(id) on delete cascade,
  category_id uuid references public.categories(id) on delete set null,
  title text not null,
  amount numeric(16,2) not null check (amount > 0),
  transaction_type text not null check (transaction_type in ('income','expense')),
  cadence text not null check (cadence in ('weekly','monthly','yearly')),
  next_run date not null,
  active boolean not null default true
);

create table if not exists public.ai_insights (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete cascade,
  insight_type text not null,
  title text not null,
  body text not null,
  period_start date,
  period_end date,
  created_at timestamptz not null default now()
);

create index if not exists transactions_owner_date_idx on public.transactions(owner_id, occurred_at desc);
create index if not exists transactions_household_date_idx on public.transactions(household_id, occurred_at desc);
create index if not exists debts_owner_idx on public.debts(owner_id);

alter table public.profiles enable row level security;
alter table public.households enable row level security;
alter table public.household_members enable row level security;
alter table public.accounts enable row level security;
alter table public.categories enable row level security;
alter table public.transactions enable row level security;
alter table public.budgets enable row level security;
alter table public.financial_goals enable row level security;
alter table public.debts enable row level security;
alter table public.debt_payments enable row level security;
alter table public.recurring_rules enable row level security;
alter table public.ai_insights enable row level security;

-- Personal records: owner-only baseline. Household sharing policies must be added
-- together with verified invitation/role workflows before enabling family writes.
create policy "profiles_select_own" on public.profiles for select using (id = auth.uid());
create policy "profiles_insert_own" on public.profiles for insert with check (id = auth.uid());
create policy "profiles_update_own" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid());

create policy "households_owner_all" on public.households for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "members_self_read" on public.household_members for select using (user_id = auth.uid());

create policy "accounts_owner_all" on public.accounts for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "categories_owner_all" on public.categories for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "transactions_owner_all" on public.transactions for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "budgets_owner_all" on public.budgets for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "goals_owner_all" on public.financial_goals for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "debts_owner_all" on public.debts for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "debt_payments_owner_all" on public.debt_payments for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "recurring_owner_all" on public.recurring_rules for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "insights_owner_all" on public.ai_insights for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
