# 4-slides build. Everything runs in Docker: no TeX / draw.io on the host.
#   make figures   regenerate diagrams/*.drawio (Deno) and export figures/*.png (draw.io)
#   make pdf       build main.pdf (XeLaTeX + bibtex)
#   make all       figures + pdf
IMG      := it4815e-slides:latest
DRAWIO   := rlespinasse/drawio-desktop-headless:latest
UID_GID  := $(shell id -u):$(shell id -g)
SRC      := $(wildcard diagrams/*.drawio)
PNG      := $(patsubst diagrams/%.drawio,figures/%.png,$(SRC))

.PHONY: all figures gen pdf image clean
all: figures pdf

image:
	docker build -t $(IMG) .

gen:
	cd diagrams && deno run --allow-read=. --allow-write=. gen.ts

figures: gen
	@for f in diagrams/*.drawio; do n=$$(basename $$f .drawio); \
	  docker run --rm -e HOME=/tmp -u $(UID_GID) -v "$$PWD":/data $(DRAWIO) \
	    -x -f png -s 2 -b 10 -o /data/figures/$$n.png /data/$$f 2>&1 | grep -- '->' ; done

pdf:
	docker run --rm -u $(UID_GID) -e HOME=/tmp -v "$$PWD":/work $(IMG) \
	  latexmk -xelatex -bibtex -interaction=nonstopmode -halt-on-error main.tex

clean:
	docker run --rm -u $(UID_GID) -v "$$PWD":/work $(IMG) latexmk -C main.tex
