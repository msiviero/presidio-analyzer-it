# presidio-analyzer-it

Presidio Analyzer image tuned for a LiteLLM "Presidio PII" guardrail with:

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

## Deploy on Coolify

**Analyzer (this repo):**

Option A — pull the published image (faster, no build on the server):

1. New resource, type **Docker Image**, image `ghcr.io/msiviero/presidio-analyzer-it:latest`.
2. Port `3000`, health check path `/health` (the image also has a built-in Docker healthcheck).
3. Enable **Connect To Predefined Network** so the LiteLLM container can resolve it.
4. No public domain (Presidio has no authentication).
5. Resources: 1.5 GB RAM, 2 vCPU. Startup takes ~10-30 s (both models load).

Option B — build on Coolify:

1. New resource from this git repo, build pack **Dockerfile**, then the same settings as above.

**Anonymizer (separate resource, no build needed)** — LiteLLM calls it for every `MASK` action:

Create a **Docker Compose Empty** resource with:

```yaml
services:
  anonymizer:
    image: ghcr.io/data-privacy-stack/presidio-anonymizer:2.2.366
    container_name: presidio-anonymizer
    restart: unless-stopped
```

Enable **Connect To Predefined Network**, no domain, 256 MB RAM.

## LiteLLM guardrail

In the LiteLLM dashboard: **Guardrails → Add Guardrail → Presidio PII**:

- Analyzer: `http://<analyzer-container-name>:3000` (read the generated container name from the Coolify resource view)
- Anonymizer: `http://presidio-anonymizer:3000`
- Language: `it`, mode: `pre_call`, default on
- Entities: `PERSON`, `LOCATION`, `EMAIL_ADDRESS`, `PHONE_NUMBER`, `IBAN_CODE`, `CREDIT_CARD` → `MASK`; the five `IT_*` entities → `MASK`
- Add the credential entities via the **Custom entity name** input: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `GITHUB_TOKEN`, `GOOGLE_API_KEY`, `SLACK_TOKEN`, `STRIPE_SECRET_KEY`, `OPENAI_API_KEY`, `JWT`, `PRIVATE_KEY` → `BLOCK`

Per-request language override (optional): a client can send `"metadata": {"guardrail_config": {"language": "en"}}`.

## Tuning

- Suppress false positives in LiteLLM with `presidio_score_thresholds` and `presidio_entities_deny_list` (e.g. Italian NER flags common capitalized words as `PERSON`).
- The `OPENAI_API_KEY` pattern (`sk-...`) is the weakest one; check it against your traffic before trusting it.
- When bumping the base image tag, diff the upstream conf files and refresh `conf/*.yaml`.
