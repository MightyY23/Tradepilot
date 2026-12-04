from pydantic_settings import BaseSettings, SettingsConfigDict

class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    tradepilot_env: str = "development"
    auth_disabled: bool = True
    database_url: str = "sqlite:///./tradepilot.db"
    market_data_primary: str = "yahoo"
    allow_simulated_fallback: bool = True

    paper_safe: bool = True
    live_trading_enabled: bool = False
    enable_live_trading: bool = False
    dhan_enabled: bool = False

    cors_origins: str = "http://localhost:3000"

    @property
    def cors_list(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

settings = Settings()

def enforce_safety() -> None:
    """Fail-closed guards. Called at startup."""
    if settings.auth_disabled and settings.tradepilot_env != "development":
        raise RuntimeError(
            "AUTH_DISABLED=true is only allowed when TRADEPILOT_ENV=development"
        )
    if settings.enable_live_trading or settings.live_trading_enabled:
        raise RuntimeError("Live trading must stay disabled in Phase 1")