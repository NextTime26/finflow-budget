-- Return only the task fields needed by the family task board and confirmation inbox.
drop function if exists public.list_finflow_family_tasks(uuid);
create function public.list_finflow_family_tasks(p_household_id uuid)
returns table(
 id uuid,title text,description text,reward numeric,assigned_to uuid,status text,
 reward_transaction_id uuid,created_at timestamptz,completed_at timestamptz,
 approved_at timestamptz,created_by uuid,reward_account_id text,
 credited_account_id text,paid_at timestamptz
) language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null or not exists(select 1 from public.finflow_household_members m
   where m.household_id=p_household_id and m.user_id=auth.uid()
     and coalesce((m.permissions->>'view')::boolean,false)) then
   raise exception 'Нет доступа к семейному пространству';
 end if;
 return query select t.id,t.title,t.description,t.reward,t.assigned_to,t.status,
   t.reward_transaction_id,t.created_at,t.completed_at,t.approved_at,t.created_by,
   t.reward_account_id,t.credited_account_id,t.paid_at
 from public.finflow_family_tasks t where t.household_id=p_household_id order by t.created_at desc;
end; $$;
revoke all on function public.list_finflow_family_tasks(uuid) from public,anon;
grant execute on function public.list_finflow_family_tasks(uuid) to authenticated;

-- Existing household accounts were created before per-member ownership existed.
-- Attribute those legacy accounts to the household owner without changing balances.
update public.finflow_household_vault v
set state=jsonb_set(coalesce(v.state,'{}'::jsonb),'{accounts}',
 coalesce((select jsonb_agg(case when a ? 'ownerId' then a
   else jsonb_set(a,'{ownerId}',to_jsonb(h.owner_id::text),true) end)
   from jsonb_array_elements(coalesce(v.state->'accounts','[]'::jsonb)) a),'[]'::jsonb),true)
from public.finflow_households h
where h.id=v.household_id and exists(
 select 1 from jsonb_array_elements(coalesce(v.state->'accounts','[]'::jsonb)) a
 where not (a ? 'ownerId')
);
