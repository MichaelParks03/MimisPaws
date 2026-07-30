# Mimi's Paws — Improvement Backlog

Generated from a full read-through of `index.html`, `signup/index.html`, `staff/login/index.html`, `README.md`, `llms.txt`, `robots.txt`, and `sitemap.xml` on 2026-07-23. Each item lists what it is, why it matters, and roughly how big a lift it is. Paste this whole file back to me (or point at specific sections) and say "do these."

Legend: **[Frontend only]** = I can do it directly, no new access needed. **[Needs Supabase access]** = requires a small SQL migration or new RPC in your Supabase project, so either grant access or be ready to run one SQL snippet I hand you.

---

## Do these first (small effort, real impact)

### 1. Rotate the staff passcode — security
Your own README says it outright: *"The current one has been written down in chats and files and should be treated as exposed."* This gates your entire operations dashboard (customer PII: names, phones, emails, home addresses). This should happen before anything else on this list, independent of me. **[Needs Supabase access — you or I update the bcrypt hash in `app_settings`.]**

### 2. Add the real photos — the site is still using placeholders
Both the hero section and the About Megan section are literally unfilled:
```html
<!-- PHOTO SLOT (hero): replace this inner content with an <img src="your-photo.jpg" ...> -->
<!-- PHOTO SLOT (about): replace with <img src="mimi-photo.jpg" alt="Mimi"> once a photo is ready. -->
```
Right now a first-time visitor sees pet photos in the gallery but never a photo of *Megan* — the person they're trusting with their house key. This is one of the highest-leverage trust signals a solo pet-care business has. **[Frontend only, once you send me the photos.]**

### 3. Add Open Graph / Twitter Card meta tags
There currently are **zero** `og:*` or `twitter:*` meta tags on the homepage. When someone texts a friend the link, or shares it in a neighborhood Facebook group (which is exactly how a business like this grows), it renders as a bare gray link with no image, title, or description. Ten minutes of work, meaningful word-of-mouth impact. **[Frontend only.]**

### 4. Fix the muted-text color contrast
`--muted: #8A7F6E` on `--cream: #FBF3E2` computes to roughly **3.56:1** contrast — it fails WCAG AA for normal text (needs 4.5:1), and this color is used everywhere: field notes, descriptions, the FAQ answers, footer links. Darkening it slightly (something like `#6E6455`) would fix accessibility and make the site easier to read in bright sunlight on a phone, which matters for a service people book on their porch. **[Frontend only.]**

### 5. Wire up real SMS/email sending
Your own README flags this: *"The `notifications_outbox` table already exists, so wiring a real sender later needs no schema change."* Right now, accepting/rejecting a request just opens a pre-filled text/email in Megan's own phone — functional, but fully manual. A Netlify Function + a provider like Resend (email) or Twilio (SMS) could send confirmations automatically. **[Needs Supabase access + a new Netlify Function + provider API key.]**

---

## Booking flow improvements

### 6. Recurring / repeat-weekly visit picker
Regular dog-walking clients (the core repeat business) currently have to manually tap every single day and time slot, up to 14 per request. A "repeat this time every Mon/Wed/Fri for the next 4 weeks" quick-select would remove real friction for your best customers. **[Frontend only — the RPC already accepts an array of visits, so this is just a smarter picker UI.]**

### 7. Customer self-serve cancel/reschedule
Right now only staff can cancel a visit (`cancel_visit` is staff-passcode gated). A signed-in customer who needs to cancel one visit from an accepted request has to text Megan directly. A "cancel this visit" button on the customer's own upcoming-visits view (new, doesn't exist yet) would save both sides a text thread. **[Needs Supabase access — a new customer-scoped RPC, e.g. `cancel_my_visit`.]**

### 8. "Book again" one-click repeat
Signed-in customers already get their pet/contact info prefilled, but they still have to click through all 4 steps every time. A "Repeat my last visit schedule" shortcut on the signup page for returning customers would turn a 2-minute flow into one click. **[Frontend only.]**

### 9. Add-to-calendar link on confirmation
The confirmation screen shows the accepted visit times as plain text. A generated `.ics` download or Google Calendar link would reduce no-shows/forgotten meet-and-greets. **[Frontend only — `.ics` can be generated client-side from the visit data already in hand.]**

### 10. Persist the computed price estimate on the request
I just added a live price estimate (base + extra pets + meds + travel fee) that's shown to the customer, but it's never sent to the backend — it only lives in the browser. Megan currently has to re-derive the total herself from the raw pet/visit data on the staff dashboard. Storing `estimated_total` on the request would let the staff dashboard just show the number. **[Needs Supabase access — one new nullable column on `booking_requests` + passing it through `create_request`.]**

---

## Staff dashboard improvements

### 11. Calendar/schedule view, not just a list
The dashboard is a flat list of request cards grouped by status (Pending/Accepted/Rejected/All/Customers). There's no day-by-day or week view of *what visits are actually happening when*. For someone doing the walks herself, "what does my Tuesday look like" is probably the single most common question, and today it requires scanning every accepted card's visit list. **[Frontend only — same data, new view.]**

### 12. Surface urgency — sort/badge by nearest visit date
Pending requests aren't sorted by how soon the requested visit is. A request for "tomorrow at 8am" and one for "in three weeks" look identical in the list. Sorting pending-by-soonest (or badging same-day/next-day requests) would help Megan triage. **[Frontend only.]**

### 13. CSV export
No way to get customer or request data out of the dashboard for backup, taxes, or mail-merge. A simple "export visible list as CSV" button is a small, self-contained add. **[Frontend only.]**

---

## Trust & conversion

### 14. Real reviews
The reviews section is explicitly a placeholder right now:
```html
<!-- REVIEW CARDS: once real reviews exist, add .review-card items here (or via JS) and remove reviews-empty -->
```
If Megan has any texts/DMs with compliments, even 2-3 real quotes with a first name would outperform the empty state. If there's a Google Business Profile, linking to it (or embedding a review widget) is also worth it. **[Frontend only, once you send me quotes/links.]**

---

## Nice-to-haves (lower priority, still worth knowing about)

- **Apple touch icon / web manifest** — there's a data-URI SVG favicon but no `apple-touch-icon` or manifest, so "Add to Home Screen" on a customer's phone won't look polished.
- **Image formats** — the 7 gallery photos total ~1.1MB (not bad, but not optimized). Serving WebP with a JPG fallback via `<picture>` would shave meaningful load time on mobile data.
- **JSON-LD pricing sync** — the structured-data block hardcodes `"price": "25.00"` for both paid services; if pricing ever changes, this and the visible `#pricing` section both need manual updates. Not urgent, just a "don't forget both places" note.

---

## What I already shipped tonight (context, not a to-do)

- Booking page now shows a live price breakdown (base + extra pets + meds + travel fee) at each step of the flow.
- Booking page and homepage Meet & Greet form both support selecting multiple animals with per-type quantities (e.g. 2 dogs + 1 cat in one request).
- The "beyond 10 miles from Aledo" travel fee is now actually computed — the customer's address is geocoded client-side (OpenStreetMap Nominatim, free, no API key) and compared against the Aledo post office (412 Old Annetta Rd) using straight-line distance, debounced as they type. Verified against real addresses (0.17 mi for a nearby address, 16.3 mi for downtown Fort Worth — correctly triggers the fee past 10 mi).
