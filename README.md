# presidio-analyzer-it

Presidio Analyzer image with:

- **Italian + English PII**: spaCy NER (`en_core_web_md`, `it_core_news_md`) plus the built-in Italian entities (`IT_FISCAL_CODE`, `IT_VAT_CODE`, `IT_DRIVER_LICENSE`, `IT_IDENTITY_CARD`, `IT_PASSPORT`) and generic entities (IBAN, credit card, email, phone, URL, ...).
- **Credentials**: custom pattern recognizers for AWS keys, GitHub tokens, Google API keys, Slack tokens, Stripe secret keys, OpenAI-style `sk-` keys, JWTs, and PEM private keys.

Base image: `ghcr.io/data-privacy-stack/presidio-analyzer:2.2.366` (the legacy `mcr.microsoft.com/presidio-*` images are no longer updated).

Published image: `ghcr.io/msiviero/presidio-analyzer-it` (public, `linux/amd64` + `linux/arm64`), built by GitHub Actions on every push to `main`.

## How it works

The analyzer server reads three config files from environment variables. This repo layers its own files on top of the stock image:

| File | Env var | Content |
|---|---|---|
| `conf/analyzer.yaml` | `ANALYZER_CONF_FILE` | `supported_languages: [en, it]`, `default_score_threshold: 0.4` |
| `conf/nlp.yaml` | `NLP_CONF_FILE` | spaCy engine with `en_core_web_md` + `it_core_news_md` |
| `conf/recognizers.yaml` | `RECOGNIZER_REGISTRY_CONF_FILE` | upstream registry, Italian recognizers enabled for `en` too, credentials recognizers |

Notes:

- `supported_languages` must be identical in `analyzer.yaml` and `recognizers.yaml`.
- The five Italian recognizers are pattern-based and registered for both languages, so fiscal codes / VAT numbers are detected regardless of the request language. Only `PERSON` / `LOCATION` NER depends on the language of the request.
- Credential patterns use scoped `(?-i:...)` groups because the registry defaults to `re.IGNORECASE` and vendor prefixes are case-sensitive.
- `GenericSecretAssignmentRecognizer` is disabled by default (false-positive prone). Flip `enabled: true` in `conf/recognizers.yaml` if you want it.
- License note: the spaCy Italian pipelines are CC BY-NC-SA 3.0. The English models are MIT.

## Get the image

Pull the published image (no build needed):

```bash
docker pull ghcr.io/msiviero/presidio-analyzer-it:latest
docker run --rm -p 3000:3000 ghcr.io/msiviero/presidio-analyzer-it:latest
```

Available tags: `latest`, `sha-<commit>` for every build, and `<semver>` / `<major.minor>` for `v*` git tags. Pin a `sha-<commit>` tag for reproducible deploys.

Build locally instead:

```bash
docker build -t presidio-analyzer-it .
docker run --rm -p 3000:3000 presidio-analyzer-it
```

Smoke test (use fake values only):

```bash
curl -s localhost:3000/supportedentities?language=it

curl -s localhost:3000/analyze -H 'content-type: application/json' -d '{
  "text": "Mario Rossi, codice fiscale RSSMRA85M01H501Q, IBAN IT60X0542811101000000123456, key AKIAIOSFODNN7EXAMPLE",
  "language": "it"
}'
```

## Run it

The analyzer serves HTTP on port `3000`. The image carries a built-in Docker healthcheck on `GET /health`.

- Startup takes ~10-30 s; both spaCy models load at boot.
- Budget ~1.5 GB RAM with both languages loaded.
- Keep the service on an internal network. The API has no authentication.
- Requests select the language with the `language` parameter (`en` or `it`); pattern-based recognizers fire on both.

For masking or redaction, pair it with the stock Presidio Anonymizer image, `ghcr.io/data-privacy-stack/presidio-anonymizer` (pin the same version tag as this image).

## Detected entities

Suggested actions in a guardrail: mask the PII entities, block the credential entities.

- **Mask — general**: `PERSON`, `LOCATION`, `EMAIL_ADDRESS`, `PHONE_NUMBER`, `IBAN_CODE`, `CREDIT_CARD`
- **Mask — Italy**: `IT_FISCAL_CODE`, `IT_VAT_CODE`, `IT_DRIVER_LICENSE`, `IT_IDENTITY_CARD`, `IT_PASSPORT`
- **Block — credentials**: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `GITHUB_TOKEN`, `GOOGLE_API_KEY`, `SLACK_TOKEN`, `STRIPE_SECRET_KEY`, `OPENAI_API_KEY`, `JWT`, `PRIVATE_KEY`
- **Also detected**: date/time, IP, URL, UUID, MAC address, crypto wallet addresses (`DATE_TIME`, `IP_ADDRESS`, `URL`, `UUID`, `MAC_ADDRESS`, `CRYPTO`)

## Tuning

- Raise `default_score_threshold` in `conf/analyzer.yaml` to cut false positives (e.g. Italian NER flags common capitalized words as `PERSON`).
- Disable single recognizers with `enabled: false` in `conf/recognizers.yaml`, or set per-recognizer `score_thresholds`.
- The `OPENAI_API_KEY` pattern (`sk-...`) is the weakest one; check it against your traffic before trusting it.
- When bumping the base image tag, diff the upstream conf files and refresh `conf/*.yaml`.
