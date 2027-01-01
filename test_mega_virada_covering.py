# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import pytest

from mega_virada_covering import (
    CoveringDesignSpec,
    GenerateCoveringGroupUseCase,
    GreedyCoveringDesignSolver,
    OptimalC1064Solver,
    verify_guarantee,
)


class TestCoveringDesignC1064:
    def test_rejects_invalid_pool(self) -> None:
        with pytest.raises(ValueError, match="não podem se repetir"):
            CoveringDesignSpec(pool_numbers=(1, 1, 3, 4, 5, 6, 7, 8, 9, 10))

        with pytest.raises(ValueError, match="mais de 6 dezenas"):
            CoveringDesignSpec(pool_numbers=(1, 2, 3, 4, 5, 6))

    def test_greedy_solver_guarantees_quadra(self) -> None:
        pool = (4, 11, 18, 23, 29, 34, 41, 47, 52, 58)
        use_case = GenerateCoveringGroupUseCase(solver=GreedyCoveringDesignSolver())

        group = use_case.execute(pool_numbers=pool, guarantee_hits=4)
        spec = CoveringDesignSpec(pool_numbers=pool, guarantee_hits=4)

        assert len(group.games) <= 25
        assert verify_guarantee(spec, group.games) is True

    def test_optimal_solver_rejects_non_10_numbers(self) -> None:
        solver = OptimalC1064Solver()
        spec_11 = CoveringDesignSpec(
            pool_numbers=(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11),
            guarantee_hits=4,
        )
        with pytest.raises(ValueError, match="exatamente 10 dezenas"):
            solver.solve(spec_11)

    def test_optimal_solver_generates_exact_20_games_with_quadra_guarantee(self) -> None:
        pool = (4, 11, 18, 23, 29, 34, 41, 47, 52, 58)
        use_case = GenerateCoveringGroupUseCase(solver=OptimalC1064Solver(seed=2026))

        group = use_case.execute(pool_numbers=pool, guarantee_hits=4)
        spec = CoveringDesignSpec(pool_numbers=pool, guarantee_hits=4)

        assert len(group.games) == 20
        assert verify_guarantee(spec, group.games) is True

