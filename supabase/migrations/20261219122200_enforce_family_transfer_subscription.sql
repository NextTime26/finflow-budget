-- Subscription entitlement is enforced by the database as well as by the UI.
-- A family transfer requires the household owner's active family plan.
create or replace function public.transfer_finflow_family_funds(
 p_household_id uuid,p_recipient_id uuid,p_from_account_id text,p_to_account_id text,p_amount numeric,p_note text default ''
) returns uuid language plpgsql security definer set search_path=public as $$
declare
 v_state jsonb; v_accounts jsonb; v_transactions jsonb; v_from numeric; v_to numeric;
 v_from_found boolean:=false; v_to_found boolean:=false; v_sender_name text; v_recipient_name text;
 v_owner uuid; v_transfer_id uuid:=gen_random_uuid(); v_out_id uuid:=gen_random_uuid(); v_in_id uuid:=gen_random_uuid();
begin
 if auth.uid() is null or not public.finflow_is_member(p_household_id) then raise exception 'Нет доступа к семейному пространству'; end if;
 select owner_id into v_owner from public.finflow_households where id=p_household_id;
 if not exists(select 1 from public.finflow_subscriptions s where s.user_id=v_owner and s.status='active'
   and s.plan in ('family','family_plus') and (s.current_period_end is null or s.current_period_end>now())) then
   raise exception 'Переводы внутри семьи доступны по активной семейной подписке';
 end if;
 if p_recipient_id=auth.uid() or not exists(select 1 from public.finflow_household_members m where m.household_id=p_household_id and m.user_id=p_recipient_id) then raise exception 'Получатель не состоит в этой семье'; end if;
 if p_amount is null or p_amount<=0 or p_amount>100000000 then raise exception 'Некорректная сумма перевода'; end if;
 select state into v_state from public.finflow_household_vault where household_id=p_household_id for update;
 if not found then raise exception 'Семейное хранилище не найдено'; end if;
 select coalesce((a->>'balance')::numeric,0) into v_from from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a where a->>'id'=p_from_account_id and a->>'ownerId'=auth.uid()::text;
 v_from_found:=found;
 select coalesce((a->>'balance')::numeric,0) into v_to from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a where a->>'id'=p_to_account_id and a->>'ownerId'=p_recipient_id::text;
 v_to_found:=found;
 if not v_from_found or not v_to_found then raise exception 'Выбери личные счета отправителя и получателя'; end if;
 if p_from_account_id=p_to_account_id then raise exception 'Нельзя переводить на тот же счёт'; end if;
 if v_from<p_amount then raise exception 'Недостаточно средств на выбранном счёте'; end if;
 select coalesce(m.display_name,m.email,'Участник') into v_sender_name from public.finflow_household_members m where m.household_id=p_household_id and m.user_id=auth.uid();
 select coalesce(m.display_name,m.email,'Участник') into v_recipient_name from public.finflow_household_members m where m.household_id=p_household_id and m.user_id=p_recipient_id;
 select coalesce(jsonb_agg(case when a->>'id'=p_from_account_id then jsonb_set(a,'{balance}',to_jsonb(v_from-p_amount),true) when a->>'id'=p_to_account_id then jsonb_set(a,'{balance}',to_jsonb(v_to+p_amount),true) else a end),'[]'::jsonb)
 into v_accounts from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a;
 v_transactions:=coalesce(v_state->'transactions','[]'::jsonb)||jsonb_build_array(
  jsonb_build_object('id',v_out_id::text,'title',coalesce(nullif(left(p_note,120),''),'Перевод участнику'),'amount',p_amount,'type','expense','category','Перевод внутри семьи','accountId',p_from_account_id,'date',current_date::text,'createdBy',auth.uid()::text,'createdByName',v_sender_name,'familyTransferId',v_transfer_id::text,'familyInternalTransferId',v_transfer_id::text),
  jsonb_build_object('id',v_in_id::text,'title',coalesce(nullif(left(p_note,120),''),'Перевод от участника'),'amount',p_amount,'type','income','category','Перевод внутри семьи','accountId',p_to_account_id,'date',current_date::text,'createdBy',p_recipient_id::text,'createdByName',v_recipient_name,'familyTransferId',v_transfer_id::text,'familyInternalTransferId',v_transfer_id::text)
 );
 v_state:=jsonb_set(v_state,'{accounts}',v_accounts,true); v_state:=jsonb_set(v_state,'{transactions}',v_transactions,true);
 update public.finflow_household_vault set state=v_state,updated_by=auth.uid(),updated_at=now() where household_id=p_household_id;
 insert into public.finflow_family_transfers(id,household_id,sender_id,recipient_id,from_account_id,to_account_id,amount,note)
 values(v_transfer_id,p_household_id,auth.uid(),p_recipient_id,p_from_account_id,p_to_account_id,p_amount,left(coalesce(p_note,''),120));
 return v_transfer_id;
end; $$;
