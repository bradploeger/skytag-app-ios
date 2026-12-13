# SkyTag Privacy Policy (draft)

*Draft for review. This isn't legal advice; have it checked before publishing.*

Last updated: [date]

SkyTag is published by Arkturis. It identifies aircraft overhead using public ADS-B data. It is
designed to work without collecting, storing or tracking information about you.

## What the app uses

**Your location.** The app uses your phone's location to work out where aircraft are relative to you.
Your exact location stays on your phone, is held only in memory while the app is open, and is never
saved or sent anywhere.

To fetch nearby aircraft, the app sends a rough area to our traffic service, the Arkturis aircraft
position forecaster: your location rounded to 0.1 degree (an area about 11 km across). This rough area
is used only to answer that request and is not stored or logged. To decide where to fetch fresh data,
the service counts which of 21 broad regions (each about 500 nautical miles across) SkyTag users have
viewed in the last 15 minutes. That count records only the region and the time.

**App code.** Each request carries a time-based code (TOTP) that proves it comes from SkyTag. The code
changes every 30 seconds and is the same for every copy of the app at that moment, so it can't
identify you or your phone. The service only checks it and never stores or logs it.

**Camera.** The camera image is shown on your screen behind the aircraft labels. It is never recorded,
saved, analysed or sent anywhere.

**Motion sensors.** The compass and motion sensors tell the app which way your phone is pointing.
These readings stay on your phone and are not saved. iOS uses your location on the phone to refer the
compass to true north; that happens inside iOS and nothing is sent by SkyTag.

## What we don't collect

No account, name, email, contacts, photos, advertising ID, device identifiers or usage history. The app
contains no analytics, advertising, crash-reporting or tracking software.

**Settings.** The only thing the app saves is your display settings (range, colours, display skin,
ground traffic, sun and moon options) and compass calibration, in one small file in the app's private
storage on your iPhone. It is never sent anywhere, is marked to be left out of iCloud and computer
backups, and is deleted when you delete the app. "Reset all settings" in Setup clears it.

## Who handles the request

Traffic requests go over an encrypted connection to our service, which runs on our own server. Like
any internet service, it receives your IP address to deliver the response; it doesn't store or log it.

The service builds its picture of air traffic from several public sources, including the ADS-B network
adsb.lol, and answers your request from that. Your request, your rough area and your IP address are not
passed on to any of those sources.

If you tap "Track on globe.adsb.lol", that website opens in your browser under its own privacy policy.
The link contains only the aircraft's identifier, not your location.

## Children

The app doesn't collect personal information from anyone, including children.

## Changes and contact

We'll post any changes here. Questions: [contact email].
