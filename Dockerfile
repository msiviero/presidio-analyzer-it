# Presidio Analyzer image for a LiteLLM "Presidio PII" guardrail.
#
# Covers Italian + English PII (NER + Italian ID entities) and
# provider-issued credentials (custom recognizers in conf/recognizers.yaml).
#
# Base image is pinned to an explicit release. When bumping this tag,
# re-check the upstream conf files and refresh conf/*.yaml in this repo:
# https://github.com/data-privacy-stack/presidio/tree/<tag>/presidio-analyzer/presidio_analyzer/conf
FROM ghcr.io/data-privacy-stack/presidio-analyzer:2.2.366

USER root

# Swap the baked-in en_core_web_lg for en_core_web_md (NER F1 0.852 vs 0.854,
# ~14x smaller) and add the Italian pipeline (NER F1 0.877).
# `spacy download` resolves a model version compatible with the spaCy release
# inside the base image.
RUN python -m spacy uninstall en_core_web_lg \
    && python -m spacy download en_core_web_md \
    && python -m spacy download it_core_news_md

COPY --chown=1001:1001 conf/analyzer.yaml conf/nlp.yaml conf/recognizers.yaml /app/

USER 1001

# The analyzer server reads its three config files from these paths.
# See: docs/analyzer/recognizer_registry_provider.md in the presidio repo.
ENV ANALYZER_CONF_FILE=/app/analyzer.yaml \
    NLP_CONF_FILE=/app/nlp.yaml \
    RECOGNIZER_REGISTRY_CONF_FILE=/app/recognizers.yaml
