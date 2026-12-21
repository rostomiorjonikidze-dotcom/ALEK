# Third-party skills: free components only

The skills in `.claude/skills` come from third-party repositories (see `.claude/THIRD_PARTY_SKILLS.md`).

- Use only their free paths. Do not start anything that is billed without the owner's explicit approval:
  kie.ai generation in `scroll-craft` (`scripts/kie.mjs`), HeyGen or other cloud generation and
  cloud, Lambda or Cloud Run rendering in the `hyperframes` skills, and paid EAS usage in the `eas-*` skills.
  Prefer the owner's own assets and local rendering.
- Run the HyperFrames CLI at the reviewed version, 0.10.59, rather than the latest release.
- Do not send feedback reports, star repositories, or open issues on behalf of the owner unless asked.
- Before a `gws` command that sends, changes, shares or deletes anything, ask the owner.
