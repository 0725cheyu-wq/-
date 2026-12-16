alter table public.credit_cards
add column if not exists sort_order integer not null default 0;

comment on column public.credit_cards.sort_order is
'User-defined display order for credit cards.';
