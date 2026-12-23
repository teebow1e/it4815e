# Build image for the Beamer slides (XeLaTeX + HUST theme dependencies).
# Usage: see Makefile (`make pdf`).
FROM debian:trixie-slim
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      make latexmk \
      texlive-xetex texlive-latex-recommended texlive-latex-extra \
      texlive-pictures texlive-science texlive-bibtex-extra texlive-fonts-recommended \
      fonts-lato fonts-liberation fonts-texgyre \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /work
