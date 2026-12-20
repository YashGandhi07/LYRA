"""LYRA's emails, in the app's own design: warm ivory, charcoal, champagne, the four-point star and the spaced
wordmark, serif headings. Table layout with inline styles for Apple Mail, Gmail and Outlook; a dark-mode palette for
clients that support it; a plain-text part for everything. The star is attached inline (cid:lyra-star)."""
from dataclasses import dataclass
from email.message import EmailMessage
from email.utils import formatdate, make_msgid, parseaddr
from datetime import datetime
from html import escape
from pathlib import Path

STAR = (Path(__file__).parent / "assets" / "star.png").read_bytes()

IVORY, PAPER, INK, MUTED, RULE, CHAMPAGNE = "#F7EDE2", "#FBF6F0", "#1F1E1B", "#76736F", "#E4DED6", "#7A6448"
SERIF = "'New York','Iowan Old Style',Georgia,'Times New Roman',serif"
SANS = "-apple-system,BlinkMacSystemFont,'Helvetica Neue',Helvetica,Arial,sans-serif"


@dataclass
class Email:
    subject: str
    text: str
    html: str


def _hello(name: str | None) -> str:
    return f"Hello {name.split()[0]}," if name and name.strip() else "Hello,"


def _code_block(code: str) -> str:
    spaced = "&nbsp;".join(escape(code))
    return (f'<tr><td style="padding:8px 0 26px;"><div style="font-family:{SERIF};font-size:38px;letter-spacing:6px;'
            f'color:{INK};" class="ink">{spaced}</div></td></tr>')


def _layout(preheader: str, heading: str, body_html: str, footer: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark"><meta name="supported-color-schemes" content="light dark">
<title>{escape(heading)}</title>
<style>
  body {{ margin:0; padding:0; }}
  a {{ color:{CHAMPAGNE}; }}
  @media (prefers-color-scheme: dark) {{
    .bg {{ background:#101210 !important; }} .card {{ background:#191A18 !important; border-color:#262725 !important; }}
    .ink {{ color:#F3F0EA !important; }} .muted {{ color:#A19E98 !important; }} .rule {{ border-color:#262725 !important; }}
    .accent {{ color:#B8A283 !important; }}
  }}
  @media (max-width:600px) {{ .card {{ padding:32px 24px !important; }} .h1 {{ font-size:28px !important; }} }}
</style></head>
<body class="bg" style="margin:0;padding:0;background:{IVORY};">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;">{escape(preheader)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="bg" style="background:{IVORY};">
<tr><td align="center" style="padding:40px 16px;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;">
    <tr><td align="center" style="padding:0 0 28px;">
      <table role="presentation" cellpadding="0" cellspacing="0"><tr>
        <td style="padding-right:12px;vertical-align:middle;"><img src="cid:lyra-star" width="18" height="20" alt="" style="display:block;border:0;"></td>
        <td style="vertical-align:middle;font-family:{SERIF};font-size:17px;letter-spacing:7px;color:{INK};" class="ink">LYRA</td>
      </tr></table>
    </td></tr>
    <tr><td class="card" style="background:{PAPER};border:1px solid {RULE};border-radius:14px;padding:44px 44px 36px;">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0">
        <tr><td class="h1 ink" style="font-family:{SERIF};font-size:32px;line-height:1.2;color:{INK};padding:0 0 18px;">{escape(heading)}</td></tr>
        {body_html}
      </table>
    </td></tr>
    <tr><td class="muted" style="font-family:{SANS};font-size:12px;line-height:1.6;color:{MUTED};padding:22px 8px 0;text-align:center;">
      {footer}<br>LYRA · Your day, in harmony.
    </td></tr>
  </table>
</td></tr></table>
</body></html>"""


def _p(text: str, muted: bool = False, pad: str = "0 0 16px") -> str:
    color, cls = (MUTED, "muted") if muted else (INK, "ink")
    return f'<tr><td class="{cls}" style="font-family:{SANS};font-size:15px;line-height:1.6;color:{color};padding:{pad};">{text}</td></tr>'


def _rows(items: list[tuple[str, str]]) -> str:
    cells = "".join(
        f'<tr><td class="muted rule" style="font-family:{SANS};font-size:13px;color:{MUTED};padding:10px 0;border-top:1px solid {RULE};">{escape(k)}</td>'
        f'<td class="ink rule" align="right" style="font-family:{SANS};font-size:13px;color:{INK};padding:10px 0;border-top:1px solid {RULE};">{escape(v)}</td></tr>'
        for k, v in items)
    return f'<tr><td style="padding:4px 0 20px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0">{cells}</table></td></tr>'


NOT_YOU = "If this wasn't you, open LYRA, go to You, then Account, and sign out the devices you don't recognise. Then change your password."
CODE_FOOTER = "You received this because someone entered this address in LYRA. If it wasn't you, you can ignore it: nothing happens without the code."


def code_email(purpose: str, code: str, minutes: int, name: str | None = None) -> Email:
    heading, intro, subject = {
        "verify_email": ("Confirm your email.", "Enter this code in LYRA to confirm your address and finish setting up your account.", "Your LYRA confirmation code"),
        "login": ("Your sign-in code.", "Enter this code in LYRA to sign in.", "Your LYRA sign-in code"),
        "reset_password": ("Reset your password.", "Enter this code in LYRA to choose a new password. Every device will be signed out.", "Reset your LYRA password"),
    }[purpose]
    body = (_p(escape(_hello(name))) + _p(escape(intro)) + _code_block(code)
            + _p(f"The code expires in {minutes} minutes and works once. LYRA will never ask you for it by phone or message.", muted=True, pad="0"))
    text = f"{_hello(name)}\n\n{intro}\n\n    {code}\n\nThe code expires in {minutes} minutes and works once.\n\n{CODE_FOOTER}\n\nLYRA"
    return Email(subject, text, _layout(f"{code} is your code. It expires in {minutes} minutes.", heading, body, escape(CODE_FOOTER)))


def welcome_email(name: str | None = None) -> Email:
    points = [("Private by design", "Your wallet, health and conversations stay on your iPhone."),
              ("Make it yours", "Change the look, your home and your voice in You, then Personalisation."),
              ("Hands-free", "Say “Hey Siri, ask LYRA what I have planned tomorrow.”")]
    rows = "".join(
        f'<tr><td class="rule" style="padding:14px 0;border-top:1px solid {RULE};">'
        f'<div class="ink" style="font-family:{SERIF};font-size:17px;color:{INK};padding:0 0 4px;">{escape(t)}</div>'
        f'<div class="muted" style="font-family:{SANS};font-size:14px;line-height:1.5;color:{MUTED};">{escape(d)}</div></td></tr>' for t, d in points)
    body = (_p(escape(_hello(name))) + _p("Your LYRA account is ready. Here is what it keeps for you, and what it doesn't.")
            + f'<tr><td style="padding:6px 0 4px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0">{rows}</table></td></tr>')
    text = (f"{_hello(name)}\n\nYour LYRA account is ready.\n\n" + "\n".join(f"- {t}: {d}" for t, d in points) + "\n\nLYRA")
    return Email("Welcome to LYRA", text, _layout("Your account is ready.", "Welcome to LYRA.", body,
                                                  "Your account holds your email, name, settings and signed-in devices. Nothing else."))


ALERTS = {
    "new_sign_in": ("A new sign-in.", "Your LYRA account was just signed in to on a device.", "New sign-in to LYRA"),
    "password_changed": ("Your password was changed.", "The password for your LYRA account was changed. Other devices were signed out.", "Your LYRA password was changed"),
    "password_reset": ("Your password was reset.", "Your LYRA password was reset with an emailed code, and every device was signed out.", "Your LYRA password was reset"),
    "mfa_enabled": ("Two-factor is on.", "Two-factor authentication is now on for your LYRA account. Keep your recovery codes somewhere safe.", "Two-factor authentication is on"),
    "mfa_disabled": ("Two-factor is off.", "Two-factor authentication was turned off for your LYRA account.", "Two-factor authentication is off"),
    "account_deleted": ("Your account was deleted.", "Your LYRA account, signed-in devices and security log have been deleted from our server. What's stored on your devices stays there until you delete LYRA.", "Your LYRA account was deleted"),
}


def alert_email(kind: str, name: str | None = None, device: str | None = None, when: datetime | None = None) -> Email:
    heading, intro, subject = ALERTS[kind]
    details = [("When", (when or datetime.now()).strftime("%a %d %b %Y, %H:%M UTC"))] + ([("Device", device)] if device else [])
    footer_note = "" if kind == "account_deleted" else NOT_YOU
    body = _p(escape(_hello(name))) + _p(escape(intro)) + _rows(details) + (_p(escape(footer_note), muted=True, pad="0") if footer_note else "")
    text = f"{_hello(name)}\n\n{intro}\n\n" + "\n".join(f"{k}: {v}" for k, v in details) + (f"\n\n{footer_note}" if footer_note else "") + "\n\nLYRA"
    return Email(subject, text, _layout(intro, heading, body, "A security message about your LYRA account. These can't be turned off."))


def build(mail: Email, sender: str, to: str) -> EmailMessage:
    """The message as sent: plain text, then HTML with the star attached inline."""
    msg = EmailMessage()
    msg["From"], msg["To"], msg["Subject"] = sender, to, mail.subject
    # Headers receiving providers' filters expect on legitimate automated mail.
    msg["Date"] = formatdate(localtime=False)
    msg["Message-ID"] = make_msgid(domain=parseaddr(sender)[1].rpartition("@")[2] or "lyra.local")
    msg["Auto-Submitted"] = "auto-generated"          # RFC 3834: no auto-replies or vacation responses back
    msg.set_content(mail.text)
    msg.add_alternative(mail.html, subtype="html")
    msg.get_payload()[1].add_related(STAR, maintype="image", subtype="png", cid="<lyra-star>", filename="lyra.png")
    return msg
