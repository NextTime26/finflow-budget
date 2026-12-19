-- RPCs for personal goals becoming shared, and for pending/confirmed contributions.
create or replace function public.join_finflow_goal(p_goal_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare v_goal public.finflow_family_goals%rowtype;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_goal from public.finflow_family_goals where id=p_goal_id for update;
 if not found or not public.finflow_is_member(v_goal.household_id) then raise exception 'Цель недоступна'; end if;
 if v_goal.owner_id=auth.uid() then raise exception 'Это твоя личная цель'; end if;
 update public.finflow_family_goals set is_shared=true where id=p_goal_id;
 insert into public.finflow_goal_participants(goal_id,user_id) values(p_goal_id,auth.uid()) on conflict do nothing;
end; $$;

create or replace function public.request_finflow_goal_contribution(p_goal_id uuid,p_amount numeric,p_from_account_id text,p_note text default '')
returns uuid language plpgsql security definer set search_path=public as $$
declare v_goal public.finflow_family_goals%rowtype; v_state jsonb; v_id uuid;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 if p_amount is null or p_amount<=0 or p_amount>100000000 then raise exception 'Некорректная сумма'; end if;
 select * into v_goal from public.finflow_family_goals where id=p_goal_id;
 if not found or not public.finflow_is_member(v_goal.household_id) or
   (v_goal.owner_id<>auth.uid() and (not v_goal.is_shared or not exists(
      select 1 from public.finflow_goal_participants gp where gp.goal_id=p_goal_id and gp.user_id=auth.uid()
   ))) then raise exception 'Нет доступа к этой цели'; end if;
 select state into v_state from public.finflow_household_vault where household_id=v_goal.household_id;
 if not exists(select 1 from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
   where a->>'id'=p_from_account_id and a->>'ownerId'=auth.uid()::text) then
   raise exception 'Выбери свой счёт для взноса';
 end if;
 insert into public.finflow_goal_contributions(goal_id,contributor_id,from_account_id,amount,note)
 values(p_goal_id,auth.uid(),p_from_account_id,p_amount,left(coalesce(p_note,''),200)) returning id into v_id;
 return v_id;
end; $$;

create or replace function public.confirm_finflow_goal_contribution(p_contribution_id uuid,p_to_account_id text)
returns uuid language plpgsql security definer set search_path=public as $$
declare
 v_c public.finflow_goal_contributions%rowtype; v_g public.finflow_family_goals%rowtype;
 v_state jsonb; v_accounts jsonb; v_transactions jsonb; v_from numeric; v_to numeric;
 v_expense_id uuid:=gen_random_uuid(); v_income_id uuid:=gen_random_uuid(); v_group_id uuid:=gen_random_uuid();
 v_owner_name text; v_contributor_name text; v_found_from boolean:=false; v_found_to boolean:=false;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_c from public.finflow_goal_contributions where id=p_contribution_id for update;
 if not found or v_c.status<>'pending' then raise exception 'Взнос уже обработан или не найден'; end if;
 select * into v_g from public.finflow_family_goals where id=v_c.goal_id;
 if v_g.owner_id<>auth.uid() then raise exception 'Подтвердить получение может только создатель цели'; end if;
 select state into v_state from public.finflow_household_vault where household_id=v_g.household_id for update;
 if not found then raise exception 'Семейное хранилище не найдено'; end if;
 select coalesce((a->>'balance')::numeric,0) into v_from from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
 where a->>'id'=v_c.from_account_id and a->>'ownerId'=v_c.contributor_id::text;
 v_found_from:=found;
 select coalesce((a->>'balance')::numeric,0) into v_to from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
 where a->>'id'=p_to_account_id and a->>'ownerId'=v_g.owner_id::text;
 v_found_to:=found;
 if not v_found_from or not v_found_to then raise exception 'Выбери личные счета отправителя и получателя'; end if;
 if v_from<v_c.amount then raise exception 'На счёте отправителя недостаточно средств'; end if;
 select coalesce(m.display_name,m.email,'Участник') into v_owner_name from public.finflow_household_members m where m.household_id=v_g.household_id and m.user_id=v_g.owner_id;
 select coalesce(m.display_name,m.email,'Участник') into v_contributor_name from public.finflow_household_members m where m.household_id=v_g.household_id and m.user_id=v_c.contributor_id;
 select coalesce(jsonb_agg(case when a->>'id'=v_c.from_account_id then jsonb_set(a,'{balance}',to_jsonb(v_from-v_c.amount),true)
   when a->>'id'=p_to_account_id then jsonb_set(a,'{balance}',to_jsonb(v_to+v_c.amount),true) else a end),'[]'::jsonb)
 into v_accounts from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a;
 v_transactions:=coalesce(v_state->'transactions','[]'::jsonb)||jsonb_build_array(
  jsonb_build_object('id',v_expense_id::text,'title','Взнос в цель: '||v_g.name,'amount',v_c.amount,'type','expense','category','Взнос в цель','accountId',v_c.from_account_id,'date',current_date::text,'createdBy',v_c.contributor_id::text,'createdByName',v_contributor_name,'familyGoalId',v_g.id::text,'familyInternalTransferId',v_group_id::text),
  jsonb_build_object('id',v_income_id::text,'title','Взнос в цель: '||v_g.name,'amount',v_c.amount,'type','income','category','Взнос в цель','accountId',p_to_account_id,'date',current_date::text,'createdBy',v_g.owner_id::text,'createdByName',v_owner_name,'familyGoalId',v_g.id::text,'familyInternalTransferId',v_group_id::text)
 );
 v_state:=jsonb_set(v_state,'{accounts}',v_accounts,true); v_state:=jsonb_set(v_state,'{transactions}',v_transactions,true);
 update public.finflow_household_vault set state=v_state,updated_by=auth.uid(),updated_at=now() where household_id=v_g.household_id;
 update public.finflow_family_goals set saved_amount=saved_amount+v_c.amount where id=v_g.id;
 update public.finflow_goal_contributions set status='confirmed',confirmed_by=auth.uid(),to_account_id=p_to_account_id,
  expense_transaction_id=v_expense_id,income_transaction_id=v_income_id,confirmed_at=now() where id=p_contribution_id;
 return v_income_id;
end; $$;

create or replace function public.reject_finflow_goal_contribution(p_contribution_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare v_c public.finflow_goal_contributions%rowtype; v_owner uuid;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_c from public.finflow_goal_contributions where id=p_contribution_id for update;
 select owner_id into v_owner from public.finflow_family_goals where id=v_c.goal_id;
 if v_owner is distinct from auth.uid() or v_c.status<>'pending' then raise exception 'Нет доступа или взнос уже обработан'; end if;
 update public.finflow_goal_contributions set status='rejected',confirmed_by=auth.uid(),confirmed_at=now() where id=p_contribution_id;
end; $$;

revoke all on function public.join_finflow_goal(uuid) from public,anon;
revoke all on function public.request_finflow_goal_contribution(uuid,numeric,text,text) from public,anon;
revoke all on function public.confirm_finflow_goal_contribution(uuid,text) from public,anon;
revoke all on function public.reject_finflow_goal_contribution(uuid) from public,anon;
grant execute on function public.join_finflow_goal(uuid) to authenticated;
grant execute on function public.request_finflow_goal_contribution(uuid,numeric,text,text) to authenticated;
grant execute on function public.confirm_finflow_goal_contribution(uuid,text) to authenticated;
grant execute on function public.reject_finflow_goal_contribution(uuid) to authenticated;
