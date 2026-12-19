-- Per-member accounts and atomic transfers inside one household.
create or replace function public.create_finflow_member_account(p_household_id uuid,p_account jsonb)
returns void language plpgsql security definer set search_path=public as $$
declare v_state jsonb; v_accounts jsonb; v_member public.finflow_household_members%rowtype; v_id text;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_member from public.finflow_household_members where household_id=p_household_id and user_id=auth.uid() for update;
 if not found or not coalesce((v_member.permissions->>'view')::boolean,false) then raise exception 'Нет доступа к семейному пространству'; end if;
 if public.finflow_is_owner(p_household_id) then raise exception 'Создатель семьи может добавить счёт обычным способом'; end if;
 v_id:=p_account->>'id';
 if nullif(v_id,'') is null or nullif(trim(p_account->>'name'),'') is null then raise exception 'Укажи название счёта'; end if;
 select state into v_state from public.finflow_household_vault where household_id=p_household_id for update;
 if not found then raise exception 'Семейное хранилище не найдено'; end if;
 if exists(select 1 from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a where a->>'id'=v_id) then raise exception 'Такой счёт уже существует'; end if;
 v_accounts:=coalesce(v_state->'accounts','[]'::jsonb)||jsonb_build_array(jsonb_build_object(
   'id',v_id,'name',left(trim(p_account->>'name'),40),'type',coalesce(p_account->>'type','cash'),
   'balance',greatest(0,coalesce((p_account->>'balance')::numeric,0)),
   'color',coalesce(p_account->>'color','#38c6a2'),'ownerId',auth.uid()::text
 ));
 v_state:=jsonb_set(v_state,'{accounts}',v_accounts,true);
 update public.finflow_household_vault set state=v_state,updated_by=auth.uid(),updated_at=now() where household_id=p_household_id;
 update public.finflow_household_members set permissions=jsonb_set(coalesce(permissions,'{}'::jsonb),'{account_ids}',coalesce(permissions->'account_ids','[]'::jsonb)||to_jsonb(v_id),true)
 where household_id=p_household_id and user_id=auth.uid();
end; $$;

create or replace function public.list_finflow_family_accounts(p_household_id uuid)
returns table(id text,name text,owner_id uuid,owner_name text)
language plpgsql security definer set search_path=public as $$
declare v_state jsonb; v_owner uuid;
begin
 if auth.uid() is null or not public.finflow_is_member(p_household_id) then raise exception 'Нет доступа к семейному пространству'; end if;
 select owner_id into v_owner from public.finflow_households where id=p_household_id;
 select state into v_state from public.finflow_household_vault where household_id=p_household_id;
 return query select a->>'id',a->>'name',coalesce(nullif(a->>'ownerId','')::uuid,v_owner),
   coalesce(m.display_name,m.email,'Участник')
 from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a
 left join public.finflow_household_members m on m.household_id=p_household_id and m.user_id=coalesce(nullif(a->>'ownerId','')::uuid,v_owner)
 where coalesce(a->>'id','')<>'';
end; $$;

create or replace function public.transfer_finflow_family_funds(
 p_household_id uuid,p_recipient_id uuid,p_from_account_id text,p_to_account_id text,p_amount numeric,p_note text default ''
) returns uuid language plpgsql security definer set search_path=public as $$
declare
 v_state jsonb; v_accounts jsonb; v_transactions jsonb; v_from numeric; v_to numeric;
 v_from_found boolean:=false; v_to_found boolean:=false; v_sender_name text; v_recipient_name text;
 v_transfer_id uuid:=gen_random_uuid(); v_out_id uuid:=gen_random_uuid(); v_in_id uuid:=gen_random_uuid();
begin
 if auth.uid() is null or not public.finflow_is_member(p_household_id) then raise exception 'Нет доступа к семейному пространству'; end if;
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

revoke all on function public.create_finflow_member_account(uuid,jsonb) from public,anon;
revoke all on function public.list_finflow_family_accounts(uuid) from public,anon;
revoke all on function public.transfer_finflow_family_funds(uuid,uuid,text,text,numeric,text) from public,anon;
grant execute on function public.create_finflow_member_account(uuid,jsonb) to authenticated;
grant execute on function public.list_finflow_family_accounts(uuid) to authenticated;
grant execute on function public.transfer_finflow_family_funds(uuid,uuid,text,text,numeric,text) to authenticated;
