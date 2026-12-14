"""Country bucket canonicalization to ISO-3166 alpha-2.

Clients send the two-letter code; the bucket must be the same uppercase code
whatever case arrives, on the write side and on the query side.
"""

from __future__ import annotations

import pytest

import community_popular
import community_scans
from countries import to_iso_alpha2
from tests.conftest import _test_actor_id


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("RU", "RU"),
        ("ru", "RU"),
        (" ru ", "RU"),
        ("PL", "PL"),
        ("", ""),
        (None, ""),
        ("Narnia", "Narnia"),  # not a code -> passthrough, still a stable bucket
    ],
)
def test_to_iso_alpha2(raw, expected):
    assert to_iso_alpha2(raw) == expected


def test_record_scan_canonicalizes_country(community_store):
    """Two uploads for the same country in different case land in one ISO
    bucket, so popular_snapshot(country="RU") sees both."""
    community_scans.record_scan(
        scan_id="canonscan01", account_actor_id=_test_actor_id("canon-a"),
        country="ru", region="Moscow", disease="leaf_spot",
        species="Spathiphyllum blandum",
    )
    community_scans.record_scan(
        scan_id="canonscan02", account_actor_id=_test_actor_id("canon-b"),
        country="RU", region="Moscow", disease="leaf_spot",
        species="Monstera deliciosa",
    )

    snap = community_popular.popular_snapshot(country="RU")
    assert snap["total"] == 2
    species = {row["species"] for row in snap["top_species"]}
    assert species == {"Spathiphyllum blandum", "Monstera deliciosa"}

    # The query side canonicalizes too, and an unknown country finds nothing.
    assert community_popular.popular_snapshot(country="ru")["total"] == 2
    assert community_popular.popular_snapshot(country="Narnia")["total"] == 0
