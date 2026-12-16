"""The common report: every level prints its results through it."""


class Report:
    """Prints [PASS] / [FAIL] / [REVIEW] lines and counts failures and reviews.

    FAIL = an error was found. REVIEW = a place a person has to check.
    """

    def __init__(self):
        self.passes = 0
        self.errors = 0
        self.reviews = 0

    def fail(self, message):
        self.errors += 1
        print(f"[FAIL] {message}")

    def review(self, message):
        self.reviews += 1
        print(f"[REVIEW] {message}")

    def ok(self, message):
        self.passes += 1
        print(f"[PASS] {message}")

    def finish(self):
        """Prints the summary and returns the exit code: 1 any FAIL, 2 only REVIEW, 0 all passed."""
        print(f"\nSummary: PASS={self.passes}, FAIL={self.errors}, REVIEW={self.reviews}")
        if self.errors:
            return 1
        if self.reviews:
            return 2
        return 0
