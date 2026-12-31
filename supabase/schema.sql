-- Chukim Utumishi Baptist School backend schema
-- Run this in Supabase SQL Editor. Then create the first admin user in Supabase Auth
-- and insert that user's UUID into user_profiles with role='admin'.

create extension if not exists pgcrypto;

create table if not exists public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  role text not null default 'parent' check (role in ('parent','admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  full_name text not null,
  admission_number text unique not null,
  grade text not null check (grade in ('Grade 1','Grade 2','Grade 3','Grade 4','Grade 5','Grade 6','Grade 7','Grade 8','Grade 9')),
  created_at timestamptz not null default now()
);

create table if not exists public.parent_students (
  parent_id uuid not null references public.user_profiles(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  primary key(parent_id, student_id)
);

create table if not exists public.fee_transactions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  amount numeric(12,2) not null check(amount > 0),
  reference text not null,
  status text not null default 'pending' check(status in ('pending','confirmed','rejected')),
  paid_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.academic_results (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  subject text not null,
  score numeric(5,2) not null check(score between 0 and 100),
  term text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text not null,
  published boolean not null default true,
  created_at timestamptz not null default now()
);

create or replace function public.is_school_admin()
returns boolean language sql stable security definer
set search_path = public
as $$
  select exists(select 1 from public.user_profiles p where p.id = auth.uid() and p.role = 'admin');
$$;

alter table public.user_profiles enable row level security;
alter table public.students enable row level security;
alter table public.parent_students enable row level security;
alter table public.fee_transactions enable row level security;
alter table public.academic_results enable row level security;
alter table public.announcements enable row level security;

drop policy if exists "profiles own or admin read" on public.user_profiles;
create policy "profiles own or admin read" on public.user_profiles for select to authenticated
using (id = auth.uid() or public.is_school_admin());
drop policy if exists "admin manages profiles" on public.user_profiles;
create policy "admin manages profiles" on public.user_profiles for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

drop policy if exists "students admin or linked parent read" on public.students;
create policy "students admin or linked parent read" on public.students for select to authenticated
using (public.is_school_admin() or exists(select 1 from public.parent_students ps where ps.student_id=students.id and ps.parent_id=auth.uid()));
drop policy if exists "admin manages students" on public.students;
create policy "admin manages students" on public.students for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

drop policy if exists "parent links own or admin read" on public.parent_students;
create policy "parent links own or admin read" on public.parent_students for select to authenticated
using (parent_id=auth.uid() or public.is_school_admin());
drop policy if exists "admin manages parent links" on public.parent_students;
create policy "admin manages parent links" on public.parent_students for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

drop policy if exists "parent sees linked fees or admin" on public.fee_transactions;
create policy "parent sees linked fees or admin" on public.fee_transactions for select to authenticated
using (public.is_school_admin() or exists(select 1 from public.parent_students ps where ps.student_id=fee_transactions.student_id and ps.parent_id=auth.uid()));
drop policy if exists "admin manages fees" on public.fee_transactions;
create policy "admin manages fees" on public.fee_transactions for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

drop policy if exists "parent sees linked results or admin" on public.academic_results;
create policy "parent sees linked results or admin" on public.academic_results for select to authenticated
using (public.is_school_admin() or exists(select 1 from public.parent_students ps where ps.student_id=academic_results.student_id and ps.parent_id=auth.uid()));
drop policy if exists "admin manages results" on public.academic_results;
create policy "admin manages results" on public.academic_results for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

drop policy if exists "published announcements public read" on public.announcements;
create policy "published announcements public read" on public.announcements for select to anon, authenticated
using (published=true or public.is_school_admin());
drop policy if exists "admin manages announcements" on public.announcements;
create policy "admin manages announcements" on public.announcements for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

grant usage on schema public to anon, authenticated;
grant select on public.announcements to anon, authenticated;
grant select, insert, update, delete on public.user_profiles, public.students, public.parent_students, public.fee_transactions, public.academic_results, public.announcements to authenticated;
