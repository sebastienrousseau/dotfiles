# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The colour library of the SDK, for this part's Python: `from sdk_colour import maths`.

bin/dot sets DOT_SDK; without it (a script run by hand, a test) the library of
the same checkout is taken.
"""

import os
import sys
from pathlib import Path

SDK = Path(os.environ.get("DOT_SDK") or Path(__file__).resolve().parents[3] / "lib/dot")
sys.path.insert(0, str(SDK))

from colour import maths, system  # noqa: E402  (its folder comes first)

__all__ = ["maths", "system"]
