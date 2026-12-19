-- Keep personal family goals and wishes private until explicitly shared.
alter table public.finflow_family_wishes
  add column if not exists is_shared boolean not null default false,
  add column if not exists status text not null default 'active';
alter table public.finflow_family_wishes
  drop constraint if exists finflow_family_wishes_status_check;
alter table public.finflow_family_wishes
  add constraint finflow_family_wishes_status_check check (status in ('active','received'));

drop policy if exists family_goals_member_read on public.finflow_family_goals;
create policy family_goals_member_read on public.finflow_family_goals
  for select to authenticated
  using (owner_id = auth.uid() or (is_shared and public.finflow_is_member(household_id)));

drop policy if exists family_wishes_member_read on public.finflow_family_wishes;
create policy family_wishes_member_read on public.finflow_family_wishes
  for select to authenticated
  using (owner_id = auth.uid() or (is_shared and public.finflow_is_member(household_id)));

drop policy if exists goal_participants_member_read on public.finflow_goal_participants;
create policy goal_participants_member_read on public.finflow_goal_participants
  for select to authenticated using (
    exists(select 1 from public.finflow_family_goals g where g.id=goal_id and
      (g.owner_id=auth.uid() or (g.is_shared and public.finflow_is_member(g.household_id))))
  );

drop policy if exists goal_contributions_member_read on public.finflow_goal_contributions;
create policy goal_contributions_member_read on public.finflow_goal_contributions
  for select to authenticated using (
    exists(select 1 from public.finflow_family_goals g where g.id=goal_id and
      (g.owner_id=auth.uid() or (g.is_shared and public.finflow_is_member(g.household_id))))
  );

create or replace function public.join_finflow_goal(p_goal_id uuid) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_goal public.finflow_family_goals%rowtype;
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 select * into v_goal from public.finflow_family_goals where id=p_goal_id for update;
 if not found or not public.finflow_is_member(v_goal.household_id) or not v_goal.is_shared then
   raise exception 'Цель недоступна';
 end if;
 if v_goal.owner_id=auth.uid() then raise exception 'Это твоя личная цель'; end if;
 insert into public.finflow_goal_participants(goal_id,user_id) values(p_goal_id,auth.uid()) on conflict do nothing;
end; $$;
revoke all on function public.join_finflow_goal(uuid) from public,anon;
grant execute on function public.join_finflow_goal(uuid) to authenticated;

drop policy if exists family_wishes_photo_read on storage.objects;
create policy family_wishes_photo_read on storage.objects for select to authenticated using (
 bucket_id='family-wishes' and exists (
  select 1 from public.finflow_family_wishes w where w.photo_path=storage.objects.name
   and (w.owner_id=auth.uid() or (w.is_shared and public.finflow_is_member(w.household_id)))
 )
);

update storage.buckets set file_size_limit=5242880,public=false,
 allowed_mime_types=array['image/jpeg','image/png','image/webp'] where id='family-wishes';

create or replace function public.set_finflow_member_display_name(p_household_id uuid,p_display_name text)
returns text language plpgsql security definer set search_path=public,pg_temp as $$
declare v_name text := trim(coalesce(p_display_name,''));
begin
 if auth.uid() is null then raise exception 'Требуется авторизация'; end if;
 if char_length(v_name)<2 or char_length(v_name)>32 then raise exception 'Имя должно содержать от 2 до 32 символов'; end if;
 update public.finflow_household_members set display_name=v_name
  where household_id=p_household_id and user_id=auth.uid();
 if not found then raise exception 'Участник семьи не найден'; end if;
 return v_name;
end; $$;
revoke all on function public.set_finflow_member_display_name(uuid,text) from public,anon;
grant execute on function public.set_finflow_member_display_name(uuid,text) to authenticated;
