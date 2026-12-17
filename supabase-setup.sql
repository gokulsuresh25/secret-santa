-- Secret Santa Club: run this entire script in Supabase > SQL Editor.
-- Then sign up once on your deployed site with the organizer's email.
-- Finally run the one-line organizer assignment shown in README.md.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 60),
  created_at timestamptz not null default now()
);

create table if not exists public.game_state (
  id boolean primary key default true check (id = true),
  organizer_id uuid references auth.users(id),
  drawn_at timestamptz,
  revealed_at timestamptz
);
insert into public.game_state(id) values (true) on conflict (id) do nothing;

create table if not exists public.pairs (
  santa_id uuid primary key references public.profiles(id) on delete cascade,
  giftee_id uuid not null unique references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  check (santa_id <> giftee_id)
);

create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  santa_id uuid not null references public.profiles(id) on delete cascade,
  giftee_id uuid not null references public.profiles(id) on delete cascade,
  task_date date not null,
  task_text text not null check (char_length(task_text) between 1 and 500),
  done boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (giftee_id, task_date)
);

create or replace function public.handle_new_secret_santa_user()
returns trigger language plpgsql security definer set search_path = public
as $$
declare n text;
begin
  if (select drawn_at is not null from public.game_state where id = true) then
    raise exception 'Registration is closed because names have already been drawn.';
  end if;
  n := coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'), ''), split_part(new.email, '@', 1));
  insert into public.profiles(id, display_name) values (new.id, left(n,60));
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_secret_santa on auth.users;
create trigger on_auth_user_created_secret_santa
after insert on auth.users for each row execute procedure public.handle_new_secret_santa_user();

alter table public.profiles enable row level security;
alter table public.game_state enable row level security;
alter table public.pairs enable row level security;
alter table public.tasks enable row level security;

drop policy if exists "Roster names are public to signed-in players" on public.profiles;
create policy "Roster names are public to signed-in players" on public.profiles
for select to authenticated using (true);
drop policy if exists "Players edit their own display name" on public.profiles;
create policy "Players edit their own display name" on public.profiles
for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "Signed-in players can read game state" on public.game_state;
create policy "Signed-in players can read game state" on public.game_state
for select to authenticated using (true);
drop policy if exists "Organizer can update game state" on public.game_state;
create policy "Organizer can update game state" on public.game_state
for update to authenticated using (organizer_id = auth.uid()) with check (organizer_id = auth.uid());

drop policy if exists "Pairings visible only to Santa until reveal" on public.pairs;
create policy "Pairings visible only to Santa until reveal" on public.pairs
for select to authenticated using (
  santa_id = auth.uid()
  or exists (select 1 from public.game_state gs where gs.id = true and gs.revealed_at is not null)
  or exists (select 1 from public.game_state gs where gs.id = true and gs.organizer_id = auth.uid())
);

drop policy if exists "Tasks visible to recipient sender and organizer" on public.tasks;
create policy "Tasks visible to recipient sender and organizer" on public.tasks
for select to authenticated using (
  giftee_id = auth.uid() or santa_id = auth.uid()
  or exists (select 1 from public.game_state gs where gs.id = true and gs.organizer_id = auth.uid())
);

create or replace function public.draw_secret_santa()
returns void language plpgsql security definer set search_path = public
as $$
declare ids uuid[]; n integer; i integer;
begin
  if auth.uid() is null or not exists(select 1 from public.game_state where id=true and organizer_id=auth.uid()) then
    raise exception 'Only the organizer can draw names.';
  end if;
  if exists(select 1 from public.game_state where id=true and drawn_at is not null) then
    raise exception 'Names have already been drawn.';
  end if;
  select array_agg(id order by random()) into ids from public.profiles;
  n := coalesce(array_length(ids,1),0);
  if n < 3 then raise exception 'At least three players are required.'; end if;
  delete from public.pairs;
  for i in 1..n loop
    insert into public.pairs(santa_id,giftee_id)
    values (ids[i], ids[(i % n)+1]);
  end loop;
  update public.game_state set drawn_at=now() where id=true;
end;
$$;

create or replace function public.reveal_secret_santa()
returns void language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null or not exists(select 1 from public.game_state where id=true and organizer_id=auth.uid()) then
    raise exception 'Only the organizer can reveal pairings.';
  end if;
  if not exists(select 1 from public.game_state where id=true and drawn_at is not null) then
    raise exception 'Draw names before revealing.';
  end if;
  update public.game_state set revealed_at=coalesce(revealed_at,now()) where id=true;
end;
$$;

create or replace function public.post_secret_task(p_text text, p_task_date date)
returns void language plpgsql security definer set search_path = public
as $$
declare g uuid;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  if char_length(trim(p_text)) < 1 or char_length(trim(p_text)) > 500 then raise exception 'Task must be 1–500 characters.'; end if;
  select giftee_id into g from public.pairs where santa_id=auth.uid();
  if g is null then raise exception 'No assignment is available yet.'; end if;
  insert into public.tasks(santa_id,giftee_id,task_date,task_text)
  values(auth.uid(),g,p_task_date,trim(p_text))
  on conflict (giftee_id,task_date)
  do update set task_text=excluded.task_text, santa_id=excluded.santa_id, done=false, updated_at=now();
end;
$$;

create or replace function public.mark_secret_task_done(p_task_id uuid, p_done boolean)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  update public.tasks set done=p_done, updated_at=now()
  where id=p_task_id and giftee_id=auth.uid();
  if not found then raise exception 'Task not found for your account.'; end if;
end;
$$;

revoke all on function public.draw_secret_santa() from public;
revoke all on function public.reveal_secret_santa() from public;
revoke all on function public.post_secret_task(text,date) from public;
revoke all on function public.mark_secret_task_done(uuid,boolean) from public;
grant execute on function public.draw_secret_santa() to authenticated;
grant execute on function public.reveal_secret_santa() to authenticated;
grant execute on function public.post_secret_task(text,date) to authenticated;
grant execute on function public.mark_secret_task_done(uuid,boolean) to authenticated;

grant select on public.profiles, public.game_state, public.pairs, public.tasks to authenticated;
grant update(display_name) on public.profiles to authenticated;
grant update(organizer_id, drawn_at, revealed_at) on public.game_state to authenticated;
