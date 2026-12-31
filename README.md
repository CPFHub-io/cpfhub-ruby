# CPFHub.io Ruby SDK: Brazilian CPF lookup API

🇺🇸 English · [🇧🇷 Português](#-português)

[![Gem Version](https://img.shields.io/gem/v/cpfhub)](https://rubygems.org/gems/cpfhub)
[![CI](https://github.com/CPFHub-io/cpfhub-ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/CPFHub-io/cpfhub-ruby/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Official Ruby client for [CPFHub.io](https://www.cpfhub.io), the Brazilian CPF lookup API:

- **Simple lookup** (`GET /cpf/{cpf}`): name, gender and birth date for a CPF. 1 credit per CPF found; not found is free.
- **Real-time Receita Federal check** (`POST /cpf/realtime`): situação cadastral (registration status), death year and official proof, straight from Receita Federal. 1.5 credits, only on success.
- **Bulk** (`POST /cpf/bulk`): up to 10,000 CPFs per job (simple lookup). **Quota** (`GET /quota`): credits and plan, free.

**10,000+ companies · 50M+ validations · Free plan: 50 credits/month, no credit card**

## Install

```bash
gem install cpfhub
```

> **Version 2.0.0, documented here, is not on RubyGems yet.** The published 1.0.0 does not work. Until the release, [call the API over HTTP](https://www.cpfhub.io/en/documentation/getting-started).

Or in your Gemfile: `gem "cpfhub", "~> 2.0"`. Ruby 3.0+, no runtime dependencies (uses `net/http`).

## Quick start

```ruby
require "cpfhub"

client = CPFHub.new(api_key: ENV.fetch("CPFHUB_API_KEY"))

person = client.lookup("123.456.789-09")
puts person.name, person.gender, person.birth_date # Fulano de Tal / M / 15/06/1990
```

## Real-time check at Receita Federal

```ruby
r = client.lookup_realtime("12345678909", "15/06/1990") # also "15061990", "1990-06-15" or a Date

r.situation    # => "REGULAR"
r.regular?     # => true
r.death_year   # => nil (nil is NOT proof of life)
r.control_code # => "A1B2.C3D4.E5F6.7890" (optional)
```

| `situation` | Meaning |
|---|---|
| `REGULAR` | In good standing (the only status with no pending issues) |
| `PENDENTE DE REGULARIZAÇÃO` | Missing tax return or registration update |
| `SUSPENSA` | Incorrect or incomplete registration |
| `CANCELADA` | Registration closed |
| `NULA` | Annulled |
| `TITULAR FALECIDO` | Death recorded |

- The death year is always present: an integer or null. Null is **not** proof of life.
- Proof fields (emission date and time, control code, `validationUrl`, `validationHtmlUrl`) are optional. `validationHtmlUrl` is a public link to personal data: keep it server-side.
- The SDK uses a 60 s timeout for this call and **never retries automatically**. `422` (e.g. birth date mismatch), `429`, `502` and `503` are not billed. Never retry a `422` with the same data. For `429`, `502` and `503`, wait the `Retry-After` seconds, or 2, 4 and 8 seconds, and stop after 3 attempts. After a timeout, don't retry blindly: the POST is not idempotent and may already have been billed. Check the quota first.

## Bulk

```ruby
job = client.bulk_submit(%w[12345678909 11144477735], file_name: "customers.csv")
status = client.bulk_wait(job.job_id) # polls GET /cpf/bulk/{jobId}
status.cpfs.each { |row| puts "#{row["cpf"]} #{row["found"]} #{row["name"]}" }

quota = client.quota
puts quota.plan, quota.remaining_credits
```

This SDK has no method for the real-time batch yet: call `POST /cpf/bulk/realtime` over HTTP.

## Errors

```ruby
begin
  client.lookup("12345678909")
rescue CPFHub::NotFoundError
  puts "Not found (not billed)"
rescue CPFHub::RateLimitError => e
  puts "Retry in #{e.retry_after}s"
rescue CPFHub::Error => e
  puts "#{e.status}: #{e.message}"
end
```

Every API error exposes the HTTP status, the API message (Portuguese) and, on `429`, the `Retry-After` seconds. Branch on the status, not the text.

| Status | Error | Meaning | Billed? |
|---|---|---|---|
| 400 | `CPFHub::BadRequestError` | Invalid CPF or birth date | No |
| 401 | `CPFHub::AuthenticationError` | Missing or invalid API key | No |
| 403 | `CPFHub::ForbiddenError` | Out of credits (plan without overage, e.g. Free) or account inactive | No |
| 404 | `CPFHub::NotFoundError` | CPF not found | No |
| 422 | `CPFHub::UnprocessableEntityError` | Wrong check digit; on real time, Receita refused (e.g. birth date mismatch) | No |
| 429 | `CPFHub::RateLimitError` | Rate limit: by default 30/min for simple CPF and CNPJ lookups combined, and 5/min for real time. Also too many pending batches, or the same CPF looked up over and over. Wait `retry_after` seconds; if it is over 60 seconds, stop and look for a loop | No |
| 5xx | `CPFHub::ServerError` | Temporary failure | 502 and 503: no. 500 on a POST: maybe, check the quota |
| — | `CPFHub::TimeoutError` / `CPFHub::ConnectionError` | Timeout / network error (`status` 0) | Maybe: check the quota, or whether the batch exists, before trying again |

Invalid input (a CPF without 11 digits, an unknown date format, an empty or oversized batch) raises `ArgumentError` before any request.

Options: `CPFHub.new(api_key:, timeout: 30, realtime_timeout: 60, base_url: "https://api.cpfhub.io")`.

## Upgrading from 1.0.0

1.0.0 called a wrong URL (`/v1`) with a Bearer token, so every call failed. 2.0.0 returns objects (`person.name`; `person["birthDate"]` also works), raises typed errors, adds real time, bulk and quota, and drops the `faraday` dependencies.

## Pricing

Free: 50 credits/month, no card (SLA 95%). Pro: monthly credit tiers, e.g. R$ 149/month for 1,000 credits (SLA 99%). Enterprise: custom (SLA 99.9%). Simple lookup = 1 credit, real time = 1.5 credits. [cpfhub.io/precos](https://www.cpfhub.io/precos)

## Links

[Free API key](https://app.cpfhub.io) · [Docs](https://www.cpfhub.io/documentacao) · [Real-time docs](https://www.cpfhub.io/documentacao/referencia/cpf-tempo-real) · [OpenAPI](https://www.cpfhub.io/openapi.yaml) · [MCP server for AI agents](https://github.com/CPFHub-io/cpfhub-mcp) · [Status](https://app.cpfhub.io/status) · [Changelog](CHANGELOG.md) · suporte@cpfhub.io

This package covers CPF only. For CNPJ lookup and identity verification, use the [REST API](https://www.cpfhub.io/en/documentation/getting-started) with the same key.

## License

MIT

---

## 🇧🇷 Português

SDK oficial em Ruby da [CPFHub.io](https://www.cpfhub.io), a API de consulta de CPF:

- **Consulta Simples:** nome, gênero e data de nascimento. 1 crédito por CPF encontrado.
- **Consulta em Tempo Real na Receita Federal:** situação cadastral, ano do óbito e comprovante. 1,5 crédito, só quando dá certo. Exige a data de nascimento.
- Também tem lote (até 10.000 CPFs) e saldo.

```ruby
client = CPFHub.new(api_key: ENV.fetch("CPFHUB_API_KEY"))

pessoa = client.lookup("123.456.789-09")                  # Consulta Simples
r = client.lookup_realtime("12345678909", "15/06/1990")   # Tempo Real na Receita
puts pessoa.name, r.situation, r.death_year.inspect       # death_year nil não prova que a pessoa está viva
```

O SDK não repete chamadas sozinho. Data de nascimento divergente (422), 429, 502 e 503 não são cobrados. Depois de um timeout, confira o saldo antes de tentar de novo: a consulta pode ter sido cobrada. Plano grátis com 50 créditos por mês, sem cartão: [app.cpfhub.io](https://app.cpfhub.io).
