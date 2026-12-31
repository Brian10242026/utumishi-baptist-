-- Chukim Utumishi Baptist School: Supabase database setup
-- Run once in Supabase Dashboard > SQL Editor.
-- Then promote the first administrator using the SQL in SETUP.md.
-- Never put the Supabase service_role key in website code.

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
  admission_number text not null unique,
  grade text not null check (grade in ('Grade 1','Grade 2','Grade 3','Grade 4','Grade 5','Grade 6','Grade 7','Grade 8','Grade 9')),
  created_at timestamptz not null default now()
);

create table if not exists public.parent_students (
  parent_id uuid not null references public.user_profiles(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (parent_id, student_id)
);

create table if not exists public.fee_invoices (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  description text not null,
  term text not null,
  amount_due numeric(12,2) not null check (amount_due > 0),
  due_date date,
  created_at timestamptz not null default now()
);

create table if not exists public.fee_transactions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  reference text not null,
  provider text not null default 'manual' check (provider in ('manual','mpesa','bank')),
  status text not null default 'pending' check (status in ('pending','confirmed','rejected')),
  paid_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.academic_results (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  subject text not null,
  score numeric(5,2) not null check (score between 0 and 100),
  term text not null,
  teacher_comment text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text not null,
  published boolean not null default true,
  created_at timestamptz not null default now()
);

-- Safe upgrades for projects where the earlier schema was already run.
alter table public.parent_students add column if not exists created_at timestamptz not null default now();
alter table public.fee_transactions add column if not exists provider text not null default 'manual';
alter table public.academic_results add column if not exists teacher_comment text not null default '';

create index if not exists idx_parent_students_parent on public.parent_students(parent_id);
create index if not exists idx_parent_students_student on public.parent_students(student_id);
create index if not exists idx_fee_transactions_student on public.fee_transactions(student_id);
create index if not exists idx_fee_transactions_reference on public.fee_transactions(reference);
create index if not exists idx_fee_invoices_student on public.fee_invoices(student_id);
create index if not exists idx_academic_results_student on public.academic_results(student_id);
create index if not exists idx_announcements_published on public.announcements(published, created_at desc);

-- Automatically create a parent profile whenever an auth user is registered.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''), 'parent')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_school_profile on auth.users;
create trigger on_auth_user_created_school_profile
after insert on auth.users
for each row execute procedure public.handle_new_user();

create or replace function public.is_school_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.user_profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  );
$$;

grant execute on function public.is_school_admin() to authenticated;

alter table public.user_profiles enable row level security;
alter table public.students enable row level security;
alter table public.parent_students enable row level security;
alter table public.fee_invoices enable row level security;
alter table public.fee_transactions enable row level security;
alter table public.academic_results enable row level security;
alter table public.announcements enable row level security;

-- Profiles: users can see their own profile; only admins can manage roles.
drop policy if exists "profiles own or admin read" on public.user_profiles;
create policy "profiles own or admin read" on public.user_profiles
for select to authenticated
using (id = (select auth.uid()) or public.is_school_admin());

drop policy if exists "admin manages profiles" on public.user_profiles;
create policy "admin manages profiles" on public.user_profiles
for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

-- Learners and parent-child links.
drop policy if exists "students admin or linked parent read" on public.students;
create policy "students admin or linked parent read" on public.students
for select to authenticated
using (
  public.is_school_admin() or exists (
    select 1 from public.parent_students ps
    where ps.student_id = students.id and ps.parent_id = (select auth.uid())
  )
);

drop policy if exists "admin manages students" on public.students;
create policy "admin manages students" on public.students
for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

drop policy if exists "parent links own or admin read" on public.parent_students;
create policy "parent links own or admin read" on public.parent_students
for select to authenticated
using (parent_id = (select auth.uid()) or public.is_school_admin());

drop policy if exists "admin manages parent links" on public.parent_students;
create policy "admin manages parent links" on public.parent_students
for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

-- Invoices are visible only to the linked parent or school admin.
drop policy if exists "linked parent reads invoices" on public.fee_invoices;
create policy "linked parent reads invoices" on public.fee_invoices
for select to authenticated
using (
  public.is_school_admin() or exists (
    select 1 from public.parent_students ps
    where ps.student_id = fee_invoices.student_id and ps.parent_id = (select auth.uid())
  )
);

drop policy if exists "admin manages invoices" on public.fee_invoices;
create policy "admin manages invoices" on public.fee_invoices
for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

-- Parents may submit a payment reference only for their own linked child.
-- They can never mark it confirmed; confirmation is admin/service-role only.
drop policy if exists "linked parent reads fees" on public.fee_transactions;
drop policy if exists "parent sees linked fees or admin" on public.fee_transactions;
create policy "parent sees linked fees or admin" on public.fee_transactions
for select to authenticated
using (
  public.is_school_admin() or exists (
    select 1 from public.parent_students ps
    where ps.student_id = fee_transactions.student_id and ps.parent_id = (select auth.uid())
  )
);

drop policy if exists "parent submits pending fee reference" on public.fee_transactions;
create policy "parent submits pending fee reference" on public.fee_transactions
for insert to authenticated
with check (
  status = 'pending' and paid_at is null and exists (
    select 1 from public.parent_students ps
    where ps.student_id = fee_transactions.student_id and ps.parent_id = (select auth.uid())
  )
);

drop policy if exists "admin manages fees" on public.fee_transactions;
create policy "admin manages fees" on public.fee_transactions
for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

-- Academic records: linked parents can read; only admins can change.
drop policy if exists "parent sees linked results or admin" on public.academic_results;
create policy "parent sees linked results or admin" on public.academic_results
for select to authenticated
using (
  public.is_school_admin() or exists (
    select 1 from public.parent_students ps
    where ps.student_id = academic_results.student_id and ps.parent_id = (select auth.uid())
  )
);

drop policy if exists "admin manages results" on public.academic_results;
create policy "admin manages results" on public.academic_results
for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

-- Public can read published announcements only.
drop policy if exists "published announcements public read" on public.announcements;
create policy "published announcements public read" on public.announcements
for select to anon, authenticated
using (published = true or public.is_school_admin());

drop policy if exists "admin manages announcements" on public.announcements;
create policy "admin manages announcements" on public.announcements
for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

grant usage on schema public to anon, authenticated;
grant select on public.announcements to anon, authenticated;
grant select on public.user_profiles, public.students, public.parent_students,
  public.fee_invoices, public.fee_transactions, public.academic_results to authenticated;
grant insert on public.fee_transactions to authenticated;
grant insert, update, delete on public.user_profiles, public.students,
  public.parent_students, public.fee_invoices, public.academic_results,
  public.announcements to authenticated;
grant update, delete on public.fee_transactions to authenticated;
