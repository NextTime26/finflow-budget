-- FinFlow v2: offline-first personal vault + secure family workspace foundation.
create extension if not exists pgcrypto;

create table if not exists public.user_vault (
  user_id uuid primary key references auth.users(id) on delete cascade,
  state jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.finflow_households (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  name text not null default 'Моя семья',
  created_at timestamptz not null default now()
);

create table if not exists public.finflow_household_members (
  household_id uuid not null references public.finflow_households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'child' check (role in ('owner','parent','child','viewer')),
  display_name text,
  email text,
  permissions jsonb not null default '{"view":true,"add":true,"edit":false,"manage":false}'::jsonb,
  joined_at timestamptz not null default now(),
  primary key (household_id,user_id),
  unique (user_id)
);

create table if not exists public.finflow_household_invitations (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.finflow_households(id) on delete cascade,
  invited_by uuid not null references auth.users(id) on delete cascade,
  email text not null,
  role text not null default 'child' check (role in ('parent','child','viewer')),
  permissions jsonb not null default '{"view":true,"add":true,"edit":false,"manage":false}'::jsonb,
  token uuid not null unique default gen_random_uuid(),
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.finflow_household_vault (
  household_id uuid primary key references public.finflow_households(id) on delete cascade,
  state jsonb not null default '{}'::jsonb,
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now()
);

create table if not exists public.finflow_subscriptions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  plan text not null default 'free' check (plan in ('free','family','family_plus','family_mega','adfree_month','adfree_lifetime')),
  status text not null default 'inactive' check (status in ('inactive','active','cancelled','expired')),
  current_period_end timestamptz,
  ad_free_lifetime boolean not null default false,
  updated_at timestamptz not null default now()
);

create or replace function public.finflow_is_member(p_household_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.finflow_household_members m where m.household_id=p_household_id and m.user_id=auth.uid());
$$;

create or replace function public.finflow_is_owner(p_household_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.finflow_households h where h.id=p_household_id and h.owner_id=auth.uid());
$$;


create or replace function public.save_finflow_user_state(p_state jsonb)
returns void language plpgsql security definer set search_path=public as $$
declare v_plan text:='free'; v_count int;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  select plan into v_plan from public.finflow_subscriptions where user_id=auth.uid() and status='active' and (current_period_end is null or current_period_end>now());
  select jsonb_array_length(coalesce(p_state->'accounts','[]'::jsonb)) into v_count;
  if coalesce(v_plan,'free') not in ('family','family_plus','family_mega') and v_count>3 then raise exception 'Бесплатный тариф позволяет создать не более 3 счетов'; end if;
  insert into public.user_vault(user_id,state,updated_at) values(auth.uid(),p_state,now())
  on conflict(user_id) do update set state=excluded.state,updated_at=now();
end; $$;

create or replace function public.create_finflow_family(p_name text default 'Моя семья')
returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid; v_existing uuid;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  select household_id into v_existing from public.finflow_household_members where user_id=auth.uid() limit 1;
  if v_existing is not null then raise exception 'Ты уже состоишь в семейной группе'; end if;
  insert into public.finflow_households(owner_id,name) values(auth.uid(),left(coalesce(nullif(trim(p_name),''),'Моя семья'),60)) returning id into v_id;
  insert into public.finflow_household_members(household_id,user_id,role,display_name,email,permissions)
  select v_id,auth.uid(),'owner',coalesce(raw_user_meta_data->>'full_name',split_part(email,'@',1)),email,'{"view":true,"add":true,"edit":true,"manage":true}'::jsonb from auth.users where id=auth.uid();
  insert into public.finflow_household_vault(household_id,state,updated_by)
  values(v_id,'{}'::jsonb,auth.uid());
  return v_id;
end; $$;

create or replace function public.create_finflow_invitation(p_household_id uuid,p_email text,p_role text,p_permissions jsonb)
returns table(invite_token uuid,invite_expires_at timestamptz) language plpgsql security definer set search_path=public as $$
declare v_plan text:='free'; v_limit int:=2; v_count int;
begin
  if auth.uid() is null or not public.finflow_is_owner(p_household_id) then raise exception 'Недостаточно прав'; end if;
  select s.plan into v_plan from public.finflow_subscriptions s where s.user_id=auth.uid() and s.status='active' and (s.current_period_end is null or s.current_period_end>now());
  v_limit:=case v_plan when 'family' then 4 when 'family_plus' then 7 when 'family_mega' then 12 else 2 end;
  select (select count(*) from public.finflow_household_members where household_id=p_household_id) + (select count(*) from public.finflow_household_invitations where household_id=p_household_id and accepted_at is null and expires_at>now()) into v_count;
  if v_count >= v_limit then raise exception 'Достигнут лимит участников для текущего тарифа'; end if;
  if p_email is null or trim(p_email) !~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$' then raise exception 'Укажи корректный email'; end if;
  if lower(trim(p_email))=lower((select email from auth.users where id=auth.uid())) then raise exception 'Нельзя пригласить самого себя'; end if;
  return query insert into public.finflow_household_invitations(household_id,invited_by,email,role,permissions)
  values(p_household_id,auth.uid(),lower(trim(p_email)),case when p_role in ('parent','child','viewer') then p_role else 'child' end,
    case when p_role='parent' then coalesce(p_permissions,'{}'::jsonb) || '{"view":true,"add":true,"edit":true,"manage":true}'::jsonb when p_role='viewer' then coalesce(p_permissions,'{}'::jsonb) || '{"view":true,"add":false,"edit":false,"manage":false}'::jsonb else coalesce(p_permissions,'{"view":true,"add":true,"edit":false,"manage":false}'::jsonb) || '{"view":true,"manage":false}'::jsonb end)
  returning token,expires_at;
end; $$;

create or replace function public.accept_finflow_invitation(p_token uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_inv public.finflow_household_invitations%rowtype; v_email text; v_plan text:='free'; v_limit int:=2; v_count int;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  select lower(email) into v_email from auth.users where id=auth.uid();
  select * into v_inv from public.finflow_household_invitations where token=p_token and accepted_at is null and expires_at>now() for update;
  if not found then raise exception 'Приглашение недействительно или истекло'; end if;
  if lower(v_inv.email)<>v_email then raise exception 'Приглашение отправлено на другой email'; end if;
  if exists(select 1 from public.finflow_household_members where user_id=auth.uid() and household_id<>v_inv.household_id) then raise exception 'Ты уже состоишь в другой семейной группе'; end if;
  select s.plan into v_plan from public.finflow_subscriptions s join public.finflow_households h on h.owner_id=s.user_id where h.id=v_inv.household_id and s.status='active' and (s.current_period_end is null or s.current_period_end>now());
  v_limit:=case v_plan when 'family' then 4 when 'family_plus' then 7 when 'family_mega' then 12 else 2 end;
  select count(*) into v_count from public.finflow_household_members where household_id=v_inv.household_id;
  if v_count>=v_limit then raise exception 'В семье больше нет свободных мест'; end if;
  insert into public.finflow_household_members(household_id,user_id,role,display_name,email,permissions)
  select v_inv.household_id,auth.uid(),v_inv.role,coalesce(raw_user_meta_data->>'full_name',split_part(email,'@',1)),email,v_inv.permissions from auth.users where id=auth.uid()
  on conflict(household_id,user_id) do update set role=excluded.role,display_name=excluded.display_name,email=excluded.email,permissions=excluded.permissions;
  update public.finflow_household_invitations set accepted_at=now() where id=v_inv.id;
  return v_inv.household_id;
end; $$;

create or replace function public.update_finflow_member(p_household_id uuid,p_member_id uuid,p_role text,p_permissions jsonb)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or not public.finflow_is_owner(p_household_id) then raise exception 'Только создатель семьи может менять права'; end if;
  if p_member_id=auth.uid() then raise exception 'Нельзя изменить права создателя'; end if;
  update public.finflow_household_members set role=case when p_role in ('parent','child','viewer') then p_role else role end,
    permissions=case when p_role='parent' then coalesce(p_permissions,'{}'::jsonb) || '{"view":true,"add":true,"edit":true,"manage":true}'::jsonb when p_role='viewer' then coalesce(p_permissions,'{}'::jsonb) || '{"view":true,"add":false,"edit":false,"manage":false}'::jsonb else coalesce(p_permissions,permissions) || '{"view":true,"manage":false}'::jsonb end
  where household_id=p_household_id and user_id=p_member_id;
  if not found then raise exception 'Участник не найден'; end if;
end; $$;


create or replace function public.get_finflow_household_state(p_household_id uuid)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_state jsonb; v_permissions jsonb; v_accounts jsonb; v_transactions jsonb; v_ids jsonb; v_manage boolean;
begin
  select m.permissions into v_permissions from public.finflow_household_members m where m.household_id=p_household_id and m.user_id=auth.uid();
  if not found then raise exception 'Нет доступа к семейному пространству'; end if;
  if not coalesce((v_permissions->>'view')::boolean,false) then raise exception 'Создатель не предоставил доступ к просмотру'; end if;
  select state into v_state from public.finflow_household_vault where household_id=p_household_id;
  v_state:=coalesce(v_state,'{}'::jsonb);
  v_manage:=coalesce((v_permissions->>'manage')::boolean,false);
  if v_manage then return v_state; end if;
  v_ids:=coalesce(v_permissions->'account_ids','[]'::jsonb);
  select coalesce(jsonb_agg(a),'[]'::jsonb) into v_accounts
    from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
    where v_ids ? (a->>'id');
  select coalesce(jsonb_agg(t),'[]'::jsonb) into v_transactions
    from jsonb_array_elements(coalesce(v_state->'transactions','[]'::jsonb)) t
    where v_ids ? (t->>'accountId');
  return jsonb_build_object(
    'settings',coalesce(v_state->'settings','{}'::jsonb),
    'accounts',v_accounts,
    'transactions',v_transactions,
    'budget',coalesce(v_state->'budget','0'::jsonb),
    'goals',case when coalesce((v_permissions->>'edit')::boolean,false) then coalesce(v_state->'goals','[]'::jsonb) else '[]'::jsonb end,
    'debts',case when coalesce((v_permissions->>'edit')::boolean,false) then coalesce(v_state->'debts','[]'::jsonb) else '[]'::jsonb end,
    'profile',coalesce(v_state->'profile','{}'::jsonb),
    'plan',coalesce(v_state->'plan','"free"'::jsonb),
    'family',jsonb_build_object('id',p_household_id,'name',coalesce((select name from public.finflow_households where id=p_household_id),'Моя семья'))
  );
end; $$;

create or replace function public.save_finflow_household_state(p_household_id uuid,p_state jsonb)
returns void language plpgsql security definer set search_path=public as $$
declare v_permissions jsonb; v_old jsonb; v_ids jsonb; v_manage boolean; v_edit boolean; v_add boolean; v_accounts jsonb; v_transactions jsonb; v_new_accounts jsonb; v_new_transactions jsonb; v_delta numeric; v_old_account jsonb; v_new_account jsonb; v_account_id text;
begin
  select m.permissions into v_permissions from public.finflow_household_members m where m.household_id=p_household_id and m.user_id=auth.uid();
  if not found then raise exception 'Нет доступа к семейному пространству'; end if;
  v_manage:=coalesce((v_permissions->>'manage')::boolean,false);
  v_edit:=coalesce((v_permissions->>'edit')::boolean,false);
  v_add:=coalesce((v_permissions->>'add')::boolean,false);
  if not v_edit and not v_manage and not v_add then raise exception 'Тебе доступен только просмотр'; end if;
  select state into v_old from public.finflow_household_vault where household_id=p_household_id for update;
  v_old:=coalesce(v_old,'{}'::jsonb);
  if v_manage then
    update public.finflow_household_vault set state=p_state,updated_by=auth.uid(),updated_at=now() where household_id=p_household_id;
    return;
  end if;
  v_ids:=coalesce(v_permissions->'account_ids','[]'::jsonb);
  if not v_edit and v_add then
    v_accounts:=coalesce(p_state->'accounts','[]'::jsonb);
    v_transactions:=coalesce(p_state->'transactions','[]'::jsonb);
    -- Add-only members cannot remove or alter existing transactions.
    if exists(
      select 1 from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) old_tx
      where v_ids ? (old_tx->>'accountId')
        and not exists(select 1 from jsonb_array_elements(v_transactions) new_tx where new_tx=old_tx)
    ) then raise exception 'Нет права изменять или удалять существующие операции'; end if;
    if exists(select 1 from jsonb_array_elements(v_transactions) t where not (v_ids ? (t->>'accountId'))) then raise exception 'Нет доступа к этому счёту'; end if;
    if exists(
      select 1 from jsonb_array_elements(v_accounts) incoming
      left join lateral (select a from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb)) a where a->>'id'=incoming->>'id' limit 1) existing on true
      where existing.a is null
         or (incoming - 'balance') <> (existing.a - 'balance')
         or coalesce((incoming->>'balance')::numeric,0) <> coalesce((existing.a->>'balance')::numeric,0) + coalesce((
           select sum(case when t->>'type'='income' then (t->>'amount')::numeric else -((t->>'amount')::numeric) end)
           from jsonb_array_elements(v_transactions) t
           where t->>'accountId'=incoming->>'id'
             and not exists(select 1 from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) old_t where old_t->>'id'=t->>'id')
         ),0)
    ) then raise exception 'Можно добавлять операции только по разрешённым счетам'; end if;
    select coalesce(jsonb_agg(a),'[]'::jsonb) into v_new_accounts from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb)) a where not (v_ids ? (a->>'id'));
    select coalesce(v_new_accounts || v_accounts,'[]'::jsonb) into v_new_accounts;
    select coalesce(jsonb_agg(t),'[]'::jsonb) into v_new_transactions from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) t where not (v_ids ? (t->>'accountId'));
    select coalesce(v_new_transactions || v_transactions,'[]'::jsonb) into v_new_transactions;
    update public.finflow_household_vault set state=v_old || jsonb_build_object('accounts',v_new_accounts,'transactions',v_new_transactions),updated_by=auth.uid(),updated_at=now() where household_id=p_household_id;
    return;
  end if;
  v_accounts:=coalesce(p_state->'accounts','[]'::jsonb);
  v_transactions:=coalesce(p_state->'transactions','[]'::jsonb);
  if not v_add and exists(select 1 from jsonb_array_elements(v_transactions) incoming where not exists(select 1 from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) old_tx where old_tx->>'id'=incoming->>'id')) then raise exception 'Нет права добавлять новые операции'; end if;
  if exists(select 1 from jsonb_array_elements(v_accounts) a where not (v_ids ? (a->>'id'))) then raise exception 'Попытка изменить счёт без разрешения'; end if;
  if exists(select 1 from jsonb_array_elements(v_transactions) t where not (v_ids ? (t->>'accountId'))) then raise exception 'Попытка изменить операции счёта без разрешения'; end if;
  select coalesce(jsonb_agg(a),'[]'::jsonb) into v_new_accounts from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb)) a where not (v_ids ? (a->>'id'));
  select coalesce(v_new_accounts || v_accounts,'[]'::jsonb) into v_new_accounts;
  select coalesce(jsonb_agg(t),'[]'::jsonb) into v_new_transactions from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) t where not (v_ids ? (t->>'accountId'));
  select coalesce(v_new_transactions || v_transactions,'[]'::jsonb) into v_new_transactions;
  update public.finflow_household_vault set state=v_old || jsonb_build_object('accounts',v_new_accounts,'transactions',v_new_transactions),updated_by=auth.uid(),updated_at=now() where household_id=p_household_id;
end; $$;

alter table public.user_vault enable row level security;
alter table public.finflow_households enable row level security;
alter table public.finflow_household_members enable row level security;
alter table public.finflow_household_invitations enable row level security;
alter table public.finflow_household_vault enable row level security;
alter table public.finflow_subscriptions enable row level security;

drop policy if exists user_vault_owner_all on public.user_vault;
create policy user_vault_owner_all on public.user_vault for select using (user_id=auth.uid());
revoke all on public.user_vault from anon, authenticated;
grant select on public.user_vault to authenticated;
grant execute on function public.save_finflow_user_state(jsonb) to authenticated;
grant select on public.finflow_households, public.finflow_household_members, public.finflow_subscriptions to authenticated;

drop policy if exists households_member_read on public.finflow_households;
create policy households_member_read on public.finflow_households for select using (public.finflow_is_member(id));
drop policy if exists households_owner_update on public.finflow_households;
create policy households_owner_update on public.finflow_households for update using (owner_id=auth.uid()) with check (owner_id=auth.uid());
drop policy if exists members_member_read on public.finflow_household_members;
create policy members_member_read on public.finflow_household_members for select using (public.finflow_is_member(household_id));
drop policy if exists members_owner_update on public.finflow_household_members;
create policy members_owner_update on public.finflow_household_members for update using (public.finflow_is_owner(household_id)) with check (public.finflow_is_owner(household_id));
drop policy if exists invites_owner_all on public.finflow_household_invitations;
create policy invites_owner_all on public.finflow_household_invitations for all using (public.finflow_is_owner(household_id)) with check (public.finflow_is_owner(household_id));
drop policy if exists household_vault_member_read on public.finflow_household_vault;
drop policy if exists household_vault_member_update on public.finflow_household_vault;
drop policy if exists household_vault_owner_insert on public.finflow_household_vault;
-- Family vault data is exposed only through security-definer RPCs that filter account IDs.
revoke all on public.finflow_household_vault from anon, authenticated;
grant execute on function public.get_finflow_household_state(uuid) to authenticated;
grant execute on function public.save_finflow_household_state(uuid,jsonb) to authenticated;
drop policy if exists subscriptions_owner_read on public.finflow_subscriptions;
create policy subscriptions_owner_read on public.finflow_subscriptions for select using (user_id=auth.uid());
drop policy if exists subscriptions_family_read on public.finflow_subscriptions;
create policy subscriptions_family_read on public.finflow_subscriptions for select using (exists(select 1 from public.finflow_households h where h.owner_id=finflow_subscriptions.user_id and public.finflow_is_member(h.id)));

revoke all on function public.finflow_is_member(uuid) from public,anon;
revoke all on function public.finflow_is_owner(uuid) from public,anon;
grant execute on function public.finflow_is_member(uuid) to authenticated;
grant execute on function public.finflow_is_owner(uuid) to authenticated;
revoke all on function public.save_finflow_user_state(jsonb) from public,anon;
revoke all on function public.get_finflow_household_state(uuid) from public,anon;
revoke all on function public.save_finflow_household_state(uuid,jsonb) from public,anon;
revoke all on function public.create_finflow_family(text) from public,anon;
revoke all on function public.create_finflow_invitation(uuid,text,text,jsonb) from public,anon;
revoke all on function public.accept_finflow_invitation(uuid) from public,anon;
revoke all on function public.update_finflow_member(uuid,uuid,text,jsonb) from public,anon;
grant execute on function public.create_finflow_family(text) to authenticated;
grant execute on function public.create_finflow_invitation(uuid,text,text,jsonb) to authenticated;
grant execute on function public.accept_finflow_invitation(uuid) to authenticated;
grant execute on function public.update_finflow_member(uuid,uuid,text,jsonb) to authenticated;
