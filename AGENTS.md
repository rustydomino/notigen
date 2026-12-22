# Project instructions

## Rule 1: Pause for user testing at important milestones

Because NotiGen generates desktop notifications, pause at important development
milestones and give the user a chance to test the result before continuing to the
next milestone. At each pause, summarize what changed, provide the exact CLI
syntax needed to run the code, and state what the user should verify. Follow the
milestone order and manual acceptance gates in `NOTIGEN_SPEC.md`; do not continue
past a gate until the user has had the opportunity to test the current milestone.

## Rule 2: Prompt at appropriate commit points

At a tested, meaningful milestone, after any required manual checkpoint, summarize
the completed changes and ask the user whether they want them committed before
moving on. Do not create a commit unless the user authorizes it.
