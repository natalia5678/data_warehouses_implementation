# ETL Process Development Documentation – Marble Guest Request Data Warehouse

- **AI tools:** Claude Code (implementation), Antigravity (code review)
- **LLM models:** Claude Opus 5.5, Gemini 4 Neon
- **Version control:** GitHub

## Main prompts

1. Read the Task 5 instruction, our Marble documentation (process, requirements, relational and semantic layer) and the
   john-book sample project, and create a CLAUDE.md with the project rules. Base the structure, methods and implementation
   techniques on john-book as much as possible.
2. Prepare a plan for implementing Task 5 (ETL – Part I) and ask me about the design questions that cannot be decided from
   the documentation.
3. Continue with step 1 of the plan: split the source data into initial and incremental snapshots, add the source database
   container and the source loader.
4. Continue with step 2: the ETL runner `02_ETL.py`, the linked server, the csv extract and the generated dimensions DATE,
   TIME and JUNK.
5. Continue with steps 3–5: HOTEL_BRANCH, ROOM, STAY_PROFILE, the SCD2 dimensions GUEST and EMPLOYEE, the hierarchy bridge,
   and the constraint and index steps.
6. Continue with steps 6–7: the fact loads and the flat tables.
7. Continue with step 8: verification of the loaded warehouse.
8. Continue with step 9: the ETL documentation and the process documentation.
9. Review our changes against the task instruction and our data warehouse documentation.
10. Tell me step by step how to check by hand that everything works: which commands, in which order, and what the output
    should be.
11. Here is the output of a second code review; go through it and check every claim against the code and the data.
12. Explain bug 6 (wrong hotel manager after a promotion) in detail, then fix it in the ETL.
13. Fix the remaining bugs that are visible, important or concern the documentation; document the rest.
14. Shorten the ETL documentation to the parts the instruction requires, and shorten the process documentation.
