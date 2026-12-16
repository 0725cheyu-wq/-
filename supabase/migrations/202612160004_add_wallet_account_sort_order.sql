alter table public.wallet_accounts
add column if not exists sort_order integer not null default 0;

comment on column public.wallet_accounts.sort_order is
'User-defined display order for wallet and bank accounts.';
