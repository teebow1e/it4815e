# Build image for the report (pdfLaTeX + T5 Vietnamese encoding).
# Usage: see Makefile (`make image`, `make pdf`).
FROM debian:trixie-slim
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      make latexmk \
      texlive-latex-base texlive-latex-recommended texlive-latex-extra \
      texlive-fonts-recommended texlive-lang-other \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /work
