# Community Library — Engineering & Architecture Notes

**Project:** R1_Racing_Assignment (Community Library)  
**Stack:** Supabase (PostgreSQL, Row Level Security, Deno Edge Functions) · Vanilla HTML/CSS/JS  

---

## 1. Part 1: Database Fixes & Verification

### Issues Identified & Resolved
1. **Table Creation Order (`loans` before `books`)**
   - **Problem:** `loans` referenced `books(id)` before the `books` table was created, causing the initial migration to fail.
   - **Fix:** Reordered the schema so `books` is created prior to `loans`.

2. **Misspelled `rating` Column (`ERROR: 42703`)**
   - **Problem:** Running the migration produced:
     ```text
     ERROR: 42703: column "rating" does not exist
     LINE 45: check (rating between 1 and 5)
     HINT: Perhaps you meant to reference the column "loans.ratng".
     ```
   - **Fix:** Corrected `ratng` to `rating` in the `loans` table definition.

3. **Missing Public Read Policy on `books` (Silent Security Bug)**
   - **Problem:** Row Level Security (RLS) was enabled on `books`, but no `SELECT` policy existed for `anon` or `authenticated` visitors.
   - **Fix:** Added `books_public_read` (`for select to anon, authenticated using (true)`), while keeping `members` and `loans` private.

### The Hardest Problem to Spot
The missing `SELECT` policy on `books` was the hardest issue to detect because it **fails silently**. Unlike syntax or foreign-key errors, enabling RLS without a policy executes cleanly in SQL, yet every public API request returns an empty array `[]` instead of the catalogue.

### Live RLS & Privacy Verification (Using Publishable Key Only)
All checks were executed against the live Supabase REST API using only the public `apikey` to simulate a real browser visitor:
- **Public Catalogue (`GET /rest/v1/books?select=*`):** Returned `HTTP 200` with all 8 seeded books.
- **Members Privacy (`GET /rest/v1/members?select=*`):** Returned `[]` (blocked by RLS).
- **Loans Privacy (`GET /rest/v1/loans?select=*`):** Returned `[]` (blocked by RLS).
- **Write Protection (`POST /rest/v1/books`):** Returned `(401) Unauthorized` (anonymous inserts blocked).

### Additional Observation: `members_own_row` Policy
The `members_own_row` policy compares `auth.uid() = members.id`. Because `members.id` is generated independently via `gen_random_uuid()` rather than matching `auth.uid()`, an authenticated user would not be able to read their own `members` row unless those IDs are explicitly linked. This was noted during review and intentionally left unchanged per the assignment scope.

---

## 2. Part 2: Reservations System (`migration_002.sql`)

All reservation rules are enforced directly at the database layer rather than relying on frontend checks:
- **Schema (`reservations`):** Links `member_id` and `book_id` (`on delete cascade`), tracks `status` (`waiting`, `notified`, `fulfilled`, `cancelled`), and records `reserved_at`, `notified_at`, and `closed_at`.
- **Duplicate Prevention:** A unique partial index (`uq_reservations_one_open`) on `(member_id, book_id) where status in ('waiting', 'notified')` prevents multiple open reservations for the same book while preserving historical rows.
- **Availability Enforcement:** A `BEFORE INSERT` trigger (`enforce_book_unavailable`) runs with `security definer` so it can count all active loans across members and reject reservations when a free copy is available.
- **Automatic Notification:** An `AFTER UPDATE` trigger (`notify_next_reservation`) detects when `returned_on` transitions from `NULL` to a date and promotes the oldest `waiting` reservation (`order by reserved_at limit 1 for update skip locked`) to `notified`.
- **Row Level Security:** Members can only read their own reservations, insert new ones with `status = 'waiting'`, and cancel their own (`status = 'cancelled'`). Deletes are disallowed to preserve audit history.

---

## 3. Part 3: Edge Function (`popular-books`)

- **Endpoint:** `https://ufhabqzzkjmrwcnbqrso.supabase.co/functions/v1/popular-books`
- **Behaviour:** Handles `OPTIONS` preflight CORS requests, rejects non-`GET` methods with `HTTP 405`, and uses `Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")` server-side to aggregate loan counts and return the top 3 books (`title`, `author`, `borrow_count`) ordered by `borrow_count` descending with a deterministic `title` tie-breaker.
- **Live Verification:** `GET` returned `HTTP 200` with the top 3 borrowed books (`The Guide` — 3, `The White Tiger` — 2, `Train to Pakistan` — 2); `POST` returned `HTTP 405`.

---

## 4. Part 4: Frontend (`index.html`)

- Built as a single, zero-build `index.html` using the Supabase JS v2 CDN.
- Fetches the public `books` catalogue and `popular-books` Edge Function independently, with live search (title/author), sorting by real database columns, HTML-escaped rendering, loading skeletons, empty states, and retryable error handling.

---

## 5. Unfinished or Unresolved Items & Limitations

- **File naming:** The repository contains `migration_broken.sql` and `migration_fixed.sql` rather than a single `migration.sql`.
- **Frontend scope:** `index.html` provides the public catalogue, search, sorting, and popular books view, but does not include member login, borrowing, or reservation actions.
- **Verification scope:** The `popular-books` Edge Function and public `books` / `members` / `loans` REST endpoints were verified live, while `migration_002.sql` was verified by static review and its embedded SQL verification block.

---

## 6. Project Links, Keys & How to Run

- **Supabase Project URL:** `https://ufhabqzzkjmrwcnbqrso.supabase.co`
- **Supabase Publishable (Anon) Key:** `sb_publishable_QkRAmxxvVl16MxHu7HzVvQ_1bEFOla6` *(safe for frontend use; database password and `service_role` key are kept server-side only)*
- **Live Edge Function:** `https://ufhabqzzkjmrwcnbqrso.supabase.co/functions/v1/popular-books`

### Run & Test Locally
```powershell
python -m http.server 8080
```
Open `http://localhost:8080/index.html` in a browser, or test the Edge Function directly:
```powershell
curl.exe "https://ufhabqzzkjmrwcnbqrso.supabase.co/functions/v1/popular-books"
```
