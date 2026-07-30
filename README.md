# Mimi's Paws (v3)

Dog walking and pet visit booking site. Static frontend on Netlify, Supabase backend, no build step. Deploy by dragging this folder into Netlify.

## Folder layout

```
index.html              Landing page with the homepage Meet and Greet form
signup/index.html       Customer booking app with accounts
staff/login/index.html  Staff dashboard (unlisted, noindex, reachable only by typing the URL)
```

## What v3 is

Every service is 30 minutes. Customers request one or many 30 minute slots across one or many days in a single submission. Megan accepts or rejects the request as a whole and can cancel individual visits afterward. Nothing is charged online.

### Customer accounts (Supabase Auth)
1. Customers sign in with a username. Behind the scenes a lookup function maps the username to the account email and Supabase Auth handles the session. The lookup returns a realistic fake address for unknown usernames, so the login form cannot be used to fish for which usernames exist.
2. Sessions persist on the device. Coming back on the same browser lands you signed in.
3. Signup requires a real email. Username is unique, case insensitive, enforced by a database index.
4. Accounts are optional. Guests can book anything, and after booking they see a popup promoting an account. Signed in customers get their name, contact, and pet details prefilled from their most recent request.
5. Staff login is completely separate (bcrypt passcode, not Supabase Auth).

### Meet and Greet
1. Third service alongside Pet Walking and Pet Visit. Single 30 minute slot.
2. The homepage has an embedded Meet and Greet form, so a brand new visitor can request one without finding the booking page.
3. When someone who has not completed a meet and greet picks a paid service, an inline note explains a meet and greet comes first, with a button to switch. It never blocks. They can continue anyway.
4. Staff can mark a customer's meet and greet complete on the Customers tab, which stops the note for that customer. Guests have no account to flag, so guests always see the note.

### Staff dashboard (/staff/login/)
1. Moved from the booking page footer to the unlisted path. No link anywhere on the public site. noindex meta tag.
2. Pending / Accepted / Rejected / All / Customers / Days off tabs, metrics, search.
3. Lists show 10 rows with a Show more and Hide toggle.
4. Accept or Reject opens a ready to send confirmation in the owner's own SMS or email app addressed to whatever contact the customer typed. Automated sending stays pending on the slightlytrashy.com sending domain. The notifications_outbox table already exists, so wiring a real sender later needs no schema change.
5. Pet weight displays without trailing zeros (12.500 shows as 12.5).
6. Schedule tab: a month calendar. Tapping a day opens an editor with a "take the whole day off" button and every 30 minute slot as a toggle. Busy (blocked) slots vanish from customer booking through get_taken_slots, booked slots show green and read only (cancel those from the request card). Off days show red on the calendar, days with busy times show gold. create_request rejects off days ('day unavailable') and blocked slots ('slot unavailable') server side, so a stale browser tab cannot book them.

### Customer account settings
Signed in customers get a "My account" link in the booking page header. They can change their display name, contact email, and phone (update_my_profile, which also keeps the legacy contact column in sync), and set a new password through Supabase Auth (no email round trip needed). The username and the hidden auth email never change.

Changing the password requires the current password. Supabase Auth has no "is this my password" call, so the form re-runs `signInWithPassword` against the hidden auth email (read off the live session, not the editable contact email) and only calls `updateUser` once that succeeds. A wrong current password leaves the existing session untouched, so a failed attempt cannot sign the customer out.

### Travel fee distance calculator
The booking page geocodes the street plus city through the free US Census geocoder (no API key, browser side only) and measures straight line miles from the Aledo post office (32.6957, -97.6022). Beyond 10 miles the price estimate adds the $5 travel fee per visit; within 10 miles it shows the distance at $0 and says the address is inside the service area. While the lookup is in flight the breakdown shows a "checking distance" line. If the lookup fails or the address does not match, the estimate falls back to the "may apply" wording, so pricing never blocks on the geocoder.

The geocoder sends no `Access-Control-Allow-Origin` header, so a plain `fetch()` is blocked by the browser and the fee silently never appeared. It does support JSONP, so the lookup goes through an injected script tag with a `callback` parameter, which CORS does not apply to. Do not switch this back to `fetch`. There is no CSP header on the site, so the third party script tag loads; adding one later means allowing `geocoding.geo.census.gov` in `script-src`.

## Backend

Supabase project vzigvpfyzztumwhniwmo. Migrations applied: mimispaws_v2_multivisit, mimispaws_v3_accounts_meetgreet, mimispaws_v4_days_off_user_settings, mimispaws_v5_blocked_slots.

Tables: booking_requests (now with customer_id and numeric(6,3) pet_weight), visits (one row per day and slot, unique partial index is the one booking per slot lock), customers, notifications_outbox, app_settings, auth_attempts, booking_throttle, days_off (one row per day Megan is off), blocked_slots (one row per 30 minute time Megan is busy).

Security pattern: RLS on every table with zero policies, all access through SECURITY DEFINER functions, staff passcode compared with bcrypt, 8 failed passcode attempts in 15 minutes locks the IP, 6 booking writes per IP per hour, 60 username lookups per IP per 15 minutes. pgcrypto lives in the extensions schema, so any function calling crypt() sets search_path to public, extensions.

Functions: get_taken_slots, create_request, get_requests_full, accept_request, reject_request, cancel_visit, delete_request, lookup_login, register_customer, get_my_profile, get_my_latest_intake, get_customers, set_meet_greet, get_days_off, set_day_off, update_my_profile, get_blocked_slots, set_slot_block (get_taken_slots also unions in blocked slots), plus internal helpers.

## Before real launch
1. Rotate the staff passcode. The current one has been written down in chats and files and should be treated as exposed.
2. Password reset emails still do not work until a real SMTP sender is connected on slightlytrashy.com. Signup itself no longer depends on email: a database trigger auto confirms every new account, so the "Confirm email" project setting no longer matters either way.
3. The Supabase free tier pauses projects after 7 days without traffic. A live business site should be on the Pro plan so the database never sleeps.
4. Point mimispaws.com at the Netlify site (DNS steps are in the project chat).
