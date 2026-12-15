-- FinFlow Family: enforce account-level and operation-level permissions.
-- Run AFTER 003_family_links_permissions.sql in Supabase SQL Editor.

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
  v_manage boolean;
  v_add boolean;
  v_edit boolean;
  v_delete boolean;
  v_new_accounts jsonb;
  v_new_transactions jsonb;
  v_merged_accounts jsonb;
  v_merged_transactions jsonb;
  v_account jsonb;
  v_old_account jsonb;
  v_old_tx jsonb;
  v_new_tx jsonb;
  v_expected numeric;
  v_account_id text;
begin
  if auth.uid() is null then raise exception 'Требуется авторизация'; end if;

  select m.permissions into v_permissions
  from public.finflow_household_members m
  where m.household_id=p_household_id and m.user_id=auth.uid();
  if not found then raise exception 'Нет доступа к семейному пространству'; end if;
  if not coalesce((v_permissions->>'view')::boolean,false) then
    raise exception 'Создатель не предоставил доступ к семейным данным';
  end if;

  select state into v_old
  from public.finflow_household_vault
  where household_id=p_household_id
  for update;
  if not found then raise exception 'Семейное хранилище не найдено'; end if;
  v_old:=coalesce(v_old,'{}'::jsonb);

  v_manage:=coalesce((v_permissions->>'manage')::boolean,false);
  v_add:=coalesce((v_permissions->>'add')::boolean,false);
  v_edit:=coalesce((v_permissions->>'edit')::boolean,false);
  v_delete:=coalesce((v_permissions->>'delete')::boolean,false);

  if v_manage then
    update public.finflow_household_vault
      set state=p_state,updated_by=auth.uid(),updated_at=now()
      where household_id=p_household_id;
    return;
  end if;

  v_ids:=coalesce(v_permissions->'account_ids','[]'::jsonb);
  v_new_accounts:=coalesce(p_state->'accounts','[]'::jsonb);
  v_new_transactions:=coalesce(p_state->'transactions','[]'::jsonb);

  -- Members may only submit accounts explicitly assigned to them.
  if exists(
    select 1 from jsonb_array_elements(v_new_accounts) a
    where not (v_ids ? (a->>'id'))
  ) then raise exception 'Нет доступа к одному из счетов'; end if;
  if exists(
    select 1 from jsonb_array_elements(v_new_transactions) t
    where not (v_ids ? (t->>'accountId'))
  ) then raise exception 'Нет доступа к операциям этого счёта'; end if;

  -- Do not allow account creation, deletion, renaming or direct balance edits.
  for v_account in select value from jsonb_array_elements(v_new_accounts)
  loop
    select value into v_old_account
    from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb))
    where value->>'id'=v_account->>'id'
    limit 1;
    if v_old_account is null then raise exception 'Нельзя создавать семейные счета с этим уровнем доступа'; end if;
    if (v_account - 'balance') is distinct from (v_old_account - 'balance') then
      raise exception 'Изменение параметров счёта запрещено';
    end if;
    v_account_id:=v_account->>'id';
    v_expected:=coalesce((v_old_account->>'balance')::numeric,0)
      + coalesce((
        select sum(case when t->>'type'='income' then (t->>'amount')::numeric else -((t->>'amount')::numeric) end)
        from jsonb_array_elements(v_new_transactions) t where t->>'accountId'=v_account_id
      ),0)
      - coalesce((
        select sum(case when t->>'type'='income' then (t->>'amount')::numeric else -((t->>'amount')::numeric) end)
        from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) t where t->>'accountId'=v_account_id
      ),0);
    if abs(coalesce((v_account->>'balance')::numeric,0)-v_expected)>0.01 then
      raise exception 'Баланс счёта можно менять только через операции';
    end if;
  end loop;

  -- All accounts assigned to this member must remain in the submitted state.
  for v_old_account in
    select value from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb))
    where v_ids ? (value->>'id')
  loop
    if not exists(select 1 from jsonb_array_elements(v_new_accounts) a where a->>'id'=v_old_account->>'id') then
      raise exception 'Нельзя удалять семейные счета';
    end if;
  end loop;

  -- Existing transactions are immutable unless edit is granted; deletion is separate.
  for v_old_tx in
    select value from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb))
    where v_ids ? (value->>'accountId')
  loop
    select value into v_new_tx
    from jsonb_array_elements(v_new_transactions)
    where value->>'id'=v_old_tx->>'id'
    limit 1;
    if v_new_tx is null then
      if not v_delete then raise exception 'Нет права удалять операции'; end if;
    elsif v_new_tx is distinct from v_old_tx and not v_edit then
      raise exception 'Нет права изменять существующие операции';
    end if;
    v_new_tx:=null;
  end loop;

  -- New transactions require add permission.
  if not v_add and exists(
    select 1 from jsonb_array_elements(v_new_transactions) incoming
    where not exists(
      select 1 from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb)) existing
      where existing->>'id'=incoming->>'id'
    )
  ) then raise exception 'Нет права добавлять операции'; end if;

  -- Merge only the member's assigned accounts back into the shared vault.
  select coalesce(jsonb_agg(value),'[]'::jsonb) into v_merged_accounts
  from jsonb_array_elements(coalesce(v_old->'accounts','[]'::jsonb))
  where not (v_ids ? (value->>'id'));
  v_merged_accounts:=v_merged_accounts || v_new_accounts;

  select coalesce(jsonb_agg(value),'[]'::jsonb) into v_merged_transactions
  from jsonb_array_elements(coalesce(v_old->'transactions','[]'::jsonb))
  where not (v_ids ? (value->>'accountId'));
  v_merged_transactions:=v_merged_transactions || v_new_transactions;

  v_old:=v_old || jsonb_build_object(
    'accounts',v_merged_accounts,
    'transactions',v_merged_transactions
  );

  if coalesce((v_permissions->>'manage_goals')::boolean,false) then
    v_old:=v_old || jsonb_build_object('goals',coalesce(p_state->'goals','[]'::jsonb));
  end if;
  if coalesce((v_permissions->>'manage_debts')::boolean,false) then
    v_old:=v_old || jsonb_build_object('debts',coalesce(p_state->'debts','[]'::jsonb));
  end if;
  if coalesce((v_permissions->>'manage_categories')::boolean,false) then
    v_old:=v_old || jsonb_build_object('categories',coalesce(p_state->'categories','[]'::jsonb));
  end if;

  update public.finflow_household_vault
    set state=v_old,updated_by=auth.uid(),updated_at=now()
    where household_id=p_household_id;
end;
$$;

revoke all on function public.save_finflow_household_state(uuid,jsonb) from public,anon;
grant execute on function public.save_finflow_household_state(uuid,jsonb) to authenticated;
