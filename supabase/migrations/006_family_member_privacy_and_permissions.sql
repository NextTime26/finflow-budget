-- FinFlow Family v8: private member budgets and a small, explicit permission set.
-- Apply after 005_family_tasks_rewards.sql.

create or replace function public.get_finflow_household_state(p_household_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=public
as $$
declare
  v_state jsonb;
  v_permissions jsonb;
  v_ids jsonb;
  v_accounts jsonb;
  v_transactions jsonb;
  v_view_others boolean;
  v_member_name text;
  v_member_email text;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;

  select m.permissions, m.display_name, m.email
    into v_permissions, v_member_name, v_member_email
  from public.finflow_household_members m
  where m.household_id=p_household_id and m.user_id=auth.uid();

  if not found then raise exception 'Нет доступа к семейному пространству'; end if;
  if not coalesce((v_permissions->>'view')::boolean,false) then
    raise exception 'Создатель не предоставил доступ к семейному пространству';
  end if;

  select state into v_state
  from public.finflow_household_vault
  where household_id=p_household_id;
  v_state:=coalesce(v_state,'{}'::jsonb);

  -- The founder always sees the complete family workspace.
  if public.finflow_is_owner(p_household_id) then return v_state; end if;

  v_ids:=coalesce(v_permissions->'account_ids','[]'::jsonb);
  v_view_others:=coalesce((v_permissions->>'view_member_budgets')::boolean,false);

  select coalesce(jsonb_agg(t),'[]'::jsonb)
    into v_transactions
  from jsonb_array_elements(coalesce(v_state->'transactions','[]'::jsonb)) t
  where v_ids ? (t->>'accountId')
    and (
      v_view_others
      or t->>'createdBy'=auth.uid()::text
    );

  -- A private member view gets a personal net balance, not the shared account balance.
  select coalesce(jsonb_agg(
    case when v_view_others then a
      else jsonb_set(
        a,
        '{balance}',
        to_jsonb(coalesce((
          select sum(
            case when t->>'type'='income'
              then coalesce((t->>'amount')::numeric,0)
              else -coalesce((t->>'amount')::numeric,0)
            end
          )
          from jsonb_array_elements(coalesce(v_transactions,'[]'::jsonb)) t
          where t->>'accountId'=a->>'id'
        ),0)),
        true
      )
    end
  ),'[]'::jsonb)
  into v_accounts
  from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
  where v_ids ? (a->>'id');

  return jsonb_build_object(
    'settings',coalesce(v_state->'settings','{}'::jsonb),
    'accounts',v_accounts,
    'transactions',v_transactions,
    'budget',coalesce(v_state->'member_budgets'->>(auth.uid()::text),'0')::numeric,
    'goals',case when coalesce((v_permissions->>'manage_goals')::boolean,false) then coalesce(v_state->'goals','[]'::jsonb) else '[]'::jsonb end,
    'debts',case when coalesce((v_permissions->>'manage_debts')::boolean,false) then coalesce(v_state->'debts','[]'::jsonb) else '[]'::jsonb end,
    'categories',coalesce(v_state->'categories','[]'::jsonb),
    'profile',jsonb_build_object('name',coalesce(nullif(v_member_name,''),'Мой бюджет'),'email',coalesce(v_member_email,'')),
    'plan',coalesce(v_state->'plan','"free"'::jsonb),
    'family',jsonb_build_object(
      'id',p_household_id,
      'name',coalesce((select h.name from public.finflow_households h where h.id=p_household_id),'Моя семья')
    )
  );
end;
$$;

create or replace function public.save_finflow_household_state(
  p_household_id uuid,
  p_state jsonb
) returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  v_permissions jsonb;
  v_old jsonb;
  v_ids jsonb;
  v_add boolean;
  v_edit boolean;
  v_delete boolean;
  v_view_others boolean;
  v_manage_others boolean;
  v_accounts jsonb;
  v_transactions jsonb;
  v_merged_accounts jsonb:='[]'::jsonb;
  v_merged_transactions jsonb:='[]'::jsonb;
  v_account jsonb;
  v_old_account jsonb;
  v_old_tx jsonb;
  v_new_tx jsonb;
  v_expected numeric;
  v_delta numeric;
  v_net_old numeric;
  v_net_new numeric;
  v_account_id text;
  v_creator text;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;

  select m.permissions into v_permissions
  from public.finflow_household_members m
  where m.household_id=p_household_id and m.user_id=auth.uid();

  if not found then raise exception 'Нет доступа к семейному пространству'; end if;
  if not coalesce((v_permissions->>'view')::boolean,false) then
    raise exception 'Нет доступа к семейному бюджету';
  end if;

  select state into v_old
  from public.finflow_household_vault
  where household_id=p_household_id
  for update;
  if not found then raise exception 'Семейное хранилище не найдено'; end if;
  v_old:=coalesce(v_old,'{}'::jsonb);

  -- The founder retains full control. Members never receive this bypass via a role flag.
  if public.finflow_is_owner(p_household_id) then
    update public.finflow_household_vault
      set state=p_state,updated_by=auth.uid(),updated_at=now()
      where household_id=p_household_id;
    return;
  end if;

  v_ids:=coalesce(v_permissions->'account_ids','[]'::jsonb);
  v_add:=coalesce((v_permissions->>'add')::boolean,false);
  v_edit:=coalesce((v_permissions->>'edit')::boolean,false);
  v_delete:=coalesce((v_permissions->>'delete')::boolean,false);
  v_view_others:=coalesce((v_permissions->>'view_member_budgets')::boolean,false);
  v_manage_others:=coalesce((v_permissions->>'manage_member_transactions')::boolean,false);

  v_accounts:=coalesce(p_state->'accounts','[]'::jsonb);
  v_transactions:=coalesce(p_state->'transactions','[]'::jsonb);

  if exists(
    select 1 from jsonb_array_elements(v_accounts) a
    where not (v_ids ? (a->>'id'))
  ) then raise exception 'Нет доступа к одному из счетов'; end if;

  if exists(
    select 1 from jsonb_array_elements(v_transactions) t
    where not (v_ids ? (t->>'accountId'))
  ) then raise exception 'Нет доступа к операциям этого счёта'; end if;

  -- A private-view member cannot smuggle a hidden transaction into the write payload.
  if not v_view_others and exists(
    select 1
    from jsonb_array_elements(v_transactions) incoming
    join jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) existing
      on existing->>'id'=incoming->>'id'
    where existing->>'createdBy' is distinct from auth.uid()::text
  ) then raise exception 'Нельзя передавать операции другого участника'; end if;

  -- Members cannot create, remove, rename or otherwise reconfigure shared accounts.
  for v_old_account in
    select value from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb))
    where v_ids ? (value->>'id')
  loop
    if not exists(
      select 1 from jsonb_array_elements(v_accounts) a
      where a->>'id'=v_old_account->>'id'
    ) then raise exception 'Нельзя удалять семейные счета'; end if;
  end loop;

  for v_account in select value from jsonb_array_elements(v_accounts)
  loop
    select value into v_old_account
    from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb))
    where value->>'id'=v_account->>'id'
    limit 1;

    if v_old_account is null then
      raise exception 'Нельзя создавать семейные счета с этим уровнем доступа';
    end if;
    if (v_account-'balance') is distinct from (v_old_account-'balance') then
      raise exception 'Изменение параметров семейного счёта запрещено';
    end if;

    v_account_id:=v_account->>'id';
    v_delta:=0;

    -- Validate and calculate changes to transactions the member is allowed to manage.
    if v_view_others then
      for v_old_tx in
        select value from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb))
        where value->>'accountId'=v_account_id
      loop
        v_creator:=v_old_tx->>'createdBy';
        select value into v_new_tx
        from jsonb_array_elements(v_transactions)
        where value->>'id'=v_old_tx->>'id'
        limit 1;

        v_net_old:=case when v_old_tx->>'type'='income'
          then coalesce((v_old_tx->>'amount')::numeric,0)
          else -coalesce((v_old_tx->>'amount')::numeric,0) end;

        if v_new_tx is not null and (
          v_new_tx->>'createdBy' is distinct from v_old_tx->>'createdBy'
          or v_new_tx->>'accountId' is distinct from v_old_tx->>'accountId'
        ) then raise exception 'Нельзя менять автора или счёт существующей операции'; end if;

        if v_new_tx is null then
          if v_creator=auth.uid()::text and v_delete then
            v_delta:=v_delta-v_net_old;
          else
            raise exception 'Нельзя удалять чужие операции или операции без права удаления';
          end if;
        elsif v_new_tx is distinct from v_old_tx then
          if v_creator=auth.uid()::text then
            if not v_edit then raise exception 'Нет права изменять свои операции'; end if;
          else
            if not v_manage_others then raise exception 'Нет права изменять операции других участников'; end if;
          end if;
          v_net_new:=case when v_new_tx->>'type'='income'
            then coalesce((v_new_tx->>'amount')::numeric,0)
            else -coalesce((v_new_tx->>'amount')::numeric,0) end;
          v_delta:=v_delta+v_net_new-v_net_old;
        end if;
        v_new_tx:=null;
      end loop;
    else
      -- Private view: only the current member's own operations are returned to the client.
      for v_old_tx in
        select value from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb))
        where value->>'accountId'=v_account_id
          and value->>'createdBy'=auth.uid()::text
      loop
        select value into v_new_tx
        from jsonb_array_elements(v_transactions)
        where value->>'id'=v_old_tx->>'id'
        limit 1;

        v_net_old:=case when v_old_tx->>'type'='income'
          then coalesce((v_old_tx->>'amount')::numeric,0)
          else -coalesce((v_old_tx->>'amount')::numeric,0) end;

        if v_new_tx is not null and (
          v_new_tx->>'createdBy' is distinct from v_old_tx->>'createdBy'
          or v_new_tx->>'accountId' is distinct from v_old_tx->>'accountId'
        ) then raise exception 'Нельзя менять автора или счёт существующей операции'; end if;

        if v_new_tx is null then
          if not v_delete then raise exception 'Нет права удалять операции'; end if;
          v_delta:=v_delta-v_net_old;
        elsif v_new_tx is distinct from v_old_tx then
          if not v_edit then raise exception 'Нет права изменять операции'; end if;
          v_net_new:=case when v_new_tx->>'type'='income'
            then coalesce((v_new_tx->>'amount')::numeric,0)
            else -coalesce((v_new_tx->>'amount')::numeric,0) end;
          v_delta:=v_delta+v_net_new-v_net_old;
        end if;
        v_new_tx:=null;
      end loop;
    end if;

    -- Every new operation must be owned by the signed-in member, unless explicit delegated entry is granted.
    for v_new_tx in
      select value from jsonb_array_elements(v_transactions)
      where value->>'accountId'=v_account_id
        and not exists(
          select 1 from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) old_tx
          where old_tx->>'id'=value->>'id'
        )
    loop
      v_creator:=v_new_tx->>'createdBy';
      if v_creator=auth.uid()::text then
        if not v_add then raise exception 'Нет права добавлять операции'; end if;
      else
        if not v_manage_others then raise exception 'Нет права добавлять операции за других участников'; end if;
        if not exists(
          select 1 from public.finflow_household_members m
          where m.household_id=p_household_id and m.user_id::text=v_creator
        ) then raise exception 'Автор операции не состоит в этой семье'; end if;
      end if;
      v_net_new:=case when v_new_tx->>'type'='income'
        then coalesce((v_new_tx->>'amount')::numeric,0)
        else -coalesce((v_new_tx->>'amount')::numeric,0) end;
      v_delta:=v_delta+v_net_new;
    end loop;

    select coalesce((value->>'balance')::numeric,0) into v_expected
    from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb)) value
    where value->>'id'=v_account_id;
    v_expected:=coalesce(v_expected,0)+v_delta;
    v_merged_accounts:=v_merged_accounts||jsonb_build_array(
      jsonb_set(v_account,'{balance}',to_jsonb(v_expected),true)
    );
  end loop;

  -- Preserve accounts not assigned to this member.
  select coalesce(jsonb_agg(value),'[]'::jsonb)||v_merged_accounts
    into v_merged_accounts
  from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb)) value
  where not (v_ids ? (value->>'id'));

  -- Keep other members' hidden transactions intact in private mode.
  select coalesce(jsonb_agg(value),'[]'::jsonb)
    into v_merged_transactions
  from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) value
  where not (v_ids ? (value->>'accountId'))
     or (not v_view_others and value->>'createdBy' is distinct from auth.uid()::text);

  v_merged_transactions:=v_merged_transactions||v_transactions;

  v_old:=v_old||jsonb_build_object(
    'accounts',v_merged_accounts,
    'transactions',v_merged_transactions,
    'member_budgets',coalesce(v_old->'member_budgets','{}'::jsonb)||
      jsonb_build_object(auth.uid()::text,coalesce(p_state->'budget','0'::jsonb))
  );

  if coalesce((v_permissions->>'manage_goals')::boolean,false) then
    v_old:=v_old||jsonb_build_object('goals',coalesce(p_state->'goals','[]'::jsonb));
  end if;
  if coalesce((v_permissions->>'manage_debts')::boolean,false) then
    v_old:=v_old||jsonb_build_object('debts',coalesce(p_state->'debts','[]'::jsonb));
  end if;
  if coalesce((v_permissions->>'manage_categories')::boolean,false) then
    v_old:=v_old||jsonb_build_object('categories',coalesce(p_state->'categories','[]'::jsonb));
  end if;

  update public.finflow_household_vault
    set state=v_old,updated_by=auth.uid(),updated_at=now()
    where household_id=p_household_id;
end;
$$;

create or replace function public.list_finflow_family_tasks(p_household_id uuid)
returns table(
  id uuid, title text, description text, reward numeric, assigned_to uuid,
  status text, reward_transaction_id uuid, created_at timestamptz,
  completed_at timestamptz, approved_at timestamptz
)
language plpgsql
security definer
set search_path=public
as $$
declare
  v_permissions jsonb;
  v_owner boolean;
  v_manage_tasks boolean;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;

  select m.permissions into v_permissions
  from public.finflow_household_members m
  where m.household_id=p_household_id and m.user_id=auth.uid();

  if not found or not coalesce((v_permissions->>'view')::boolean,false) then
    raise exception 'Нет доступа к семейным заданиям';
  end if;

  v_owner:=public.finflow_is_owner(p_household_id);
  v_manage_tasks:=coalesce((v_permissions->>'manage_tasks')::boolean,false);

  return query
    select t.id,t.title,t.description,t.reward,t.assigned_to,t.status,
      t.reward_transaction_id,t.created_at,t.completed_at,t.approved_at
    from public.finflow_family_tasks t
    where t.household_id=p_household_id
      and (v_owner or v_manage_tasks or t.assigned_to=auth.uid())
    order by t.created_at desc;
end;
$$;

revoke all on function public.get_finflow_household_state(uuid) from public,anon;
grant execute on function public.get_finflow_household_state(uuid) to authenticated;
revoke all on function public.save_finflow_household_state(uuid,jsonb) from public,anon;
grant execute on function public.save_finflow_household_state(uuid,jsonb) to authenticated;
revoke all on function public.list_finflow_family_tasks(uuid) from public,anon;
grant execute on function public.list_finflow_family_tasks(uuid) to authenticated;
