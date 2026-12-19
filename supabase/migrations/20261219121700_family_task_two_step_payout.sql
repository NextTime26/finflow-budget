-- Task completion and payout are separate: the creator approves the work,
-- then the assigned member chooses their own receiving account to accept payment.

alter table public.finflow_family_tasks
  add column if not exists credited_account_id text,
  add column if not exists paid_at timestamptz;
alter table public.finflow_family_tasks drop constraint if exists finflow_family_tasks_status_check;
alter table public.finflow_family_tasks add constraint finflow_family_tasks_status_check
  check(status in ('open','completed','approved','paid'));

create or replace function public.approve_finflow_family_task(p_task_id uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_task public.finflow_family_tasks%rowtype;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_task from public.finflow_family_tasks where id=p_task_id for update;
 if not found or v_task.created_by<>auth.uid() then raise exception 'Подтвердить выполнение может только создатель задания'; end if;
 if v_task.status<>'completed' or v_task.reward_transaction_id is not null then raise exception 'Задание ещё не готово к подтверждению'; end if;
 update public.finflow_family_tasks set status='approved',approved_at=now(),approved_by=auth.uid() where id=p_task_id;
 return p_task_id;
end; $$;

create or replace function public.return_finflow_family_task(p_task_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare v_task public.finflow_family_tasks%rowtype;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_task from public.finflow_family_tasks where id=p_task_id for update;
 if not found or v_task.created_by<>auth.uid() then raise exception 'Вернуть задание может только его создатель'; end if;
 update public.finflow_family_tasks set status='open',completed_at=null where id=p_task_id and status='completed';
 if not found then raise exception 'Задание не ожидает проверки'; end if;
end; $$;

create or replace function public.credit_finflow_family_task(p_task_id uuid,p_account_id text)
returns uuid language plpgsql security definer set search_path=public as $$
declare
 v_task public.finflow_family_tasks%rowtype; v_state jsonb; v_accounts jsonb; v_transactions jsonb;
 v_source numeric; v_dest numeric; v_source_found boolean:=false; v_dest_found boolean:=false;
 v_expense_id uuid:=gen_random_uuid(); v_income_id uuid:=gen_random_uuid(); v_group uuid:=gen_random_uuid();
 v_creator_name text; v_assignee_name text;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_task from public.finflow_family_tasks where id=p_task_id for update;
 if not found or v_task.assigned_to<>auth.uid() or v_task.status<>'approved' or v_task.reward_transaction_id is not null then raise exception 'Награда недоступна для зачисления'; end if;
 select state into v_state from public.finflow_household_vault where household_id=v_task.household_id for update;
 if not found then raise exception 'Семейное хранилище не найдено'; end if;
 select coalesce((a->>'balance')::numeric,0) into v_source from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a where a->>'id'=v_task.reward_account_id and a->>'ownerId'=v_task.created_by::text;
 v_source_found:=found;
 select coalesce((a->>'balance')::numeric,0) into v_dest from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a where a->>'id'=p_account_id and a->>'ownerId'=v_task.assigned_to::text;
 v_dest_found:=found;
 if not v_source_found or not v_dest_found then raise exception 'Счёт создателя или получателя не найден'; end if;
 if v_source<v_task.reward then raise exception 'На счёте плательщика недостаточно средств'; end if;
 select coalesce(m.display_name,m.email,'Участник') into v_creator_name from public.finflow_household_members m where m.household_id=v_task.household_id and m.user_id=v_task.created_by;
 select coalesce(m.display_name,m.email,'Участник') into v_assignee_name from public.finflow_household_members m where m.household_id=v_task.household_id and m.user_id=v_task.assigned_to;
 select coalesce(jsonb_agg(case when a->>'id'=v_task.reward_account_id then jsonb_set(a,'{balance}',to_jsonb(v_source-v_task.reward),true) when a->>'id'=p_account_id then jsonb_set(a,'{balance}',to_jsonb(v_dest+v_task.reward),true) else a end),'[]'::jsonb) into v_accounts from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a;
 v_transactions:=coalesce(v_state->'transactions','[]'::jsonb)||jsonb_build_array(
  jsonb_build_object('id',v_expense_id::text,'title','Награда за задание: '||v_task.title,'amount',v_task.reward,'type','expense','category','Семейные задания','accountId',v_task.reward_account_id,'date',current_date::text,'createdBy',v_task.created_by::text,'createdByName',v_creator_name,'familyTaskId',v_task.id::text,'familyInternalTransferId',v_group::text),
  jsonb_build_object('id',v_income_id::text,'title','Награда за задание: '||v_task.title,'amount',v_task.reward,'type','income','category','Семейные задания','accountId',p_account_id,'date',current_date::text,'createdBy',v_task.assigned_to::text,'createdByName',v_assignee_name,'familyTaskId',v_task.id::text,'familyInternalTransferId',v_group::text)
 );
 v_state:=jsonb_set(v_state,'{accounts}',v_accounts,true); v_state:=jsonb_set(v_state,'{transactions}',v_transactions,true);
 update public.finflow_household_vault set state=v_state,updated_by=auth.uid(),updated_at=now() where household_id=v_task.household_id;
 update public.finflow_family_tasks set status='paid',credited_account_id=p_account_id,paid_at=now(),reward_transaction_id=v_income_id where id=p_task_id;
 return v_income_id;
end; $$;

revoke all on function public.approve_finflow_family_task(uuid) from public,anon;
revoke all on function public.return_finflow_family_task(uuid) from public,anon;
revoke all on function public.credit_finflow_family_task(uuid,text) from public,anon;
grant execute on function public.approve_finflow_family_task(uuid) to authenticated;
grant execute on function public.return_finflow_family_task(uuid) to authenticated;
grant execute on function public.credit_finflow_family_task(uuid,text) to authenticated;
