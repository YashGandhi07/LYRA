"""Sends one of each LYRA email to your own Gmail (the address saved by set-email.sh), marked [Preview], so you can
check how they look in Apple Mail. The codes in them are examples and don't work. The app password is read from the
Keychain on stdin; it is never printed.
    .venv/bin/python scripts/send-preview-emails.py "First name"   (the name is optional)"""
import smtplib
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from app import emails  # noqa: E402

user = (Path(__file__).resolve().parents[1] / ".devdata" / "smtp-user").read_text().strip()
pw = subprocess.run(["security", "find-generic-password", "-s", "lyra-dev-smtp", "-a", user, "-w"],
                    capture_output=True, text=True, check=True).stdout.strip()
name = sys.argv[1] if len(sys.argv) > 1 else None
mails = [emails.code_email("verify_email", "482913", 10, name), emails.welcome_email(name),
         emails.code_email("login", "730164", 10, name), emails.code_email("reset_password", "915827", 10, name),
         emails.alert_email("new_sign_in", name, "iPhone"), emails.alert_email("password_changed", name),
         emails.alert_email("mfa_enabled", name), emails.alert_email("account_deleted", name)]
with smtplib.SMTP("smtp.gmail.com", 587, timeout=20) as s:
    s.starttls(); s.login(user, pw)
    for m in mails:
        m.subject = f"[Preview] {m.subject}"
        s.send_message(emails.build(m, f"LYRA <{user}>", user))
        print("sent:", m.subject)
