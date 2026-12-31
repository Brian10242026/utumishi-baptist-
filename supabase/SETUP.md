# Chukim Utumishi Baptist School backend setup

The database code is in `supabase/schema.sql`. The site is static GitHub Pages; Supabase provides authentication and the database.

## 1. Create the Supabase project
1. Create a project at https://supabase.com/dashboard.
2. Choose a secure database password and save it privately.
3. In Project Settings > API, copy the Project URL and the **anon/public** key.
4. Never put the service_role key in `index.html`, `admin.html`, GitHub Pages, or a public repository.

## 2. Create the database tables
1. Open the project in Supabase.
2. Open SQL Editor > New query.
3. Copy all of `supabase/schema.sql` into the editor and run it.
4. Confirm that the tables `user_profiles`, `students`, `parent_students`, `fee_invoices`, `fee_transactions`, `academic_results`, and `announcements` exist.

## 3. Create the first administrator
1. In Supabase, open Authentication > Users > Add user.
2. Create the school's administrator account using an email controlled by the school.
3. Copy that user's UUID.
4. Run this SQL after replacing the UUID and name:

```sql
update public.user_profiles
set role = 'admin', full_name = 'School Administrator'
where id = 'REPLACE-WITH-AUTH-USER-UUID';
```

The trigger in the schema creates a parent-role profile automatically when a user is created. Only an existing admin can change profile roles through the app.

## 4. Connect the website
In `index.html` and `admin.html`, replace:
- `YOUR_SUPABASE_PROJECT_URL` with the Project URL.
- `YOUR_SUPABASE_ANON_KEY` with the anon/public key.

These two values are intended for browser use when Row Level Security is enabled. Never use the service_role key.

## 5. Add parent accounts and link children
1. Create a parent account under Authentication > Users.
2. Find the parent's UUID in Authentication > Users.
3. Add the learner in the Admin panel.
4. In SQL Editor, link the parent and learner (replace both UUIDs):

```sql
insert into public.parent_students (parent_id, student_id)
values (
  'REPLACE-WITH-PARENT-USER-UUID',
  'REPLACE-WITH-STUDENT-UUID'
)
on conflict do nothing;
```

A parent can only read students, invoices, payment records and results linked to their own account. The database enforces this with Row Level Security.

## 6. Fees and payment verification
- The admin can create invoices and manage payment records.
- A parent can submit a payment reference only for a linked learner. It is stored as `pending`.
- Only an admin (or a trusted server using the service role) can confirm or reject it.
- Automatic M-Pesa or bank confirmation is **not active** yet. It requires a server-side payment integration, provider credentials, and a verified callback/webhook. Do not confirm payments from a browser or trust a reference typed by a parent.

## 7. Go live checklist
- Confirm GitHub Actions deployment succeeds.
- Add the Supabase URL and anon key to both website files.
- Create the first admin and test admin sign-in.
- Create a test learner and parent, link them, and verify the parent cannot see another learner.
- Test payment submissions as pending before using real payments.
- Use real parent/student data only after access tests and school approval.

## Important
The SQL schema and access policies are code; they do not create a Supabase project or configure external payment-provider accounts by themselves. Do not share passwords, service-role keys, M-Pesa passkeys, or bank credentials in chat or in this public repository.
