-- FinFlow Family v7: family chores with approval-backed reward credits.
-- Run after 004_family_permissions_integrity.sql in Supabase SQL Editor.

create table if not exists public.finflow_family_tasks (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.finflow_households(id) on delete cascade,
  title text not null check (char_length(trim(title)) between 1 and 100),
  description text not null default '',
  reward numeric(14,2) not null default 0 check (reward >= 0),
  assigned_to uuid not null,
  reward_account_id text not null,
  status text not null default 'open' check (status in ('open','completed','approved')),
  created_by uuid not null,
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  approved_at timestamptz,
  approved_by uuid,
  reward_transaction_id uuid
);

create index if not exists finflow_family_tasks_household_created
  on public.finflow_family_tasks(household_id, created_at desc);
create index if not exists finflow_family_tasks_assignee_status
  on public.finflow_family_tasks(assigned_to, status);

alter table public.finflow_family_tasks enable row level security;
revoke all on public.finflow_family_tasks from anon, authenticated;

create or replace function public.list_finflow_family_tasks(p_household_id uuid)
returns table(
  id uuid, title text, description text, reward numeric, assigned_to uuid,
  status text, reward_transaction_id uuid, created_at timestamptz,
  completed_at timestamptz, approved_at timestamptz
)
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or not exists(
    select 1 from public.finflow_household_members m
    where m.household_id=p_household_id and m.user_id=auth.uid()
      and coalesce((m.permissions->>'view')::boolean,false)
  ) then raise exception 'Нет доступа к семейному пространству'; end if;

  return query
    select t.id,t.title,t.description,t.reward,t.assigned_to,t.status,
      t.reward_transaction_id,t.created_at,t.completed_at,t.approved_at
    from public.finflow_family_tasks t
    where t.household_id=p_household_id
    order by t.created_at desc;
end; $$;

create or replace function public.create_finflow_family_task(
  p_household_id uuid, p_title text, p_description text,
  p_assigned_to uuid, p_reward numeric, p_reward_account_id text
) returns uuid
language plpgsql security definer set search_path=public as $$
declare v_state jsonb; v_permissions jsonb; v_id uuid;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  select m.permissions into v_permissions
    from public.finflow_household_members m
    where m.household_id=p_household_id and m.user_id=auth.uid();
  if not found then raise exception 'Нет доступа к семейному пространству'; end if;
  if not public.finflow_is_owner(p_household_id)
     and not coalesce((v_permissions->>'manage_tasks')::boolean,false) then
    raise exception 'Нет права создавать семейные задания';
  end if;
  if nullif(trim(p_title),'') is null or char_length(trim(p_title))>100 then
    raise exception 'Укажи название задания до 100 символов';
  end if;
  if p_reward is null or p_reward<0 or p_reward>100000000 then
    raise exception 'Некорректная сумма вознаграждения';
  end if;
  if not exists(select 1 from public.finflow_household_members m
    where m.household_id=p_household_id and m.user_id=p_assigned_to) then
    raise exception 'Исполнитель не состоит в этой семье';
  end if;
  select state into v_state from public.finflow_household_vault
    where household_id=p_household_id;
  if not exists(select 1 from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
    where a->>'id'=p_reward_account_id) then
    raise exception 'Выбранный счёт не найден в семейном бюджете';
  end if;
  insert into public.finflow_family_tasks(
    household_id,title,description,reward,assigned_to,reward_account_id,created_by
  ) values (
    p_household_id,trim(p_title),left(coalesce(p_description,''),300),
    p_reward,p_assigned_to,p_reward_account_id,auth.uid()
  ) returning id into v_id;
  return v_id;
end; $$;

create or replace function public.complete_finflow_family_task(p_task_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  update public.finflow_family_tasks t
    set status='completed',completed_at=now()
    where t.id=p_task_id and t.assigned_to=auth.uid() and t.status='open'
      and exists(select 1 from public.finflow_household_members m
        where m.household_id=t.household_id and m.user_id=auth.uid());
  if not found then raise exception 'Задание недоступно или уже отправлено на проверку'; end if;
end; $$;

create or replace function public.return_finflow_family_task(p_task_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare v_household uuid;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  select household_id into v_household from public.finflow_family_tasks where id=p_task_id;
  if not found or not public.finflow_is_owner(v_household) then
    raise exception 'Только создатель семьи может вернуть задание';
  end if;
  update public.finflow_family_tasks
    set status='open',completed_at=null
    where id=p_task_id and status='completed';
  if not found then raise exception 'Задание не ожидает проверки'; end if;
end; $$;

create or replace function public.approve_finflow_family_task(p_task_id uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare
  v_task public.finflow_family_tasks%rowtype;
  v_state jsonb;
  v_accounts jsonb;
  v_transactions jsonb;
  v_account_found boolean:=false;
  v_tx_id uuid:=gen_random_uuid();
  v_member_name text;
  v_old_balance numeric;
  v_new_tx jsonb;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
  select * into v_task from public.finflow_family_tasks
    where id=p_task_id for update;
  if not found or not public.finflow_is_owner(v_task.household_id) then
    raise exception 'Только создатель семьи может подтвердить задание';
  end if;
  if v_task.status<>'completed' or v_task.reward_transaction_id is not null then
    raise exception 'Задание ещё не готово к начислению или награда уже выдана';
  end if;

  select state into v_state from public.finflow_household_vault
    where household_id=v_task.household_id for update;
  if not found then raise exception 'Семейный бюджет не найден'; end if;

  select coalesce(m.display_name,m.email,'Участник') into v_member_name
    from public.finflow_household_members m
    where m.household_id=v_task.household_id and m.user_id=v_task.assigned_to;

  select coalesce((a->>'balance')::numeric,0) into v_old_balance
    from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
    where a->>'id'=v_task.reward_account_id;
  v_account_found:=found;
  if not v_account_found then raise exception 'Счёт для начисления больше не существует'; end if;

  select coalesce(jsonb_agg(
    case when a->>'id'=v_task.reward_account_id
      then jsonb_set(a,'{balance}',to_jsonb(v_old_balance+v_task.reward),true)
      else a end
  ),'[]'::jsonb) into v_accounts
  from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a;

  v_new_tx:=jsonb_build_object(
    'id',v_tx_id::text,
    'title','Награда: '||v_task.title,
    'amount',v_task.reward,
    'type','income',
    'category','Награды семьи',
    'accountId',v_task.reward_account_id,
    'date',current_date::text,
    'createdBy',v_task.assigned_to::text,
    'createdByName',v_member_name
  );
  v_transactions:=coalesce(v_state->'transactions','[]'::jsonb)||jsonb_build_array(v_new_tx);
  v_state:=jsonb_set(v_state,'{accounts}',v_accounts,true);
  v_state:=jsonb_set(v_state,'{transactions}',v_transactions,true);

  update public.finflow_household_vault
    set state=v_state,updated_by=auth.uid(),updated_at=now()
    where household_id=v_task.household_id;
  update public.finflow_family_tasks
    set status='approved',approved_at=now(),approved_by=auth.uid(),
        reward_transaction_id=v_tx_id
    where id=p_task_id;
  return v_tx_id;
end; $$;

revoke all on function public.list_finflow_family_tasks(uuid) from public,anon;
revoke all on function public.create_finflow_family_task(uuid,text,text,uuid,numeric,text) from public,anon;
revoke all on function public.complete_finflow_family_task(uuid) from public,anon;
revoke all on function public.return_finflow_family_task(uuid) from public,anon;
revoke all on function public.approve_finflow_family_task(uuid) from public,anon;
grant execute on function public.list_finflow_family_tasks(uuid) to authenticated;
grant execute on function public.create_finflow_family_task(uuid,text,text,uuid,numeric,text) to authenticated;
grant execute on function public.complete_finflow_family_task(uuid) to authenticated;
grant execute on function public.return_finflow_family_task(uuid) to authenticated;
grant execute on function public.approve_finflow_family_task(uuid) to authenticated;
