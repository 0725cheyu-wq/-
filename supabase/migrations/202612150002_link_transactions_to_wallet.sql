-- Link manual income/expense records to wallet accounts.
-- Existing transactions remain unlinked and their amounts are not replayed.
begin;

alter table public.transactions
  add column if not exists wallet_account_id uuid
  references public.wallet_accounts(id) on delete restrict;

create or replace function public.save_wallet_transaction(
  p_transaction_id uuid,
  p_wallet_account_id uuid,
  p_kind text,
  p_occurred_on date,
  p_name text,
  p_total_amount numeric,
  p_note text default null
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_old public.transactions%rowtype;
  v_account public.wallet_accounts%rowtype;
  v_id uuid;
begin
  if v_user_id is null then raise exception '請先登入。'; end if;
  if p_kind not in ('income','expense') then raise exception '收支類型不正確。'; end if;
  if p_total_amount is null or p_total_amount <= 0 then raise exception '金額必須大於 0。'; end if;
  if p_name is null or length(trim(p_name)) = 0 then raise exception '請輸入項目名稱。'; end if;

  if p_transaction_id is not null then
    select * into v_old from public.transactions
      where id = p_transaction_id and user_id = v_user_id for update;
    if not found then raise exception '找不到這筆收支紀錄。'; end if;

    if v_old.wallet_account_id is not null then
      select * into v_account from public.wallet_accounts
        where id = v_old.wallet_account_id and user_id = v_user_id for update;
      if found then
        update public.wallet_accounts
        set balance = balance + case when v_old.kind = 'expense' then v_old.total_amount else -v_old.total_amount end
        where id = v_old.wallet_account_id and user_id = v_user_id
          and balance + case when v_old.kind = 'expense' then v_old.total_amount else -v_old.total_amount end >= 0;
        if not found then raise exception '原銀行帳戶餘額不足，無法回復這筆收入紀錄。'; end if;
      end if;
    end if;
  end if;

  select * into v_account from public.wallet_accounts
    where id = p_wallet_account_id and user_id = v_user_id and is_active = true for update;
  if not found then raise exception '請選擇有效的銀行／現金帳戶。'; end if;
  if v_account.currency_code <> 'TWD' then raise exception '目前收支管理使用新台幣，請選擇 TWD 帳戶。'; end if;

  if p_kind = 'expense' then
    update public.wallet_accounts set balance = balance - p_total_amount
      where id = p_wallet_account_id and user_id = v_user_id and balance >= p_total_amount;
    if not found then raise exception '所選帳戶餘額不足。'; end if;
  else
    update public.wallet_accounts set balance = balance + p_total_amount
      where id = p_wallet_account_id and user_id = v_user_id;
  end if;

  if p_transaction_id is null then
    insert into public.transactions(user_id, wallet_account_id, kind, occurred_on, name, total_amount, currency_code, note)
    values (v_user_id, p_wallet_account_id, p_kind, p_occurred_on, trim(p_name), p_total_amount, 'TWD', nullif(trim(coalesce(p_note,'')), ''))
    returning id into v_id;
  else
    update public.transactions set wallet_account_id = p_wallet_account_id, kind = p_kind,
      occurred_on = p_occurred_on, name = trim(p_name), total_amount = p_total_amount,
      currency_code = 'TWD', note = nullif(trim(coalesce(p_note,'')), '')
    where id = p_transaction_id and user_id = v_user_id
    returning id into v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.delete_wallet_transaction(p_transaction_id uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_tx public.transactions%rowtype;
begin
  if v_user_id is null then raise exception '請先登入。'; end if;
  select * into v_tx from public.transactions
    where id = p_transaction_id and user_id = v_user_id for update;
  if not found then raise exception '找不到這筆收支紀錄。'; end if;

  if v_tx.wallet_account_id is not null then
    if v_tx.kind = 'expense' then
      update public.wallet_accounts set balance = balance + v_tx.total_amount
        where id = v_tx.wallet_account_id and user_id = v_user_id;
    else
      update public.wallet_accounts set balance = balance - v_tx.total_amount
        where id = v_tx.wallet_account_id and user_id = v_user_id and balance >= v_tx.total_amount;
      if not found then raise exception '帳戶目前餘額不足以沖回這筆收入，請先確認帳戶資金。'; end if;
    end if;
  end if;
  delete from public.transactions where id = p_transaction_id and user_id = v_user_id;
end;
$$;

grant execute on function public.save_wallet_transaction(uuid,uuid,text,date,text,numeric,text) to authenticated;
grant execute on function public.delete_wallet_transaction(uuid) to authenticated;
commit;
