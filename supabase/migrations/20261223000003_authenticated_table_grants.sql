-- Grant authenticated role table privileges required alongside Row Level Security (RLS).
-- RLS policies in 20261222000002_rls_and_storage_policies.sql enforce auth.uid() = user_id
-- isolation; PostgreSQL also requires explicit table-level privileges for the authenticated role.

grant usage on schema public to authenticated;

grant select, insert, update, delete on table public.profiles to authenticated;
grant select, insert, update, delete on table public.wallets to authenticated;
grant select, insert, update, delete on table public.tasks to authenticated;
grant select, insert, update, delete on table public.transactions to authenticated;
grant select, insert, update, delete on table public.borrowed_money to authenticated;
grant select, insert, update, delete on table public.borrowed_repayments to authenticated;
grant select, insert, update, delete on table public.money_to_receive to authenticated;
grant select, insert, update, delete on table public.money_to_receive_repayments to authenticated;
grant select, insert, update, delete on table public.budgets to authenticated;
grant select, insert, update, delete on table public.recurring_transactions to authenticated;
grant select, insert, update, delete on table public.savings_goals to authenticated;
grant select, insert, update, delete on table public.reminders to authenticated;
grant select, insert, update, delete on table public.migration_logs to authenticated;
