# Repository Expectations

- Use Conventional Commits: https://www.conventionalcommits.org/en/v1.0.0/
- Always include a commit body with a summary of what changed as a list of items.
- Instructions to build the project are on the README.md file
- Consult `docs/DECISIONS.md` for project context and add new durable project decisions there.
- Run `make verify` for F*/spec changes, run `make extract` for extraction-relevant executable code, dependency, toolchain, or KaRaMeL configuration changes, and run the C smoke gates when generated C boundary/linkage changes.
- Keep the trusted-boundary inventory in `docs/THREAT_MODEL.md` current when adding or removing mocks, admissions, assumptions, or unverified adapters.

## ASD-STE100 output

- Always use the `asd-ste100` skill for English prose you author. This includes progress messages, final responses, documentation, and comments.
- Read its `SKILL.md` before use. Use Strict mode for instructions and STE-flavored mode for explanatory prose.
- Before sending or saving prose, run the skill's `scripts/ste-lint.py` on the draft. Fix hard findings without disabling rules or increasing the baseline. Review advisory findings and rules that the linter cannot check.
- Preserve technical meaning, uncertainty, conditions, and scope. Keep code, commands, identifiers, paths, URLs, and literal quotations unchanged. If a rule conflicts with accuracy, preserve accuracy. State the exception.
- If the skill or linter is unavailable, report that limitation. Do not claim that validation passed.
- Passing the linter does not establish full ASD-STE100 compliance. The skill does not include the official approved-word dictionary.
