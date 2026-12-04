from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings, enforce_safety
from app.db import Base, engine
from app.routers import analysis, dashboard, health, market, strategies, watchlist
from app.seed import seed_instruments

@asynccontextmanager
async def lifespan(app: FastAPI):
    enforce_safety()
    Base.metadata.create_all(bind=engine)
    seed_instruments()
    yield

app = FastAPI(title="TradePilot AI API", version="0.3.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_list,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health.router)
app.include_router(market.router)
app.include_router(dashboard.router)
app.include_router(analysis.router)
app.include_router(watchlist.router)
app.include_router(strategies.router)

@app.get("/")
def root():
    return {"name": "TradePilot AI", "phase": 3, "docs": "/docs"}