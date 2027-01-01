# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import pytest

from lotofacil import (
    CompositeLotofacilFilter,
    FrameFilter,
    GenerateLotofacilPortfolioUseCase,
    LotofacilGame,
    OddParityFilter,
    RandomLotofacilGenerator,
    RepeatedFromLastDrawFilter,
    SumRangeFilter,
    format_lotofacil_as_text,
)


class TestLotofacilDomain:
    def test_rejects_invalid_game(self) -> None:
        with pytest.raises(ValueError, match="exatamente 15"):
            LotofacilGame((1, 2, 3, 4, 5))

        with pytest.raises(ValueError, match="entre 1 e 25"):
            LotofacilGame((1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 26))

    def test_generates_filtered_lotofacil_portfolio(self) -> None:
        last_draw = LotofacilGame(
            (1, 2, 4, 5, 7, 9, 11, 12, 14, 16, 18, 20, 22, 23, 25)
        )
        composite = CompositeLotofacilFilter(
            filters=[
                FrameFilter(min_frame=9, max_frame=11),
                OddParityFilter(min_odds=7, max_odds=9),
                SumRangeFilter(min_sum=180, max_sum=210),
                RepeatedFromLastDrawFilter(
                    last_draw=last_draw, min_repeated=8, max_repeated=10
                ),
            ]
        )
        use_case = GenerateLotofacilPortfolioUseCase(
            generator=RandomLotofacilGenerator(seed=2026)
        )
        games = use_case.execute(quantity=5, game_filter=composite)

        assert len(games) == 5
        for g in games:
            assert 9 <= g.frame_count <= 11
            assert 7 <= g.odd_count <= 9
            assert 180 <= g.total_sum <= 210
            assert 8 <= g.repeated_from(last_draw) <= 10

        txt = format_lotofacil_as_text(games, last_draw=last_draw)
        assert "LOTOFÁCIL - PORTFÓLIO DE JOGOS FILTRADOS" in txt
        assert "Total: 5 jogos" in txt

