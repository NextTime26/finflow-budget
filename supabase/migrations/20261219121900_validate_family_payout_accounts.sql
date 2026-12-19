-- Require payout and contribution funds to come from accounts owned by
-- the person who creates the task or submits the contribution.
create or replace function public.create_finflow_family_task(
 p_household_id uuid,p_title text,p_description text,p_assigned_to uuid,p_reward numeric,p_reward_account_id text
) returns uuid language plpgsql security definer set search_path=public as $$
declare v_permissions jsonb; v_state jsonb; v_id uuid;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select permissions into v_permissions from public.finflow_household_members where household_id=p_household_id and user_id=auth.uid();
 if not found then raise exception 'Нет доступа к семейному пространству'; end if;
 if not public.finflow_is_owner(p_household_id) and not coalesce((v_permissions->>'manage_tasks')::boolean,false) then raise exception 'Нет права создавать семейные задания'; end if;
 if nullif(trim(p_title),'') is null or char_length(trim(p_title))>100 then raise exception 'Укажи название задания до 100 символов'; end if;
 if p_reward is null or p_reward<0 or p_reward>100000000 then raise exception 'Некорректная сумма вознаграждения'; end if;
 if not exists(select 1 from public.finflow_household_members where household_id=p_household_id and user_id=p_assigned_to) then raise exception 'Исполнитель не состоит в этой семье'; end if;
 select state into v_state from public.finflow_household_vault where household_id=p_household_id;
 if not exists(select 1 from jsonb_array_elements(coalesce(v_state->'accounts','[]'::jsonb)) a where a->>'id'=p_reward_account_id and a->>'ownerId'=auth.uid()::text) then raise exception 'Выбери свой счёт, с которого будет выплачена награда'; end if;
 insert into public.finflow_family_tasks(household_id,title,description,reward,assigned_to,reward_account_id,created_by)
 values(p_household_id,trim(p_title),left(coalesce(p_description,''),300),p_reward,p_assigned_to,p_reward_account_id,auth.uid()) returning id into v_id;
 return v_id;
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
   where a->>'id'=p_from_account_id and a->>'ownerId'=auth.uid()::text) then raise exception 'Выбери свой счёт для взноса'; end if;
 insert into public.finflow_goal_contributions(goal_id,contributor_id,from_account_id,amount,note)
 values(p_goal_id,auth.uid(),p_from_account_id,p_amount,left(coalesce(p_note,''),200)) returning id into v_id;
 return v_id;
end; $$;
