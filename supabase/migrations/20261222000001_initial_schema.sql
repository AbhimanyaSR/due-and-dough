-- MyLedger Supabase Initial Schema Migration
-- Creates user-owned tables linked to auth.users(id) with UUID keys,
-- constraints, indexes, updated_at triggers, auto-profile creation,
-- and safe self-service account deletion.

create extension if not exists "pgcrypto";

-- Generic updated_at trigger function
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = timezone('utc', now());
  return new;
end;
$$;

-- 1. User Profiles
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text not null default '',
  mobile_number text not null default '',
  date_of_birth date null,
  country text not null default 'India',
  currency text not null default 'INR' check (char_length(currency) between 3 and 5),
  language text not null default 'English',
  avatar_url text null,
  avatar_path text null,
  onboarding_completed boolean not null default false,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  constraint profiles_id_matches_user_id check (id = user_id)
);

create index if not exists idx_profiles_user_id on public.profiles(user_id);

drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

-- Automatically create a profile row when a new auth user signs up (Email or Google).
-- Uses ON CONFLICT DO NOTHING so repeated logins never create duplicate profiles.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  resolved_name text;
  resolved_avatar text;
begin
  resolved_name := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
    split_part(coalesce(new.email, ''), '@', 1),
    'MyLedger User'
  );
  resolved_avatar := nullif(trim(new.raw_user_meta_data ->> 'avatar_url'), '');

  insert into public.profiles (
    id,
    user_id,
    full_name,
    email,
    avatar_url,
    currency,
    language,
    onboarding_completed
  )
  values (
    new.id,
    new.id,
    resolved_name,
    coalesce(new.email, ''),
    resolved_avatar,
    'INR',
    'English',
    false
  )
  on conflict (id) do update
  set
    email = coalesce(nullif(excluded.email, ''), public.profiles.email),
    full_name = case
      when public.profiles.full_name = '' then excluded.full_name
      else public.profiles.full_name
    end,
    avatar_url = coalesce(public.profiles.avatar_url, excluded.avatar_url);

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- 2. Wallets / Accounts
create table if not exists public.wallets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(trim(name)) > 0),
  wallet_type text not null check (wallet_type in ('cash', 'bank', 'upi', 'card', 'other')),
  opening_balance numeric(14, 2) not null default 0.00,
  current_balance numeric(14, 2) not null default 0.00,
  currency text not null default 'INR',
  is_primary boolean not null default false,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists idx_wallets_user_id on public.wallets(user_id);

drop trigger if exists trg_wallets_updated_at on public.wallets;
create trigger trg_wallets_updated_at
before update on public.wallets
for each row execute function public.set_updated_at();

-- 3. Tasks
create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  title text not null check (char_length(trim(title)) > 0),
  notes text not null default '',
  done boolean not null default false,
  due_date timestamptz null,
  priority text not null default 'medium' check (priority in ('low', 'medium', 'high')),
  category text not null default 'Personal',
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, client_id)
);

create index if not exists idx_tasks_user_id on public.tasks(user_id);
create index if not exists idx_tasks_user_due on public.tasks(user_id, due_date);

drop trigger if exists trg_tasks_updated_at on public.tasks;
create trigger trg_tasks_updated_at
before update on public.tasks
for each row execute function public.set_updated_at();

-- 4. Transactions (Income & Expenses)
create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  wallet_id uuid null references public.wallets(id) on delete set null,
  client_id text not null,
  tx_type text not null check (tx_type in ('income', 'expense')),
  title text not null check (char_length(trim(title)) > 0),
  category text not null default 'Other',
  amount numeric(14, 2) not null check (amount > 0),
  occurred_on timestamptz not null,
  month_key text not null check (month_key ~ '^\d{4}-\d{2}$'),
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, client_id)
);

create index if not exists idx_transactions_user_month on public.transactions(user_id, month_key);

drop trigger if exists trg_transactions_updated_at on public.transactions;
create trigger trg_transactions_updated_at
before update on public.transactions
for each row execute function public.set_updated_at();

-- 5. Borrowed Money & Repayments
create table if not exists public.borrowed_money (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  person_name text not null check (char_length(trim(person_name)) > 0),
  amount numeric(14, 2) not null check (amount > 0),
  borrowed_date timestamptz not null,
  due_date timestamptz null,
  description text not null default '',
  month_key text not null check (month_key ~ '^\d{4}-\d{2}$'),
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, client_id)
);

create index if not exists idx_borrowed_money_user_month on public.borrowed_money(user_id, month_key);

drop trigger if exists trg_borrowed_money_updated_at on public.borrowed_money;
create trigger trg_borrowed_money_updated_at
before update on public.borrowed_money
for each row execute function public.set_updated_at();

create table if not exists public.borrowed_repayments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  borrowed_id uuid not null references public.borrowed_money(id) on delete cascade,
  client_id text not null,
  amount numeric(14, 2) not null check (amount > 0),
  repaid_on timestamptz not null,
  note text not null default '',
  created_at timestamptz not null default timezone('utc', now()),
  unique (user_id, client_id)
);

create index if not exists idx_borrowed_repayments_user_borrowed on public.borrowed_repayments(user_id, borrowed_id);

-- 6. Money to Receive (Lent Money) & Received Repayments
create table if not exists public.money_to_receive (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  person_name text not null check (char_length(trim(person_name)) > 0),
  amount numeric(14, 2) not null check (amount > 0),
  given_date timestamptz not null,
  expected_return_date timestamptz null,
  notes text not null default '',
  month_key text not null check (month_key ~ '^\d{4}-\d{2}$'),
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, client_id)
);

create index if not exists idx_money_to_receive_user_month on public.money_to_receive(user_id, month_key);

drop trigger if exists trg_money_to_receive_updated_at on public.money_to_receive;
create trigger trg_money_to_receive_updated_at
before update on public.money_to_receive
for each row execute function public.set_updated_at();

create table if not exists public.money_to_receive_repayments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  receivable_id uuid not null references public.money_to_receive(id) on delete cascade,
  client_id text not null,
  amount numeric(14, 2) not null check (amount > 0),
  received_on timestamptz not null,
  note text not null default '',
  created_at timestamptz not null default timezone('utc', now()),
  unique (user_id, client_id)
);

create index if not exists idx_mtr_repayments_user_receivable on public.money_to_receive_repayments(user_id, receivable_id);

-- 7. Budgets
create table if not exists public.budgets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  month_key text not null check (month_key ~ '^\d{4}-\d{2}$'),
  category text not null default 'Overall',
  monthly_income_target numeric(14, 2) not null default 0.00 check (monthly_income_target >= 0),
  monthly_budget_limit numeric(14, 2) not null default 0.00 check (monthly_budget_limit >= 0),
  currency text not null default 'INR',
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, month_key, category)
);

create index if not exists idx_budgets_user_month on public.budgets(user_id, month_key);

drop trigger if exists trg_budgets_updated_at on public.budgets;
create trigger trg_budgets_updated_at
before update on public.budgets
for each row execute function public.set_updated_at();

-- 8. Recurring Transactions
create table if not exists public.recurring_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  wallet_id uuid null references public.wallets(id) on delete set null,
  tx_type text not null check (tx_type in ('income', 'expense')),
  title text not null check (char_length(trim(title)) > 0),
  category text not null default 'Bills',
  amount numeric(14, 2) not null check (amount > 0),
  frequency text not null check (frequency in ('daily', 'weekly', 'monthly', 'yearly')),
  next_run_on date not null,
  is_active boolean not null default true,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists idx_recurring_user_next on public.recurring_transactions(user_id, next_run_on);

drop trigger if exists trg_recurring_updated_at on public.recurring_transactions;
create trigger trg_recurring_updated_at
before update on public.recurring_transactions
for each row execute function public.set_updated_at();

-- 9. Savings Goals
create table if not exists public.savings_goals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(trim(title)) > 0),
  target_amount numeric(14, 2) not null check (target_amount > 0),
  current_amount numeric(14, 2) not null default 0.00 check (current_amount >= 0),
  target_date date null,
  currency text not null default 'INR',
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists idx_savings_goals_user on public.savings_goals(user_id);

drop trigger if exists trg_savings_goals_updated_at on public.savings_goals;
create trigger trg_savings_goals_updated_at
before update on public.savings_goals
for each row execute function public.set_updated_at();

-- 10. Reminders
create table if not exists public.reminders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(trim(title)) > 0),
  notes text not null default '',
  remind_at timestamptz not null,
  related_type text null check (related_type in ('task', 'borrowed', 'money_to_receive', 'budget', 'general')),
  related_id uuid null,
  is_done boolean not null default false,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists idx_reminders_user_time on public.reminders(user_id, remind_at);

drop trigger if exists trg_reminders_updated_at on public.reminders;
create trigger trg_reminders_updated_at
before update on public.reminders
for each row execute function public.set_updated_at();

-- 11. Local Data Migration Verification Log
create table if not exists public.migration_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  device_migration_key text not null,
  migrated_counts jsonb not null default '{}'::jsonb,
  status text not null check (status in ('in_progress', 'verified', 'failed')),
  verified_at timestamptz null,
  created_at timestamptz not null default timezone('utc', now()),
  unique (user_id, device_migration_key)
);

create index if not exists idx_migration_logs_user on public.migration_logs(user_id);

-- 12. Self-service Account Deletion RPC (deletes ONLY the calling authenticated user)
create or replace function public.delete_own_account()
returns void
language plpgsql
security definer
set search_path = public, auth, storage
as $$
declare
  caller_id uuid := auth.uid();
begin
  if caller_id is null then
    raise exception 'Authentication required to delete account';
  end if;

  -- Remove user profile photos from Storage
  delete from storage.objects
  where bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = caller_id::text;

  -- Cascading FK on auth.users(id) cleans up profiles, wallets, tasks, transactions, etc.
  delete from auth.users where id = caller_id;
end;
$$;

revoke all on function public.delete_own_account() from public;
grant execute on function public.delete_own_account() to authenticated;
