# syntax=docker/dockerfile:1
FROM python:3.15-slim-trixie AS base
COPY --from=ghcr.io/astral-sh/uv:0.14.0 /uv /uvx /bin/

WORKDIR /app
ENV UV_PROJECT_ENVIRONMENT=/opt/venv \
    PATH="/opt/venv/bin:$PATH" \
    UV_LINK_MODE=copy \
    PYTHONDONTWRITEBYTECODE=1

COPY pyproject.toml uv.lock ./
COPY services/publisher/pyproject.toml ./services/publisher/
CMD ["python", "-m", "publisher"]

FROM base AS development
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --package publisher --no-install-workspace
COPY services/publisher/src/ ./services/publisher/src/
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --package publisher

FROM base AS runtime
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --package publisher --no-default-groups --no-install-workspace
COPY services/publisher/src/ ./services/publisher/src/
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --package publisher --no-default-groups --no-editable
