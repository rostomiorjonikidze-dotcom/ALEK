-- MIMO AI SCHOOL: Supabase schema (migration mimo_school_init, 2026-12-21)

-- MIMO AI SCHOOL: separate tables with mimo_ prefix; no triggers on auth.users (shared project)
create table if not exists public.mimo_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'parent' check (role in ('parent','admin')),
  display_name text not null check (char_length(display_name) between 1 and 60),
  consent_version text not null,
  consent_at timestamptz not null default now(),
  pin_hash text,
  disabled boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists public.mimo_children (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid not null references public.mimo_profiles(id) on delete cascade,
  nickname text not null check (char_length(nickname) between 1 and 30),
  grade int not null check (grade between 1 and 5),
  tutor text not null default 'xuechuan',
  created_at timestamptz not null default now()
);
create table if not exists public.mimo_sessions (
  id uuid primary key default gen_random_uuid(),
  child_id uuid not null references public.mimo_children(id) on delete cascade,
  lesson_id text not null,
  subject text not null,
  grade int not null,
  day date not null default current_date,
  started_at timestamptz not null default now(),
  duration_sec int not null default 0 check (duration_sec >= 0),
  completed boolean not null default false
);
create table if not exists public.mimo_results (
  id uuid primary key default gen_random_uuid(),
  child_id uuid not null references public.mimo_children(id) on delete cascade,
  lesson_id text not null,
  subject text not null,
  kind text not null check (kind in ('practice','quiz','exam')),
  score int not null check (score >= 0),
  total int not null check (total > 0 and score <= total),
  weak_skills text[] not null default '{}',
  week text,
  created_at timestamptz not null default now()
);
create table if not exists public.mimo_questions (
  id uuid primary key default gen_random_uuid(),
  child_id uuid references public.mimo_children(id) on delete cascade,
  lesson_id text,
  question text not null check (char_length(question) <= 500),
  answered boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists public.mimo_custom_lessons (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.mimo_profiles(id) on delete cascade,
  title text not null check (char_length(title) between 1 and 160),
  grade int not null check (grade between 1 and 5),
  subject text not null,
  data jsonb not null,
  published boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists public.mimo_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);
create table if not exists public.mimo_audit (
  id bigserial primary key,
  actor uuid,
  action text not null,
  detail jsonb,
  created_at timestamptz not null default now()
);
create index if not exists mimo_children_parent on public.mimo_children(parent_id);
create index if not exists mimo_sessions_child on public.mimo_sessions(child_id, day);
create index if not exists mimo_results_child on public.mimo_results(child_id, created_at);
create index if not exists mimo_questions_child on public.mimo_questions(child_id);
create index if not exists mimo_custom_owner on public.mimo_custom_lessons(owner_id);

create or replace function public.mimo_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.mimo_profiles where id = auth.uid() and role = 'admin' and not disabled);
$$;
create or replace function public.mimo_owns_child(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.mimo_children ch join public.mimo_profiles p on p.id = ch.parent_id
                where ch.id = c and ch.parent_id = auth.uid() and not p.disabled);
$$;

alter table public.mimo_profiles enable row level security;
alter table public.mimo_children enable row level security;
alter table public.mimo_sessions enable row level security;
alter table public.mimo_results enable row level security;
alter table public.mimo_questions enable row level security;
alter table public.mimo_custom_lessons enable row level security;
alter table public.mimo_settings enable row level security;
alter table public.mimo_audit enable row level security;

-- profiles
create policy mimo_profiles_select on public.mimo_profiles for select to authenticated using (id = auth.uid() or public.mimo_is_admin());
create policy mimo_profiles_insert on public.mimo_profiles for insert to authenticated with check (id = auth.uid() and role = 'parent' and disabled = false);
create policy mimo_profiles_update_self on public.mimo_profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy mimo_profiles_admin_update on public.mimo_profiles for update to authenticated using (public.mimo_is_admin()) with check (public.mimo_is_admin());
create policy mimo_profiles_delete_self on public.mimo_profiles for delete to authenticated using (id = auth.uid() or public.mimo_is_admin());
-- prevent self role/disabled escalation
create or replace function public.mimo_profiles_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.mimo_is_admin() then
    if new.role is distinct from old.role or new.disabled is distinct from old.disabled then
      raise exception 'role change not allowed';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists mimo_profiles_guard on public.mimo_profiles;
create trigger mimo_profiles_guard before update on public.mimo_profiles for each row execute function public.mimo_profiles_guard();

-- children
create policy mimo_children_rw on public.mimo_children for all to authenticated
  using (parent_id = auth.uid() or public.mimo_is_admin())
  with check (parent_id = auth.uid() and exists(select 1 from public.mimo_profiles p where p.id = auth.uid() and not p.disabled));
-- sessions / results / questions
create policy mimo_sessions_rw on public.mimo_sessions for all to authenticated using (public.mimo_owns_child(child_id) or public.mimo_is_admin()) with check (public.mimo_owns_child(child_id));
create policy mimo_results_rw on public.mimo_results for all to authenticated using (public.mimo_owns_child(child_id) or public.mimo_is_admin()) with check (public.mimo_owns_child(child_id));
create policy mimo_questions_rw on public.mimo_questions for all to authenticated using (public.mimo_owns_child(child_id) or public.mimo_is_admin()) with check (child_id is null or public.mimo_owns_child(child_id));
-- custom lessons: owner/admin manage; everyone reads published
create policy mimo_custom_read on public.mimo_custom_lessons for select to anon, authenticated using (published or owner_id = auth.uid() or public.mimo_is_admin());
create policy mimo_custom_write on public.mimo_custom_lessons for insert to authenticated with check (owner_id = auth.uid());
create policy mimo_custom_update on public.mimo_custom_lessons for update to authenticated using (owner_id = auth.uid() or public.mimo_is_admin()) with check (owner_id = auth.uid() or public.mimo_is_admin());
create policy mimo_custom_delete on public.mimo_custom_lessons for delete to authenticated using (owner_id = auth.uid() or public.mimo_is_admin());
-- settings: public read, admin write
create policy mimo_settings_read on public.mimo_settings for select to anon, authenticated using (true);
create policy mimo_settings_write on public.mimo_settings for all to authenticated using (public.mimo_is_admin()) with check (public.mimo_is_admin());
-- audit: admin read, authenticated insert own
create policy mimo_audit_read on public.mimo_audit for select to authenticated using (public.mimo_is_admin());
create policy mimo_audit_insert on public.mimo_audit for insert to authenticated with check (actor = auth.uid());

-- owner admin claim: only the site owner's verified email, only if no admin yet
create or replace function public.mimo_claim_admin() returns boolean
language plpgsql security definer set search_path = public as $$
declare em text;
begin
  select email into em from auth.users where id = auth.uid() and email_confirmed_at is not null;
  if em is null or lower(em) <> 'rostomi.orjonikidze@gmail.com' then return false; end if;
  if exists(select 1 from public.mimo_profiles where role = 'admin') then
    return exists(select 1 from public.mimo_profiles where id = auth.uid() and role = 'admin');
  end if;
  update public.mimo_profiles set role = 'admin' where id = auth.uid();
  insert into public.mimo_audit(actor, action) values (auth.uid(), 'claim_admin');
  return found;
end $$;

-- admin overview (aggregates only)
create or replace function public.mimo_admin_users() returns table(id uuid, email text, display_name text, role text, disabled boolean, created_at timestamptz, children int, last_activity timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.mimo_is_admin() then raise exception 'forbidden'; end if;
  return query select p.id, u.email::text, p.display_name, p.role, p.disabled, p.created_at,
    (select count(*)::int from public.mimo_children c where c.parent_id = p.id),
    (select max(s.started_at) from public.mimo_sessions s join public.mimo_children c on c.id = s.child_id where c.parent_id = p.id)
  from public.mimo_profiles p join auth.users u on u.id = p.id order by p.created_at desc;
end $$;

revoke all on function public.mimo_admin_users() from anon;
revoke all on function public.mimo_claim_admin() from anon;
insert into public.mimo_settings(key, value) values
 ('calendar', '{"start":"2026-09-15","end":"2027-06-15","breaks":[{"from":"2026-12-30","to":"2027-01-15","name":"ზამთრის არდადეგები (ადმინისტრატორმა გადაამოწმოს ოფიციალური ბრძანებით)"}]}'::jsonb),
 ('subjects', '{"georgian":true,"math":true,"science":true,"english":true,"french":true,"german":true,"art":true}'::jsonb),
 ('tutors', '{"disabled":[]}'::jsonb),
 ('ai', '{"remote_enabled":false}'::jsonb)
on conflict (key) do nothing;
;
