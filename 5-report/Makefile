# 5-report build. Everything runs in Docker: no TeX on the host.
#   make image   build the Docker image (first time only)
#   make figures regenerate diagrams/*.drawio (Deno) and export Figures/*.png (draw.io)
#   make pdf     build main.pdf (pdfLaTeX via latexmk; reruns for TOC/refs)
#   make watch   rebuild on every save (latexmk -pvc)
#   make clean   remove build artefacts (keeps main.pdf); make distclean removes it too
IMG     := it4815e-report:latest
UID_GID := $(shell id -u):$(shell id -g)
RUN     := docker run --rm -u $(UID_GID) -e HOME=/tmp -v "$$PWD":/work $(IMG)
LATEXMK := latexmk -pdf -interaction=nonstopmode -halt-on-error

.PHONY: all image gen figures pdf watch clean distclean
all: figures pdf

image:
	docker build -t $(IMG) .

gen:
	cd diagrams && deno run --allow-read=. --allow-write=. gen.ts

# Report-specific figures: diagrams/*.drawio -> Figures/*.png (draw.io runs in Docker)
figures: gen
	@for f in diagrams/*.drawio; do n=$$(basename $$f .drawio); \
	  docker run --rm -e HOME=/tmp -u $(UID_GID) -v "$$PWD":/data rlespinasse/drawio-desktop-headless:latest \
	    -x -f png -s 2 -b 10 -o /data/Figures/$$n.png /data/$$f 2>&1 | grep -- '->' ; done

pdf:
	$(RUN) $(LATEXMK) main.tex

watch:
	docker run --rm -it -u $(UID_GID) -e HOME=/tmp -v "$$PWD":/work $(IMG) $(LATEXMK) -pvc main.tex

clean:
	$(RUN) latexmk -c main.tex

distclean:
	$(RUN) latexmk -C main.tex
