-- ============================================================================
-- Mimi's Paws v4 migration — customer portal + price estimate
-- Run this in the Supabase SQL editor (Dashboard -> SQL -> New query).
--
-- Adds:
--   1. booking_requests.estimated_total  (numeric column)
--   2. set_request_estimate(ref, total)  (set-once, called after booking)
--   3. get_my_requests()                 (a signed-in customer's own bookings)
--   4. cancel_my_visit(visit_id)         (self-serve cancel, 24h+ notice enforced)
--
-- SAFETY: everything is additive. It does NOT touch create_request, visits, or
-- any existing function, so nothing that works today can break. Run it inside a
-- transaction and roll back if the diagnostic below shows different names.
--
-- ⚠️ TWO IDENTIFIERS ARE ASSUMED FROM THE DOCUMENTED SCHEMA. Verify them with the
--    diagnostic block first, and if they differ, fix the two marked spots:
--      A)  visits  ->  booking_requests   foreign key column   (assumed: request_id)
--      B)  get_my_profile() returns the customer's id as column "id"
--    If get_my_profile() does NOT expose "id", tell me and paste its definition;
--    I'll swap in the correct auth->customer lookup.
-- ============================================================================


-- ---------------------------------------------------------------------------
-- DIAGNOSTIC (run this FIRST, on its own, to confirm the two assumptions).
-- Nothing here changes data. Paste the output back to me if anything looks off.
-- ---------------------------------------------------------------------------
-- select column_name, data_type from information_schema.columns
--   where table_schema='public' and table_name='visits' order by ordinal_position;
-- select column_name, data_type from information_schema.columns
--   where table_schema='public' and table_name='booking_requests' order by ordinal_position;
-- select pg_get_functiondef('public.get_my_profile'::regproc);
-- select pg_get_functiondef('public.cancel_visit'::regproc);


begin;

-- ---------------------------------------------------------------------------
-- 1. Price estimate column (safe: additive, nullable)
-- ---------------------------------------------------------------------------
alter table public.booking_requests
  add column if not exists estimated_total numeric(8,2);


-- ---------------------------------------------------------------------------
-- 2. set_request_estimate: store the customer-visible estimate once, by ref.
--    Set-once (only when currently null) so it can't be overwritten by a
--    replayed/forged call. Low-sensitivity field (an estimate staff sees).
-- ---------------------------------------------------------------------------
create or replace function public.set_request_estimate(p_ref text, p_total numeric)
returns void
language sql
security definer
set search_path = public
as $$
  update public.booking_requests
     set estimated_total = p_total
   where ref = p_ref
     and estimated_total is null;
$$;

grant execute on function public.set_request_estimate(text, numeric) to anon, authenticated;


-- ---------------------------------------------------------------------------
-- 3. get_my_requests: the signed-in customer's own requests, each with its
--    visits. Ownership is resolved through the existing get_my_profile(), so we
--    don't duplicate the auth->customer mapping.
--
--    ⚠️ A) visits FK column below is assumed to be  v.request_id
--    ⚠️ B) get_my_profile() is assumed to return the customer id as  gp.id
-- ---------------------------------------------------------------------------
create or replace function public.get_my_requests()
returns table (
  id uuid,
  ref text,
  service text,
  status text,
  created_at timestamptz,
  pet_type text,
  pet_type_other text,
  pet_weight numeric,
  comments text,
  estimated_total numeric,
  visits jsonb
)
language sql
security definer
set search_path = public
as $$
  select
    r.id, r.ref, r.service, r.status, r.created_at,
    r.pet_type, r.pet_type_other, r.pet_weight,
    r.comments, r.estimated_total,
    coalesce((
      select jsonb_agg(
               jsonb_build_object('id', v.id, 'day', v.day, 'slot', v.slot, 'status', v.status)
               order by v.day, v.slot)
        from public.visits v
       where v.request_id = r.id          -- ⚠️ A) adjust FK name if needed
    ), '[]'::jsonb) as visits
  from public.booking_requests r
  where r.customer_id = (select gp.id from public.get_my_profile() gp limit 1)  -- ⚠️ B)
  order by r.created_at desc;
$$;

grant execute on function public.get_my_requests() to authenticated;


-- ---------------------------------------------------------------------------
-- 4. cancel_my_visit: a customer cancels one of their own visits, but only
--    when it's at least 24 hours away. Server-enforced; the UI pre-check is
--    only a convenience. Times are stored as local (Central) wall-clock:
--    day (date) + slot (minutes from midnight).
--
--    ⚠️ Same two assumptions as above (v.request_id, get_my_profile().id).
-- ---------------------------------------------------------------------------
create or replace function public.cancel_my_visit(p_visit_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_customer uuid;
  v_owner    uuid;
  v_day      date;
  v_slot     int;
  v_status   text;
  v_when     timestamptz;
begin
  v_customer := (select gp.id from public.get_my_profile() gp limit 1);  -- ⚠️ B)
  if v_customer is null then
    raise exception 'not signed in';
  end if;

  select r.customer_id, v.day, v.slot, v.status
    into v_owner, v_day, v_slot, v_status
  from public.visits v
  join public.booking_requests r on r.id = v.request_id                  -- ⚠️ A)
  where v.id = p_visit_id;

  if v_owner is null then
    raise exception 'not found';
  end if;
  if v_owner <> v_customer then
    raise exception 'not your visit';
  end if;
  if v_status = 'cancelled' then
    return;  -- already cancelled, no-op
  end if;

  -- interpret stored wall-clock as America/Chicago, then compare to now()
  v_when := (v_day::timestamp + make_interval(mins => v_slot)) at time zone 'America/Chicago';
  if v_when < now() + interval '24 hours' then
    raise exception 'too late: visits can only be cancelled at least 24 hours in advance';
  end if;

  update public.visits set status = 'cancelled' where id = p_visit_id;
end;
$$;

grant execute on function public.cancel_my_visit(uuid) to authenticated;


commit;

-- ============================================================================
-- After running PART 1: reload the site. The account page (/account/) will
-- start showing bookings, cancel buttons will work, and new bookings will store
-- an estimated_total. If get_my_requests() errors, re-check assumptions A)/B).
-- ============================================================================



-- ============================================================================
-- PART 2 — CUSTOMER REVIEWS (approve-first moderation)
--
-- Adds a reviews table + RPCs so a customer who has at least one ACCEPTED
-- booking can leave one review. Reviews are 'pending' until Megan approves them
-- from the staff dashboard; only 'approved' reviews show on the public homepage.
--
-- Same assumption B) as PART 1: get_my_profile() returns the customer id as "id"
-- and display_name as "display_name" (both already used by the live site).
--
-- Staff moderation functions verify the passcode by DELEGATING to your existing
-- get_requests_full(p_passcode) — which already raises on a bad passcode — so we
-- don't re-implement the bcrypt check. If get_requests_full is named differently
-- or does NOT raise on a wrong passcode, tell me and I'll adjust the two spots
-- marked ⚠️ C).
--
-- ⚠️ D) reviews.customer_id is typed uuid to match customers.id / booking_requests
--        .customer_id. If your customer id is not uuid, change the type below.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 5. reviews table (RLS on, zero policies — access only via functions below)
-- ---------------------------------------------------------------------------
create table if not exists public.reviews (
  id           uuid primary key default gen_random_uuid(),
  customer_id  uuid not null,                              -- ⚠️ D) match customers.id type
  rating       int  not null check (rating between 1 and 5),
  body         text not null,
  display_name text,
  status       text not null default 'pending',           -- pending | approved | hidden
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- one review per customer (submitting again updates the existing one)
create unique index if not exists reviews_one_per_customer on public.reviews(customer_id);
create index if not exists reviews_status_idx on public.reviews(status, created_at desc);

alter table public.reviews enable row level security;


-- ---------------------------------------------------------------------------
-- 6. can_i_review(): true if the signed-in customer has an accepted booking
-- ---------------------------------------------------------------------------
create or replace function public.can_i_review()
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.booking_requests r
    where r.customer_id = (select gp.id from public.get_my_profile() gp limit 1)
      and r.status = 'accepted'
  );
$$;

grant execute on function public.can_i_review() to authenticated;


-- ---------------------------------------------------------------------------
-- 7. get_my_review(): the signed-in customer's own review (for the form)
-- ---------------------------------------------------------------------------
create or replace function public.get_my_review()
returns table (rating int, body text, status text, created_at timestamptz)
language sql
security definer
set search_path = public
as $$
  select rating, body, status, created_at
  from public.reviews
  where customer_id = (select gp.id from public.get_my_profile() gp limit 1);
$$;

grant execute on function public.get_my_review() to authenticated;


-- ---------------------------------------------------------------------------
-- 8. submit_review(): create/replace my review. Requires an accepted booking.
--    Always lands as 'pending' (re-moderated on edit).
-- ---------------------------------------------------------------------------
create or replace function public.submit_review(p_rating int, p_body text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_customer uuid;
  v_name     text;
begin
  v_customer := (select gp.id from public.get_my_profile() gp limit 1);
  if v_customer is null then
    raise exception 'not signed in';
  end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'rating must be between 1 and 5';
  end if;
  if p_body is null or length(trim(p_body)) < 4 then
    raise exception 'please write a few words';
  end if;
  if not exists (
    select 1 from public.booking_requests r
    where r.customer_id = v_customer and r.status = 'accepted'
  ) then
    raise exception 'reviews are for customers with a confirmed booking';
  end if;

  v_name := (select gp.display_name from public.get_my_profile() gp limit 1);

  insert into public.reviews (customer_id, rating, body, display_name, status, updated_at)
  values (v_customer, p_rating, left(trim(p_body), 1000), v_name, 'pending', now())
  on conflict (customer_id) do update
     set rating       = excluded.rating,
         body         = excluded.body,
         display_name = excluded.display_name,
         status       = 'pending',
         updated_at   = now();
end;
$$;

grant execute on function public.submit_review(int, text) to authenticated;


-- ---------------------------------------------------------------------------
-- 9. get_reviews(): PUBLIC — approved reviews for the homepage
-- ---------------------------------------------------------------------------
create or replace function public.get_reviews()
returns table (rating int, body text, display_name text, created_at timestamptz)
language sql
security definer
set search_path = public
as $$
  select rating, body,
         coalesce(nullif(trim(display_name), ''), 'A happy client') as display_name,
         created_at
  from public.reviews
  where status = 'approved'
  order by created_at desc
  limit 30;
$$;

grant execute on function public.get_reviews() to anon, authenticated;


-- ---------------------------------------------------------------------------
-- 10. get_reviews_admin(passcode): staff — every review, any status
-- ---------------------------------------------------------------------------
create or replace function public.get_reviews_admin(p_passcode text)
returns table (id uuid, rating int, body text, display_name text, status text, created_at timestamptz)
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.get_requests_full(p_passcode);   -- ⚠️ C) raises if passcode is wrong
  return query
    select r.id, r.rating, r.body, r.display_name, r.status, r.created_at
    from public.reviews r
    order by
      case r.status when 'pending' then 0 when 'approved' then 1 else 2 end,
      r.created_at desc;
end;
$$;

grant execute on function public.get_reviews_admin(text) to anon, authenticated;


-- ---------------------------------------------------------------------------
-- 11. set_review_status(passcode, id, status): staff — approve / hide a review
-- ---------------------------------------------------------------------------
create or replace function public.set_review_status(p_passcode text, p_review_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.get_requests_full(p_passcode);   -- ⚠️ C) raises if passcode is wrong
  if p_status not in ('pending','approved','hidden') then
    raise exception 'invalid status';
  end if;
  update public.reviews set status = p_status, updated_at = now() where id = p_review_id;
end;
$$;

grant execute on function public.set_review_status(text, uuid, text) to anon, authenticated;

commit;

-- ============================================================================
-- After running PART 2: eligible customers (an accepted booking) can leave a
-- review on /account/. It stays hidden until you approve it under the new
-- "Reviews" tab in the staff dashboard, then it appears on the homepage.
-- ============================================================================
