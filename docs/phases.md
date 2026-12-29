# BookEasy phases

Each phase ends with something you can try. Each follows the same steps: write the
API, build with both agents, review, fix, test together, update the build log.

| Phase | You can... | Status |
|---|---|---|
| 1. Accounts | sign up, log in, log out | Done |
| 2. Business setup | set up a practice as an owner | Done |
| 3. Browse and free slots | see services and free times as a customer | Done |
| 4. Booking | book, reschedule, cancel | Done |
| 5. Owner calendar | see the day and week, add walk-ins | Done |
| 6. Stats | see bookings, no-shows, busiest hours | Done |
| 7. Reminders | get an email before the appointment, and when the owner changes it | Done |
| 8A. Account safety | confirm your email, reset a password, log out everywhere, delete your account | Done |
| New design | use the app with Apple's Liquid Glass | Done |
| 8B. Going online | use it from anywhere, and get real emails | Next |
| 8C. Phones and rules | install it on real phones | Later |

## Phase 2: business setup
- **Owner screens:** create practice, services, staff, weekly hours, days off
- **Done when:** an owner can set all of this up and still see it after logging in
  again, and no owner can reach another owner's data

## Phase 3: browse and free slots
- **Customer screens:** find a practice, its page, choose staff or "anyone", calendar
- **Hard part:** working out free slots, including days when the clocks change
- **Done when:** the 9:00, 10:30, 10:45, 11:00 example in spec.md passes as a test
- **Decided:** customers can search all bookable practices, or type a dentist's code

## Phase 4: booking
- **Customer screens:** confirm, my appointments, reschedule, cancel
- **Hard part:** two people booking the same slot at the same moment
- **Also:** save the price with each booking; stop owners from archiving staff or
  services that have upcoming appointments
- **Done when:** two simultaneous bookings give one success and one "just taken"

## Phase 5: owner calendar
- **Owner screens:** today, week, walk-in or phone booking, completed or no-show
- **Also:** owners can cancel or move any appointment, for example before days off
- **Done when:** a customer and the owner who take the same time at the same moment give
  one booking and one "just taken"

## Phase 6: stats
- **Owner screen:** bookings, no-shows, busiest hours, for a chosen period
- **Done when:** the numbers match a count made straight from the database, and always add up

## Phase 7: reminders
- **Hard part:** never sending the same reminder twice, and none after cancelling
- **Also:** tell customers when the owner moves or cancels their appointment
- **Decided:** email first. Push or SMS can be added later; SMS usually costs money per message
- **Done when:** several servers at once send each reminder once, and a cancelled appointment
  gets none

## Phase 8A: account safety
- **Everybody:** confirm the email, reset the password, log out everywhere, delete the account
- **Hard part:** codes that cannot be guessed, and not telling strangers who has an account
- **Done when:** only confirmed addresses get appointment emails, and nothing personal is left of
  a deleted account

## New design
- **Everybody:** a cleaner, rounder look on every page
- **iPhones with iOS 26 or newer:** real Liquid Glass on the menu, buttons and pop-ups
- **Hard part:** iOS draws the glass, not Flutter, so both have to fit together
- **Done when:** every page has the new look, and older iPhones, Android and the website get the
  same look without glass

## Phase 8B: going online
- Hosting, HTTPS, backups we have practised restoring, error alerts, load test
- Choose an email service, set up our own domain with it (SPF, DKIM), and try real delivery
- Check that the read-only database setting works with the hosting company's database
- Share the "too many tries" count if there is more than one server
- Let each practice use only one database connection for saves, so one stuck practice
  cannot slow the others
- Compress large answers from the server

## Phase 8C: phones and rules
- iPhone and Android builds, tested on real phones, also with VoiceOver and TalkBack
- Privacy policy and legal check
- Share link and QR code for a practice
- Remember an unfinished booking on the phone, in case the app closes before the answer

## Later
Deposits, multiple branches, staff logins, web booking page, AI booking assistant.
