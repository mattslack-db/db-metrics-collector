from __future__ import annotations

from dataclasses import dataclass, field


@dataclass
class Target:
    name: str
    cloud: str
    db_type: str
    hours: float = 1.0
    interval: str = "PT1M"
    params: dict = field(default_factory=dict)

    @property
    def implementation(self) -> str:
        """The provider code path for this platform (the 1.x ``service`` id)."""
        from .platforms import DB_TYPES
        return DB_TYPES[self.db_type]["implementation"]
