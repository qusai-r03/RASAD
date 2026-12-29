"""Explicit browser origins for the hosted API; authentication is unchanged."""
import os
from urllib.parse import urlsplit

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware


def allowed_origins(raw: str) -> list[str]:
    origins = []
    for entry in raw.split(","):
        origin = entry.strip()
        if not origin:
            continue
        try:
            parsed = urlsplit(origin)
            port = parsed.port
            valid = (
                parsed.hostname
                and parsed.scheme in ("http", "https")
                and (parsed.scheme == "https" or parsed.hostname in ("localhost", "127.0.0.1", "::1"))
                and parsed.username is None
                and parsed.password is None
                and not parsed.path
                and not parsed.query
                and not parsed.fragment
                and not any(c.isspace() or c in "*?#\\%" for c in origin)
                and parsed.netloc == (
                    ("[" + parsed.hostname + "]" if ":" in parsed.hostname else parsed.hostname)
                    + (":" + str(port) if port is not None else "")
                )
                and (port is None or 0 < port <= 65535)
                and origin == f"{parsed.scheme}://{parsed.netloc}"
            )
        except ValueError:
            valid = False
        if not valid:
            raise ValueError("RASD_CORS_ORIGINS must contain exact HTTPS or loopback HTTP origins")
        if origin not in origins:
            origins.append(origin)
    return origins


def configure_cors(app: FastAPI) -> None:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=allowed_origins(os.getenv("RASD_CORS_ORIGINS", "")),
        allow_methods=["GET", "POST", "PATCH", "PUT", "DELETE"],
        allow_headers=["Authorization", "Content-Type"],
        expose_headers=["Retry-After"],
        allow_credentials=False,
    )
