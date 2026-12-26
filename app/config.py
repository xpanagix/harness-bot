from __future__ import annotations

from functools import lru_cache
from pathlib import Path

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


BASE_DIR = Path(__file__).resolve().parent.parent


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=BASE_DIR / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
    )

    dashscope_api_key: SecretStr = Field(default=SecretStr(""))
    dashscope_base_url: str = "https://dashscope.aliyuncs.com/compatible-mode/v1"

    harness_default_model: str = "qwen3.8-flash"
    harness_default_model_strong: str = "qwen3.8-max"
    harness_default_model_fast: str = "qwen3.8-flash"
    harness_max_output_tokens: int = 8192
    harness_llm_timeout: float = 180.0
    harness_llm_retries: int = 2

    harness_host: str = "127.0.0.1"
    harness_port: int = 8000
    harness_api_token: SecretStr = Field(default=SecretStr(""))
    harness_allow_public_no_token: bool = False
    harness_cors_origins: str = ""
    harness_cors_origin_regex: str = r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$"

    harness_data_dir: Path = BASE_DIR / "data"
    harness_pricing_file: Path = BASE_DIR / "data" / "pricing.json"
    harness_max_iteration_per_run: int = 150
    harness_max_open_sessions: int = 12

    harness_attachment_max_mb: int = 20
    harness_attachment_max_chars: int = 20_000
    harness_attachment_total_chars: int = 40_000
    harness_vision_enabled: bool = True

    harness_search_provider: str = "auto"
    harness_fetch_max_chars: int = 30000
    harness_fetch_max_bytes: int = 3_000_000
    tavily_api_key: SecretStr = Field(default=SecretStr(""))
    bocha_api_key: SecretStr = Field(default=SecretStr(""))

    @property
    def data_dir(self) -> Path:
        return self.harness_data_dir

    @property
    def sessions_dir(self) -> Path:
        return self.data_dir / "sessions"

    @property
    def persistence_dir(self) -> Path:
        return self.data_dir / "persistence"

    @property
    def workspaces_dir(self) -> Path:
        return self.data_dir / "workspaces"

    @property
    def db_path(self) -> Path:
        return self.data_dir / "harness.db"

    @property
    def cors_origins(self) -> list[str]:
        raw = self.harness_cors_origins.strip()
        if raw == "*":
            return ["*"]
        return [item.strip() for item in raw.split(",") if item.strip()]

    def ensure_dirs(self) -> None:
        for path in (self.data_dir, self.sessions_dir, self.persistence_dir, self.workspaces_dir):
            path.mkdir(parents=True, exist_ok=True)


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    settings = Settings()
    settings.ensure_dirs()
    return settings
