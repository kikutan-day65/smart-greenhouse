import subprocess
import sys


def test_publisher_prints_greeting() -> None:
    result = subprocess.run(
        [sys.executable, "-m", "publisher"],
        capture_output=True,
        text=True,
        check=True,
    )

    assert result.stdout == "Hello, Smart Greenhouse!\n"
