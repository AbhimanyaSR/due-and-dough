-- Fix public.delete_own_account() so it never performs direct SQL DELETEs
-- against storage.objects (which Supabase blocks with:
-- "Direct deletion from storage tables is not allowed. Use the Storage API instead.").
--
-- Storage object cleanup is handled via the official Storage API inside the
-- `delete-account` Supabase Edge Function before deleting DB rows and the Auth user.

create or replace function public.delete_own_account()
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  caller_id uuid := auth.uid();
begin
  if caller_id is null then
    raise exception 'Authentication required to delete account';
  end if;

  -- Delete application rows in child-to-parent order, strictly scoped to caller_id.
  delete from public.borrowed_repayments where user_id = caller_id;
  delete from public.money_to_receive_repayments where user_id = caller_id;
  delete from public.borrowed_money where user_id = caller_id;
  delete from public.money_to_receive where user_id = caller_id;
  delete from public.transactions where user_id = caller_id;
  delete from public.recurring_transactions where user_id = caller_id;
  delete from public.tasks where user_id = caller_id;
  delete from public.budgets where user_id = caller_id;
  delete from public.savings_goals where user_id = caller_id;
  delete from public.reminders where user_id = caller_id;
  delete from public.migration_logs where user_id = caller_id;
  delete from public.wallets where user_id = caller_id;
  delete from public.profiles where user_id = caller_id;

  delete from auth.users where id = caller_id;
end;
$$;

revoke all on function public.delete_own_account() from public;
grant execute on function public.delete_own_account() to authenticated;
