# Community Library --- Implementation Notes

**Assignment:** Full Stack Development Internship --- Final Round\
**Project folder:** `R1_Racing_Assignment`\
**Repository:** https://github.com/KushaalYadav/X1_Racing_Assignment\
**Live URL:** https://x1-race-llp-assignment.vercel.app/\
**Live Edge Function:** https://ufhabqzzkjmrwcnbqrso.supabase.co/functions/v1/popular-books\
**Supabase project:** `https://ufhabqzzkjmrwcnbqrso.supabase.co`\
**Supabase anon/publishable key:** `sb_publishable_QkRAmxxvVl16MxHu7HzVvQ_1bEFOla6`

## 1. Part 1 --- Fixing and deploying the database

I started with the supplied broken migration and kept its original
structure and verification block rather than replacing it with a newly
designed schema.

I found and corrected three issues:

1.  **Incorrect column name:** The loans table definition used `ratng`,
    while its constraint referred to `rating`. PostgreSQL therefore
    failed with error `42703` because the referenced column did not
    exist. I corrected the column name to `rating` so the column and its
    check constraint agree.
2.  **Table creation order:** The migration attempted to create a table
    with a foreign key before the referenced table was available. I
    reordered the relevant creation blocks so that `books` is created
    before `loans`, allowing the foreign-key dependency to resolve.
3.  **Silent Row Level Security (RLS) issue:** The migration enabled
    RLS, but the public catalogue did not have a policy allowing
    visitors to read books. The SQL migration could complete without
    reporting this as an error, while an anonymous REST request returned
    an empty catalogue. I added a `SELECT` policy on `books` for the
    `anon` and `authenticated` roles, using `USING (true)`, so the
    catalogue can be read publicly.

I verified the database from outside the SQL Editor using the Supabase
REST API and the publishable key. The books endpoint returned the eight
seeded book records. Anonymous reads of `members` and `loans` returned
empty arrays, consistent with those tables not being publicly readable.

I also attempted an anonymous `POST` to the books endpoint. The request
was rejected with `401 Unauthorized`. This confirms that the test
request was not accepted; by itself, the HTTP status does not isolate
RLS as the only possible cause, so I have not treated it as stronger
proof than it is.

**RLS design observation:** The existing `members_own_row` policy
compares `auth.uid()` with `members.id`. However, `members.id` is
generated independently with `gen_random_uuid()`. Unless the application
explicitly links a member row to the corresponding Supabase Auth user
UUID, those values will not match. I identified this identity-mapping
limitation and preserved the supplied policy model rather than silently
redesigning the authentication/member relationship.

## 2. Part 2 --- Reservations migration

I added `migration_002.sql` to introduce reservations while keeping the
existing `members`, `books`, and `loans` tables as the foundation.

The `reservations` table includes: - A generated UUID primary key. -
Foreign keys to `members` and `books`. - A status with the allowed
values `waiting`, `notified`, `fulfilled`, and `cancelled`. -
Reservation, notification, and closure timestamps.

I used a **partial unique index** on `(member_id, book_id)` for
reservations whose status is `waiting` or `notified`. This prevents a
member from holding two simultaneously open reservations for the same
book, while allowing a later reservation after an earlier one has been
closed or cancelled.

I added a database trigger that checks book availability before
accepting a reservation. A member should reserve a book only when all
its copies are currently on loan. I also added a loan-return trigger:
when a loan changes from outstanding to returned, the oldest waiting
reservation for that book is moved to `notified` and receives a
notification timestamp.

RLS is enabled on `reservations`, with policies intended to let members
read their own reservations, create their own waiting reservations, and
update their own reservations within the permitted cancellation flow.
The migration also includes indexes to support the reservation lookups.

The Part 2 verification script checks the table, RLS and policies,
rejection of a reservation when a copy is available, prevention of
duplicate open reservations, and notification after a loan is returned.
The screenshot-friendly verification run displays the results as rows so
the checks can be reviewed easily.

## 3. Part 3 --- `popular-books` Edge Function

I created and deployed a Supabase Edge Function named `popular-books`.

It: - Accepts `GET` requests and handles CORS preflight `OPTIONS`
requests. - Queries the books and their related loan counts. - Returns
the three books with the highest borrow counts, including `title`,
`author`, and `borrow_count`, ordered from highest to lowest. - Returns
a JSON error response for unsupported methods or query/runtime failures
rather than exposing an unhandled crash.

The function uses the Supabase service-role credential through the
server-side environment. That credential is not embedded in the browser
code or intended for submission. The deployed endpoint was opened and
tested, and it returned a JSON array containing three books.

**Live endpoint:**\
`https://ufhabqzzkjmrwcnbqrso.supabase.co/functions/v1/popular-books`

## 4. Part 4 --- Frontend

I created a single `index.html` frontend for the library. It reads the
full catalogue directly from the Supabase project and reads the
popular-books section from the deployed Edge Function. The page is
designed to present both data sources together and provide a usable
catalogue experience.

The assignment specifically asks for a standalone HTML file that opens
by double-clicking, without a build step, framework, or development
server. The submitted `index.html` should therefore remain
self-contained and should be checked once more by opening it directly
from the file system before packaging. A hosted preview is useful, but
does not replace this requirement.

## 5. Verification evidence

The screenshot set has been prepared for the requested implementation
evidence:

-   `part1-verification.png` --- visible PASS results for the three Part
    1 checks.
-   `part2-verification.png` --- visible PASS results for the six Part 2
    checks.
-   `part3-function-json.png` --- live Edge Function response showing
    the returned JSON.
-   `part4-frontend-live.png` --- frontend with the catalogue and
    popular-books data visible.

The assignment explicitly asks for the three Part 1 PASS lines and a
page showing data. The additional Part 2 and Edge Function screenshots
make the implementation easier to review.

## 6. Remaining checks and limitations

The core database, reservation migration, Edge Function, and frontend
have been implemented. Before submission, I will do a final clean-room
check:

1.  Open `index.html` directly by double-clicking it and confirm both
    data sections populate.
2.  Confirm the screenshots are readable and correspond to the final
    code and deployed project.
3.  Confirm the repository contains the fixed `migration.sql`,
    `migration_002.sql`, `index.html`, this `notes.md`, and
    `supabase/functions/popular-books/index.ts`.
4.  Confirm no database password, service-role/secret key, access token,
    or local environment file is included in the repository or ZIP.

The member-to-auth-user UUID mapping described in Part 1 remains a known
integration limitation. A complete production authentication flow would
need to establish and enforce that mapping explicitly. The assignment's
requested database and data-fetching flows have been implemented, but I
have not claimed that a full member sign-in/borrowing workflow was built
where it was not part of the delivered frontend.

## 7. Security note

Only the Supabase project URL and publishable/anon key belong in a
public browser client or the submission. The database password and any
secret/service-role key must remain private and must not be committed,
placed in `index.html`, or included in the ZIP. If a database password
or secret key has been exposed in a chat, screenshot, repository, or
other shared location, rotate it in Supabase before submission.
