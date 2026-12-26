from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import RedirectResponse

from app import __version__
from app.agents import configured_models, ensure_subagents_registered
from app.automations import AutomationScheduler
from app.api import router
from app.config import get_settings
from app.pricing import load_price_overrides, resolve_price
from app.rooms import RoomService
from app.runtime import RuntimeManager


logger = logging.getLogger("starbot")

_LOOPBACK_HOSTS = {"127.0.0.1", "localhost", "::1"}


def guard_public_bind(settings) -> None:
    """A public bind without a token lets any reachable client drive agents."""
    if settings.harness_api_token.get_secret_value():
        return
    if settings.harness_host.strip().lower() in _LOOPBACK_HOSTS:
        return
    if settings.harness_allow_public_no_token:
        logger.warning(
            "backend is bound to %s without HARNESS_API_TOKEN because "
            "HARNESS_ALLOW_PUBLIC_NO_TOKEN is set; this is unsafe",
            settings.harness_host,
        )
        return
    raise RuntimeError(
        f"refusing to bind {settings.harness_host} without HARNESS_API_TOKEN; "
        "set the token, bind 127.0.0.1, or set HARNESS_ALLOW_PUBLIC_NO_TOKEN=1 "
        "for a throwaway debug run"
    )


@asynccontextmanager
async def lifespan(app: FastAPI):
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )
    settings = get_settings()
    guard_public_bind(settings)
    ensure_subagents_registered()
    overrides = load_price_overrides(settings.harness_pricing_file)
    for tier, model_id in configured_models().items():
        if resolve_price(model_id, overrides) is None:
            logger.warning(
                "model tier %r (%s) has no price; /v1/usage will record cost 0",
                tier,
                model_id,
            )
    manager = RuntimeManager(settings)
    manager.mark_stale_running_sessions()
    app.state.manager = manager
    scheduler = AutomationScheduler(manager)
    scheduler.start()
    app.state.scheduler = scheduler
    app.state.rooms = RoomService(manager, settings)
    logger.info(
        "Star Bot backend ready on %s:%s (data=%s, model=%s, pricing=%s)",
        settings.harness_host,
        settings.harness_port,
        settings.data_dir,
        settings.harness_default_model,
        settings.harness_pricing_file,
    )
    try:
        yield
    finally:
        await scheduler.stop()
        await manager.close_all()
        logger.info("Star Bot backend stopped")


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title="Star Bot",
        version=__version__,
        description=(
            "Universal research / multi-agent orchestration / browser agent backend "
            "built on the OpenHands Agent SDK."
        ),
        lifespan=lifespan,
    )
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_origin_regex=settings.harness_cors_origin_regex or None,
        allow_credentials=False,
        allow_methods=["*"],
        allow_headers=["*"],
        expose_headers=["Last-Event-ID"],
    )
    app.include_router(router, prefix="/v1")

    @app.get("/", include_in_schema=False)
    async def root() -> RedirectResponse:
        return RedirectResponse("/docs")

    return app


app = create_app()
