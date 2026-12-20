"""LYRA account server. Holds only what an account needs: sign-in identities, profile name, preferences and device
sessions. Wallet cards, health data, messages and assistant history stay on the customer's devices."""
import logging
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles
from sqlalchemy import select, text

from .config import settings
from .db import scoped
from .routers import account, admin, auth, vault

logging.basicConfig(level=logging.INFO)
cfg = settings()
production = cfg.env == "production"
app = FastAPI(title="LYRA Account API", version="1.0.0",
              docs_url=None if production else "/docs", redoc_url=None, openapi_url=None if production else "/openapi.json")
MAX_BODY = 64 * 1024


@app.middleware("http")
async def guard(request: Request, call_next):
    if int(request.headers.get("content-length") or 0) > MAX_BODY:
        return JSONResponse({"detail": "Request too large."}, status_code=413)
    response = await call_next(request)
    # The admin dashboard may load its own script and styles, nothing from anywhere else; the API loads nothing.
    csp = ("default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; "
           "form-action 'none'; base-uri 'none'; frame-ancestors 'none'") if request.url.path.startswith("/admin") \
        else "default-src 'none'; frame-ancestors 'none'"
    response.headers.update({"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff", "X-Frame-Options": "DENY",
                             "Referrer-Policy": "no-referrer", "Content-Security-Policy": csp,
                             "Cross-Origin-Opener-Policy": "same-origin", "Permissions-Policy": "camera=(), microphone=(), geolocation=()"})
    if production:
        response.headers["Strict-Transport-Security"] = "max-age=63072000; includeSubDomains"
    return response


@app.exception_handler(Exception)
async def unexpected(request: Request, exc: Exception):
    logging.getLogger("lyra").exception("unhandled error on %s", request.url.path)
    return JSONResponse({"detail": "Something went wrong on our side. Please try again."}, status_code=500)


@app.get("/healthz", tags=["health"])
def health():
    with scoped() as s:
        s.execute(text("select 1"))
    return {"status": "ok"}


@app.get("/v1/status", tags=["health"])
def status():
    """Public: what the app shows before sign-in (maintenance notice, whether new accounts are accepted)."""
    from .models import SystemSetting
    with scoped() as s:
        rows = {r.key: r.value for r in s.execute(select(SystemSetting)).scalars()}
    return {"registration_open": rows.get("registration_open", True) is not False,
            "maintenance_notice": rows.get("maintenance_notice") or ""}


app.include_router(auth.router)
app.include_router(account.router)
app.include_router(admin.router)
app.include_router(vault.router)
app.mount("/admin", StaticFiles(directory=Path(__file__).parent / "admin_ui", html=True), name="admin-ui")
