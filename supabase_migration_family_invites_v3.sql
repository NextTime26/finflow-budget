-- FinFlow family links: invite by reusable-to-share one-time link, no email delivery.
-- Run in Supabase SQL Editor AFTER 002_finflow_v2.sql.

alter table public.finflow_household_invitations alter column email drop not null;
alter table public.finflow_household_invitations add column if not exists display_name text;

alter table public.finflow_household_members drop constraint if exists finflow_household_members_role_check;
alter table public.finflow_household_members add constraint finflow_household_members_role_check
  check (role in ('owner','parent','child','viewer','member'));
alter table public.finflow_household_invitations drop constraint if exists finflow_household_invitations_role_check;
alter table public.finflow_household_invitations add constraint finflow_household_invitations_role_check
  check (role in ('parent','child','viewer','member'));

-- Replace old email-bound invite function with a name-labelled link invite.
drop function if exists public.create_finflow_invitation(uuid,text,text,jsonb);
create or replace function public.create_finflow_invitation(
  p_household_id uuid, p_email text default null, p_role text default 'member',
  p_permissions jsonb default '{}'::jsonb, p_display_name text default 'Участник'
) returns table(invite_token uuid, invite_expires_at timestamptz)
language plpgsql security definer set search_path=public as $$
declare v_plan text:='free'; v_limit int:=2; v_count int;
begin
  if auth.uid() is null or not public.finflow_is_owner(p_household_id) then raise exception 'Недостаточно прав'; end if;
  select s.plan into v_plan from public.finflow_subscriptions s
   where s.user_id=auth.uid() and s.status='active' and (s.current_period_end is null or s.current_period_end>now());
  v_limit:=case v_plan when 'family' then 5 when 'family_plus' then 10 else 2 end;
  select (select count(*) from public.finflow_household_members where household_id=p_household_id) +
         (select count(*) from public.finflow_household_invitations where household_id=p_household_id and accepted_at is null and expires_at>now()) into v_count;
  if v_count >= v_limit then raise exception 'Достигнут лимит участников для текущего тарифа'; end if;
  return query insert into public.finflow_household_invitations(household_id,invited_by,email,role,permissions,display_name)
  values(p_household_id, auth.uid(), null, 'member',
    coalesce(p_permissions,'{}'::jsonb) || jsonb_build_object('view',coalesce((p_permissions->>'view')::boolean,true)),
    left(coalesce(nullif(trim(p_display_name),''),'Участник'),40))
  returning token,expires_at;
end; $$;

-- The link itself is the authorization. It is random, expires after 7 days and can be accepted once.
drop function if exists public.accept_finflow_invitation(uuid);
create or replace function public.accept_finflow_invitation(p_token uuid, p_display_name text default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_inv public.finflow_household_invitations%rowtype; v_email text; v_plan text:='free'; v_limit int:=2; v_count int;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  select lower(email) into v_email from auth.users where id=auth.uid();
  select * into v_inv from public.finflow_household_invitations
   where token=p_token and accepted_at is null and expires_at>now() for update;
  if not found then raise exception 'Приглашение недействительно или истекло'; end if;
  if v_inv.email is not null and lower(v_inv.email)<>v_email then raise exception 'Приглашение отправлено на другой email'; end if;
  if exists(select 1 from public.finflow_household_members where user_id=auth.uid() and household_id<>v_inv.household_id) then
    raise exception 'Ты уже состоишь в другой семейной группе';
  end if;
  select s.plan into v_plan from public.finflow_subscriptions s
   join public.finflow_households h on h.owner_id=s.user_id
   where h.id=v_inv.household_id and s.status='active' and (s.current_period_end is null or s.current_period_end>now());
  v_limit:=case v_plan when 'family' then 5 when 'family_plus' then 10 else 2 end;
  select count(*) into v_count from public.finflow_household_members where household_id=v_inv.household_id;
  if v_count>=v_limit then raise exception 'В семье больше нет свободных мест'; end if;
  insert into public.finflow_household_members(household_id,user_id,role,display_name,email,permissions)
  values(v_inv.household_id,auth.uid(),'member',
    left(coalesce(nullif(trim(p_display_name),''),v_inv.display_name,'Участник'),40),v_email,v_inv.permissions)
  on conflict(household_id,user_id) do update set role='member',display_name=excluded.display_name,email=excluded.email,permissions=excluded.permissions;
  update public.finflow_household_invitations set accepted_at=now() where id=v_inv.id;
  return v_inv.household_id;
end; $$;

-- Keep custom member role when permissions are edited; do not force parent/child/viewer presets.
create or replace function public.update_finflow_member(p_household_id uuid,p_member_id uuid,p_role text,p_permissions jsonb)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or not public.finflow_is_owner(p_household_id) then raise exception 'Только создатель семьи может менять права'; end if;
  if p_member_id=auth.uid() then raise exception 'Нельзя изменить права создателя'; end if;
  update public.finflow_household_members
    set role=case when p_role in ('parent','child','viewer','member') then p_role else role end,
        permissions=coalesce(p_permissions,permissions)
    where household_id=p_household_id and user_id=p_member_id;
  if not found then raise exception 'Участник не найден'; end if;
end; $$;

-- Respect separate permissions for goals, debts and categories in family state reads/writes.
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
    'goals',case when coalesce((v_permissions->>'edit')::boolean,false) or coalesce((v_permissions->>'manage_goals')::boolean,false) then coalesce(v_state->'goals','[]'::jsonb) else '[]'::jsonb end,
    'debts',case when coalesce((v_permissions->>'edit')::boolean,false) or coalesce((v_permissions->>'manage_debts')::boolean,false) then coalesce(v_state->'debts','[]'::jsonb) else '[]'::jsonb end,
    'categories',coalesce(v_state->'categories','[]'::jsonb),
    'profile',coalesce(v_state->'profile','{}'::jsonb),
    'plan',coalesce(v_state->'plan','"free"'::jsonb),
    'family',jsonb_build_object('id',p_household_id,'name',coalesce((select name from public.finflow_households where id=p_household_id),'Моя семья'))
  );
end; $$;


create or replace function public.save_finflow_household_state(p_household_id uuid,p_state jsonb)
returns void language plpgsql security definer set search_path=public as $$
declare v_permissions jsonb; v_old jsonb; v_ids jsonb; v_manage boolean; v_edit boolean; v_add boolean; v_delete boolean; v_new_state jsonb; v_accounts jsonb; v_transactions jsonb; v_new_accounts jsonb; v_new_transactions jsonb; v_delta numeric; v_old_account jsonb; v_new_account jsonb; v_account_id text;
begin
  select m.permissions into v_permissions from public.finflow_household_members m where m.household_id=p_household_id and m.user_id=auth.uid();
  if not found then raise exception 'Нет доступа к семейному пространству'; end if;
  v_manage:=coalesce((v_permissions->>'manage')::boolean,false);
  v_edit:=coalesce((v_permissions->>'edit')::boolean,false);
  v_add:=coalesce((v_permissions->>'add')::boolean,false);
  v_delete:=coalesce((v_permissions->>'delete')::boolean,false);
  if not v_edit and not v_manage and not v_add and not coalesce((v_permissions->>'manage_goals')::boolean,false) and not coalesce((v_permissions->>'manage_debts')::boolean,false) and not coalesce((v_permissions->>'manage_categories')::boolean,false) then raise exception 'Тебе доступен только просмотр'; end if;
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
    v_new_state:=v_old || jsonb_build_object('accounts',v_new_accounts,'transactions',v_new_transactions);
    if coalesce((v_permissions->>'manage_goals')::boolean,false) then v_new_state:=v_new_state || jsonb_build_object('goals',coalesce(p_state->'goals','[]'::jsonb)); end if;
    if coalesce((v_permissions->>'manage_debts')::boolean,false) then v_new_state:=v_new_state || jsonb_build_object('debts',coalesce(p_state->'debts','[]'::jsonb)); end if;
    if coalesce((v_permissions->>'manage_categories')::boolean,false) then v_new_state:=v_new_state || jsonb_build_object('categories',coalesce(p_state->'categories','[]'::jsonb)); end if;
    update public.finflow_household_vault set state=v_new_state,updated_by=auth.uid(),updated_at=now() where household_id=p_household_id;
    return;
  end if;
  v_accounts:=coalesce(p_state->'accounts','[]'::jsonb);
  v_transactions:=coalesce(p_state->'transactions','[]'::jsonb);
  if not v_add and exists(select 1 from jsonb_array_elements(v_transactions) incoming where not exists(select 1 from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) old_tx where old_tx->>'id'=incoming->>'id')) then raise exception 'Нет права добавлять новые операции'; end if;
  if exists(select 1 from jsonb_array_elements(v_accounts) a where not (v_ids ? (a->>'id'))) then raise exception 'Попытка изменить счёт без разрешения'; end if;
  if exists(select 1 from jsonb_array_elements(v_transactions) t where not (v_ids ? (t->>'accountId'))) then raise exception 'Попытка изменить операции счёта без разрешения'; end if;
  if not v_delete and exists(select 1 from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) old_tx where v_ids ? (old_tx->>'accountId') and not exists(select 1 from jsonb_array_elements(v_transactions) new_tx where new_tx->>'id'=old_tx->>'id')) then raise exception 'Нет права удалять операции'; end if;
  select coalesce(jsonb_agg(a),'[]'::jsonb) into v_new_accounts from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb)) a where not (v_ids ? (a->>'id'));
  select coalesce(v_new_accounts || v_accounts,'[]'::jsonb) into v_new_accounts;
  select coalesce(jsonb_agg(t),'[]'::jsonb) into v_new_transactions from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) t where not (v_ids ? (t->>'accountId'));
  select coalesce(v_new_transactions || v_transactions,'[]'::jsonb) into v_new_transactions;
  v_new_state:=v_old || jsonb_build_object('accounts',v_new_accounts,'transactions',v_new_transactions);
  if coalesce((v_permissions->>'manage_goals')::boolean,false) then v_new_state:=v_new_state || jsonb_build_object('goals',coalesce(p_state->'goals','[]'::jsonb)); end if;
  if coalesce((v_permissions->>'manage_debts')::boolean,false) then v_new_state:=v_new_state || jsonb_build_object('debts',coalesce(p_state->'debts','[]'::jsonb)); end if;
  if coalesce((v_permissions->>'manage_categories')::boolean,false) then v_new_state:=v_new_state || jsonb_build_object('categories',coalesce(p_state->'categories','[]'::jsonb)); end if;
  update public.finflow_household_vault set state=v_new_state,updated_by=auth.uid(),updated_at=now() where household_id=p_household_id;
end; $$;


-- Updated limits for the two family plans.
revoke all on function public.create_finflow_invitation(uuid,text,text,jsonb,text) from public,anon;
revoke all on function public.accept_finflow_invitation(uuid,text) from public,anon;
grant execute on function public.create_finflow_invitation(uuid,text,text,jsonb,text) to authenticated;
grant execute on function public.accept_finflow_invitation(uuid,text) to authenticated;
