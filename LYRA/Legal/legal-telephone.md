# Telephone Communication and Consent

> **Draft for review.** Written to describe how LYRA actually works. It has not been reviewed by a lawyer and is not a statement of legal compliance.

_Last updated: 13 December 2026 · Maintainer: Yash Gandhi_

**Status:** the telephone line is built but not connected to a carrier yet.

## Who LYRA calls
Only the one number you approve in Settings → Calls on your Mac: your own. LYRA refuses emergency, service and star codes and any other number.

## Consent
You give consent by turning on calls from LYRA and choosing which events may ring you. You can withdraw it at any time: turn the setting off, or say "stop calling me" during a call. LYRA confirms and stops.

## Limits
Quiet hours, a daily limit, no repeat calls about the same thing, and no call back after you decline. If a call isn't answered, LYRA sends a notification instead and does not leave personal details on voicemail.

## Calls to LYRA
Anyone can dial LYRA's number, but LYRA shares nothing personal until the caller says your passphrase. Caller ID alone is never trusted. Five wrong attempts in an hour pause checks for an hour.

## Recording
Calls are not recorded. Speech is turned into text on your Mac for the conversation and not kept.

## Encryption
Between your Mac and the carrier, calls use TLS and SRTP encryption. The ordinary phone network beyond the carrier is not encrypted, so LYRA's calls are not end-to-end encrypted.

## Costs
A carrier charges for the number and minutes. LYRA shows limits and never calls numbers other than yours, but carrier charges are yours.
