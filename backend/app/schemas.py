from pydantic import BaseModel, EmailStr, Field, field_validator


class Device(BaseModel):
    name: str = Field("iPhone", max_length=80)
    platform: str = Field("ios", max_length=20)


class Register(BaseModel):
    email: EmailStr
    password: str = Field(max_length=256)
    display_name: str = Field("", max_length=60)


class EmailOnly(BaseModel):
    email: EmailStr


class CodeRequest(BaseModel):
    email: EmailStr
    purpose: str = Field(pattern="^(verify_email|login|reset_password)$")


class CodeSubmit(BaseModel):
    email: EmailStr
    code: str = Field(min_length=6, max_length=6)
    device: Device = Device()


class Login(BaseModel):
    email: EmailStr
    password: str = Field(max_length=256)
    device: Device = Device()


class MfaLogin(BaseModel):
    mfa_token: str
    code: str = Field(max_length=20)


class Refresh(BaseModel):
    refresh_token: str = Field(max_length=200)


class Reset(BaseModel):
    email: EmailStr
    code: str = Field(min_length=6, max_length=6)
    new_password: str = Field(max_length=256)


class Apple(BaseModel):
    identity_token: str = Field(max_length=8000)
    display_name: str = Field("", max_length=60)
    device: Device = Device()


class AccountPatch(BaseModel):
    display_name: str | None = Field(None, max_length=60)
    preferences: dict | None = None

    @field_validator("preferences")
    @classmethod
    def small(cls, v):
        import json
        if v is not None and len(json.dumps(v)) > 8000:
            raise ValueError("Preferences are limited to 8 KB.")
        return v


class PasswordChange(BaseModel):
    current_password: str | None = Field(None, max_length=256)
    new_password: str = Field(max_length=256)


class Code(BaseModel):
    code: str = Field(max_length=20)


class Delete(BaseModel):
    confirm: str
    password: str | None = Field(None, max_length=256)


def norm(email: str) -> str:
    return email.strip().lower()
