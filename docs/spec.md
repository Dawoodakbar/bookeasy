# BookEasy version 1

For dentists only, with one business per owner.

## Customer screens
1. Sign up and log in
2. Business page: services, prices, durations
3. Choose a staff member, or "anyone available"
4. Calendar with free slots
5. Confirm booking
6. My appointments, with reschedule and cancel

## Owner screens
1. Today's schedule
2. Week calendar, filtered by staff member
3. Add a walk-in or phone booking
4. Manage services, staff, working hours and days off
5. Stats: bookings, no-shows, busiest hours

## Free slots
1. Take the staff member's working hours for that day, in the business's timezone.
2. Remove time off and appointments that are not cancelled.
3. Try start times every 15 minutes, counted from the start of the working period.
4. Keep starts where the full service fits. Drop starts in the past.

Example: working 9:00 to 12:00, booked 10:00 to 10:30, 60-minute service.
Free starts: 9:00, 10:30, 10:45, 11:00.

"Anyone available" merges the slots of all staff who offer the service. The
backend picks a free staff member when the booking is made.

## Finding a practice
Customers search by name or address, or type the 6-character code their dentist gave
them. Only practices that can really be booked are shown. Owners see their code, and
what is missing if customers cannot find them yet. Slots open 90 days ahead.

## Rules
- The database blocks double bookings. The API returns 409, and the app shows
  "That slot was just taken" and refreshes the list.
- Every booking is also checked against working hours, time off, and whether
  the staff member offers the service.
- Customers can cancel or reschedule up to 24 hours before the start. They can still
  book closer than that, and the app warns them first that it cannot be changed.
- The price and length are saved with each booking. If either changes just before
  confirming, the customer must see the new one first.
- A customer can have 10 upcoming appointments at most. They may overlap, so a parent can
  book for the family.
- A staff member or service with upcoming appointments cannot be removed. New days off or
  hours do not cancel existing appointments; the app warns the owner about days off.
- Reminders go out by email, 24 hours and 2 hours before. Never twice, and never after
  cancelling. Guests have no email address, so they get none.
- Customers get an email when the owner moves or cancels their appointment.
- Only confirmed email addresses get emails about appointments. The app asks customers to
  confirm, and owners see who has not.
- A forgotten password is replaced with a code from an email. That logs out all devices.
- Everybody can log out everywhere, and delete their account when nothing is coming up. Names
  and emails are then erased; the other side keeps its appointments without them.
- Owners can only access their own business's data. Customers can only access
  their own appointments.
- Days off are whole days in version 1.
- Walk-ins have no customer account: they need a guest name; phone is optional.

- Owners can cancel or reschedule at any time. They see the customer's name and email, and
  whether the email about the change was sent. They must contact guests themselves.
- Owners can add someone from up to 15 minutes ago, for a person at the desk.
- Completed or no-show can be set once the appointment has started, and undone.
- Stats leave cancelled appointments out of the bookings and show them apart. The share of
  no-shows is only of visits that were marked completed or no-show.

## Later
Share link and QR code (needs a website address, Phase 8), deposits, multiple branches, web booking page, AI booking assistant.
