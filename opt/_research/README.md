<!-- CCD: ff_target="discovery" ff_band="30-50" -->
# Research Records (Isolate)

This directory retains 156 advisory PDF reports. The reports describe proposals and historical arguments; they do not define current policy, commands or implementation.

Use [the research catalogue](../../docs/RESEARCH.md) to find a report by topic and title. Open only the report relevant to the question. `PoT.md` and its named canon govern the repository.

Each record is `<slug>.pdf`. `SHA256SUMS` binds the retained PDF bytes. From this directory, run `sha256sum -c SHA256SUMS` to verify them. The operational restoration does not retain the separate records-digest lint or its verification lane.

The files remain isolated from global context. `tools/verify.sh` admits only PDF records, `SHA256SUMS` and this README in the research directory. Research grants no execution authority.
