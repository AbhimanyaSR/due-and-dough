-- MyLedger Row Level Security (RLS) & Storage Policies
-- Enforces strict auth.uid() = user_id isolation across every user-owned table
-- and restricts profile-photos storage access to user-specific folders.

-- Helper macro: enable RLS on all user-owned tables
alter table public.profiles enable row level security;
alter table public.wallets enable row level security;
alter table public.tasks enable row level security;
alter table public.transactions enable row level security;
alter table public.borrowed_money enable row level security;
alter table public.borrowed_repayments enable row level security;
alter table public.money_to_receive enable row level security;
alter table public.money_to_receive_repayments enable row level security;
alter table public.budgets enable row level security;
alter table public.recurring_transactions enable row level security;
alter table public.savings_goals enable row level security;
alter table public.reminders enable row level security;
alter table public.migration_logs enable row level security;

-- PROFILES
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles
  for select to authenticated
  using (auth.uid() = id and auth.uid() = user_id);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert to authenticated
  with check (auth.uid() = id and auth.uid() = user_id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update to authenticated
  using (auth.uid() = id and auth.uid() = user_id)
  with check (auth.uid() = id and auth.uid() = user_id);

drop policy if exists "profiles_delete_own" on public.profiles;
create policy "profiles_delete_own" on public.profiles
  for delete to authenticated
  using (auth.uid() = id and auth.uid() = user_id);

-- WALLETS
drop policy if exists "wallets_select_own" on public.wallets;
create policy "wallets_select_own" on public.wallets
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "wallets_insert_own" on public.wallets;
create policy "wallets_insert_own" on public.wallets
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "wallets_update_own" on public.wallets;
create policy "wallets_update_own" on public.wallets
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "wallets_delete_own" on public.wallets;
create policy "wallets_delete_own" on public.wallets
  for delete to authenticated using (auth.uid() = user_id);

-- TASKS
drop policy if exists "tasks_select_own" on public.tasks;
create policy "tasks_select_own" on public.tasks
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "tasks_insert_own" on public.tasks;
create policy "tasks_insert_own" on public.tasks
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "tasks_update_own" on public.tasks;
create policy "tasks_update_own" on public.tasks
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "tasks_delete_own" on public.tasks;
create policy "tasks_delete_own" on public.tasks
  for delete to authenticated using (auth.uid() = user_id);

-- TRANSACTIONS
drop policy if exists "transactions_select_own" on public.transactions;
create policy "transactions_select_own" on public.transactions
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "transactions_insert_own" on public.transactions;
create policy "transactions_insert_own" on public.transactions
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "transactions_update_own" on public.transactions;
create policy "transactions_update_own" on public.transactions
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "transactions_delete_own" on public.transactions;
create policy "transactions_delete_own" on public.transactions
  for delete to authenticated using (auth.uid() = user_id);

-- BORROWED MONEY
drop policy if exists "borrowed_money_select_own" on public.borrowed_money;
create policy "borrowed_money_select_own" on public.borrowed_money
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "borrowed_money_insert_own" on public.borrowed_money;
create policy "borrowed_money_insert_own" on public.borrowed_money
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "borrowed_money_update_own" on public.borrowed_money;
create policy "borrowed_money_update_own" on public.borrowed_money
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "borrowed_money_delete_own" on public.borrowed_money;
create policy "borrowed_money_delete_own" on public.borrowed_money
  for delete to authenticated using (auth.uid() = user_id);

-- BORROWED REPAYMENTS
drop policy if exists "borrowed_repayments_select_own" on public.borrowed_repayments;
create policy "borrowed_repayments_select_own" on public.borrowed_repayments
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "borrowed_repayments_insert_own" on public.borrowed_repayments;
create policy "borrowed_repayments_insert_own" on public.borrowed_repayments
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "borrowed_repayments_update_own" on public.borrowed_repayments;
create policy "borrowed_repayments_update_own" on public.borrowed_repayments
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "borrowed_repayments_delete_own" on public.borrowed_repayments;
create policy "borrowed_repayments_delete_own" on public.borrowed_repayments
  for delete to authenticated using (auth.uid() = user_id);

-- MONEY TO RECEIVE
drop policy if exists "money_to_receive_select_own" on public.money_to_receive;
create policy "money_to_receive_select_own" on public.money_to_receive
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "money_to_receive_insert_own" on public.money_to_receive;
create policy "money_to_receive_insert_own" on public.money_to_receive
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "money_to_receive_update_own" on public.money_to_receive;
create policy "money_to_receive_update_own" on public.money_to_receive
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "money_to_receive_delete_own" on public.money_to_receive;
create policy "money_to_receive_delete_own" on public.money_to_receive
  for delete to authenticated using (auth.uid() = user_id);

-- MONEY TO RECEIVE REPAYMENTS
drop policy if exists "mtr_repayments_select_own" on public.money_to_receive_repayments;
create policy "mtr_repayments_select_own" on public.money_to_receive_repayments
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "mtr_repayments_insert_own" on public.money_to_receive_repayments;
create policy "mtr_repayments_insert_own" on public.money_to_receive_repayments
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "mtr_repayments_update_own" on public.money_to_receive_repayments;
create policy "mtr_repayments_update_own" on public.money_to_receive_repayments
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "mtr_repayments_delete_own" on public.money_to_receive_repayments;
create policy "mtr_repayments_delete_own" on public.money_to_receive_repayments
  for delete to authenticated using (auth.uid() = user_id);

-- BUDGETS
drop policy if exists "budgets_select_own" on public.budgets;
create policy "budgets_select_own" on public.budgets
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "budgets_insert_own" on public.budgets;
create policy "budgets_insert_own" on public.budgets
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "budgets_update_own" on public.budgets;
create policy "budgets_update_own" on public.budgets
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "budgets_delete_own" on public.budgets;
create policy "budgets_delete_own" on public.budgets
  for delete to authenticated using (auth.uid() = user_id);

-- RECURRING TRANSACTIONS
drop policy if exists "recurring_select_own" on public.recurring_transactions;
create policy "recurring_select_own" on public.recurring_transactions
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "recurring_insert_own" on public.recurring_transactions;
create policy "recurring_insert_own" on public.recurring_transactions
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "recurring_update_own" on public.recurring_transactions;
create policy "recurring_update_own" on public.recurring_transactions
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "recurring_delete_own" on public.recurring_transactions;
create policy "recurring_delete_own" on public.recurring_transactions
  for delete to authenticated using (auth.uid() = user_id);

-- SAVINGS GOALS
drop policy if exists "savings_goals_select_own" on public.savings_goals;
create policy "savings_goals_select_own" on public.savings_goals
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "savings_goals_insert_own" on public.savings_goals;
create policy "savings_goals_insert_own" on public.savings_goals
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "savings_goals_update_own" on public.savings_goals;
create policy "savings_goals_update_own" on public.savings_goals
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "savings_goals_delete_own" on public.savings_goals;
create policy "savings_goals_delete_own" on public.savings_goals
  for delete to authenticated using (auth.uid() = user_id);

-- REMINDERS
drop policy if exists "reminders_select_own" on public.reminders;
create policy "reminders_select_own" on public.reminders
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "reminders_insert_own" on public.reminders;
create policy "reminders_insert_own" on public.reminders
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "reminders_update_own" on public.reminders;
create policy "reminders_update_own" on public.reminders
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "reminders_delete_own" on public.reminders;
create policy "reminders_delete_own" on public.reminders
  for delete to authenticated using (auth.uid() = user_id);

-- MIGRATION LOGS
drop policy if exists "migration_logs_select_own" on public.migration_logs;
create policy "migration_logs_select_own" on public.migration_logs
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "migration_logs_insert_own" on public.migration_logs;
create policy "migration_logs_insert_own" on public.migration_logs
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "migration_logs_update_own" on public.migration_logs;
create policy "migration_logs_update_own" on public.migration_logs
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "migration_logs_delete_own" on public.migration_logs;
create policy "migration_logs_delete_own" on public.migration_logs
  for delete to authenticated using (auth.uid() = user_id);

-- STORAGE BUCKET & POLICIES FOR PROFILE PHOTOS
-- Private bucket: photos are served via signed URLs and restricted to <auth.uid()>/...
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'profile-photos',
  'profile-photos',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "profile_photos_select_own" on storage.objects;
create policy "profile_photos_select_own" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "profile_photos_insert_own" on storage.objects;
create policy "profile_photos_insert_own" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "profile_photos_update_own" on storage.objects;
create policy "profile_photos_update_own" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "profile_photos_delete_own" on storage.objects;
create policy "profile_photos_delete_own" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
