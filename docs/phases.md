# BookEasy phases

Each phase ends with something you can try. Each follows the same steps: write the
API, build with both agents, review, fix, test together, update the build log.

| Phase | You can... | Status |
|---|---|---|
| 1. Accounts | sign up, log in, log out | Done |
| 2. Business setup | set up a practice as an owner | Done |
| 3. Browse and free slots | see services and free times as a customer | Next |
| 4. Booking | book, reschedule, cancel | |
| 5. Owner calendar | see the day and week, add walk-ins | |
| 6. Stats | see bookings, no-shows, busiest hours | |
| 7. Reminders | get a message before the appointment | |
| 8. Ready for real users | use it safely on phones and online | |

## Phase 2: business setup
- **Owner screens:** create practice, services, staff, weekly hours, days off
- **Done when:** an owner can set all of this up and still see it after logging in
  again, and no owner can reach another owner's data

## Phase 3: browse and free slots
- **Customer screens:** find a practice, its page, choose staff or "anyone", calendar
- **Hard part:** working out free slots, including days when the clocks change
- **Done when:** the 9:00, 10:30, 10:45, 11:00 example in spec.md passes as a test
- **To decide:** do customers search all practices, or open one with a link or code?

## Phase 4: booking
- **Customer screens:** confirm, my appointments, reschedule, cancel
- **Hard part:** two people booking the same slot at the same moment
- **Also:** save the price with each booking; stop owners from archiving staff or
  services that have upcoming appointments
- **Done when:** two simultaneous bookings give one success and one "just taken"

## Phase 5: owner calendar
- **Owner screens:** today, week, walk-in or phone booking, completed or no-show

## Phase 6: stats
- **Owner screen:** bookings, no-shows, busiest hours, for a chosen period

## Phase 7: reminders
- **Hard part:** never sending the same reminder twice, and none after cancelling
- **To decide:** email, push or SMS. SMS usually costs money per message

## Phase 8: ready for real users
- Password reset, confirm email, log out everywhere, delete my account
- iPhone and Android builds, tested on real phones
- Hosting, HTTPS, backups we have practised restoring, error alerts, load test
- Privacy policy and legal check

## Later
Deposits, multiple branches, staff logins, web booking page, AI booking assistant.
