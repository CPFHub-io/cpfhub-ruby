# Changelog

## 2.0.0 (unreleased)

- Fixed: requests go to `https://api.cpfhub.io` with the `x-api-key` header. 1.0.0 called `/v1` with a Bearer token and every call failed.
- New: `lookup_realtime(cpf, birth_date)`, Consulta em Tempo Real at Receita Federal (`POST /cpf/realtime`): `situation`, `death_year` (nil is not proof of life) and optional proof fields. 60 s default timeout, never retried automatically.
- New: `bulk_submit`, `bulk_status`, `bulk_wait` and `quota`.
- Results are objects (`Person`, `RealtimeResult`, `Quota`, `BulkJob`, `BulkStatus`); typed errors (`BadRequestError`, `AuthenticationError`, `ForbiddenError`, `NotFoundError`, `UnprocessableEntityError`, `RateLimitError` with `retry_after`, `ServerError`, `TimeoutError`, `ConnectionError`).
- Any response outside 200-299, such as a redirect, raises an error. `inspect` no longer shows the API key.
- Removed the `faraday` and `faraday-retry` dependencies (automatic retries are unsafe for the real-time POST).
- Examples are now `.rb` files.

## 1.0.0

- Initial release (broken: wrong base URL and auth header).
