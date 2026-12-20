"""FlightLab. Дані рейсів є навчальними."""
import os
from threading import Lock
from fastapi import Response
from cachetools import TTLCache
cache = TTLCache(maxsize=128, ttl=30)
lock = Lock()
import secrets
from contextlib import asynccontextmanager
from datetime import datetime, timezone, timedelta

import jwt
from fastapi import FastAPI, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, Field, model_validator
from sqlalchemy import (URL, Column, Integer, MetaData, String, Table,
                        create_engine, select, text)

VERSION = "1.0.0"
local = os.getenv("LOCAL_DEMO") == "1"
key = secrets.token_hex(32) if local else os.environ["JWT_KEY"]
if len(key) < 32:
    raise ValueError("JWT_KEY too short")
db = create_engine(URL.create("postgresql+psycopg", username="flightadmin",
    password=os.getenv("DB_PASSWORD"), host=os.environ["DB_HOST"],
    database="flights", query={"sslmode": "disable" if local else "require",
                               "connect_timeout": "4"}), pool_pre_ping=True)
metadata = MetaData()
flights = Table("flights", metadata, Column("id", Integer, primary_key=True),
    Column("number", String(8), nullable=False),
    Column("origin", String(3), nullable=False),
    Column("destination", String(3), nullable=False))


@asynccontextmanager
async def lifespan(app):
    with db.begin() as conn:
        # Серіалізація створення таблиці під час запуску кількох завдань ECS.
        conn.execute(text("SELECT pg_advisory_xact_lock(1432)"))
        metadata.create_all(conn)
    yield
    db.dispose()


app = FastAPI(title="FlightLab", version=VERSION, lifespan=lifespan)


class Flight(BaseModel):
    number: str = Field(pattern=r"^[A-Z]{2}[0-9]{1,4}$", examples=["FL132"])
    origin: str = Field(pattern=r"^[A-Z]{3}$", examples=["WAW"])
    destination: str = Field(pattern=r"^[A-Z]{3}$", examples=["FRA"])

    @model_validator(mode="after")
    def different_airports(self):
        if self.origin == self.destination:
            raise ValueError("Airports must differ")
        return self


class Record(Flight):
    id: int


def authorize(cred: HTTPAuthorizationCredentials | None = Depends(HTTPBearer(auto_error=False))):
    if cred:
        try:
            payload = jwt.decode(cred.credentials, key, algorithms=["HS256"],
                audience="flightlab", issuer="lab1", options={"require": ["exp", "sub"]})
            if payload["sub"] == "editor":
                return
        except jwt.InvalidTokenError:
            pass
    raise HTTPException(401, "Valid editor token required",
                        headers={"WWW-Authenticate": "Bearer"})


if local:
    @app.post("/demo-token")
    def demo_token():
        return {"token": jwt.encode(dict(sub="editor", iss="lab1", aud="flightlab",
            exp=datetime.now(timezone.utc) + timedelta(minutes=15)), key, algorithm="HS256")}


@app.get("/")
def index():
    return {"service": "FlightLab", "version": VERSION, "docs": "/docs", "commit": os.getenv("REVISION", "local")}


@app.get("/health")
def health():
    with db.connect() as conn:
        conn.execute(text("SELECT 1"))
    return {"status": "ok"}


@app.get("/flights", response_model=list[Record])
def listing(response: Response, origin: str | None = None):
    key = (origin or "").upper()
    if os.getenv("CACHE_ENABLED", "1") != "1":
        response.headers["X-Cache"] = "OFF"
        return read_list(key)
    with lock:
        if key in cache:
            response.headers["X-Cache"] = "HIT"
            return cache[key]
        response.headers["X-Cache"] = "MISS"
        cache[key] = read_list(key)
        return cache[key]


@app.get("/flights/{flight_id}", response_model=Record)
def single(flight_id: int):
    with db.connect() as conn:
        row = conn.execute(select(flights).where(flights.c.id == flight_id)).mappings().first()
    if row is None:
        raise HTTPException(404)
    return row


def read_list(origin):
    query = select(flights).order_by(flights.c.id.desc()).limit(100)
    if origin:
        query = query.where(flights.c.origin == origin.upper())
    with db.connect() as conn:
        return conn.execute(query).mappings().all()


@app.post("/flights", status_code=201, response_model=Record, dependencies=[Depends(authorize)])
def add(flight: Flight):
    with db.begin() as conn:
        return conn.execute(flights.insert().values(**flight.model_dump())
                            .returning(flights)).mappings().one()


@app.delete("/flights/{flight_id}", status_code=204, dependencies=[Depends(authorize)])
def remove(flight_id: int):
    with db.begin() as conn:
        if not conn.execute(flights.delete().where(flights.c.id == flight_id)).rowcount:
            raise HTTPException(404, "Flight not found")


if __name__ == "__main__":
    # Одноразове приватне завдання ECS для демонстрації запису у RDS.
    row = add(Flight(number="FL132", origin="WAW", destination="FRA"))
    print("Created flight", row["id"])
