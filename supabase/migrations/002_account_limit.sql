create or replace function public.check_account_limit() returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform pg_advisory_xact_lock(hashtext(new.owner_id::text));
  if (select count(*) from accounts where owner_id = new.owner_id and not archived) >= 3 then
    raise exception 'Бесплатно доступно 3 счёта';
  end if;
  return new;
end $$;
create trigger account_limit before insert on public.accounts for each row execute function public.check_account_limit();
