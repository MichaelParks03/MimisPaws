# Mimi's Paws

Booking platform for a real pet care business, live at https://mimispaws.com.
Static frontend on Netlify, PostgreSQL on Supabase, no build step and no app
server: every read and write goes through SECURITY DEFINER database functions.

## Layout

    index.html              Landing page: pricing, gallery, Meet and Greet form
    signup/index.html       Booking app: multi day visits, customer accounts
    staff/login/index.html  Owner dashboard: requests, schedule, gallery, bio

## Setup

There is nothing to build or install. Deploy by dragging this folder into
Netlify, or serve it with any static file server. The pages talk to the
production Supabase project with a publishable key that is safe to expose:
row level security is enabled on every table with zero policies, so the key
can only call the database functions.

## Demo

1. Open https://mimispaws.com and choose `Pet Walking`.
2. Add a pet, then enter a name, email, phone, street, and city.
3. Pick 3 days, choose `2` visits a day and `Mid day`.
   Expected: the summary shows 6 visits and the price shows $150.
4. Send it. Expected: a confirmation with a reference like `MP1234`.
5. Open `/staff/login/` and unlock. Expected: the request shows each day
   grouped as 2 visits with the time left to the owner, and Accept opens a
   ready to send text message to the customer.

## Verification

1. Book the same exact Meet and Greet slot from two browsers. Expected: the
   second one is rejected with `slot taken`, enforced by a unique partial
   index, not by JavaScript.
2. Enter `<script>alert(1)</script>` as the owner bio in the staff Bio tab.
   Expected: it renders on the homepage as plain text.
3. Fail the staff passcode 8 times. Expected: that device is locked out for
   15 minutes (bcrypt check with per IP lockout).